//// The sprint energy on the game connection (`genesis_prime/connection/connection`): a
//// payment of slot 0 writes its 0x935 to the player's own client, and the refill's timer
//// is a timer of the connection. The rule's decisions are `class_resource_test`'s; this
//// tests the connection's own job, once. Expected values come from these places:
//// - `opcode.0x935`: a 32-bit unit, a 5-bit stat and a float; stat 2 is slot 0.
//// - A cost of type 5 reads slot 0 (`CheckInnateCost` 0x1403b3320, `spell_plan.slot_of`).
////   The client's Spell4 1316 holds one of 25 and is the combat sprint
////   (`game_connection_sprint_combat_test`); this test plants the cost (5, 25) in Spell Surge
////   47273, whose row holds none, and presses it, so the payment and the refill's timer are
////   tested apart from the sprint's own rule.
//// - The server's marked guesses: the sprint energy starts full at 1000 and refills 50
////   a second in 250 ms ticks, which is 12.5 a tick.

import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state.{Settings}
import genesis_prime/data/message/float32
import genesis_prime/data/message/unit_float_stat_changed.{UnitFloatStatChanged}
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/shared/spell/class_resource
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import gleam/option.{None}
import shared/spell/server_proxy_support
import support/fixture_tables
import support/game_connection_support as connection_support
import support/planted_table.{Integer}
import support/resource_frames_support
import tools/owned_test

/// Spell Surge's place in the Spellslinger's ability bag (`game_connection_surge_test`).
const spell_surge = 3

/// The Spellslinger in the world, its unit id, and what its press of Spell Surge
/// leads to, with Spell4 47273 given the innate cost (5, 25).
fn pressing_with_a_cost_of_25(
  body body: fn(game_connection.State, Int, List(ConnectionStep(Request))) -> a,
) -> a {
  use tables <- fixture_tables.changed(table: "Spell4", id: 47_273, with: [
    #("innateCostType0", Integer(5)),
    #("innateCost0", Integer(25)),
  ])
  let #(state, entered) =
    connection_support.entered_with(
      settings: Settings(
        ..connection_support.settings(),
        tables:,
        server_proxies: server_proxy_support.none(),
      ),
      class_id: 7,
      saved_health: None,
    )
  let #(state, steps) =
    connection_support.pressed_until(
      state:,
      bag_index: spell_surge,
      client_cast_id: 1000,
      ms: 1000,
      until_ms: 3500,
    )
  body(state, connection_support.player_in(entered).unit_id, steps)
}

pub fn the_sprint_timer_fires_through_the_connection_and_writes_0x935_of_stat_2_test() -> Nil {
  use <- owned_test.run(10_000)
  use state, unit_id, steps <- pressing_with_a_cost_of_25
  assert list.flat_map(steps, resource_frames_support.changes_written)
    == [
      UnitFloatStatChanged(unit_id:, stat_id: 2, value: float32.to_bits(975.0)),
    ]
    as "the press pays 25 of the 1000 the player entered with, as 0x935 of stat 2, once"
  assert list.flat_map(steps, resource_frames_support.resource_timers_started)
    == [#(class_resource.sprint_timer, 250)]
    as "the refill starts, 250 ms ticks (a marked guess)"
  let #(_, ticked) =
    connection_support.fired_at(
      state:,
      timer: class_resource.sprint_timer,
      ms: 4000,
    )
  assert resource_frames_support.changes_written(ticked)
    == [
      UnitFloatStatChanged(unit_id:, stat_id: 2, value: float32.to_bits(987.5)),
    ]
    as "the refill's tick, a timer of the connection: 50 a second in 250 ms ticks is 12.5"
  assert resource_frames_support.resource_timers_started(ticked)
    == [#(class_resource.sprint_timer, 250)]
    as "and the next tick is started, the slot being below its maximum"
}
