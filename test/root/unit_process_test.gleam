//// The unit's process rule (genesis_prime/unit/process): what each input of the service shell
//// makes of the unit's taker and what the outs become, and the process tests of the unit
//// supervisor, the registry and the shell (the Design, 4 and 5, D7 to D13).

import character/world_entry_support
import genesis_prime/character/barrier
import genesis_prime/character/character.{State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{ToLink, ToUnit}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/camp_request.{CampRequest}
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/chat_line_accepted
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/quest_abandon.{QuestAbandon}
import genesis_prime/data/message/unit_create_player.{UnitCreatePlayer}
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/generation
import genesis_prime/platform/health/health
import genesis_prime/platform/recording/recorder.{type WriteError}
import genesis_prime/platform/recording/wire_recording
import genesis_prime/platform/recording/writer
import genesis_prime/platform/seed
import genesis_prime/platform/service/service
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/socket/script.{type Players, Script}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{
  type Address, type Effect, Connection, ConnectionId, Map, OwnEffect, OwnEvent,
  Send, ServiceTimerFired, StartServiceTimer, Started, Stop, Stopping, Told,
  WatchEnded, Woken,
}
import genesis_prime/root/server
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/combat/player_change
import genesis_prime/shared/item/gear
import genesis_prime/shared/player/character_address
import genesis_prime/shared/player/departures
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/exchange
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/player_life
import genesis_prime/unit/mail.{type Mail, type Outgoing}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out
import genesis_prime/unit/player/copy as connection_copy
import genesis_prime/unit/process as unit_process
import genesis_prime/unit/registry as unit_registry
import genesis_prime/unit/stage
import genesis_prime/unit/start.{type UnitLaunch, UnitLaunch}
import genesis_prime/unit/supervisor as unit_supervisor
import genesis_prime/unit/take
import genesis_prime/unit/tell as unit_tell
import gleam/dynamic.{type Dynamic}
import gleam/erlang/atom
import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/otp/system
import gleam/result
import gleam/set
import map/map_support
import root/ask_support
import root/unit_take_support
import simplifile
import support/already_there
import support/character_rule_driver_support as driver
import support/connection_rule_support as support
import support/driven_time
import support/event_wait
import support/game_connection_support
import support/mailbox_support
import support/map_player_support
import support/place_support
import support/recording_support
import tools/log_capture
import tools/open_wait
import tools/owned_test
import unit/cast/cast_support
import unit/life/player_life_support

const link = ConnectionId(7)

fn launch() -> UnitLaunch {
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  UnitLaunch(
    start:,
    placement:,
    link:,
    ordinal: 1,
    stamp: step.Now(monotonic_ms: 0, filetime: 0),
    writer: None,
  )
}

fn unit_process_settings() -> unit_process.Settings {
  let assert Ok(settings) =
    unit_process.settings(
      launch: launch(),
      unit_settings: unit_take_support.the_unit_settings(),
      entry_deadline_ms: 10_000,
    )
    as "the tables hold the level's rows"
  settings
}

fn state() -> unit_process.State {
  unit_process.new(unit_process_settings())
}

fn taken(
  state state: unit_process.State,
  event event: step.ServiceEvent(Mail, step.NoAnswer),
) -> #(unit_process.State, List(Effect(step.ServiceEffect(Outgoing)))) {
  let #(next, taken) =
    unit_process.step(
      state:,
      input: step.Input(now: world_entry_support.now(), event: OwnEvent(event)),
    )
  #(next, support.effects_of(taken))
}

fn taken_plain(
  state state: unit_process.State,
  event event: step.Event(step.ServiceEvent(Mail, step.NoAnswer)),
) -> #(unit_process.State, List(Effect(step.ServiceEffect(Outgoing)))) {
  let #(next, taken) =
    unit_process.step(
      state:,
      input: step.Input(now: world_entry_support.now(), event:),
    )
  #(next, support.effects_of(taken))
}

fn begun() -> unit_process.State {
  let #(state, _) = taken(state: state(), event: Started)
  let #(state, _) = taken(state:, event: begin())
  state
}

fn begin() -> step.ServiceEvent(Mail, step.NoAnswer) {
  Told(
    mail.FromHost(
      unit_message.FromCharacterTold(unit_message.Begin(
        from: unit_take_support.the_character(),
        block: [],
        quests: unit_take_support.loaded_quests(),
      )),
    ),
  )
}

fn sends(
  effects effects: List(Effect(step.ServiceEffect(Outgoing))),
) -> List(#(Address, Outgoing)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      OwnEffect(Send(to:, message:)) -> Ok(#(to, message))
      _ -> Error(Nil)
    }
  })
}

fn marked(message_id message_id: Int, mark mark: Int) -> Frame {
  Frame(message_id:, body: <<mark>>)
}

fn the_last_message(
  effects effects: List(Effect(step.ServiceEffect(Outgoing))),
) -> List(character_message.Message) {
  list.filter_map(sends(effects:), fn(sent) {
    case sent.1 {
      mail.ToCharacter(message:, ..) -> Ok(message)
      _ -> Error(Nil)
    }
  })
}

pub fn a_started_unit_watches_its_map_and_its_connection_and_starts_the_entry_deadline_test() -> Nil {
  use <- owned_test.run(20_000)
  let launch = launch()
  let #(_, effects) = taken(state: state(), event: Started)
  assert support.watches(step.Effects(effects))
    == [
      #(
        unit_process.map_watch,
        Map(launch.placement.map, launch.placement.incarnation),
      ),
      #(unit_process.character_watch, Connection(link)),
    ]
  assert list.contains(
    effects,
    OwnEffect(StartServiceTimer(unit_process.entry_deadline_timer, 10_000)),
  )
}

pub fn a_unit_writes_in_the_order_its_step_made_them_around_a_message_to_the_character_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit = unit_take_support.entered()
  let now = world_entry_support.now()
  let message = character_message.UnitLost(from: unit.address)
  let sent =
    unit_process.effects_of(
      unit:,
      link:,
      stamp: now,
      burst: False,
      held: [],
      outs: [
        out.Write(marked(1, 1)),
        out.ToCharacter(message),
        out.Write(marked(2, 2)),
      ],
    )
    |> sends
  assert sent
    == [
      #(
        Connection(link),
        mail.ToLink(
          stamp: now,
          mail: exchange.Wrote(from: unit.address, frames: [marked(1, 1)]),
        ),
      ),
      #(
        Connection(link),
        mail.ToCharacter(stamp: now, from: unit.address, message:),
      ),
      #(
        Connection(link),
        mail.ToLink(
          stamp: now,
          mail: exchange.Wrote(from: unit.address, frames: [marked(2, 2)]),
        ),
      ),
    ]
}

pub fn the_begin_step_sends_its_first_run_of_writes_as_entered_with_no_wrote_before_it_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, _) = taken(state: state(), event: Started)
  let #(_, effects) = taken(state:, event: begin())
  let assert [#(_, mail.ToLink(mail: first, ..)), ..] = sends(effects:)
    as "the burst is the step's first send"
  let assert exchange.Entered(from:, frames:) = first
    as "the first run of a Begin is Entered, never a Wrote"
  assert from == launch().placement.address
  assert frames != []
  assert list.contains(
    effects,
    OwnEffect(step.CancelServiceTimer(unit_process.entry_deadline_timer)),
  )
}

pub fn a_unit_that_gets_no_begin_within_the_entry_deadline_stops_with_an_error_line_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, _) = taken(state: state(), event: Started)
  let #(after, effects) =
    taken(state:, event: ServiceTimerFired(unit_process.entry_deadline_timer))
  assert list.contains(effects, Stop)
  assert [] == sends(effects:) as "an entering unit stops silent"
  assert list.any(effects, fn(effect) {
    case effect {
      step.Log(line) -> line.level == step.LogError
      _ -> False
    }
  })
  assert unit_process.unit_of(after).stage == stage.Stopped
}

pub fn a_begin_cancels_the_entry_deadline_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(_, effects) =
    taken(
      state: begun(),
      event: ServiceTimerFired(unit_process.entry_deadline_timer),
    )
  assert !list.contains(effects, Stop)
}

pub fn a_timer_no_family_owns_ends_the_unit_with_an_error_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(_, effects) =
    taken(state: begun(), event: ServiceTimerFired(step.TimerId(-5)))
  assert list.contains(effects, Stop)
  let assert [character_message.UnitFailed(text:, notice: None, ..)] =
    the_last_message(effects:)
    as "a begun unit that ends says so once"
  assert text != ""
}

pub fn an_entered_unit_whose_map_crashed_sends_map_lost_and_stops_at_once_test() -> Nil {
  use <- owned_test.run(20_000)
  // The DOWN reason of the map's run says it crashed (`killed`, or an exception term): the unit
  // gives the last report as a map's loss and stops in the same step, with no timer between.
  let crashes = [
    process.Killed,
    process.Abnormal(dynamic.string("a panic of the map's rule")),
  ]
  list.each(crashes, fn(reason) {
    let end = runtime.end_kind(reason)
    assert end == step.Crashed as "a reason that is not a stop is a crash"
    let #(after, effects) =
      taken_plain(
        state: begun(),
        event: WatchEnded(unit_process.map_watch, end),
      )
    let assert [character_message.MapLost(from:, report:, ..)] =
      the_last_message(effects:)
    assert from == launch().placement.address
    assert report.revision > 0
    assert list.last(effects) == Ok(Stop)
    assert !list.any(effects, fn(effect) {
      case effect {
        OwnEffect(StartServiceTimer(..)) -> True
        _ -> False
      }
    })
      as "no timer waits for the world's stop"
    assert nothing_is_sent_by_a_second_end(after:)
      as "every end that comes after it is dropped"
  })
}

