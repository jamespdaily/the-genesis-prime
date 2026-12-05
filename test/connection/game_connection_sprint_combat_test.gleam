//// The combat sprint on the game connection (`genesis_prime/connection/connection`): the client's
//// 0x017E 1 in combat casts Spell4 1316, which pays 25 of the sprint energy, and the rule's
//// effects are written to the player's client. The rule's decisions are `sprint_test`'s and
//// `cast_sprint_combat_test`'s; this tests the connection's own job. Expected values come
//// from these places.
//// - `opcode.0x17e`: the frame is one bit; in combat the client sends 1 at the key's press and
////   0 at its release, whatever the setting, and its own press check refuses a cast below the
////   cost, so a press with the energy under 25 comes from a client holding a stale value.
//// - Spell4 1316: castTime 0, cost (5, 25) of the sprint energy (stat 2), persistence 38044
////   (the energy holds 25), and a periodic gain of -25 of vital 5 every 250 ms
////   (`client-facts.toml`, `spell4_1316`).
//// - `opcode.0x7ff`, `opcode.0x935`, `opcode.0x93a`, `opcode.0x7f9` and `opcode.0x7fe`: the
////   cast, the payment of stat 2, the change of properties 100 and 16, the failure and the end.
//// - The server's choices: the persistence is the server's (the client never evaluates 38044),
////   and a press the energy cannot pay is dropped with a log line and the true energy sent
////   again, as a dash is (`game_connection_dash_test`).

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/float32
import genesis_prime/data/message/unit_float_stat_changed.{
  type UnitFloatStatChanged, UnitFloatStatChanged,
}
import genesis_prime/platform/step/step.{
  type ConnectionStep, CancelTimer, OwnEffect, OwnEvent, StartTimer,
}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/class_resource.{Payment}
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/exchange.{type Request}
import genesis_prime/unit/state as unit_state
import gleam/int
import gleam/list
import support/connection_rule_support as support
import support/game_connection_support as connection_support
import support/message_support
import support/resource_frames_support
import support/unit_driver
import tools/owned_test
import unit/cast/cast_support

/// Spell4 1316, "Sprint - Tier 1", the combat sprint.
const combat_sprint = 1316

/// The tests' player in the world and in combat (a creature has it on its threat list), and its
/// unit id. Its setting is the client's default, Sprint, so its free sprint ended with the
/// combat's start.
fn in_combat() -> #(game_connection.State, Int) {
  let #(state, burst) = connection_support.entered()
  let #(state, _) =
    connection_support.feed(
      state:,
      event: connection_support.foe(strike_tell.Threatened(unit_id: 7, life: 3)),
    )
  #(state, connection_support.player_in(burst).unit_id)
}

/// The client's 0x017E of the key at the monotonic time `ms`: 1 at the press, 0 at the release.
fn key(
  state state: game_connection.State,
  start start: Int,
  ms ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  connection_support.at(
    state:,
    ms:,
    event: OwnEvent(
      step.Read(connection_support.world_message(
        message_id: 0x017E,
        body: message_support.packed([#(1, start)]),
      )),
    ),
  )
}

/// The 0x935 of stat 2 that tells the sprint energy is `value`.
fn energy(unit_id unit_id: Int, value value: Float) -> UnitFloatStatChanged {
  UnitFloatStatChanged(unit_id:, stat_id: 2, value: float32.to_bits(value))
}

pub fn a_press_below_25_is_dropped_with_a_log_and_the_true_value_of_stat_2_is_sent_again_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, unit_id) = in_combat()
  let state =
    unit_driver.with_unit(state:, change: fn(unit) {
      unit_state.State(
        ..unit,
        resources: class_resource.paid(resources: unit.resources, payments: [
          Payment(slot: class_resource.sprint_slot, amount: 980),
        ]),
      )
    })
  let #(_, stale) = key(state:, start: 1, ms: 1000)
  let assert [line] = support.logs_of(step: stale, level: step.LogWarning)
    as "one log line: the client's own press check refuses a cast below its cost, so this client holds a stale value"
  assert support.says(line, "0x017E")
  assert resource_frames_support.changes_written(stale)
    == [energy(unit_id:, value: 20.0)]
    as "the true value, 20, is sent again so the client's meter is corrected"
  assert connection_support.written_ids(stale) == [0x0935]
    as "nothing else is written: no cast starts, so no 0x7ff and no change of properties"
  assert connection_support.cast_starts(connection_support.news_broadcast(stale))
    == []
    as "and no viewer is told a cast"
  assert !support.stops(stale) as "a stale client is not ended"
}

