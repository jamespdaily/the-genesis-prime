//// Which spells the plan holds stages under (`genesis_prime/shared/spell/spell_plan`):
//// only a spell whose thresholdTime is above 0. Expected values come from these places.
//// - `0x1403bfd60`: the client opens a threshold for a pressed RapidTap or ChargeRelease
////   ability (opcode 0x816, fact `cast.proxy_press`), and a RapidTap or ChargeRelease spell
////   with a thresholdTime of 0 opens none (`spell_plan.lacks_threshold_time`).
//// - Spell4 39246 False Retreat (class 5, thresholdTime 5000), its stage 39252 (Spell4Thresholds
////   299) and the Return Proxy 39254, which Spell4Effects 85598 of 39252 starts. 39254 has
////   thresholdTime 0 and Spell4Thresholds 300 names it as a parent of the stage 39252, so
////   a plan with stages under every parent runs 39246, 39252, 39254, 39252 round
////   (`table_rows -- Spell4 39246 39252 39254`, `-- Spell4Thresholds 299 300`).
//// - Spell4Thresholds: 25 of its rows have a parent of thresholdTime 0, over 17 parents.

import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_thresholds
import genesis_prime/shared/spell/spell_plan
import gleam/dict
import gleam/int
import gleam/list
import gleam/order
import support/client_tables
import support/fixture_tables
import support/planted_table
import support/spell_tables
import support/whole_data
import tools/owned_test
import unitest

fn stage_ids(spell spell: spell_plan.Spell) -> List(Int) {
  list.map(spell.stages, fn(stage) { stage.spell.spell4_id.value })
}

/// Return Proxy 39254 as False Retreat's second press starts it, planned under the stage
/// 39252 that Spell4Effects 85598 belongs to.
pub fn false_retreat_return_proxy_opens_no_stage_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let assert Ok(retreat) =
    spell_tables.ability_planned_alone(tables:, spell4_id: 39_246)
    as "False Retreat plans as an ability: the Return Proxy opens no threshold"
  assert stage_ids(spell: retreat) == [39_252]
    as "Spell4Thresholds 299: the one stage of 39246 is 39252"
  let assert [return] = retreat.stages
  let assert [proxy] =
    spell_plan.payloads(spell: return.spell, as_kind: spell_plan.as_proxy)
    as "Spell4Effects 85598 is the one Proxy row of the stage 39252"
  assert proxy.spell.spell4_id == Spell4Id(39_254)
    as "Spell4Effects 85598 names 39254 in dataBits00"
  assert proxy.spell.threshold_ms == 0
    as "Spell4.39254 has thresholdTime 0, so no threshold opens for it"
  assert proxy.spell.stages == []
    as "Spell4Thresholds 300 (parent 39254, stage 39252) plans no stage under 39254"
}