pub fn a_unit_takes_a_map_end_by_its_stage_and_end_kind_test() -> Nil {
  use <- owned_test.run(20_000)
  let left = Told(unit_take_support.leave_mail())
  let #(entering, _) = taken(state: state(), event: Started)
  let #(ended, _) = taken(state: begun(), event: left)
  let #(stopped, _) =
    taken_plain(state: begun(), event: Stopping(deadline_ms: 1000))
  let assert stage.Entering(..) = unit_process.unit_of(state: entering).stage
  assert unit_process.unit_of(state: ended).stage == stage.Ended
  assert unit_process.unit_of(state: stopped).stage == stage.Stopped
  let rows = [
    #("Entering", entering, step.Crashed, "silent"),
    #("Entering", entering, step.Stopped, "silent"),
    #("Entered", begun(), step.Crashed, "map lost"),
    #("Entered", begun(), step.Stopped, "map ended"),
    #("Ended", ended, step.Crashed, "unit ended"),
    #("Ended", ended, step.Stopped, "unit ended"),
    #("Stopped", stopped, step.Crashed, "dropped"),
    #("Stopped", stopped, step.Stopped, "dropped"),
  ]
  list.each(rows, fn(row) {
    let #(name, state, end, expected) = row
    let #(_, effects) =
      taken_plain(state:, event: WatchEnded(unit_process.map_watch, end))
    let end_name = case end {
      step.Crashed -> "crashed"
      step.Stopped -> "stopped"
    }
    let why = name <> " unit, " <> end_name
    case expected, the_last_message(effects:) {
      "silent", [] -> {
        assert list.contains(effects, Stop) as why
      }
      "dropped", [] -> Nil
      "map lost", [character_message.MapLost(..)]
      | "map ended", [character_message.MapEnded(..)]
      | "unit ended", [character_message.UnitEnded(..)]
      -> {
        assert list.last(effects) == Ok(Stop) as why
      }
      _, messages ->
        panic as {
          why <> " sent " <> int.to_string(list.length(messages)) <> " messages"
        }
    }
  })
}

pub fn a_second_map_end_or_a_late_stopping_sends_nothing_test() -> Nil {
  use <- owned_test.run(20_000)
  // A world stop ends the unit before its map's late end: the map's end after the stop is the
  // same end, and a stop after a map's end is dropped as well.
  let #(stopped, effects) =
    taken_plain(state: begun(), event: Stopping(deadline_ms: 1000))
  let assert [character_message.MapEnded(..)] = the_last_message(effects:)
  assert nothing_is_sent_by_a_second_end(after: stopped)
    as "a map's end after the stop sends nothing, of either kind"
  let #(crashed, effects) =
    taken_plain(
      state: begun(),
      event: WatchEnded(unit_process.map_watch, step.Crashed),
    )
  let assert [character_message.MapLost(..)] = the_last_message(effects:)
  assert nothing_is_sent_by_a_second_end(after: crashed)
    as "a stop, or a map's end of either kind, after a map's loss sends nothing"
  let #(ended, effects) =
    taken_plain(
      state: begun(),
      event: WatchEnded(unit_process.map_watch, step.Stopped),
    )
  let assert [character_message.MapEnded(..)] = the_last_message(effects:)
  assert nothing_is_sent_by_a_second_end(after: ended)
    as "a map's end after a map's end sends nothing"
}

pub fn a_host_leave_sent_with_the_maps_end_gives_the_leave_and_no_rejoin_test() -> Nil {
  use <- owned_test.run(20_000)
  // The host's leave and the map's end meet in either order. The unit gives the character one
  // last message, and the character, which keeps a leave it has started when the map's loss
  // arrives, does not join again; a connection that ended before the map's end is not joined.
  let left = Told(unit_take_support.leave_mail())
  let map_crashed = WatchEnded(unit_process.map_watch, step.Crashed)
  // Order 1: the map's end first. The unit reports the map lost and stops; the leave that comes
  // after it reaches no unit and sends nothing, so the leave is the character's own.
  let #(lost, effects) = taken_plain(state: begun(), event: map_crashed)
  let assert [character_message.MapLost(..)] = the_last_message(effects:)
  let #(_, effects) = taken(state: lost, event: left)
  assert the_last_message(effects:) == []
    as "a leave after the map's loss sends nothing from the unit"
  // Order 2: the leave first. The unit has ended by the leave, so the map's end after it is the
  // unit's end and no loss of the map.
  let #(leaving, _) = taken(state: begun(), event: left)
  let #(_, effects) = taken_plain(state: leaving, event: map_crashed)
  let assert [character_message.UnitEnded(..)] = the_last_message(effects:)
    as "a map's end after the leave is the unit's end, never a loss to join again"
  // Order 3: the connection ended first. Its end is the unit's end, and the map's end after it
  // sends nothing.
  let #(without_host, effects) =
    taken_plain(
      state: begun(),
      event: WatchEnded(unit_process.character_watch, step.Crashed),
    )
  let assert [character_message.UnitEnded(..)] = the_last_message(effects:)
  let #(_, effects) = taken_plain(state: without_host, event: map_crashed)
  assert the_last_message(effects:) == []
    as "a map's end after the connection's end sends nothing to join"
}

pub fn a_unit_whose_map_ends_while_entering_stops_and_sends_no_terminal_message_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, _) = taken(state: state(), event: Started)
  let #(_, effects) =
    taken_plain(state:, event: WatchEnded(unit_process.map_watch, step.Crashed))
  assert the_last_message(effects:) == []
  assert list.contains(effects, Stop)
}

pub fn a_unit_ends_when_the_connection_it_watches_ends_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(after, effects) =
    taken_plain(
      state: begun(),
      event: WatchEnded(unit_process.character_watch, step.Crashed),
    )
  let assert [character_message.UnitEnded(..)] = the_last_message(effects:)
  assert list.last(effects) == Ok(Stop)
  assert nothing_is_sent_by_a_second_end(after:)
    as "every end that comes after it is dropped"
}

pub fn a_unit_stopped_by_its_supervisor_gives_a_last_report_and_stops_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(after, effects) =
    taken_plain(state: begun(), event: Stopping(deadline_ms: 1000))
  let assert [character_message.MapEnded(..)] = the_last_message(effects:)
  assert list.last(effects) == Ok(Stop)
  assert nothing_is_sent_by_a_second_end(after:)
    as "every end that comes after it is dropped"
}

/// Whether a unit that has ended sends nothing, and stops again, at each input that ends one: the
/// end of its map, of its character's connection, a `Left` and its supervisor's stop. Each of the
/// ends of a unit is run twice, as a message of the ending is delivered twice or two ends meet.
fn nothing_is_sent_by_a_second_end(after after: unit_process.State) -> Bool {
  list.all(
    [
      WatchEnded(unit_process.map_watch, step.Crashed),
      WatchEnded(unit_process.map_watch, step.Stopped),
      WatchEnded(unit_process.character_watch, step.Crashed),
      Stopping(deadline_ms: 1000),
    ],
    fn(event) {
      let #(_, effects) = taken_plain(state: after, event:)
      the_last_message(effects:) == []
    },
  )
  && {
    let #(_, effects) = taken(state: after, event: Told(mail.TakenOut))
    the_last_message(effects:) == []
  }
}

pub fn a_mail_from_a_character_that_is_not_attached_is_dropped_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(after, effects) =
    taken(
      state: begun(),
      event: Told(
        mail.FromHost(
          unit_message.FromCharacterTold(
            unit_message.Leave(from: character_address.CharacterAddress(
              play: 999,
            )),
          ),
        ),
      ),
    )
  assert the_last_message(effects:) == []
  assert unit_process.unit_of(after).stage == stage.Entered
}

pub fn a_unit_started_under_the_supervisor_joins_its_address_and_takes_a_message_sent_to_it_test() -> Nil {
  use <- owned_test.run(20_000)
  let world = started_world()
  let launch = launch()
  let assert Ok(Nil) =
    unit_supervisor.start_unit(supervisor: world.supervisor, launch:)
  let assert Ok(_) =
    unit_registry.find(world.registry, launch.placement.address)
    as "the unit joined its address before its first step"
  let assert Ok(Nil) =
    unit_registry.tell(
      world.registry,
      launch.placement.address,
      unit_take_support.begin_mail(),
    )
  let #(_, sent) = process.receive_forever(world.sink)
  let assert mail.ToLink(mail: exchange.Entered(..), ..) = sent
    as "the burst reaches the host first"
  Nil
}

pub fn a_message_to_an_address_no_unit_holds_reaches_no_process_test() -> Nil {
  use <- owned_test.run(20_000)
  let world = started_world()
  assert unit_registry.tell(
      world.registry,
      launch().placement.address,
      unit_take_support.begin_mail(),
    )
    == Error(Nil)
}

