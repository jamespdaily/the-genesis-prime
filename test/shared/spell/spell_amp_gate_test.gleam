//// The spell gates that hold a type 231 condition (an AMP already unlocked,
//// `Prerequisite.prerequisiteTypeId.231`, `0x14049d7b0`). Expected values come from these places.
//// - The rule: comparison 2 passes while the AMP is not in the player's unlocked list; the
////   server never grants an AMP, so the list is empty (a marked guess) and every such gate
////   passes.
//// - `Spell4.prerequisiteIdCasterCast`: the press is refused where the gate fails (151), and a
////   gate the server cannot read is refused as not read.
//// - The client's rows (`gleam run -m tools/table_rows -- Spell4 51515 51526`, `-- Prerequisite
////   28321 28322`): Spell4 51515 ("War - Power Hitter - Tier 1") holds Prerequisite 28321 as its
////   CasterCast (type 231, comparison 2, EldanAugmentation 30); Spell4 51526 ("War - Radiate -
////   Tier 1") holds 28322 (EldanAugmentation 21). Each holds no other prerequisite column.

import genesis_prime/data/table/spell4
import genesis_prime/shared/quest/prerequisite.{Passes}
import genesis_prime/shared/spell/spell_plan
import gleam/int
import gleam/list
import shared/quest/prerequisite_support
import support/client_tables
import support/spell_tables
import support/whole_data
import tools/owned_test
import unitest

pub fn every_spell4_caster_cast_gate_with_231_passes_for_a_character_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let gated =
    spell4.all(tables)
    |> list.filter(fn(row) {
      prerequisite_support.reaches(
        tables:,
        type_id: 231,
        row_id: row.prerequisite_id_caster_cast,
      )
    })
  assert gated != []
    as "some Spell4 row's CasterCast holds a type 231 condition"
  list.each(gated, fn(row) {
    let label = "Spell4 " <> int.to_string(row.id)
    let gate = spell_tables.cast_gate_of(tables:, spell4_id: row.id)
    assert prerequisite.unread_types(prerequisite: gate) == []
      as { label <> ": its CasterCast reads whole" }
    assert prerequisite.check(
        prerequisite: gate,
        subject: prerequisite_support.empty_handed_caster(),
      )
      == Passes
      as { label <> ": a character who has unlocked no AMP casts it" }
  })
  // Spell4 51515 and 51526 are among them, behind Prerequisite 28321 and 28322.
  list.each([#(51_515, 28_321), #(51_526, 28_322)], fn(pair) {
    let #(spell4_id, gate_id) = pair
    assert list.any(gated, fn(row) { row.id == spell4_id })
      as { "Spell4 " <> int.to_string(spell4_id) <> " holds a type 231 gate" }
    assert spell_tables.cast_gate_of(tables:, spell4_id:)
      == prerequisite_support.gate_of(tables:, id: gate_id)
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " is gated by Prerequisite "
        <> int.to_string(gate_id)
      }
  })
}

pub fn an_amp_spell_casts_when_no_amp_is_unlocked_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let assert Ok(planned) =
    spell_tables.planned_alone(tables:, spell4_id: 51_515)
    as "Spell4 51515 plans alone"
  let assert spell_plan.CastGate(prerequisite: gate) = planned.caster_cast
    as "its CasterCast is a gate"
  assert prerequisite.unread_types(prerequisite: gate) == []
    as "the gate reads whole, so a press is not refused as not read"
  assert prerequisite.check(
      prerequisite: gate,
      subject: prerequisite_support.empty_handed_caster(),
    )
    == Passes
    as "the gate passes for a character whose AMP list is empty"
}

pub fn the_type_231_gate_leaves_no_spell4_row_refused_as_not_read_for_it_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let rows = spell4.all(tables)
  assert rows != [] as "the tables hold Spell4 rows"
  // Every prerequisite column of a Spell4 row, so a row that names a type 231 gate in any of
  // them is found, whatever the plan reads it for.
  let columns = fn(row: spell4.Spell4) {
    [
      row.prerequisite_id_caster_cast,
      row.prerequisite_id_target_cast,
      row.prerequisite_id_caster_persistence,
      row.prerequisite_id_target_persistence,
      row.prerequisite_id_aoe_target,
      row.prerequisite_id_aoe_preferred_target,
      row.prerequisite_id_runner00,
      row.prerequisite_id_runner01,
    ]
  }
  let named =
    list.flat_map(rows, columns)
    |> list.unique
    |> list.filter(fn(id) {
      id != 0 && prerequisite_support.reaches(tables:, type_id: 231, row_id: id)
    })
  assert named != [] as "some Spell4 row names a gate with a type 231 condition"
  list.each(named, fn(id) {
    let gate = prerequisite_support.gate_of(tables:, id:)
    assert !list.contains(prerequisite.unread_types(prerequisite: gate), 231)
      as {
        "Prerequisite "
        <> int.to_string(id)
        <> ": type 231 is not left unread, so no Spell4 row naming it is refused as not read for it"
      }
  })
}