/// Checks every spell in the plans of `tables`: a spell whose thresholdTime is above 0 holds the
/// stages its Spell4Thresholds rows name, in row order, and a spell of thresholdTime 0 holds none.
/// Returns the Spell4Thresholds rows whose parent has thresholdTime 0, and the parents of those
/// rows that plan alone.
fn stages_follow_thresholds(
  tables tables: store.Tables,
) -> #(List(spell4_thresholds.Spell4Thresholds), List(spell_plan.Spell)) {
  let rows = spell4_thresholds.all(tables)
  let casts_of = fn(parent) {
    list.filter(rows, fn(row) { row.spell4_id_parent == parent })
    |> list.sort(fn(first, second) {
      case int.compare(first.order_index, second.order_index) {
        order.Eq -> int.compare(first.id, second.id)
        other -> other
      }
    })
    |> list.map(fn(row) { row.spell4_id_to_cast })
  }
  let times =
    spell4.all(tables)
    |> list.map(fn(row) { #(row.id, row.threshold_time) })
    |> dict.from_list
  let members =
    spell_plan.plans_with_later(tables:)
    |> dict.values
    |> list.flat_map(spell_plan.tree_with_alternate)
    |> list.unique
  list.each(members, fn(spell) {
    let wanted = case dict.get(times, spell.spell4_id.value) {
      Ok(time) if time > 0 -> casts_of(spell.spell4_id.value)
      Ok(_) | Error(Nil) -> []
    }
    assert stage_ids(spell:) == wanted
      as {
        "Spell4 "
        <> int.to_string(spell.spell4_id.value)
        <> " holds the stages of its Spell4Thresholds rows when its thresholdTime is above 0, and none else"
      }
  })
  let staged = list.filter(members, fn(spell) { spell.stages != [] })
  assert list.any(staged, fn(spell) { spell.method == spell_plan.RapidTap })
    && list.any(staged, fn(spell) { spell.method == spell_plan.ChargeRelease })
    as "the plans hold RapidTap and ChargeRelease spells with stages, so the check above is not empty"
  let idle_parents =
    list.filter(rows, fn(row) { dict.get(times, row.spell4_id_parent) == Ok(0) })
  let planned =
    list.map(idle_parents, fn(row) { row.spell4_id_parent })
    |> list.unique
    |> list.filter_map(fn(parent) {
      spell_tables.planned_alone(tables:, spell4_id: parent)
    })
  list.each(planned, fn(spell) {
    assert spell.stages == []
      as {
        "Spell4 "
        <> int.to_string(spell.spell4_id.value)
        <> " has thresholdTime 0 and plans no stage"
      }
  })
  #(idle_parents, planned)
}

/// The shared fixture holds the False Retreat rows: its Return Proxy 39254 is a parent of
/// thresholdTime 0 that plans, with no stage.
pub fn stages_of_a_spell_with_a_threshold_time_are_planned_in_the_fixture_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(idle_parents, planned) =
    stages_follow_thresholds(tables: fixture_tables.shared())
  assert list.any(idle_parents, fn(row) { row.spell4_id_parent == 39_254 })
    as "Spell4Thresholds 300 has the parent 39254, thresholdTime 0"
  assert list.any(planned, fn(spell) { spell.spell4_id == Spell4Id(39_254) })
    as "39254 is one of the parents that plan"
}

/// The same check over every plan the client's tables hold, and the 17 spells the table names
/// as parents with thresholdTime 0. It reads whole tables, so the nightly whole-data run holds it.
pub fn stages_of_a_spell_with_a_threshold_time_are_still_planned_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let #(idle_parents, planned) =
    stages_follow_thresholds(tables: client_tables.shared())
  assert list.length(idle_parents) == 25
    as "Spell4Thresholds: 25 rows have a parent with thresholdTime 0"
  let parents =
    list.map(idle_parents, fn(row) { row.spell4_id_parent }) |> list.unique
  assert list.length(parents) == 17 as "the 25 rows have 17 parents"
  assert list.any(planned, fn(spell) { spell.spell4_id == Spell4Id(39_254) })
    as "39254 is one of the parents that plan"
}

/// A stage that a spell opens still closes a loop: with 39254 given a thresholdTime, its
/// Spell4Thresholds row 300 opens the stage 39252 again, and the plan of 39246 fails as a
/// cycle naming the chain.
pub fn a_cycle_through_a_stage_that_a_spell_opens_is_still_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: no client row opens a threshold that loops, so Spell4 39254 (the Return
  // Proxy, thresholdTime 0) is given the thresholdTime of 39246.
  fixture_tables.changed(
    table: "Spell4",
    id: 39_254,
    with: [#("thresholdTime", planted_table.Integer(5000))],
    body: fn(tables) {
      assert spell_tables.ability_planned_alone(tables:, spell4_id: 39_246)
        == Error(spell_plan.ProxyCycle(chain: [39_246, 39_252, 39_254, 39_252]))
        as "Spell4Thresholds 300 opens the stage 39252 from 39254, which Spell4Effects 85598 started from 39252"
    },
  )
}