type World {
  World(
    supervisor: process.Name(unit_supervisor.UnitSupervisor),
    registry: unit_registry.UnitRegistry,
    sink: Subject(#(Address, Outgoing)),
  )
}

fn started_world() -> World {
  started_world_on(
    players: driven_time.players(driven_time.new()),
    entry_deadline_ms: 60_000,
  )
}

/// A unit tree whose units take their time from the scripts `players` gives and wait
/// `entry_deadline_ms` for a `Begin`.
fn started_world_on(
  players players: Players,
  entry_deadline_ms entry_deadline_ms: Int,
) -> World {
  started_world_for(players:, entry_deadline_ms:, host: fn() { process.self() })
}

/// A unit tree as `started_world_on` makes it, whose units' host (the process at their link's
/// address) is the one `host` gives when a unit looks for it.
fn started_world_for(
  players players: Players,
  entry_deadline_ms entry_deadline_ms: Int,
  host host: fn() -> process.Pid,
) -> World {
  let registry = unit_registry.new()
  let name = process.new_name("unit_supervisor")
  let sink = process.new_subject()
  let assert Ok(started) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.restart_tolerance(intensity: 3, period: 10)
    |> supervisor.add(unit_registry.supervised(registry))
    |> supervisor.add(
      unit_supervisor.supervisor(name:, shutdown_ms: 1000, start: fn(start) {
        unit_supervisor.start_process(
          start:,
          registry:,
          unit_settings: unit_take_support.the_unit_settings(),
          entry_deadline_ms:,
          shutdown_ms: 1000,
          players:,
          reach: stand_in_reach(sink:, start:, host:),
        )
      }),
    )
    |> supervisor.start
    as "the unit tree started"
  process.unlink(started.pid)
  World(supervisor: name, registry:, sink:)
}

fn stand_in_reach(
  sink sink: Subject(#(Address, Outgoing)),
  start start: unit_supervisor.UnitProcessStart,
  host host: fn() -> process.Pid,
) -> service.Reach(Outgoing) {
  let host = host()
  service.Reach(
    ..service.watch_only(locate: fn(address) {
      case address {
        Connection(_) -> Ok(host)
        Map(..) -> Ok(start.run)
        _ -> Error(Nil)
      }
    }),
    send: fn(to, outgoing) {
      process.send(sink, #(to, outgoing))
      Ok(Nil)
    },
  )
}

pub fn a_sessions_restart_leaves_the_units_timers_running_and_holds_a_departure_test() -> Nil {
  use <- owned_test.run(20_000)
  // Row 13 (R11): the unit watches its map and its connection and nothing else, so the end of
  // Sessions' process reaches the host's rule alone. The unit goes on with its timers (the
  // regeneration row above) and its address; the departure the paused character bounces is the
  // departure row below.
  let #(_, effects) = taken(state: state(), event: Started)
  let targets =
    list.map(support.watches(step.Effects(effects)), fn(watch) { watch.1 })
  assert !list.contains(targets, step.Sessions)
    as "Sessions is not among the unit's watches"
}

pub fn a_unit_whose_start_fails_is_not_started_and_its_starter_is_told_test() -> Nil {
  use <- owned_test.run(20_000)
  let world = started_world()
  let launch = launch()
  // The tables hold no Base Health row at level 200 (`entry.start`'s fault).
  let unit = launch.placement.unit
  let broken =
    UnitLaunch(
      ..launch,
      placement: start.Placement(
        ..launch.placement,
        unit: UnitCreatePlayer(
          ..unit,
          tail: unit_fields.with_stat(
            tail: unit.tail,
            stat: unit_fields.integer_stat(
              stat_id: unit_fields.level_stat,
              value: 200,
            ),
          ),
        ),
      ),
    )
  let assert Error(service.ChildNotStarted(..)) =
    unit_supervisor.start_unit(supervisor: world.supervisor, launch: broken)
  assert unit_registry.find(world.registry, launch.placement.address)
    == Error(Nil)
}

pub fn a_unit_that_ends_is_not_restarted_test() -> Nil {
  use <- owned_test.run(20_000)
  let world = started_world()
  let launch = launch()
  let assert Ok(Nil) =
    unit_supervisor.start_unit(supervisor: world.supervisor, launch:)
  let assert Ok(pid) =
    unit_registry.find(world.registry, launch.placement.address)
  let monitor = process.monitor(pid)
  process.kill(pid)
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(down) { down })
    |> process.selector_receive_forever
  // The supervisor has taken the child's exit once it answers a system message sent after it
  // (`mailbox_support.settled`), and a restart it made joined its address in the child's start,
  // so a unit restarted would be a member by now; the scope drops a member that ended by its own
  // monitor, so the group empties once it has seen the end.
  let assert Ok(supervisor_pid) = process.named(world.supervisor)
    as "the unit supervisor is registered"
  let _settled = mailbox_support.settled(supervisor_pid)
  event_wait.until("the registry holds no unit at the address", fn() {
    unit_registry.find(world.registry, launch.placement.address) == Error(Nil)
  })
  let _settled = mailbox_support.settled(supervisor_pid)
  assert unit_registry.find(world.registry, launch.placement.address)
    == Error(Nil)
    as "no unit took the address again: a unit is a temporary child"
}

/// The Overview's players are this count: the units supervisor is `tree.Units` of the health
/// report (`genesis_prime.gleam`), and its active children are the units alive, one for each
/// player's stay.
pub fn a_started_unit_is_one_active_child_of_its_supervisor_and_an_ended_unit_is_none_test() -> Nil {
  use <- owned_test.run(20_000)
  let world = started_world()
  let launch = launch()
  let assert Ok(supervisor_pid) = process.named(world.supervisor)
    as "the unit supervisor is registered"
  assert health.children(supervisor_pid, bound_ms: 60_000) == Ok(0)
    as "a supervisor with no unit counts none"
  let assert Ok(Nil) =
    unit_supervisor.start_unit(supervisor: world.supervisor, launch:)
  assert health.children(supervisor_pid, bound_ms: 60_000) == Ok(1)
    as "a started unit is one active child"
  let assert Ok(pid) =
    unit_registry.find(world.registry, launch.placement.address)
  let monitor = process.monitor(pid)
  process.kill(pid)
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(down) { down })
    |> process.selector_receive_forever
  // The supervisor has taken the child's exit once it answers a system message sent after it.
  let _settled = mailbox_support.settled(supervisor_pid)
  assert health.children(supervisor_pid, bound_ms: 60_000) == Ok(0)
    as "an ended unit is no child: a unit is a temporary child"
}

pub fn a_unit_takes_a_timer_while_the_stand_in_host_takes_nothing_test() -> Nil {
  use <- owned_test.run(20_000)
  // The unit's host holds mail while it asks (`platform/socket/shell`); here the host is this process,
  // which takes none of what the unit sends. The unit is its own process on its own timers.
  let time = driven_time.new()
  let world =
    started_world_on(players: driven_time.players(time), entry_deadline_ms: 100)
  let launch = launch()
  let assert Ok(Nil) =
    unit_supervisor.start_unit(supervisor: world.supervisor, launch:)
  let assert Ok(pid) =
    unit_registry.find(world.registry, launch.placement.address)
  let monitor = process.monitor(pid)
  driven_time.advance(time:, ms: 100)
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(down) { down })
    |> process.selector_receive_forever
  assert already_there.look(
      world.sink,
      because: "the unit's end, which the test took, follows every send it made to its host",
    )
    == Error(Nil)
    as "a unit that was never begun sends its host nothing as it stops on its deadline"
}

