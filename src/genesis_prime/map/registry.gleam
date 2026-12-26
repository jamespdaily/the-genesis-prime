//// Maps: the registry that finds a map by its id and starts it on the first
//// ask. It is a plain actor, not a rule: it makes no game decision, only
//// "running, or start it", as the store's factory supervisor makes none.
//// One actor serialises the finds, so two connections that enter a map at
//// once never start it twice.
////
//// ```
//// world supervisor (rest_for_one, 3 restarts in 10 s)       permanent
////  ├─ creature registry: OTP's pg scope, named               permanent
////  ├─ unit registry: OTP's pg scope, named                   permanent
////  ├─ Maps: this actor, named                               permanent
////  ├─ creature supervisor: factory supervisor, named         permanent
////  ├─ map supervisor: factory supervisor, named              permanent
////  │    └─ one map per MapId: service shell + map rule, unnamed  temporary
////  └─ unit supervisor: factory supervisor, named             permanent
//// ```
////
//// Find, from the asker's side (the server's directory and `Locate`, in the
//// asker's process):
////
//// ```
//// directory                       Maps                        map supervisor
////   find_or_start(map) ──call──▶ known: the map's process
////                                 else start_child(map)  ──▶ starts the map
////                                 monitor it, keep it
////   ◀── Ok(MapProcess) ◀─────────
////   service.call_subject(map's subject, Join, reply) ──────────────▶ map
//// ```
////
//// - **The call is timed**: a call up the tree to a registry (the
////   designing-processes skill). It ends at the asker's deadline: an ask's
////   own, which the directory is given, so the lookup never holds the asker
////   past it, and a watch's, which the server's locate makes from the time a
////   watch's call may take. `find_or_start` answers `Error(Nil)` for no answer
////   in time, Maps not running or a start that fails, which the asker's shell
////   gives its rule as `NotRunning`.
//// - **A find says why it found nothing** (`FindFailure`): `NotFound` when Maps
////   answered that the map is not running as that run, or is not running
////   itself, and `NoReply` when it gave no answer by the deadline. A leave's
////   ask (`ask_run`) tells them apart: a map that is not running holds no
////   player, so the asker goes on (`NotRunning`); a Maps that did not answer
////   may have a live map holding the player, so the directory says no reply
////   came (`NoReplyInTime`), the asker's rule gets `NoAnswerInTime` and its
////   connection ends, which drops the player by the map's watch on it.
//// - **Incarnations.** Each start gets a new incarnation, unique in the
////   node's life, and the map answers it with every `Joined`; `find` takes
////   it, so a joiner watches the run that holds its player, and a watch on a
////   run that ended ends at once.
//// - **Why not a rule.** Maps' only choice is "running, or start it", like
////   the connection registry (a `pg` scope) and the store's factory
////   supervisor, which are OTP processes with no rule. It holds process
////   handles, which a rule may not, and makes no game decision to replay.
//// - **`find`** answers only a running map and never starts one; a watch
////   uses it, so watching a map that is not running ends the watch at once, and
////   so does `ask_run`.
//// - **A map ends.** Maps' monitor drops it, so the next find starts it
////   again, empty. A find that reaches Maps before its monitor's DOWN holds a process that is
////   no longer alive: it is dropped (`is_alive`) and the map started in its place, so a
////   player's join after its map crashed never reaches the dead run. The dropped run's monitor
////   is the only one its DOWN matches, so a DOWN that arrives late never forgets the
////   replacement. Its players' units end with `MapLost` and their connections join the new run.
//// - **Maps restarts.** It is the third child under `rest_for_one`, so the
////   creature, map and unit supervisors restart with it and every creature,
////   unit and map ends: a registry that lost its list must not start a
////   second copy of a running map. The unit supervisor is after the map supervisor, so it stops first and
////   every unit ends with `MapEnded` while its map stands, or with no last message when it had not
////   begun; so every player's connection ends with reason 8 and its client logs in again.
//// - **A map starts its creatures while Maps waits.** Maps holds the call that
////   starts a map until the map has started, and the map starts its creatures as
////   it starts (genesis_prime/unit/creature/creature_supervisor), so a creature
////   cannot find its run through Maps: it is given the run's pid.
//// - **The map supervisor restarts alone.** Every map ends, and so does the unit supervisor after
////   it: Maps' monitors drop each map, and the next finds start them again.
//// - **The server stopping.** The world subtree starts before the login and
////   game subtrees, so it stops after them: no connection is left asking a
////   map that has stopped.
//// - **A late reply.** An asker that gave up at its deadline may still be sent
////   Maps' reply, which waits unread in its mailbox: the asker is a
////   connection, and a lookup that failed ends it (the ask's outcome is
////   `NoAnswerInTime`, a watch's end is `WatchEnded`, each ending the
////   connection), so the reply goes with it.

