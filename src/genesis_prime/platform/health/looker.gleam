//// The looker: one actor that, each tick, lists the running maps, asks each once for its look,
//// gathers the answers under one deadline and writes one record of them.
////
//// ```text
//// tick ─► list the maps ─► ask each map once ─► gather ─► write ─► arm the next tick
////          (registry         (monitor each        (one        (look.rec)  (after the write,
////           bound)            ask)                 deadline)               so ticks never queue)
//// ```
////
//// Rules:
//// - One ask is outstanding for each key: Maps (for the list) or a map's id with its incarnation.
////   A key still outstanding at a tick is not asked again, and its map is listed as not answering.
//// - Each outstanding ask holds a monitor on the process asked. An answer, or the death of that
////   process, ends the ask and removes its monitor.
//// - An answer or a death that comes after the tick it was asked in is late: its ask is ended
////   and its data dropped, and the next tick asks again. A late answer is never written into a
////   later record.
//// - A map that ends before it answers is listed as ended, with no wait for the bound. A map that
////   does not answer within the bound is listed as not answering.
//// - A list that does not come within the registry's bound, or whose asker has ended, gives a
////   record whose maps are not listed, and no map is asked in that tick.
//// - The record's times are read on the settings' clock: `began_ms` before the list is asked for,
////   `ended_ms` after the gather.
//// - A wait ends when its answers have all come or its `Deadline` does: the looker asks the
////   settings for the deadline when the wait begins, and one that comes when its wait has ended
////   ends nothing. What is already waiting in the mailbox when the deadline comes is taken first.
//// - A map's answer is made into a record in the looker, never in the map: the map's process
////   hands over a function and the looker calls it for an answer it keeps.
////
//// Evidence: the sampler (`sampler.gleam`), whose tick this follows: the sequence number is taken
//// each tick, a failed write is one warning and a write that works again is one line, and the
//// next tick is armed after the write ends. The map's answer is `look.Outcome`.
////
//// Gaps:
//// - A map that does not answer is listed as not answering whatever the cause; the looker does
////   not know a stuck map from a slow one.
//// - The ask table holds one entry for each ask not yet ended, so a map that never answers and
////   never ends holds its entry and its monitor until it does one of them.
//// - A player's place in the record is the last move the connection told the map: it is behind
////   the player by at most one period, one collection and one connection tick.
//// - A restarted looker loses its ask table, Maps' ask included: it sends at most the restart
////   intensity in extra looks to each map that is blocked, in each period, and one more ask for
////   the list.
//// - `seq` and `generation` come from the counters in the settings, which outlive the looker, so
////   a restarted looker goes on from where the last one stopped.
//// - `say` repeats the shape of `sampler.say` with the look record's own words.
////
//// The two gaps about players' places and about a restart reach the coverage measure through
//// `gaps`.

import genesis_prime/data/gap
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/health/health.{
  type Deadline, type LookChild, type LookSettings, type Target, type Tick,
  Deadline, ForAnswers, ForListing, LookChild, Tick,
}
import genesis_prime/platform/health/look.{
  type MapEntry, type Outcome, EndedBeforeAnswer, MapEntry, NotAnswering,
}
import genesis_prime/platform/health/look_file
import genesis_prime/platform/health/report.{
  type Notice, type Streak, FirstFailure, NoNotice, Writing, WritingAgain,
}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step
import gleam/bool
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Monitor, type Selector, type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/otp/supervision.{type ChildSpecification}
import gleam/result
import gleam/string
import simplifile.{type FileError}

/// What one ask is about: Maps' list, or one run of one map.
type Key {
  Listing
  Run(map: MapId, incarnation: Int)
}

/// An ask not yet ended: the monitor on the process asked, and the tick it was asked in.
type Ask {
  Ask(monitor: Monitor, tick: Int)
}

/// What a map said, with the key and the tick it was asked for, so that a reply to an ask that
/// has ended is told from the reply to the ask now outstanding. `answer` makes the `Outcome` of
/// what the map said, and the looker calls it for an answer it keeps.
type Reply {
  Reply(key: Key, tick: Int, answer: fn() -> Outcome)
}

/// What reaches the looker from the processes it asks, and from its own deadlines.
type Incoming(running) {
  Listed(List(running))
  Replied(Reply)
  Down(process.Down)
  Expired(Deadline)
}

type Message(running) {
  Ticked(Tick)
  Incoming(Incoming(running))
}

/// What an ask came to within the tick it was asked in. `GotOutcome` holds the function that
/// makes what a map said into an `Outcome`, so that it runs once, in the looker, for an answer
/// the record holds.
type Got(running) {
  GotList(List(running))
  GotOutcome(fn() -> Outcome)
  GotDown
}