/// A living player enters with its class's start passive and out of combat at the default Sprint
/// setting, so right after its burst the unit tells the map these casts for the viewers: a start
/// and a go for the passive, for the shield spell it starts and for the sprint, then the
/// property 100 change the sprint's modifier makes (`sprint.out_of_combat`).
fn the_entry_casts_reach_the_map(sink: Subject(#(Address, Outgoing))) -> Nil {
  list.each([1, 2, 3, 4, 5, 6, 7], fn(_) {
    let #(_, told) = process.receive_forever(sink)
    let assert mail.ToMap(told: map_message.PlayerBroadcast(..)) = told
      as "the unit's own entry casts follow the burst, told to the map"
    Nil
  })
}

pub fn a_unit_timer_is_taken_while_the_character_asks_the_store_test() -> Nil {
  use <- owned_test.run(20_000)
  // Failure table row 5, T6's first half: the unit's host holds mail while it asks the store
  // (`platform/socket/shell`); here the host is this process, which takes none of what the unit sends.
  // The unit is hurt, alive and out of combat, so its regeneration tick falls due on its own
  // timer, and its frames reach the host's address with no answer from the host.
  let time = driven_time.new()
  let world =
    started_world_on(
      players: driven_time.players(time),
      entry_deadline_ms: 60_000,
    )
  let launch = launch()
  let launch =
    UnitLaunch(
      ..launch,
      start: start.UnitStart(..launch.start, saved_health: Some(10)),
    )
  let assert Ok(Nil) =
    unit_supervisor.start_unit(supervisor: world.supervisor, launch:)
  let assert Ok(Nil) =
    unit_registry.tell(
      world.registry,
      launch.placement.address,
      unit_take_support.begin_mail(),
    )
  let #(_, sent) = process.receive_forever(world.sink)
  let assert mail.ToLink(mail: exchange.Entered(..), ..) = sent
    as "the burst reaches the host first"
  the_entry_casts_reach_the_map(world.sink)
  driven_time.advance(time:, ms: 10_000)
  let #(_, sent) = process.receive_forever(world.sink)
  let assert mail.ToLink(mail: exchange.Wrote(frames:, ..), ..) = sent
    as "the unit's regeneration tick is written to the host with no answer from it"
  assert frames != []
}

pub fn an_end_out_of_the_unit_sends_its_writes_then_unit_failed_with_the_notice_and_stops_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit = unit_process.unit_of(begun())
  let now = world_entry_support.now()
  // A copy whose level has no bases in the tables: the unit cannot take it (`End` with notice).
  let change =
    copy.LevelChanged(
      level: 100_000,
      gear: unit.copies.gear,
      gear_revision: unit.copies.revisions.gear + 1,
      after_stat: [],
    )
  let revision = unit.copies.revisions.level + 1
  let #(after, effects) =
    taken(
      state: begun(),
      event: Told(
        mail.FromHost(
          unit_message.FromCharacterTold(
            unit_message.Copy(
              from: unit_take_support.the_character(),
              revision:,
              change:,
              before: [],
            ),
          ),
        ),
      ),
    )
  let assert Error(error) =
    connection_copy.applied(
      entered: unit,
      unit_settings: unit_take_support.the_unit_settings(),
      now:,
      revision:,
      change:,
      before: [],
    )
    as "the tables have no bases for level 100000"
  assert sends(effects:)
    == [
      #(
        Connection(link),
        mail.ToCharacter(
          stamp: now,
          from: unit.address,
          message: character_message.UnitFailed(
            from: unit.address,
            text: gear.describe(error:),
            notice: Some(LostUserServer),
            report: unit_report.Report(
              revision: unit.report_seq + 1,
              place: movement.place(state: unit.movement),
              health: Some(player_life.saved_health(life: unit.life)),
            ),
          ),
        ),
      ),
    ]
    as "the unit's last message is its failure with the client's reason 8 and its final report"
  assert list.last(effects) == Ok(Stop) as "and it stops after it"
  assert unit_process.unit_of(after).stage == stage.Stopped
  // The writes the step made before the end stand and go first.
  let #(_, outs) =
    take.failed(after: unit, outs: [
      out.Write(frame: marked(1, 1)),
      out.End(text: "refused", notice: None),
    ])
  let sent =
    sends(effects: unit_process.effects_of(
      unit:,
      link:,
      stamp: now,
      burst: False,
      held: [],
      outs:,
    ))
  let assert [
    #(_, mail.ToLink(mail: exchange.Wrote(frames: [written], ..), ..)),
    #(_, mail.ToCharacter(message: character_message.UnitFailed(..), ..)),
  ] = sent
    as "the write, then the failure"
  assert written == marked(1, 1)
}

pub fn the_unit_takes_its_script_by_the_ordinal_of_its_launch_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let carried = 5
  // A unit asks `players` for the script by the ordinal its launch names.
  let asked = process.new_subject()
  let world =
    started_world_on(
      players: fn(ordinal) {
        process.send(asked, ordinal)
        driven_time.players(time)(ordinal)
      },
      entry_deadline_ms: 60_000,
    )
  let assert Ok(Nil) =
    unit_supervisor.start_unit(
      supervisor: world.supervisor,
      launch: UnitLaunch(..launch(), ordinal: carried),
    )
  assert open_wait.received(from: asked, what: "the unit's ask for its script")
    == carried
    as "the unit took the script of the ordinal the launch names"
}

pub fn a_unit_draws_the_same_values_whatever_seed_its_script_holds_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let seeded = fn(seed_byte: Int) {
    let assert Ok(seed) = seed.from_bytes(<<seed_byte, 0:size(248)>>)
      as "32 bytes are a seed"
    fn(ordinal) {
      use script <- result.map(driven_time.players(time)(ordinal))
      Script(..script, seed:)
    }
  }
  let streams =
    list.map([1, 2], fn(seed_byte) {
      let world =
        started_world_on(players: seeded(seed_byte), entry_deadline_ms: 60_000)
      let launch = launch()
      let assert Ok(Nil) =
        unit_supervisor.start_unit(supervisor: world.supervisor, launch:)
      let assert Ok(pid) =
        unit_registry.find(world.registry, launch.placement.address)
      unit_process.unit_of(of_running(system.get_state(pid))).random
    })
  let assert [first, second] = streams
  assert first == second
    as "two units of one start draw from one stream, whichever seed their scripts hold"
}

/// The process state inside a started service shell's `Running`, which `sys:get_state` gives
/// (the fourth element of the shell's record: settings, parent, state).
@external(erlang, "erlang", "element")
fn of_running_element(position: Int, running: Dynamic) -> unit_process.State

fn of_running(running: Dynamic) -> unit_process.State {
  of_running_element(4, running)
}

/// The settled leaves (the host's `input_settled`) run for a unit in the world whatever its
/// stage. A unit still `Entering` ends a cast that stopped persisting, tells the creature its
/// view ended and rechecks the sight after the input it takes; the client has been sent
/// nothing of it, so its writes wait for the burst and the tells go at once.
pub fn a_unit_that_has_not_begun_runs_the_settled_leaves_and_holds_their_writes_for_its_burst_test() -> Nil {
  use <- owned_test.run(20_000)
  let entering = unit_take_support.entering()
  let #(buff, hiding) =
    unit_take_support.hiding_past_its_persistence(unit: entering)
  let assert Ok(settings) =
    unit_process.settings(
      launch: launch(),
      unit_settings: unit_take_support.unit_settings_with_sight(unit: entering),
      entry_deadline_ms: 10_000,
    )
    as "the tables hold the level's rows"
  let #(started, _) =
    taken(
      state: unit_process.new(unit_process.Settings(..settings, unit: hiding)),
      event: Started,
    )
  let #(after, effects) =
    taken(
      state: started,
      event: Told(
        mail.FromHost(
          unit_message.FromCharacterTold(unit_message.TellMap(
            from: unit_take_support.the_character(),
            told: map_message.Released(unit_id: 3),
          )),
        ),
      ),
    )
  let address = launch().placement.address
  assert list.filter_map(sends(effects:), fn(sent) {
      case sent.1 {
        mail.ToMap(told:) -> Ok(told)
        mail.ToLink(..) | mail.ToCharacter(..) | mail.ToUnit(..) -> Error(Nil)
      }
    })
    == [
      map_message.FromCharacter(map_message.Released(unit_id: 3)),
      map_message.PlayerBroadcast(
        from: address,
        news: unit_news.PeerNews(
          unit_id: entering.unit_id,
          news: unit_news.CastFinished(cast_id: buff),
        ),
      ),
      map_message.PlayerBroadcast(
        from: address,
        news: unit_news.PeerNews(
          unit_id: entering.unit_id,
          news: unit_news.Stealth(stealthed: False),
        ),
      ),
      map_message.StealthChanged(unit: address, stealthed: False),
      map_message.TellCreature(
        from: address,
        unit_id: unit_take_support.creature_told_of_the_cast,
        life: 1,
        payload: map_message.CastViewEnds(cast_id: buff),
      ),
      map_message.VisibilityChanged(unit: address, hidden: set.new()),
    ]
    as "the input's own tell, then what ending the cast tells the viewers and the map (the cast finished, the stealth left), then the creature told the view ended, then the sight rechecked"
  assert list.all(sends(effects:), fn(sent) {
    case sent.1 {
      mail.ToLink(..) -> False
      mail.ToCharacter(..) | mail.ToMap(..) | mail.ToUnit(..) -> True
    }
  })
    as "the client is sent nothing of a unit that has not begun"
  let assert stage.Entering(held:, ..) = unit_process.unit_of(after).stage
    as "the unit has not begun"
  assert list.map(held, fn(frame) { frame.message_id })
    == [0x07F9, 0x07FE, 0x08F5]
    as "the frames that ending the cast made wait for the burst (0x7f9, 0x7fe, 0x8f5)"
}

/// What a script given to a unit's shell was asked, in order.
type Asked {
  Dispatched
  Caused(stamp: step.Now)
  Clocked(input: wire_recording.Input)
}

pub fn a_units_start_takes_the_time_the_host_stamped_on_the_join_and_no_clock_reading_test() -> Nil {
  use <- owned_test.run(20_000)
  // The unit's start is an input its player's shell caused (the host's ask of the map): a replay
  // of the player's recording holds no line for it, so the shell calls `dispatched`, then takes
  // the stamp through `caused`, and reads the clock only for the inputs that follow.
  let asked = process.new_subject()
  let stamp = step.Now(monotonic_ms: 12_345, filetime: 678)
  let assert Ok(counting) =
    seed.from_bytes(recording_support.counting_seed_bytes())
    as "32 bytes are a seed"
  let script =
    Script(
      seed: counting,
      clock: fn(input) {
        process.send(asked, Clocked(input:))
        world_entry_support.now()
      },
      node_monotonic_ms: fn(now) { now.monotonic_ms },
      schedule: fn(_subject, _timer, _reference, _after_ms) { fn() { Nil } },
      next_read: fn() { None },
      caused: fn(stamped) {
        process.send(asked, Caused(stamp: stamped))
        stamped
      },
      dispatched: fn() { process.send(asked, Dispatched) },
      finished: fn() { Nil },
    )
  let world =
    started_world_on(
      players: fn(_ordinal) { Ok(script) },
      entry_deadline_ms: 60_000,
    )
  let launch = UnitLaunch(..launch(), stamp:)
  let assert Ok(Nil) =
    unit_supervisor.start_unit(supervisor: world.supervisor, launch:)
  let assert Ok(Nil) =
    unit_registry.tell(
      world.registry,
      launch.placement.address,
      unit_take_support.begin_mail(),
    )
  let first = process.receive_forever(asked)
  let second = process.receive_forever(asked)
  let third = process.receive_forever(asked)
  assert [first, second, third]
    == [Dispatched, Caused(stamp:), Clocked(input: wire_recording.Woken)]
    as "the start is dispatched and takes the stamp, and the first clock reading is for the Begin that follows"
}

