//// The unit's process rule (genesis_prime/unit/process): what each input of the service shell
//// makes of the unit's taker and what the outs become, and the process tests of the unit
//// supervisor, the registry and the shell (the Design of #1483, 4 and 5, D7 to D13).

import connection_rule_support as support
import driven_time
import event_wait
import genesis_prime/character/message as character_message
import genesis_prime/connection/frame.{type Frame, Frame}
import genesis_prime/message/unit_create_player.{UnitCreatePlayer}
import genesis_prime/service
import genesis_prime/shared/character_address
import genesis_prime/shared/unit_fields
import genesis_prime/step.{
  type Address, type Effect, Connection, ConnectionId, Map, OwnEffect, OwnEvent,
  Send, ServiceTimerFired, StartServiceTimer, Started, Stop, Stopping, Told,
  WatchEnded,
}
import genesis_prime/unit/mail.{type Mail, type Outgoing}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out
import genesis_prime/unit/process as unit_process
import genesis_prime/unit/registry as unit_registry
import genesis_prime/unit/stage
import genesis_prime/unit/start.{type UnitLaunch, UnitLaunch}
import genesis_prime/unit/supervisor as unit_supervisor
import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/option.{None}
import gleam/otp/static_supervisor as supervisor
import owned_test
import unit_take_support
import world_entry_support

const link = ConnectionId(7)

fn launch() -> UnitLaunch {
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  UnitLaunch(start:, placement:, link:, ordinal: 1)
}

fn state() -> unit_process.State {
  let assert Ok(settings) =
    unit_process.settings(
      launch: launch(),
      rules: unit_take_support.the_rules(),
      entry_deadline_ms: 10_000,
    )
    as "the tables hold the level's rows"
  unit_process.new(settings)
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
    mail.CharacterSent(unit_message.Begin(
      from: unit_take_support.the_character(),
      block: [],
      quests: unit_take_support.loaded_quests(),
    )),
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
    unit_process.effects_of(unit:, link:, stamp: now, burst: False, outs: [
      out.Write(marked(1, 1)),
      out.ToCharacter(message),
      out.Write(marked(2, 2)),
    ])
    |> sends
  assert sent
    == [
      #(
        Connection(link),
        mail.ToLink(
          stamp: now,
          mail: mail.Wrote(from: unit.address, frames: [marked(1, 1)]),
        ),
      ),
      #(Connection(link), mail.ToCharacter(stamp: now, message:)),
      #(
        Connection(link),
        mail.ToLink(
          stamp: now,
          mail: mail.Wrote(from: unit.address, frames: [marked(2, 2)]),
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
  let assert mail.Entered(from:, frames:) = first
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

pub fn a_begin_cancels_the_entry_deadline_so_its_firing_later_stops_nothing_test() -> Nil {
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

pub fn a_unit_whose_map_ends_gives_the_last_report_and_stops_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(after, effects) =
    taken_plain(state: begun(), event: WatchEnded(unit_process.map_watch))
  let assert [character_message.MapEnded(from:, report:)] =
    the_last_message(effects:)
  assert from == launch().placement.address
  assert report.revision > 0
  assert list.last(effects) == Ok(Stop)
  let #(_, again) =
    taken_plain(state: after, event: WatchEnded(unit_process.map_watch))
  assert the_last_message(effects: again) == []
    as "the second input after the end is dropped"
}

pub fn a_unit_whose_map_ends_while_entering_stops_and_sends_no_terminal_message_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, _) = taken(state: state(), event: Started)
  let #(_, effects) =
    taken_plain(state:, event: WatchEnded(unit_process.map_watch))
  assert the_last_message(effects:) == []
  assert list.contains(effects, Stop)
}

pub fn a_unit_ends_when_the_connection_it_watches_ends_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(_, effects) =
    taken_plain(state: begun(), event: WatchEnded(unit_process.character_watch))
  let assert [character_message.UnitEnded(..)] = the_last_message(effects:)
  assert list.last(effects) == Ok(Stop)
}

pub fn a_unit_stopped_by_its_supervisor_gives_a_last_report_and_stops_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(_, effects) =
    taken_plain(state: begun(), event: Stopping(deadline_ms: 1000))
  let assert [character_message.MapEnded(..)] = the_last_message(effects:)
  assert list.last(effects) == Ok(Stop)
}

pub fn a_mail_from_a_character_that_is_not_attached_is_dropped_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(after, effects) =
    taken(
      state: begun(),
      event: Told(
        mail.CharacterSent(
          unit_message.Leave(from: character_address.CharacterAddress(play: 999)),
        ),
      ),
    )
  assert the_last_message(effects:) == []
  assert unit_process.unit_of(after).stage == stage.Entered
}

pub fn the_servers_stand_in_host_collects_what_a_unit_started_under_the_supervisor_sends_test() -> Nil {
  use <- owned_test.run(20_000)
  let world = started_world()
  let launch = launch()
  let assert Ok(Nil) =
    unit_supervisor.start_unit(supervisor: world.supervisor, launch:)
  let assert Ok(_) =
    unit_registry.find(world.registry, launch.placement.address)
    as "the unit joined its address before its first step"
  let assert Ok(Nil) =
    unit_registry.tell(world.registry, launch.placement.address, begin_mail())
  let #(_, sent) = process.receive_forever(world.sink)
  let assert mail.ToLink(mail: mail.Entered(..), ..) = sent
    as "the burst reaches the host first"
  Nil
}

fn begin_mail() -> Mail {
  mail.CharacterSent(unit_message.Begin(
    from: unit_take_support.the_character(),
    block: [],
    quests: unit_take_support.loaded_quests(),
  ))
}

pub fn a_message_to_an_address_no_unit_holds_reaches_no_process_test() -> Nil {
  use <- owned_test.run(20_000)
  let world = started_world()
  assert unit_registry.tell(
      world.registry,
      launch().placement.address,
      begin_mail(),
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
  let registry = unit_registry.new()
  let name = process.new_name("unit_supervisor")
  let sink = process.new_subject()
  let time = driven_time.service_time(driven_time.new())
  let assert Ok(started) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.restart_tolerance(intensity: 3, period: 10)
    |> supervisor.add(unit_registry.supervised(registry))
    |> supervisor.add(
      unit_supervisor.supervisor(name:, shutdown_ms: 1000, start: fn(start) {
        unit_supervisor.start_process(
          start:,
          registry:,
          rules: unit_take_support.the_rules(),
          entry_deadline_ms: 60_000,
          shutdown_ms: 1000,
          time:,
          reach: stand_in_reach(sink:, start:),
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
) -> service.Reach(Outgoing) {
  let host = process.self()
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
  // The scope drops a member that ended by its own monitor, so the group empties once it has
  // seen the end; a unit its supervisor restarted would be a member again.
  event_wait.until("the registry holds no unit at the address", fn() {
    unit_registry.find(world.registry, launch.placement.address) == Error(Nil)
  })
}