import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/service/service.{
  type Call, type Sent, NoReplyInTime,
}
import genesis_prime/platform/step/runtime
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Monitor, type Name, type Pid, type Subject}
import gleam/int
import gleam/list
import gleam/order
import gleam/otp/actor
import gleam/otp/factory_supervisor
import gleam/otp/supervision.{type ChildSpecification}
import gleam/result

/// A running map: its process, to watch, its subject, to ask, and the
/// incarnation it was started with.
pub type MapProcess {
  MapProcess(
    pid: Pid,
    subject: Subject(Call(map_message.Message, map_message.Outgoing)),
    incarnation: Int,
  )
}

/// What the map supervisor starts a map with: its id, and an incarnation
/// Maps takes from `runtime.unique_id` as it starts it.
pub type MapStart {
  MapStart(map: MapId, incarnation: Int)
}

/// The map supervisor's messages.
pub type MapSupervisor =
  factory_supervisor.Message(
    MapStart,
    Subject(Call(map_message.Message, map_message.Outgoing)),
  )

/// What a find does when the map is not running.
pub type Lookup {
  /// Start the map.
  FindOrStart
  /// Answer that it is not running.
  FindOnly
}

/// What reaches Maps.
pub opaque type Message {
  /// Find the map; start it when `lookup` is `FindOrStart` and it is not
  /// running.
  Find(map: MapId, lookup: Lookup, reply: Subject(Result(MapProcess, Nil)))
  /// The maps that run: each with its process, in the order of their ids.
  Running(reply: Subject(List(RunningMap)))
  /// A map Maps started has ended.
  MapEnded(down: process.Down)
}