/// The map change the unit's departure timer sends, as the unit's step on its timer makes it.
fn the_departure_of(
  effects effects: List(Effect(step.ServiceEffect(Outgoing))),
) -> Result(character_message.Move, Nil) {
  list.find_map(the_last_message(effects:), fn(message) {
    case message {
      character_message.MapChange(move:, ..) -> Ok(move)
      _ -> Error(Nil)
    }
  })
}

pub fn a_departure_that_fires_before_the_pause_is_taken_does_not_change_maps_until_the_resume_test() -> Nil {
  use <- owned_test.run(20_000)
  // D3: the unit has no pause. The character, which knows it, bounces a departure it takes while
  // paused back to the unit whole (`DepartureHeld`), and the unit sends it again after 100 ms
  // (`connection_departures.retry_ms`), as long as the pause lasts: no map change until the
  // `Resume`. Whichever of the pause and the departure the character takes first, it changes
  // maps once the pause is over (`character_rule` `MapChange`, `unit/take` `DepartureHeld`).
  let #(entered, rules) = driver.a_player_with(quests: [])
  let move =
    character_message.Move(
      place: player_life_support.place(),
      health: Some(736),
      told: None,
      kind: character_message.Landing,
    )
  let from_unit = entered.unit.address
  let host = fn(character, messages) {
    driver.steps(state: character, rules:, messages:)
  }
  let departure = fn(move) {
    character_message.MapChange(from: from_unit, move:)
  }
  // What the unit does with a bounced departure: it holds it and starts its timer again, and the
  // timer's firing sends the departure it held, whole.
  let unit_resends = fn(unit, bounced) {
    let #(unit, started) =
      taken(
        state: unit,
        event: Told(
          mail.FromHost(
            unit_message.FromCharacterTold(unit_message.DepartureHeld(
              from: unit_take_support.the_character(),
              move: bounced,
            )),
          ),
        ),
      )
    assert list.any(started, fn(effect) {
      effect
      == OwnEffect(step.StartServiceTimer(
        timer: departures.timer,
        after_ms: 100,
      ))
    })
      as "the unit starts its departure timer again after 100 ms"
    let #(unit, fired) =
      taken(state: unit, event: ServiceTimerFired(departures.timer))
    let assert Ok(resent) = the_departure_of(effects: fired)
      as "the timer's firing sends the departure again"
    #(unit, resent)
  }
  // The pause first: the departure is bounced, resent, bounced again while paused.
  let #(paused, bounced) =
    host(entered.character, [character_message.Pause, departure(move)])
  let assert [ToUnit(unit_message.DepartureHeld(move: bounced_move, ..))] =
    bounced
    as "a departure taken while paused is bounced and nothing else is done"
  assert bounced_move == move && paused.leaving == None
    as "it is bounced whole and starts no leave"
  let #(unit, resent) = unit_resends(begun(), bounced_move)
  assert resent == move as "the unit sends the departure it held, unchanged"
  let #(paused, bounced_again) = host(paused, [departure(resent)])
  assert bounced_again
    == [
      ToUnit(unit_message.DepartureHeld(from: entered.character.address, move:)),
    ]
    as "a second firing during the pause is bounced again"
  let #(_, resent) = unit_resends(unit, move)
  let #(_, carried) =
    host(paused, [character_message.Resume, departure(resent)])
  let #(expected, expected_outs) = host(entered.character, [departure(move)])
  assert carried == expected_outs && expected_outs != []
    as "after the resume the departure is carried out as it is with no pause ever taken"
  assert expected.leaving != None as "and a leave begins"
  // The departure first, the pause after: the leave began and the pause changes nothing of it.
  let #(leaving, outs) =
    host(entered.character, [departure(move), character_message.Pause])
  assert outs == [] as "a pause after the departure sends nothing"
  assert leaving.leaving == expected.leaving
    as "the leave the departure began stands"
}

/// What a unit of a real process sends its host from its `Begin` to its last message when the
/// map's `Left` and the host's `Leave` (with the pull of its report that follows it) reach it in
/// the order given: the messages in the order they were sent, ending with the `UnitEnded`.
fn sent_until_ended(order order: List(Mail)) -> List(#(Address, Outgoing)) {
  let world = started_world()
  let launch = launch()
  let assert Ok(Nil) =
    unit_supervisor.start_unit(supervisor: world.supervisor, launch:)
  let assert Ok(Nil) =
    unit_registry.tell(
      world.registry,
      launch.placement.address,
      unit_take_support.begin_mail(),
    )
  let #(_, entered) = process.receive_forever(world.sink)
  let assert mail.ToLink(mail: exchange.Entered(..), ..) = entered
    as "the burst reaches the host first"
  list.each(order, fn(sent) {
    // A message to a unit that has already ended finds no process: the order's second message.
    let _sent =
      unit_registry.tell(world.registry, launch.placement.address, sent)
    Nil
  })
  collected_until_ended(sink: world.sink, collected: [])
}

