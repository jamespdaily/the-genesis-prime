//// A crowd-control state a creature's strike puts on the tests' player, on the game
//// connection (`genesis_prime/unit/life/player_control` run by `genesis_prime/unit/life/life`):
//// the 0x87f to the player's own client and the news to its viewers when it lands, the timer
//// that ends it by its end time, the 0x880 and the news when it ends, and the timers a stay's
//// end cancels. Expected values come from these places.
//// - The tests' creature is the unit 7, so its first state's instance id is 7 x 4096 + 1 =
////   28673 (`cc_state.instance_id`, `crowd_control.instance_id`); the strike is the cast
////   2147500100's, at the monotonic time 1,000 ms.
//// - The Stun row of Spell4Effects 138106 (spell 57627) lasts 4,500 ms, so a level 1 player
////   with the default CC Resilience 0 and CC Duration Modifier 1.0 holds it until 5,500 ms
////   (`CCStateSetEffectLifetime`, GameFormula 1274).
//// - 0x87f is {unit, state, instance id} and 0x880 is {unit, state, cast id, instance id,
////   keeps flag 4 entries} (`opcode.0x87f`, `opcode.0x880`); a Stun is state 0.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/crowd_control_state.{Stun}
import genesis_prime/data/message/unit_cc_state_applied.{UnitCcStateApplied}
import genesis_prime/data/message/unit_cc_state_ended.{UnitCcStateEnded}
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type ConnectionStep, type Event, CancelTimer, OwnEffect,
}
import genesis_prime/shared/combat/strike_tell.{ControlLanded, ControlTell}
import genesis_prime/shared/spell/crowd_control.{Row}
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/exchange.{type Answer, type Message, type Request}
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/life/player_control
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{None, Some}
import root/unit_take_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/fixture_tables
import support/game_connection_support
import support/planted_table.{Integer}
import support/unit_driver
import tools/owned_test
import unit/life/player_life_support

const cast_id = 2_147_500_100

const stun_id = 28_673

const the_stun =
  ControlTell(
    effect_id: 138_106,
    instance_id: 28_673,
    row: Row(
      state: Stun,
      delay_ms: 0,
      lasts: lasts.For(duration_ms: 4500),
      armor_removed: 1,
    ),
    throw: None,
  )

/// The creature's strike that carries the Stun and no blow.
fn stun_strike() -> Event(ConnectionEvent(Message, Answer)) {
  game_connection_support.foe(
    strike_tell.Attacks(
      tell: strike_tell.Strike(
        key: strike_tell.Key(
          cast_id:,
          occasion: strike_tell.AtGo(phase: 0),
          unit_id: game_connection_support.own_unit_id,
        ),
        from: game_connection_support.fighter(),
        striker: spawn_support.beast_striker(),
        offence: player_life_support.without_blows(),
        controls: [the_stun],
        gates: [],
      ),
    ),
  )
}

/// The connection in the world, watched by the viewer 2, after the Stun lands at 1,000 ms,
/// and the step that took it.
fn stunned() -> #(game_connection.State, ConnectionStep(Request)) {
  let state =
    game_connection_support.watched_by(
      state: game_connection_support.in_world(),
      viewers: [2],
    )
  game_connection_support.at(state:, ms: 1000, event: stun_strike())
}

/// The timers a step cancels.
fn cancelled(taken: ConnectionStep(Request)) -> List(step.TimerId) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(CancelTimer(timer:)) -> Ok(timer)
      _ -> Error(Nil)
    }
  })
}

pub fn a_state_landing_writes_0x87f_to_the_players_own_client_and_news_to_its_viewers_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, landed) = stunned()
  assert game_connection_support.decoded(
      game_connection_support.heard(landed, game_connection_support.keyed()),
      0x087F,
      unit_cc_state_applied.decode,
    )
    == [
      UnitCcStateApplied(
        unit_id: game_connection_support.own_unit_id,
        state: Stun,
        instance_id: stun_id,
      ),
    ]
    as "0x87f to the player's own client: its unit, the Stun and the instance id the creature's go lists"
  assert game_connection_support.news_broadcast(landed)
    == [unit_news.CrowdControlApplied(state: Stun, instance_id: stun_id)]
    as "the viewer is told the state and the instance id (it writes its own 0x87f)"
  assert list.filter(
      game_connection_support.timers_started(taken: landed),
      fn(started) { player_control.owns(timer: started.0) },
    )
    == [#(player_control.timer_of(number: 1), 4500)]
    as "the end timer is the control's own, 4,500 ms after 1,000 ms"
}