pub fn a_combat_press_writes_0x7ff_then_0x935_of_stat_2_then_0x93a_to_the_player_and_tells_the_viewers_the_cast_only_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, unit_id) = in_combat()
  let #(_, pressed) = key(state:, start: 1, ms: 1000)
  let frames = connection_support.written(taken: pressed)
  assert list.filter(list.map(frames, fn(frame) { frame.message_id }), fn(id) {
      id == 0x07FF || id == 0x0935 || id == 0x093A
    })
    == [0x07FF, 0x0935, 0x093A, 0x093A]
    as "the cast starts, its 25 is paid from stat 2 and the changes of properties follow the go, one 0x93A for each of the properties 100 and 16 (the cast rule's first go pays what the press reserved)"
  assert connection_support.started_spells(frames:) == [combat_sprint]
    as "the cast is Spell4 1316"
  assert resource_frames_support.changes_written(pressed)
    == [energy(unit_id:, value: 975.0)]
    as "1000 less 25, as 0x935 of stat 2, once"
  assert connection_support.property_values(
      frames: connection_support.written(taken: pressed),
      property_id: 100,
    )
    == [float32.to_bits(1.5)]
    as "property 100 rises by half (effect 1921)"
  assert connection_support.property_values(
      frames: connection_support.written(taken: pressed),
      property_id: 16,
    )
    == [float32.to_bits(0.0)]
    as "and property 16 is zeroed (effect 1923)"
  assert !sprint_refill_runs(steps: [pressed])
    as "so the sprint energy's refill timer does not run while the sprint does: the energy is below its maximum, but the factor is 0"
  let news = connection_support.news_broadcast(pressed)
  assert list.map(connection_support.cast_starts(news), fn(start) {
      start.spell4_id
    })
    == [combat_sprint]
    as "the map is told the cast's start to relay to the viewers"
  assert list.all(news, fn(each) {
    case each {
      unit_news.CastStarted(..)
      | unit_news.CastWent(..)
      | unit_news.PropertiesChanged(..) -> True
      _ -> False
    }
  })
    as "and the cast's own go and change of properties, and nothing of the player's resources: a 0x935 goes to the player alone"
  assert !support.stops(pressed) && support.logs(pressed) == []
}

pub fn a_combat_sprint_the_drain_runs_dry_ends_with_0x7f9_and_0x7fe_and_property_100_back_at_1_through_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, unit_id) = in_combat()
  let #(state, pressed) = key(state:, start: 1, ms: 1000)
  let #(_, steps) =
    connection_support.casts_run(
      state:,
      pending: connection_support.cast_timers(steps: [pressed], ms: 1000),
      until_ms: 20_000,
      steps: [pressed],
    )
  // 975 after the payment and 25 less at each tick: the 39th tick leaves 0, which is less than
  // the 25 the persistence holds, and the 38th leaves 25, which is not.
  assert list.flat_map(steps, resource_frames_support.changes_written)
    == list.index_map(list.repeat(Nil, times: 40), fn(_, tick) {
      energy(unit_id:, value: int.to_float(975 - 25 * tick))
    })
    as "the payment's 975, then 25 less at each 250 ms tick, to 0: one 0x935 each, and no tick after the end"
  let assert [ending] =
    list.filter(steps, fn(taken) {
      list.contains(connection_support.written_ids(taken), 0x07F9)
    })
    as "one step writes the failure: the tick that leaves 0"
  assert connection_support.written_ids(ending)
    == [0x0935, 0x07F9, 0x093A, 0x093A, 0x07FE]
    as "the tick's 0x935, then the failure, the two changes taken off (one 0x93A each) and the end, as the cast rule ends a cast (`live_ended`: modifiers first)"
  assert cast_support.failed_in(frames: connection_support.written(
      taken: ending,
    ))
    == [#(first_cast_id(steps:), 282, unit_id, 0)]
    as "the failure is result 282, the persistence's (`cast_persistence_test`)"
  assert connection_support.property_values(
      frames: connection_support.written(taken: ending),
      property_id: 100,
    )
    == [float32.to_bits(1.0)]
    as "property 100 is back at 1"
  assert connection_support.property_values(
      frames: connection_support.written(taken: ending),
      property_id: 16,
    )
    == [float32.to_bits(1.0)]
    as "and property 16 is back at its factor 1"
  let #(before, _) =
    list.split_while(steps, fn(taken) {
      !list.contains(connection_support.written_ids(taken), 0x07F9)
    })
  assert !sprint_refill_runs(steps: before)
    as "the refill timer stays off for every step of the drain"
  assert sprint_refill_runs(steps: list.append(before, [ending]))
    as "and starts again in the step that ends the sprint, because the factor is above 0 and the energy is 0"
  assert !list.any(steps, support.stops) as "the connection goes on"
}

/// Whether the sprint energy's refill timer runs after the steps, in order: the last start or
/// cancel of it among their effects decides, and the timer does not run before the first.
fn sprint_refill_runs(steps steps: List(ConnectionStep(Request))) -> Bool {
  list.fold(steps, False, fn(running, taken) {
    list.fold(support.effects_of(taken), running, fn(running, effect) {
      case effect {
        OwnEffect(StartTimer(timer:, ..))
          if timer == class_resource.sprint_timer
        -> True
        OwnEffect(CancelTimer(timer:)) if timer == class_resource.sprint_timer ->
          False
        _ -> running
      }
    })
  })
}

/// The cast id the first cast start the steps tell the map carries.
fn first_cast_id(steps steps: List(ConnectionStep(Request))) -> Int {
  let assert [start, ..] =
    list.flat_map(steps, fn(taken) {
      connection_support.cast_starts(connection_support.news_broadcast(taken))
    })
    as "the press tells the map the cast's start"
  start.cast_id
}