fn collected_until_ended(
  sink sink: Subject(#(Address, Outgoing)),
  collected collected: List(#(Address, Outgoing)),
) -> List(#(Address, Outgoing)) {
  let sent = process.receive_forever(sink)
  let collected = list.append(collected, [sent])
  case sent.1 {
    mail.ToCharacter(message: character_message.UnitEnded(..), ..) -> collected
    _ -> collected_until_ended(sink:, collected:)
  }
}

pub fn a_left_that_reaches_the_unit_before_the_hosts_leave_still_ends_the_camp_with_the_same_frames_test() -> Nil {
  use <- owned_test.run(30_000)
  // D10: the map's `Left` and the host's `Leave` go to the unit from two processes, so either may
  // come first. The unit's end performs the cleanup once, whichever it is, so the frames it
  // writes and the last message it sends are the same, and the queued `Leave` and the pull after
  // it find the unit ended. The camp's order the client reads (0xC0, then 0x594) is the host's.
  let leave = unit_take_support.leave_mail()
  let pull =
    mail.FromHost(
      unit_message.FromCharacterTold(unit_message.ReportNow(
        from: unit_take_support.the_character(),
        request: 1,
      )),
    )
  let leave_first = sent_until_ended(order: [leave, pull, mail.TakenOut])
  let left_first = sent_until_ended(order: [mail.TakenOut, leave, pull])
  let ended = fn(sent: List(#(Address, Outgoing))) {
    let assert Ok(#(_, mail.ToCharacter(message: last, ..))) = list.last(sent)
      as "the unit's last message goes to the character"
    last
  }
  let assert character_message.UnitEnded(..) = ended(left_first)
    as "a unit that was taken out first ends with its last message"
  let frames = fn(sent: List(#(Address, Outgoing))) {
    list.flat_map(sent, fn(one) {
      case one.1 {
        mail.ToLink(mail: exchange.Wrote(frames:, ..), ..) -> frames
        _ -> []
      }
    })
  }
  assert frames(left_first) == frames(leave_first)
    as "the frames the unit writes at its end are the same whichever of the two came first"
  // The pull a `Leave` is followed by is answered while the unit lives, so a unit that got its
  // `Leave` first has counted one more report; the place, the health and what it carried are the
  // same.
  let assert character_message.UnitEnded(
    carried: carried_left_first,
    report: Some(report_left_first),
    ..,
  ) = ended(left_first)
  let assert character_message.UnitEnded(
    carried: carried_leave_first,
    report: Some(report_leave_first),
    ..,
  ) = ended(leave_first)
  assert report_left_first.place == report_leave_first.place
    && report_left_first.health == report_leave_first.health
    as "the last report holds the same place and health"
  assert carried_left_first.move_seq == carried_leave_first.move_seq
    && carried_left_first.moving == carried_leave_first.moving
    as "and the unit carried the same movement to the host"
}

pub fn a_refused_summon_answered_while_a_level_is_pending_writes_its_line_after_the_0x1c2_in_two_processes_test() -> Nil {
  use <- owned_test.run(20_000)
  // The character holds a level it sent the unit (`barrier.sent`) and the map refuses its
  // `!summon`: the 0x1c2 that answers the line and the refusal line wait for the unit's
  // `Applied`. The `Applied` is what the unit (its own process, as its rule takes the copy
  // there) answers to the copy: the character writes the 0x1c2 and then the line when it takes
  // it, whichever came first. The pair of rules is the only place the real server meets this
  // order: the character holds its next client line only while an intent is unsettled, and the
  // map's answer is taken only between two inputs.
  let #(state, rules, _) = driver.a_chatter()
  let rules = Rules(..rules, dev_commands: True)
  let #(waiting, revision) =
    barrier.sent(barrier: state.barrier, kind: copy.LevelKind)
  let step_on = fn(state, message) {
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message:,
    )
  }
  let #(asked, _) =
    step_on(
      State(..state, barrier: waiting),
      driver.said_by_the_player(chat_channel.Say, 0, "!summon 73464"),
    )
  let #(answered, outs) =
    step_on(
      asked,
      character_message.Answered(
        outcome: character_ask.Mapped(answer: map_message.NotSummoned(
          reason: map_message.NoPlayerHere,
        )),
      ),
    )
  assert driver.seen(outs) == driver.nothing_seen()
    as "nothing is written while the level is unapplied"
  // The unit takes the level the character sent, as its process does, and answers it.
  let unit = unit_process.unit_of(begun())
  assert revision == unit.copies.revisions.level + 1
    as "the copy the character sent is the next one the unit takes"
  let #(_, unit_effects) =
    taken(
      state: begun(),
      event: Told(
        mail.FromHost(
          unit_message.FromCharacterTold(
            unit_message.Copy(
              from: unit_take_support.the_character(),
              revision:,
              change: copy.LevelChanged(
                level: 2,
                gear: unit.copies.gear,
                gear_revision: unit.copies.revisions.gear + 1,
                after_stat: [],
              ),
              before: [],
            ),
          ),
        ),
      ),
    )
  let assert [character_message.Applied(kind:, revision: applied, ..)] =
    list.filter(the_last_message(effects: unit_effects), fn(message) {
      case message {
        character_message.Applied(..) -> True
        _ -> False
      }
    })
    as "the unit answers the copy with one Applied"
  assert kind == copy.LevelKind && applied == revision
  let #(_, released) =
    step_on(
      answered,
      character_message.Applied(from: answered.unit, kind:, revision: applied),
    )
  assert list.flat_map(released, fn(out) {
      case out {
        ToLink(link_message.Frames(frames:)) -> cast_support.ids(frames:)
        _ -> []
      }
    })
    == [chat_line_accepted.message_id, chat_line.message_id]
    as "the 0x1c2 first, then the refusal line"
}

pub fn a_unit_ended_by_the_worlds_stop_gives_its_last_report_and_the_host_saves_test() -> Nil {
  use <- owned_test.run(20_000)
  // Row 10: the world's end stops the unit, which gives its final report in its last message
  // (the rule of the unit); the host (the rule of the connection) takes that message, saves the
  // place it carries and tells the client reason 8, and the watch end that follows the unit's
  // stop is dropped.
  let #(_, effects) =
    taken_plain(state: begun(), event: Stopping(deadline_ms: 1000))
  let assert [character_message.MapEnded(report:, ..)] =
    the_last_message(effects:)
    as "the unit's last message is its map's end with the final report"
  let address = game_connection_support.own_address()
  let #(state, taken) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      OwnEvent(
        Woken(message: exchange.SentToCharacter(
          stamp: world_entry_support.now(),
          from: address,
          message: character_message.MapEnded(from: address, report:),
        )),
      ),
    )
  let assert Some(save) = support.asked(taken)
    as "the host saves the report the unit gave"
  assert save.request
    == game_connection_support.save_asked_keeping(
      sequence: 1,
      place: report.place,
      health: report.health,
    )
    as "the save carries the place and health of the unit's final report"
  let #(state, ended) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  assert game_connection_support.disconnect(
      ended,
      game_connection_support.keyed(),
    )
    == LostUserServer
    as "the client is told reason 8"
  let #(_, dropped) =
    game_connection_support.feed(
      state,
      step.WatchEnded(connection_state.unit_watch, step.Crashed),
    )
  assert support.asked(dropped) == None
    as "the watch end that follows the unit's last message is dropped"
}

pub fn the_host_ending_ends_its_unit_and_frees_the_maps_slot_test() -> Nil {
  use <- owned_test.run(30_000)
  // Row 11: the host (the connection) ends, by a client that closed, a takeover or a crash. The
  // unit's watch on its connection ends the unit, which runs its cleanup, sends its last message
  // (to a host that is gone: the message is dropped) and stops; the group of its address empties,
  // so the map's watch on it, which frees the player's slot (`map` header), ends too.
  let ended = process.new_subject()
  let host = process.spawn_unlinked(fn() { process.receive_forever(ended) })
  let world =
    started_world_for(
      players: driven_time.players(driven_time.new()),
      entry_deadline_ms: 60_000,
      host: fn() { host },
    )
  let launch = launch()
  let assert Ok(Nil) =
    unit_supervisor.start_unit(supervisor: world.supervisor, launch:)
  let assert Ok(Nil) =
    unit_registry.tell(
      world.registry,
      launch.placement.address,
      unit_take_support.begin_mail(),
    )
  let #(_, entered) = process.receive_forever(world.sink)
  let assert mail.ToLink(mail: exchange.Entered(..), ..) = entered
    as "the burst reaches the host first"
  the_entry_casts_reach_the_map(world.sink)
  let assert Ok(unit) =
    unit_registry.find(world.registry, launch.placement.address)
  let gone = process.monitor(unit)
  process.kill(host)
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(gone, fn(down) { down })
    |> process.selector_receive_forever
  let #(_, last) = process.receive_forever(world.sink)
  let assert mail.ToCharacter(message: character_message.UnitEnded(..), ..) =
    last
    as "the unit's last message is its end, given to a host that is gone"
  event_wait.until("the registry holds no unit at the address", fn() {
    unit_registry.find(world.registry, launch.placement.address) == Error(Nil)
  })
}

// The unit's recording (the shell the unit's inputs are written by is its rule's name, and the
// writer is its connection's): each unstamped input the unit takes is a line of the connection's
// file, written before the rule's step; the unit's start and a tell the host stamped are the
// host's inputs and write none. Expected values are `genesis_prime/platform/recording/writer`'s
// doc comments and the rule's own name.

const unit_shell = "genesis_prime/unit/process"

/// A world whose units are recorded through a writer of `folder`, and the writer's file; each
/// failed write is told to `failed`.
fn recorded_world(
  folder folder: String,
  answer_ms answer_ms: Int,
  failed failed: fn(WriteError) -> Nil,
) -> #(World, writer.Writer, String) {
  let #(writer, path) =
    recording_support.started_writer(folder:, answer_ms:, failed:)
  let time = driven_time.new()
  let world =
    started_world_on(
      players: driven_time.players(time),
      entry_deadline_ms: 60_000,
    )
  #(world, writer, path)
}

fn unit_started(
  world world: World,
  writer writer: writer.Writer,
) -> #(UnitLaunch, process.Pid) {
  let launch = UnitLaunch(..launch(), writer: Some(writer))
  let assert Ok(Nil) =
    unit_supervisor.start_unit(supervisor: world.supervisor, launch:)
  let assert Ok(pid) =
    unit_registry.find(world.registry, launch.placement.address)
    as "the unit is running"
  #(launch, pid)
}

/// A unit started on a world with a recording writer into `folder`, the writer, and the path of
/// the connection's file.
type RecordedUnit {
  RecordedUnit(
    world: World,
    writer: writer.Writer,
    launch: UnitLaunch,
    pid: process.Pid,
    path: String,
  )
}

fn recorded_unit(folder folder: String) -> RecordedUnit {
  recorded_unit_with(
    folder:,
    answer_ms: recording_support.answer_ms,
    failed: fn(_error) { Nil },
  )
}

fn recorded_unit_with(
  folder folder: String,
  answer_ms answer_ms: Int,
  failed failed: fn(WriteError) -> Nil,
) -> RecordedUnit {
  let #(world, writer, path) = recorded_world(folder:, answer_ms:, failed:)
  let #(launch, pid) = unit_started(world:, writer:)
  RecordedUnit(world:, writer:, launch:, pid:, path:)
}

/// What a map sends a unit that is no step of the unit's own: an unstamped input to it.
fn a_notice() -> Mail {
  mail.StaySent(sent: exchange.SentByMap(map_message.ObjectsSeen(units: [])))
}

/// Waits until the unit has taken what was sent it before this call.
fn unit_has_taken_what_was_sent(pid pid: process.Pid) -> Nil {
  let _settled = mailbox_support.settled(pid)
  Nil
}

/// The inputs of the lines the unit's shell took, in the file's order.
fn unit_inputs(path path: String) -> List(wire_recording.Input) {
  list.filter_map(recording_support.lines_so_far(path:), fn(line) {
    case line {
      wire_recording.TookBy(shell:, input:, ..) if shell == unit_shell ->
        Ok(input)
      wire_recording.TookBy(..)
      | wire_recording.Took(..)
      | wire_recording.Wrote(..) -> Error(Nil)
    }
  })
}