/// What the looker holds between ticks: its settings, its generation, the subjects it is told
/// on, the selector for what the processes it asks and its own deadlines send, whether its last
/// write failed and the asks not yet ended.
type State(running) {
  State(
    settings: LookSettings(running),
    generation: Int,
    ticks: Subject(Tick),
    listings: Subject(List(running)),
    replies: Subject(Reply),
    deadlines: Subject(Deadline),
    incoming: Selector(Incoming(running)),
    streak: Streak,
    /// The asks not yet ended. A restarted looker loses them, Maps' ask included: each blocked
    /// map is sent at most the restart intensity in extra looks in a period, and Maps one more
    /// ask for the list.
    asks: Dict(Key, Ask),
  )
}

/// One listed map as the tick placed it: its entry in the record's order, and whether it was
/// asked in this tick. A map not asked has its outcome already.
type Placed {
  Placed(map: MapId, key: Key, known: Option(Outcome))
}

/// The looker as `Settings` holds it: the settings' file, period and bounds, and the child
/// specification the status supervisor starts it by.
pub fn child(settings: LookSettings(running)) -> LookChild {
  LookChild(
    file: settings.file,
    period_ms: settings.period_ms,
    registry_bound_ms: settings.registry_bound_ms,
    ask_bound_ms: settings.ask_bound_ms,
    supervised: supervised(settings, _),
  )
}

/// The looker as a permanent child of the status supervisor, with the shutdown time given: the
/// status supervisor gives both its children the one time the settings name.
pub fn supervised(
  settings: LookSettings(running),
  shutdown_ms: Int,
) -> ChildSpecification(Subject(Tick)) {
  supervision.worker(fn() { start(settings) })
  |> supervision.restart(supervision.Permanent)
  |> supervision.timeout(ms: shutdown_ms)
}

/// Starts the looker. It sends itself its first tick, and gives the subject a tick is sent to.
pub fn start(
  settings: LookSettings(running),
) -> actor.StartResult(Subject(Tick)) {
  actor.new_with_initialiser(5000, fn(_subject) {
    let ticks = process.new_subject()
    let listings = process.new_subject()
    let replies = process.new_subject()
    let deadlines = process.new_subject()
    let incoming =
      process.new_selector()
      |> process.select_map(listings, Listed)
      |> process.select_map(replies, Replied)
      |> process.select_map(deadlines, Expired)
      |> process.select_monitors(Down)
    let idle =
      process.new_selector()
      |> process.select_map(ticks, Ticked)
      |> process.merge_selector(process.map_selector(incoming, Incoming))
    let generation = health.next_generation(settings.counters)
    process.send(ticks, Tick)
    Ok(
      actor.initialised(State(
        settings:,
        generation:,
        ticks:,
        listings:,
        replies:,
        deadlines:,
        incoming:,
        streak: Writing,
        asks: dict.new(),
      ))
      |> actor.selecting(idle)
      |> actor.returning(ticks),
    )
  })
  |> actor.on_message(handle)
  |> actor.start
}

/// A tick, or what a process asked in an earlier tick sends between ticks: the latter is late,
/// so its ask ends and its data is dropped, and a deadline between ticks is late too.
fn handle(
  state: State(running),
  message: Message(running),
) -> actor.Next(State(running), Message(running)) {
  case message {
    Ticked(Tick) -> actor.continue(tick(state))
    Incoming(incoming) -> {
      let #(state, _dropped) = take(state, between_ticks, incoming, dict.new())
      actor.continue(state)
    }
  }
}

/// The tick no ask belongs to: ticks are numbered from 1.
const between_ticks = 0

/// One tick: takes the next sequence number and reads the clock, lists the running maps, asks
/// each map not already asked, gathers the answers, reads the clock again, and writes the record
/// with one write. It says once when the writing stops or starts again, and asks for the next
/// tick after the write has ended, so a slow collection or disk stretches the period and ticks
/// never queue.
fn tick(state: State(running)) -> State(running) {
  let settings = state.settings
  let seq = health.next_seq(settings.counters)
  let began_ms = settings.clock()
  let #(state, listed) = list_maps(state, seq)
  let #(state, listing) = case listed {
    Ok(maps) -> {
      let #(state, entries) = look_at(state, seq, maps)
      #(state, Ok(entries))
    }
    Error(Nil) -> #(state, Error(Nil))
  }
  let ended_ms = settings.clock()
  let current =
    look.assemble(
      seq:,
      generation: state.generation,
      began_ms:,
      ended_ms:,
      listing:,
    )
  let written = look_file.write(file: settings.file, text: look.encode(current))
  let #(streak, notice) =
    report.after_attempt(state.streak, result.is_ok(written))
  say(notice, settings.file, written)
  settings.schedule(state.ticks, settings.period_ms)
  State(..state, streak:)
}

