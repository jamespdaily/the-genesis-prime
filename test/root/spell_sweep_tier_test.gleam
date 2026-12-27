//// The tiers 2 to 9 the spell sweep buys and presses: a bot that holds an ability at a tier,
//// bought through the client's ability-builder save (0x00B1), casts that tier's Spell4.

import bots/spell_sweep
import bots/spell_sweep/answer
import bots/spell_sweep/plan
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/set
import support/client_tables
import support/spell_sweep_support
import tools/owned_test
import unitest

// Whole server: the sweep's bots buy tiers through the 0x00B1 save on a fresh database and press each tier's ability on a real connection, which no layer below holds
/// A press at each held tier casts that tier's spell: every tier row the plans hold that answered
/// with a cast started its own tier's Spell4 (the row's `spell4_id` is the tier's, and the cast
/// start is read back from the server's frame), and every tier from 2 to the highest bought has
/// at least one planned ability cast at it, so no tier is only listed.
pub fn a_press_at_each_held_tier_casts_that_tiers_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("spell_sweep")
  use <- unitest.guard(client_tables.present())
  let plan = plan.of_tables(client_tables.shared())
  let runs =
    spell_sweep_support.tiered_run_of(
      faction_id: spell_sweep_support.gate_faction,
    ).0
  let rows =
    list.flat_map(runs, fn(run) { run.sweep.rows })
    |> list.filter(fn(row: spell_sweep.Row) { row.tier > 1 })
  assert rows != [] as "the sweep pressed rows at tiers above 1"
  let cast =
    list.filter(rows, fn(row: spell_sweep.Row) {
      plan.is_planned(plan:, row: row.expected, tier: row.tier)
      && case row.answer {
        answer.Cast(..) -> True
        _ -> False
      }
    })
  assert cast != [] as "a planned tier row cast"
  let cast_tiers = set.from_list(list.map(cast, fn(row) { row.tier }))
  let tiers = set.from_list(list.map(rows, fn(row) { row.tier }))
  assert set.difference(tiers, cast_tiers) == set.new()
    as "every tier the sweep bought has a planned ability that cast at it"
}

// Whole server: a tier of Voidspring is bought through the 0x00B1 save on a fresh database and pressed with 0x9b on a real connection
/// Voidspring (Spell4Base 23481), placed on the ground, is cast at the placed point at each
/// tier from 2 to 9.
pub fn each_tier_of_voidspring_is_cast_at_its_point_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("spell_sweep")
  use <- unitest.guard(client_tables.present())
  let runs =
    spell_sweep_support.tiered_run_of(
      faction_id: spell_sweep_support.gate_faction,
    ).0
  let rows =
    list.flat_map(runs, fn(run) { run.sweep.rows })
    |> list.filter(fn(row: spell_sweep.Row) {
      row.tier > 1 && row.expected.spell4_base_id == 23_481
    })
  assert list.map(rows, fn(row) { row.tier }) |> list.sort(by: int.compare)
    == [2, 3, 4, 5, 6, 7, 8, 9]
    as "Voidspring was pressed at each tier"
  list.each(rows, fn(row) {
    // Its own go strikes nobody: what reaches the ally is the field it places, so the cast
    // and its field both start.
    assert answer.baseline_word(answer: row.answer, reach: row.reach)
      == "ally+self"
      as { "tier " <> int.to_string(row.tier) <> " is cast and heals the ally" }
    let assert Some(spell_sweep.Placed(point:, caster:, starts:)) = row.placed
      as { "tier " <> int.to_string(row.tier) <> " was pressed at a point" }
    assert point != caster
      && list.length(starts) >= 2
      && list.all(starts, fn(start) { start == point })
      as { "tier " <> int.to_string(row.tier) <> " is cast at the point" }
  })
}