pub fn a_units_timer_input_is_written_through_its_connections_writer_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // The unit is hurt, alive and out of combat, so its regeneration tick falls due on its own
  // timer (as in `a_unit_timer_is_taken_while_the_character_asks_the_store_test`).
  let time = driven_time.new()
  let #(writer, path) =
    recording_support.started_writer(
      folder:,
      answer_ms: recording_support.answer_ms,
      failed: fn(_error) { Nil },
    )
  let world =
    started_world_on(
      players: driven_time.players(time),
      entry_deadline_ms: 60_000,
    )
  let launch = launch()
  let launch =
    UnitLaunch(
      ..launch,
      start: start.UnitStart(..launch.start, saved_health: Some(10)),
      writer: Some(writer),
    )
  let assert Ok(Nil) =
    unit_supervisor.start_unit(supervisor: world.supervisor, launch:)
  let assert Ok(Nil) =
    unit_registry.tell(
      world.registry,
      launch.placement.address,
      unit_take_support.begin_mail(),
    )
  let #(_, entered) = process.receive_forever(world.sink)
  let assert mail.ToLink(mail: exchange.Entered(..), ..) = entered
    as "the burst reaches the host first"
  the_entry_casts_reach_the_map(world.sink)
  driven_time.advance(time:, ms: 10_000)
  let #(_, written) = process.receive_forever(world.sink)
  let assert mail.ToLink(mail: exchange.Wrote(..), ..) = written
    as "the regeneration tick was taken and written to the host"
  let inputs = unit_inputs(path:)
  assert list.any(inputs, fn(input) {
    case input {
      wire_recording.TimerFired(..) -> True
      _ -> False
    }
  })
    as "the timer's firing is a line the unit's shell took, named by its rule"
}

pub fn a_unit_input_taken_after_the_connection_closed_its_file_writes_nothing_and_logs_nothing_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let failures = process.new_subject()
  let RecordedUnit(world:, writer:, launch:, pid:, path:) =
    recorded_unit_with(
      folder:,
      answer_ms: recording_support.answer_ms,
      failed: fn(error) { process.send(failures, error) },
    )
  let lines = process.new_subject()
  let capture = log_capture.start(from: pid, into: lines)
  let assert Ok(Nil) =
    unit_registry.tell(world.registry, launch.placement.address, a_notice())
  unit_has_taken_what_was_sent(pid:)
  assert unit_inputs(path:) == [wire_recording.Woken]
    as "a line is written while the recording is open"
  let assert Ok(_sequence) = writer.closed(writer, by: wire_recording.Client)
    as "the connection closes its file"
  let assert Ok(Nil) =
    unit_registry.tell(world.registry, launch.placement.address, a_notice())
  unit_has_taken_what_was_sent(pid:)
  assert unit_inputs(path:) == [wire_recording.Woken]
    as "the input after the close is not written"
  assert already_there.drained(
      lines,
      because: "settled(pid) in unit_has_taken_what_was_sent follows every log line the unit wrote",
    )
    == []
    as "a clean close is no fault: nothing is logged"
  assert already_there.look(
      failures,
      because: "a failed write is told to failed in the unit's process, before the settled reply that follows it",
    )
    == Error(Nil)
    as "and the connection is not told of a failure"
  log_capture.stop(capture)
  assert process.is_alive(pid) as "the unit goes on"
}

pub fn a_unit_write_that_fails_ends_the_recording_and_its_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  // Rows: how the recording fails under a unit that is running. The unit tells its connection
  // through the writer's `failed` notice (the connection's shell ends on it) and goes on.
  list.each(
    [
      #("the file refuses the line", fn(folder: String, _writer: writer.Writer) {
        let assert Ok(Nil) = simplifile.delete(folder)
          as "the folder is removed"
        Nil
      }),
      #("the writer is gone", fn(_folder: String, writer: writer.Writer) {
        let assert Ok(pid) = writer.process(writer:) as "the writer runs"
        let monitor = process.monitor(pid)
        process.kill(pid)
        let _down =
          process.new_selector()
          |> process.select_specific_monitor(monitor, fn(down) { down })
          |> process.selector_receive_forever
        Nil
      }),
    ],
    fn(row) {
      let #(reason, break) = row
      use folder <- recording_support.in_folder
      let failures = process.new_subject()
      let RecordedUnit(world:, writer:, launch:, pid:, path:) =
        recorded_unit_with(
          folder:,
          answer_ms: recording_support.answer_ms,
          failed: fn(error) { process.send(failures, error) },
        )
      break(folder, writer)
      let assert Ok(Nil) =
        unit_registry.tell(world.registry, launch.placement.address, a_notice())
      unit_has_taken_what_was_sent(pid:)
      let assert Ok(error) =
        already_there.look(
          failures,
          because: "a failed write is told to failed in the unit's process, before the settled reply that follows it",
        )
        as { reason <> ": the connection is told the recording failed" }
      assert error.path == path as reason
      assert process.is_alive(pid) as { reason <> ": the unit goes on" }
      let assert Ok(Nil) = simplifile.create_directory_all(folder)
        as "the folder is there for the test's end"
    },
  )
}

pub fn a_unit_write_with_no_answer_in_time_ends_the_recording_and_its_late_answer_is_not_stray_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let failures = process.new_subject()
  // The writer is held, as on a stuck disk write: a wait of 0 ms is over when no answer is in
  // the mailbox, which the held writer guarantees.
  let RecordedUnit(world:, writer:, launch:, pid:, ..) =
    recorded_unit_with(folder:, answer_ms: 0, failed: fn(error) {
      process.send(failures, error)
    })
  let assert Ok(writer_pid) = writer.process(writer:) as "the writer runs"
  let lines = process.new_subject()
  let capture = log_capture.start(from: pid, into: lines)
  system.suspend(writer_pid)
  let assert Ok(Nil) =
    unit_registry.tell(world.registry, launch.placement.address, a_notice())
  unit_has_taken_what_was_sent(pid:)
  let assert Ok(_error) =
    already_there.look(
      failures,
      because: "a failed write is told to failed in the unit's process, before the settled reply that follows it",
    )
    as "the connection is told the recording failed, the writer having given no answer in time"
  // The writer wakes and answers the line late: the answer goes to no one that waits for it.
  system.resume(writer_pid)
  let _settled = mailbox_support.settled(writer_pid)
  unit_has_taken_what_was_sent(pid:)
  assert already_there.drained(
      lines,
      because: "settled(writer_pid) then settled(pid) follow the late answer and every log line the unit wrote for it",
    )
    == []
    as "the late answer is not logged as a message the unit does not take"
  log_capture.stop(capture)
  assert process.is_alive(pid) as "the unit goes on"
}

pub fn a_unit_that_dies_leaves_the_lines_it_wrote_and_the_recording_goes_on_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let RecordedUnit(world:, writer:, launch:, pid:, path:) =
    recorded_unit(folder:)
  let assert Ok(Nil) =
    unit_registry.tell(world.registry, launch.placement.address, a_notice())
  unit_has_taken_what_was_sent(pid:)
  let monitor = process.monitor(pid)
  process.kill(pid)
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(down) { down })
    |> process.selector_receive_forever
  let assert Ok(_sequence) =
    writer.taken(
      writer,
      at: world_entry_support.now(),
      input: wire_recording.PeerClosed,
    )
    as "the connection's own line is written after the unit's end"
  assert list.map(recording_support.lines_so_far(path:), fn(line) {
      case line {
        wire_recording.TookBy(input:, ..) -> #("unit", input)
        wire_recording.Took(input:, ..) -> #("connection", input)
        wire_recording.Wrote(..) -> #("write", wire_recording.Accepted)
      }
    })
    == [
      #("unit", wire_recording.Woken),
      #("connection", wire_recording.PeerClosed),
    ]
    as "the line the unit wrote stays, and the recording goes on with the connection's"
}

pub fn the_units_shell_name_is_a_fixed_string_declared_beside_its_rule_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // The string below is the name recordings hold; the literal inside `rule` once held it and
  // `rule_name` is the one declaration of it.
  assert unit_process.rule_name == "genesis_prime/unit/process"
    as "the name the recordings in ~/.genesis-prime/sittings and the committed ones hold in a unit's line (wire_recording.gleam's layout)"
  assert unit_process.rule(unit_process_settings()).name
    == unit_process.rule_name
    as "the rule is named by the constant"
  let RecordedUnit(world:, launch:, pid:, path:, ..) = recorded_unit(folder:)
  let assert Ok(Nil) =
    unit_registry.tell(world.registry, launch.placement.address, a_notice())
  unit_has_taken_what_was_sent(pid:)
  assert list.any(recording_support.lines_so_far(path:), fn(line) {
    case line {
      wire_recording.TookBy(shell:, ..) -> shell == unit_process.rule_name
      wire_recording.Took(..) | wire_recording.Wrote(..) -> False
    }
  })
    as "the unit's line in its connection's file names the shell by the constant"
}