/// The running maps, or an error when Maps gives no list before the registry's deadline, ends
/// before it gives one, is not there, or still holds the ask of an earlier tick. In the last case
/// nothing is asked, so the registry's queue holds one ask whatever its delay.
fn list_maps(
  state: State(running),
  seq: Int,
) -> #(State(running), Result(List(running), Nil)) {
  let settings = state.settings
  case dict.has_key(state.asks, Listing) {
    True -> #(state, Error(Nil))
    False ->
      case settings.ask_running(state.listings) {
        Error(Nil) -> #(state, Error(Nil))
        Ok(registry) -> {
          let state = ask_made(state, Listing, registry, seq)
          let #(state, got) =
            gather(
              state,
              Deadline(tick: seq, wait: ForListing),
              [Listing],
              settings.registry_bound_ms,
              dict.new(),
            )
          case dict.get(got, Listing) {
            Ok(GotList(running)) -> #(state, Ok(running))
            Ok(GotOutcome(_)) | Ok(GotDown) | Error(Nil) -> #(state, Error(Nil))
          }
        }
      }
  }
}

/// The record's entries for the listed maps, in the order listed: each map not already asked
/// is asked at once, and the answers are gathered under one deadline.
fn look_at(
  state: State(running),
  seq: Int,
  maps: List(running),
) -> #(State(running), List(MapEntry)) {
  let #(state, placed) =
    list.map_fold(maps, state, fn(state, running) {
      ask_map(state, seq, state.settings.target_of(running))
    })
  let known =
    list.fold(placed, dict.new(), fn(got, one) {
      case one.known {
        Some(outcome) -> dict.insert(got, one.key, GotOutcome(fn() { outcome }))
        None -> got
      }
    })
  let asked =
    list.filter_map(placed, fn(one) {
      case one.known {
        None -> Ok(one.key)
        Some(_) -> Error(Nil)
      }
    })
  let #(state, got) =
    gather(
      state,
      Deadline(tick: seq, wait: ForAnswers),
      asked,
      state.settings.ask_bound_ms,
      known,
    )
  let entries =
    list.map(placed, fn(one) {
      MapEntry(map: one.map, outcome: outcome_of(got, one.key))
    })
  #(state, entries)
}

/// Asks one map for its look unless the ask of an earlier tick is still outstanding, which
/// leaves the map not answering, and monitors the process asked. A map the ask cannot be sent to
/// has ended.
fn ask_map(
  state: State(running),
  seq: Int,
  target: Target,
) -> #(State(running), Placed) {
  let key = Run(map: target.map, incarnation: target.incarnation)
  let placed = fn(known) { Placed(map: target.map, key:, known:) }
  case dict.has_key(state.asks, key) {
    True -> #(state, placed(Some(NotAnswering)))
    False ->
      case
        target.ask(fn(answer) {
          process.send(state.replies, Reply(key:, tick: seq, answer:))
        })
      {
        Error(Nil) -> #(state, placed(Some(EndedBeforeAnswer)))
        Ok(asked) -> #(ask_made(state, key, asked, seq), placed(None))
      }
  }
}

/// Holds the ask just sent to the process at `asked`, with a monitor on it.
fn ask_made(
  state: State(running),
  key: Key,
  asked: process.Pid,
  seq: Int,
) -> State(running) {
  let ask = Ask(monitor: process.monitor(asked), tick: seq)
  State(..state, asks: dict.insert(state.asks, key, ask))
}

/// What a map's entry says: what it answered (made into an `Outcome` here, in the looker), ended
/// before answering, or not answering when nothing came by the deadline.
fn outcome_of(got: Dict(Key, Got(running)), key: Key) -> Outcome {
  case dict.get(got, key) {
    Ok(GotOutcome(make)) -> make()
    Ok(GotDown) -> EndedBeforeAnswer
    Ok(GotList(_)) | Error(Nil) -> NotAnswering
  }
}

/// Takes what the asked processes send until every key in `asked` has come to something or
/// `deadline` has come, whichever is first; `bound_ms` is how long after the call the settings
/// are asked to send it. A message already waiting when the deadline comes is taken too. Nothing
/// is asked for when every key has come to something already.
fn gather(
  state: State(running),
  deadline: Deadline,
  asked: List(Key),
  bound_ms: Int,
  got: Dict(Key, Got(running)),
) -> #(State(running), Dict(Key, Got(running))) {
  use <- bool.guard(when: all_in(asked, got), return: #(state, got))
  state.settings.deadline(state.deadlines, deadline, bound_ms)
  gather_until(state, deadline, asked, got)
}