/// Maps' state: each running map by its id, with its monitor.
type State {
  State(
    supervisor: Name(MapSupervisor),
    maps: Dict(MapId, #(MapProcess, Monitor)),
  )
}

/// How long Maps has to stop, in milliseconds: it holds nothing to save.
const shutdown_ms = 1000

/// Maps, named, as a permanent child of the world supervisor.
pub fn supervised(
  name name: Name(Message),
  supervisor supervisor: Name(MapSupervisor),
) -> ChildSpecification(Subject(Message)) {
  supervision.worker(fn() {
    actor.new_with_initialiser(5000, fn(subject) {
      let selector =
        process.new_selector()
        |> process.select(subject)
        |> process.select_monitors(MapEnded)
      Ok(
        actor.initialised(State(supervisor:, maps: dict.new()))
        |> actor.selecting(selector)
        |> actor.returning(subject),
      )
    })
    |> actor.on_message(handle)
    |> actor.named(name)
    |> actor.start
  })
  |> supervision.restart(supervision.Permanent)
  |> supervision.timeout(ms: shutdown_ms)
}

/// The map supervisor, named, whose children are maps started by `start`,
/// each temporary: a map that ends is started again by the next find. A map
/// has `shutdown_ms` to stop.
pub fn map_supervisor(
  name name: Name(MapSupervisor),
  shutdown_ms shutdown_ms: Int,
  start start: fn(MapStart) ->
    actor.StartResult(Subject(Call(map_message.Message, map_message.Outgoing))),
) -> ChildSpecification(
  factory_supervisor.Supervisor(
    MapStart,
    Subject(Call(map_message.Message, map_message.Outgoing)),
  ),
) {
  service.temporary_factory(name:, shutdown_ms:, start:)
}

/// The running map, started when it is not running: `Error(Nil)` when Maps
/// does not answer by `deadline_ms` on the monotonic clock (the asker's
/// ask's deadline), is not running, or the start fails.
pub fn find_or_start(
  maps maps: Name(Message),
  map map: MapId,
  deadline_ms deadline_ms: Int,
) -> Result(MapProcess, Nil) {
  ask(maps:, map:, lookup: FindOrStart, deadline_ms:)
  |> result.replace_error(Nil)
}

/// Why a find of a running map gave no process.
pub type FindFailure {
  /// Maps answered, or is not running: the map is not running, or runs as
  /// another incarnation. A map that is not running holds no player.
  NotFound
  /// Maps gave no answer by the deadline, so whether the map is running is not
  /// known: a live map may still hold the asker's player.
  NoReply
}

/// The run of the map with this incarnation, never started, found by
/// `deadline_ms` on the monotonic clock (the asker's ask's deadline, as
/// `find_or_start` takes it): `NotFound` when it is not running (another
/// incarnation is not it), `NoReply` when Maps does not answer by the
/// deadline. A watch's locate and the leave's ask use it.
pub fn find(
  maps maps: Name(Message),
  map map: MapId,
  incarnation incarnation: Int,
  deadline_ms deadline_ms: Int,
) -> Result(MapProcess, FindFailure) {
  use found <- result.try(ask(maps:, map:, lookup: FindOnly, deadline_ms:))
  case found.incarnation == incarnation {
    True -> Ok(found)
    False -> Error(NotFound)
  }
}

/// One running map: its id and its process, whose incarnation says which run it is.
pub type RunningMap {
  RunningMap(map: MapId, process: MapProcess)
}

/// The maps that run, in the order of their ids, by `deadline_ms` on the monotonic clock:
/// `Error(Nil)` when Maps is not running or gives no answer by the deadline, never an empty
/// list, which says no map runs. A page that lists the live world uses it.
pub fn running(
  maps maps: Name(Message),
  deadline_ms deadline_ms: Int,
) -> Result(List(RunningMap), Nil) {
  call(maps:, deadline_ms:, message: Running)
  |> result.replace_error(Nil)
}

/// Sends Maps the ask for the maps that run, with a reply subject the caller owns, and gives
/// Maps' pid for the caller to monitor: `Error(Nil)` when no process holds the name. Nothing
/// waits here, so an answer that comes after the caller gave up reaches the caller's own
/// mailbox, where the caller takes it off; `running` makes its subject inside the call, so a
/// late answer stays in the caller's mailbox for good.
pub fn ask_running(
  maps maps: Name(Message),
  reply reply: Subject(List(RunningMap)),
) -> Result(Pid, Nil) {
  service.send_by_name(maps, Running(reply:))
}

/// Serves a connection's ask of the run of a map: the message is sent to the
/// run `find` finds, which is never started, and its answer goes to `reply`.
/// `Error(Nil)` when the map is not running (the asker's shell gives its rule
/// `NotRunning`). When Maps gives no answer by the deadline the result is
/// `Ok(NoReplyInTime)` with nothing sent, and the asker's shell gives its rule
/// `NoAnswerInTime` at once, never `NotRunning`: a live map is never taken for
/// an absent one.
pub fn ask_run(
  maps maps: Name(Message),
  map map: MapId,
  incarnation incarnation: Int,
  message message: map_message.Message,
  deadline_ms deadline_ms: Int,
  reply reply: fn(map_message.Outgoing) -> Nil,
) -> Result(Sent, Nil) {
  find(maps:, map:, incarnation:, deadline_ms:)
  |> asked_of(message:, reply:)
}

/// `ask_run` for whichever run of the map is running: the message goes to it, the map is
/// never started.
pub fn ask_any(
  maps maps: Name(Message),
  map map: MapId,
  message message: map_message.Message,
  deadline_ms deadline_ms: Int,
  reply reply: fn(map_message.Outgoing) -> Nil,
) -> Result(Sent, Nil) {
  ask(maps:, map:, lookup: FindOnly, deadline_ms:)
  |> asked_of(message:, reply:)
}

/// Sends the run of a map a find gave the message, as `ask_run` says.
fn asked_of(
  found found: Result(MapProcess, FindFailure),
  message message: map_message.Message,
  reply reply: fn(map_message.Outgoing) -> Nil,
) -> Result(Sent, Nil) {
  case found {
    Ok(found) -> service.call_subject(found.subject, message, reply)
    Error(NotFound) -> Error(Nil)
    Error(NoReply) -> Ok(NoReplyInTime)
  }
}

/// Sends Maps the find and waits for its reply until the deadline.
fn ask(
  maps maps: Name(Message),
  map map: MapId,
  lookup lookup: Lookup,
  deadline_ms deadline_ms: Int,
) -> Result(MapProcess, FindFailure) {
  use found <- result.try(
    call(maps:, deadline_ms:, message: fn(reply) { Find(map:, lookup:, reply:) }),
  )
  result.replace_error(found, NotFound)
}

/// Sends Maps a message that carries a reply subject and waits for the reply until
/// the deadline. An ask whose deadline has passed is never sent, and a reply that is
/// already queued once the deadline passes is never taken. `NotFound` when Maps is not
/// running, `NoReply` when it gives no answer in time.
fn call(
  maps maps: Name(Message),
  deadline_ms deadline_ms: Int,
  message message: fn(Subject(answer)) -> Message,
) -> Result(answer, FindFailure) {
  use _left <- result.try(
    time_left(deadline_ms) |> result.replace_error(NoReply),
  )
  let reply = process.new_subject()
  use _pid <- result.try(
    service.send_by_name(maps, message(reply))
    |> result.replace_error(NotFound),
  )
  use left <- result.try(
    time_left(deadline_ms) |> result.replace_error(NoReply),
  )
  process.receive(reply, within: left) |> result.replace_error(NoReply)
}

/// The time left until the deadline on the monotonic clock, or `Error(Nil)`
/// when it has passed.
fn time_left(deadline_ms: Int) -> Result(Int, Nil) {
  case deadline_ms - runtime.now().monotonic_ms {
    left if left > 0 -> Ok(left)
    _ -> Error(Nil)
  }
}

fn handle(state: State, message: Message) -> actor.Next(State, Message) {
  case message {
    Find(map:, lookup:, reply:) -> {
      let #(state, found) = find_in(state:, map:, lookup:)
      process.send(reply, found)
      actor.continue(state)
    }
    Running(reply:) -> {
      process.send(reply, running_maps(state))
      actor.continue(state)
    }
    MapEnded(down:) -> actor.continue(forget(state:, down:))
  }
}

/// The maps Maps holds, by world and then instance.
fn running_maps(state: State) -> List(RunningMap) {
  dict.to_list(state.maps)
  |> list.sort(fn(first, second) {
    int.compare(first.0.world_id, second.0.world_id)
    |> order.break_tie(int.compare(first.0.instance, second.0.instance))
  })
  |> list.map(fn(held) { RunningMap(map: held.0, process: held.1.0) })
}

/// The running map, or, for `FindOrStart`, the map just started. A held run that is no longer
/// alive is dropped first, with its monitor, as its DOWN has not reached Maps yet.
fn find_in(
  state state: State,
  map map: MapId,
  lookup lookup: Lookup,
) -> #(State, Result(MapProcess, Nil)) {
  case dict.get(state.maps, map) {
    Ok(#(running, monitor)) ->
      case process.is_alive(running.pid) {
        True -> #(state, Ok(running))
        False -> {
          process.demonitor_process(monitor)
          find_in(
            state: State(..state, maps: dict.delete(state.maps, map)),
            map:,
            lookup:,
          )
        }
      }
    Error(Nil) ->
      case lookup {
        FindOrStart -> start_map(state:, map:)
        FindOnly -> #(state, Error(Nil))
      }
  }
}

/// Starts the map under the map supervisor with a new incarnation, and keeps
/// it with a monitor. `Error(Nil)` when the map supervisor is not running or
/// the map does not start.
fn start_map(
  state state: State,
  map map: MapId,
) -> #(State, Result(MapProcess, Nil)) {
  let incarnation = runtime.unique_id()
  case
    service.start_child(
      supervisor: state.supervisor,
      argument: MapStart(map:, incarnation:),
    )
  {
    Error(error) -> {
      service.warn_unless_not_running(error)
      #(state, Error(Nil))
    }
    Ok(started) -> {
      let running =
        MapProcess(pid: started.pid, subject: started.data, incarnation:)
      let monitor = process.monitor(started.pid)
      #(
        State(..state, maps: dict.insert(state.maps, map, #(running, monitor))),
        Ok(running),
      )
    }
  }
}

/// Drops the map whose monitor fired, so the next find starts it again.
fn forget(state state: State, down down: process.Down) -> State {
  let monitor = runtime.down_monitor(down)
  State(
    ..state,
    maps: dict.filter(state.maps, fn(_map, held) { held.1 != monitor }),
  )
}