pub fn a_held_state_ends_by_its_timer_with_a_0x880_and_a_crowd_control_ended_news_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = stunned()
  let timer = player_control.timer_of(number: 1)
  let #(state, ended) =
    game_connection_support.fired_at(state:, timer:, ms: 5500)
  assert game_connection_support.decoded(
      game_connection_support.heard(ended, game_connection_support.keyed()),
      0x0880,
      unit_cc_state_ended.decode,
    )
    == [
      UnitCcStateEnded(
        unit_id: game_connection_support.own_unit_id,
        state: Stun,
        cast_id:,
        instance_id: stun_id,
        keeps_flag_4_entries: 0,
      ),
    ]
    as "0x880 to the player's own client: the Stun, the strike's cast id and the instance id"
  assert game_connection_support.news_broadcast(ended)
    == [
      unit_news.CrowdControlEnded(state: Stun, cast_id:, instance_id: stun_id),
    ]
    as "the viewer is told the end"
  let #(_, again) = game_connection_support.fired_at(state:, timer:, ms: 5600)
  assert game_connection_support.decoded(
      game_connection_support.heard(again, game_connection_support.keyed()),
      0x0880,
      unit_cc_state_ended.decode,
    )
    == []
    && game_connection_support.news_broadcast(again) == []
    as "a timer whose state is gone writes and tells nothing"
}

pub fn a_state_ends_with_the_connection_and_leaves_no_timer_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = stunned()
  let #(state, _) =
    game_connection_support.read(
      state:,
      bytes: game_connection_support.camp_request_message(True),
    )
  let #(_, finished) =
    game_connection_support.read(
      state:,
      bytes: game_connection_support.camp_finished_message(),
    )
  assert list.filter(cancelled(finished), fn(timer) {
      player_control.owns(timer:)
    })
    == [player_control.timer_of(number: 1)]
    as "the camp ends the stay, and the stay's end cancels the Stun's timer"
  let #(controls, _) =
    player_control.hold(state: player_control.new(), cast_id:, landed: [
      ControlLanded(
        tell: the_stun,
        ends_at_ms: lasts.EndsAtMs(ms: 5500),
        interrupted: None,
      ),
    ])
  let unit = unit_state.State(..unit_take_support.entered(), controls:)
  let #(_, outs) =
    unit_take_support.take(
      state: unit,
      input: unit_input.FromCharacter(
        message: unit_message.Leave(from: unit_take_support.the_character()),
      ),
    )
  assert list.filter(outs, fn(out) {
      case out {
        unit_out.CancelTimer(timer:) -> player_control.owns(timer:)
        _ -> False
      }
    })
    == [unit_out.CancelTimer(timer: player_control.timer_of(number: 1))]
    as "the map's leave of the unit cancels the Stun's timer the same way"
}

/// The spell press of Paralytic Surge with a cast time of 1,500 ms, so a cast is in
/// progress when the Stun lands.
fn with_a_surge_that_casts(body body: fn(game_connection.State) -> a) -> a {
  let assert Ok(rows) =
    fixture_tables.change(
      rows: fixture_tables.rows(),
      table: "Spell4",
      id: 42_352,
      with: [#("castTime", Integer(1500))],
    )
    as "the fixture holds Spell4 42352"
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  body(
    game_connection_support.feed(
      state: game_connection_support.medic_with_beast_in_world(tables),
      event: game_connection_support.foe(strike_tell.Threatened(
        unit_id: 7,
        life: 3,
      )),
    ).0,
  )
}

pub fn a_cast_in_progress_runs_on_when_a_state_lands_test() -> Nil {
  use <- owned_test.run(60_000)
  use state <- with_a_surge_that_casts
  let #(state, pressed) =
    game_connection_support.press_paralytic_surge_at(
      state:,
      client_cast_id: 1,
      ms: 1000,
    )
  let timers = game_connection_support.cast_timers(steps: [pressed], ms: 1000)
  let assert Ok(before) = unit_cast_of(state:)
  let #(state, landed) =
    game_connection_support.at(state:, ms: 1500, event: stun_strike())
  assert unit_cast_of(state:) == Ok(before)
    as "the cast's own state is as it was: a state landing does not end it (the client does not end a cast when a state takes hold)"
  let frames =
    game_connection_support.heard(landed, game_connection_support.keyed())
  assert list.any(frames, fn(frame) { frame.message_id == 0x087F })
    as "the state landed and the player's client was told (0x87f)"
  assert list.filter(frames, fn(frame) {
      frame.message_id == 0x07F9 || frame.message_id == 0x07FE
    })
    == []
    as "no 0x7f9 and no 0x7fe: the cast is neither failed nor finished by the state"
  let #(_, steps) =
    game_connection_support.casts_run(
      state:,
      pending: timers,
      until_ms: 2500,
      steps: [],
    )
  assert list.flat_map(steps, game_connection_support.strikes_told) != []
    as "the cast runs on to its go at 2,500 ms and strikes"
}

fn unit_cast_of(state state: game_connection.State) {
  case unit_driver.unit_of(state:) {
    Some(unit) -> Ok(unit.cast)
    None -> Error(Nil)
  }
}
