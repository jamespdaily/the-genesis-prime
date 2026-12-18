//// The spell gates that hold a type 117 condition (a public event being active,
//// `Prerequisite.prerequisiteTypeId.117`, `0x1404a0540`). Expected values come from these
//// places.
//// - The rule: comparison 1 passes when the event is active and comparison 2 when it is
////   not; the server holds no public event, so none is active (a marked guess).
//// - `Spell4.prerequisiteIdCasterCast` and `prerequisiteIdTargetCast`: the press is refused
////   where the gate fails (151 for the caster's), and a gate the server cannot read is
////   refused as not read.
//// - `Spell4Effects.prerequisiteIdCasterApply`: a row lands only where its prerequisite
////   passes against the caster, and a row whose prerequisite the server cannot read fails the
////   load, naming what is not read.
//// - The client's rows (`gleam run -m tools/table_rows -- Prerequisite 39143 39144 28199
////   12137 20380 20381 14401`, `-- Spell4Effects 84897 112402 112405 134965`):
////   Prerequisite 39143 (`117, comparison 1, objectId 822`) is the CasterCast of Spell4
////   83024, 39144 (type 11 conditions on 35206, 39143 and 35201) that of 83043, and 28199
////   (`117, comparison 1, objectId 419` and `28, comparison 2`) the TargetCast of Spell4
////   26778. The effect rows are all effectType 81 aimed at the caster: 84897 (Spell4 39073)
////   is behind 12137 (`117, comparison 2, objectId 101`); 112402 and 112405 (Spell4 47811) are
////   behind 20380 (flags 1, comparison 1 on objects 405 and 451) and 20381 (flags 1,
////   comparison 1 on objects 414 and 451); 134965 (Spell4 56564) is behind 14401
////   (`117, comparison 1, objectId 234`).

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/quest/prerequisite.{Fails, Passes}
import genesis_prime/shared/spell/spell_plan
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support
import support/client_tables
import support/spell_tables
import support/whole_data
import tools/owned_test
import unitest

fn caster() -> prerequisite.Subject {
  prerequisite_support.holding(held: [], second_unit: None)
  |> prerequisite_support.checked_by(items: [], book: [], world_difficulty: 0)
}

fn gate_of(
  tables tables: table_store.Tables,
  id id: Int,
) -> prerequisite.Prerequisite {
  let assert Ok(gate) = prerequisite_support.from_tables(tables:, row: id)
    as "the client's Prerequisite row loads"
  gate
}

pub fn type_117_caster_cast_gates_decide_by_the_comparison_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  // Spell4 83024 and 83043: the CasterCast gate, 39143 itself and 39144 nesting it.
  list.each([#(83_024, 39_143), #(83_043, 39_144)], fn(spell) {
    let #(spell4_id, gate_id) = spell
    let label = "Spell4 " <> int.to_string(spell4_id)
    let assert Ok(planned) =
      spell_plan.spell_alone(tables:, sources:, spell4_id:, chain: [])
      as { label <> " plans alone" }
    let assert spell_plan.CastGate(prerequisite: gate) = planned.caster_cast
      as { label <> " has a CasterCast gate" }
    assert prerequisite.unread_types(prerequisite: gate) == []
      as {
        label <> ": its CasterCast reads whole, a type 117 condition included"
      }
    assert gate == gate_of(tables:, id: gate_id)
      as { label <> " is gated by Prerequisite " <> int.to_string(gate_id) }
    assert prerequisite.check(prerequisite: gate, subject: caster()) == Fails
      as {
        label
        <> ": no public event is active, so the press is refused by the rule"
      }
  })
  // Spell4 26778: the TargetCast gate 28199 (117 comparison 1, and 28 comparison 2).
  let assert Ok(planned) =
    spell_plan.spell_alone(tables:, sources:, spell4_id: 26_778, chain: [])
    as "Spell4 26778 plans alone"
  let assert Some(gate) = planned.target_cast
    as "Spell4 26778 has a TargetCast gate"
  assert gate == gate_of(tables:, id: 28_199)
    as "Spell4 26778 is gated by Prerequisite 28199"
  assert prerequisite.check(
      prerequisite: gate,
      subject: prerequisite_support.pressed_creature(),
    )
    == Fails
    as "Spell4 26778: no public event is active, so the press on the creature is refused by the rule, not as not read"
}

pub fn type_117_effect_rows_load_by_the_comparison_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  // Each row: Spell4Effects id, its Spell4, and whether its caster gate passes.
  let rows = [
    #(84_897, 39_073, Passes),
    #(112_402, 47_811, Fails),
    #(112_405, 47_811, Fails),
    #(134_965, 56_564, Fails),
  ]
  list.each(rows, fn(row) {
    let #(effect_id, spell4_id, expected) = row
    let label = "Spell4Effects " <> int.to_string(effect_id)
    let effect = spell_tables.effect_row_in(tables:, id: effect_id)
    assert effect.effect_type == 81 as { label <> " is effectType 81" }
    let assert Ok(spell_plan.Applied(_)) =
      spell_plan.read_row(
        tables:,
        sources: spell_plan.sources_of(tables:),
        place: spell_tables.pressed,
        effect:,
      )
      as { label <> " loads: its gate is read" }
    let assert Ok(planned) = spell_tables.planned_alone(tables:, spell4_id:)
      as { "Spell4 " <> int.to_string(spell4_id) <> " plans alone" }
    let assert Ok(lasting) =
      spell_tables.lasting_row_of(spell: planned, effect_id:)
      as { label <> " is one of the spell's lasting rows" }
    let assert spell_plan.GatedOnCaster(gates:) = lasting.condition
      as { label <> " is behind its caster apply prerequisite only" }
    assert list.all(gates, fn(gate) {
      prerequisite.check(prerequisite: gate, subject: caster()) == expected
    })
      as {
        label <> ": its gate decides by the comparison against no active event"
      }
  })
}