/// Whether every key in `asked` has come to something.
fn all_in(asked: List(Key), got: Dict(Key, Got(running))) -> Bool {
  list.all(asked, dict.has_key(got, _))
}

fn gather_until(
  state: State(running),
  deadline: Deadline,
  asked: List(Key),
  got: Dict(Key, Got(running)),
) -> #(State(running), Dict(Key, Got(running))) {
  use <- bool.guard(when: all_in(asked, got), return: #(state, got))
  let incoming = process.selector_receive_forever(state.incoming)
  case incoming {
    Expired(coming) if coming == deadline ->
      take_waiting(state, deadline.tick, got)
    Listed(_) | Replied(_) | Down(_) | Expired(_) -> {
      let #(state, got) = take(state, deadline.tick, incoming, got)
      gather_until(state, deadline, asked, got)
    }
  }
}

/// Takes what is waiting in the mailbox now and nothing that has not come.
fn take_waiting(
  state: State(running),
  tick: Int,
  got: Dict(Key, Got(running)),
) -> #(State(running), Dict(Key, Got(running))) {
  case process.selector_receive(from: state.incoming, within: 0) {
    Error(Nil) -> #(state, got)
    Ok(incoming) -> {
      let #(state, got) = take(state, tick, incoming, got)
      take_waiting(state, tick, got)
    }
  }
}

/// Takes one message from an asked process. The ask it answers ends and its monitor is removed.
/// What it says is kept in `got` when the ask was made in `tick`, and dropped when the ask is
/// of an earlier tick. A reply to an ask that has already ended changes nothing, and nor does a
/// deadline that is not the one the looker waits for.
fn take(
  state: State(running),
  tick: Int,
  incoming: Incoming(running),
  got: Dict(Key, Got(running)),
) -> #(State(running), Dict(Key, Got(running))) {
  case incoming {
    Listed(maps) -> end_ask(state, tick, Listing, GotList(maps), got)
    Replied(Reply(key:, tick: asked_in, answer:)) ->
      case dict.get(state.asks, key) {
        Ok(Ask(tick: held, ..)) if held == asked_in ->
          end_ask(state, tick, key, GotOutcome(answer), got)
        Ok(_) | Error(Nil) -> #(state, got)
      }
    Down(down) ->
      case ask_on(state.asks, runtime.down_monitor(down)) {
        Ok(key) -> end_ask(state, tick, key, GotDown, got)
        Error(Nil) -> #(state, got)
      }
    Expired(_) -> #(state, got)
  }
}

/// The key of the ask held on `monitor`.
fn ask_on(asks: Dict(Key, Ask), monitor: Monitor) -> Result(Key, Nil) {
  dict.to_list(asks)
  |> list.find(fn(entry) { { entry.1 }.monitor == monitor })
  |> result.map(fn(entry) { entry.0 })
}

/// Ends the ask for `key`: removes it and its monitor, and keeps `what` when the ask was made
/// in `tick`.
fn end_ask(
  state: State(running),
  tick: Int,
  key: Key,
  what: Got(running),
  got: Dict(Key, Got(running)),
) -> #(State(running), Dict(Key, Got(running))) {
  case dict.get(state.asks, key) {
    Error(Nil) -> #(state, got)
    Ok(ask) -> {
      process.demonitor_process(ask.monitor)
      let state = State(..state, asks: dict.delete(state.asks, key))
      case ask.tick == tick {
        True -> #(state, dict.insert(got, key, what))
        False -> #(state, got)
      }
    }
  }
}

/// What a write's end says to the log: one warning when the writing stops, one line at info
/// when it starts again, nothing for the ticks between.
fn say(notice: Notice, file: String, written: Result(Nil, FileError)) -> Nil {
  case notice, written {
    FirstFailure, Error(error) ->
      runtime.log(
        step.LogWarning,
        "The look record could not be written to "
          <> file
          <> " ("
          <> string.inspect(error)
          <> "); it is tried again each period",
        step.no_one,
      )
    WritingAgain, _ ->
      runtime.log(
        step.LogInfo,
        "The look record is written again to " <> file,
        step.no_one,
      )
    FirstFailure, Ok(Nil) | NoNotice, _ -> Nil
  }
}

/// What the looker leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Look file",
      missing: "where a player stands: a player's place in the look is the last move the connection told the map, behind the player by at most one period, one collection and one connection tick",
    ),
    gap.Entry(
      area: "Look file",
      missing: "the asks a restarted looker had out: it forgets them, Maps' ask included, so each map that is blocked is sent at most the restart intensity in extra looks in a period, and Maps one more ask for its list",
    ),
  ]
}