pub fn every_kind_of_mail_a_map_sends_a_unit_unstamped_writes_one_line_test() -> Nil {
  use <- owned_test.run(60_000)
  // Rows: what a map or a peer sends a unit with no stamp (Design 9a section 3: a peer's unstamped
  // input writes a line), each through the server's own route to the unit: `server.unit_told_by_map`
  // for a map's outgoing and `server.unit_told_by_move` for the move a viewer's unit takes from the
  // unit's reach. The unit's start writes no line, so the one line is the send's.
  list.each(
    [
      #("the map's notice", fn(units, address) {
        server.unit_told_by_map(
          units:,
          address:,
          outgoing: map_message.Noticed(
            notice: map_message.ObjectsSeen(units: []),
          ),
        )
      }),
      #("a creature's news", fn(units, address) {
        server.unit_told_by_map(
          units:,
          address:,
          outgoing: map_message.Relayed(
            delivered: map_message.News(news: unit_news.PeerNews(
              unit_id: 5,
              news: unit_news.Removed,
            )),
          ),
        )
      }),
      #("a viewer's unit's move", fn(units, address) {
        server.unit_told_by_move(
          units:,
          address:,
          move: game_connection_support.moving(
            unit_id: 5,
            generation: generation.first(),
            server_time_ms: 0,
            commands: [],
          ),
        )
      }),
      #("the map's taking the unit out", fn(units, address) {
        server.unit_told_by_map(units:, address:, outgoing: map_message.Left)
      }),
    ],
    fn(row) {
      let #(why, send) = row
      use folder <- recording_support.in_folder
      let RecordedUnit(world:, launch:, pid:, path:, ..) =
        recorded_unit(folder:)
      let assert Ok(Nil) = send(world.registry, launch.placement.address)
        as { why <> " reaches the unit" }
      unit_has_taken_what_was_sent(pid:)
      assert unit_inputs(path:) == [wire_recording.Woken]
        as {
          why
          <> " is one line, named by the unit's shell, and the unit's start wrote none"
        }
    },
  )
}

pub fn a_tell_of_the_connection_to_its_own_unit_is_stamped_and_writes_no_line_for_every_host_tell_test() -> Nil {
  use <- owned_test.run(60_000)
  // Rows: one `HostTold` of each variant (unit/message.gleam), through `server.tell_a_unit`,
  // which sends it stamped (`unit_registry.tell_stamped`), and the host's Begin, which the unit
  // answers to its host as its start. A notice after it, which writes its line, shows the writer
  // takes the unit's lines.
  let stamp = step.Now(monotonic_ms: 5, filetime: 50)
  list.each(
    [
      #(
        "the link's",
        unit_message.FromLinkTold(message: unit_message.Client(
          seq: 1,
          intent: intent_character.Quest(
            asked: quest.AbandonAsked(request: QuestAbandon(quest_id: 5)),
          ),
        )),
        False,
      ),
      #(
        "the host's decoding",
        unit_message.IntentTold(
          intent: intent_unit.Camping(
            camp: intent_unit.CampAsked(request: CampRequest(start: 1)),
          ),
        ),
        False,
      ),
      #(
        "the character's",
        unit_message.FromCharacterTold(unit_message.ReportNow(
          from: unit_take_support.the_character(),
          request: 1,
        )),
        False,
      ),
      #(
        "the host's Begin, the unit's start,",
        unit_message.FromCharacterTold(unit_message.Begin(
          from: unit_take_support.the_character(),
          block: [],
          quests: unit_take_support.loaded_quests(),
        )),
        True,
      ),
    ],
    fn(row) {
      let #(why, told, answers_entered) = row
      use folder <- recording_support.in_folder
      let RecordedUnit(world:, launch:, pid:, path:, ..) =
        recorded_unit(folder:)
      let assert Ok(Nil) =
        server.tell_a_unit(
          units: world.registry,
          address: launch.placement.address,
          request: connection_exchange.AskGame(exchange.TellUnit(
            unit: launch.placement.address,
            told:,
            stamp:,
          )),
        )
      case answers_entered {
        True -> {
          let #(_, entered) = process.receive_forever(world.sink)
          let assert mail.ToLink(mail: exchange.Entered(..), ..) = entered
            as "the host's stamped Begin was taken"
          Nil
        }
        False -> Nil
      }
      let assert Ok(Nil) =
        unit_registry.tell(world.registry, launch.placement.address, a_notice())
      unit_has_taken_what_was_sent(pid:)
      assert unit_inputs(path:) == [wire_recording.Woken]
        as { why <> " tell wrote no line: only the notice after it did" }
    },
  )
}

pub fn a_killed_map_run_gives_its_unit_map_lost_with_no_wait_test() -> Nil {
  use <- owned_test.run(30_000)
  // The run of the map is a process of its own that started the unit, as a map's is. Killing it
  // is the map's crash: the unit reports the loss to its host as a lost map, not as the end of the player's stay, and stops.
  let host = process.spawn_unlinked(process.sleep_forever)
  let world =
    started_world_for(
      players: script.operating_system_player,
      entry_deadline_ms: 60_000,
      host: fn() { host },
    )
  let launch = launch()
  let started = process.new_subject()
  let run =
    process.spawn_unlinked(fn() {
      let assert Ok(Nil) =
        unit_supervisor.start_unit(supervisor: world.supervisor, launch:)
      process.send(started, Nil)
      process.sleep_forever()
    })
  let Nil = open_wait.received(from: started, what: "the unit to start")
  let assert Ok(unit) =
    unit_registry.find(world.registry, launch.placement.address)
    as "the unit joined its address"
  let assert Ok(Nil) =
    unit_registry.tell(
      world.registry,
      launch.placement.address,
      unit_take_support.begin_mail(),
    )
  let #(_, entered) =
    open_wait.received(from: world.sink, what: "the unit's burst")
  let assert mail.ToLink(mail: exchange.Entered(..), ..) = entered
    as "the burst reaches the host first"
  let unit_ended = process.monitor(unit)
  // The unit is held while the run is killed, until its mailbox holds the DOWN of the run (the
  // DOWN sent to the test is no proof of that: signals are ordered only between two processes).
  // Once it runs again it takes the DOWN with no wait: it settles, having stopped, and its last
  // message is in the host's sink.
  ask_support.while_suspended(process: unit, body: fn() {
    process.kill(run)
    event_wait.until(
      "the DOWN of the map's run to be in the unit's mailbox",
      fn() { mailbox_support.tagged(unit, atom.create("DOWN")) == 1 },
    )
  })
  let _unit = mailbox_support.settled(unit)
  assert !process.is_alive(unit)
    as "the unit took the DOWN and stopped in the same step, with no timer to wait out"
  let sent = unit_take_support.last_message_in(sink: world.sink)
  let assert mail.ToCharacter(message: character_message.MapLost(..), ..) = sent
    as "the unit tells its host the map was lost, not that the player's stay ended"
  let _reason =
    ask_support.ended(
      watched: unit_ended,
      what: "the unit to stop after its last message",
    )
  Nil
}

/// Each of the thirteen tells a player's unit makes of itself leaves it as the one send to the
/// run of its map, the map's `Told` unchanged, field for field, whichever tell it is.
pub fn every_player_tell_leaves_the_unit_as_one_send_to_the_map_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit = unit_take_support.entered()
  let from = unit.address
  let other = map_support.address_for(incarnation: 1, number: 2, rank: 8)
  let news =
    unit_news.PeerNews(unit_id: 4, news: unit_news.Stealth(stealthed: True))
  let rows = [
    #(
      "Moved",
      map_message.Moved(
        unit: from,
        place: place_support.live_character_place(),
        seq: 3,
      ),
    ),
    #("Ready", map_message.Ready(unit: from, seq: 3)),
    #("StealthChanged", map_message.StealthChanged(unit: from, stealthed: True)),
    #("LifeChanged", map_message.LifeChanged(unit: from, alive: False)),
    #(
      "VisibilityChanged",
      map_message.VisibilityChanged(unit: from, hidden: set.new()),
    ),
    #("Released", map_message.FromCharacter(map_message.Released(unit_id: 6))),
    #(
      "TellCreature",
      map_message.TellCreature(
        from:,
        unit_id: 12,
        life: 2,
        payload: map_message.ControlsEnd(cast_id: 9),
      ),
    ),
    #("PlayerBroadcast", map_message.PlayerBroadcast(from:, news:)),
    #(
      "PlayerSnapshot",
      map_message.PlayerSnapshot(
        by: from,
        viewer: other,
        generation: generation.first(),
        burst: [news],
      ),
    ),
    #(
      "TellLanding",
      map_message.TellLanding(
        from:,
        to: other,
        landing: map_message.CastWent(change: player_change.PlayerCastWent(
          from:,
          cast_id: 5,
        )),
      ),
    ),
    #(
      "Say",
      map_message.FromCharacter(map_message.Say(
        from:,
        said: map_player_support.said_by(connection: 7, text: "hello"),
      )),
    ),
    #(
      "ClaimChair",
      map_message.FromCharacter(map_message.ClaimChair(
        unit: from,
        chair_unit_id: 11,
      )),
    ),
    #(
      "ReleaseChair",
      map_message.FromCharacter(map_message.ReleaseChair(
        unit: from,
        chair_unit_id: 11,
      )),
    ),
  ]
  assert list.length(rows) == 13
    as "one row for each tell a player's unit makes"
  list.each(rows, fn(row) {
    assert sends(
        effects: unit_process.effects_of(
          unit:,
          link:,
          stamp: world_entry_support.now(),
          burst: False,
          held: [],
          outs: [unit_tell.to_the_map(told: row.1)],
        ),
      )
      == [
        #(
          Map(map: unit.map, incarnation: unit.incarnation),
          mail.ToMap(told: row.1),
        ),
      ]
      as {
        row.0 <> ": one send to the unit's map run, the tell field for field"
      }
  })
}
