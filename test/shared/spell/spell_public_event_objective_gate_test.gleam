//// The spell gates that hold a type 123 condition (a public event objective's count,
//// `Prerequisite.prerequisiteTypeId.123`, `0x1404a09d0`). Expected values come from these
//// places.
//// - The rule: the objective's count is compared with the value (comparison 1 equal, 3
////   greater, 4 at least, and so on); the server holds no public event, so every objective
////   counts 0 (a marked guess).
//// - `Spell4.prerequisiteIdCasterCast`: the press is refused where the gate fails (151), and
////   a gate the server cannot read is refused as not read.
//// - `Spell4Effects.prerequisiteIdCasterApply` and `prerequisiteIdTargetPersistence`: a row
////   lands only where its prerequisite passes against the caster, and a row whose
////   prerequisite the server cannot read fails the load, naming what is not read.
//// - The client's rows (`gleam run -m tools/table_rows -- Prerequisite 12836 12837 30916
////   37856 20268 26195 26196 26239`, `-- Spell4 28296 28450 72279 80293 62962`, `--
////   Spell4Effects 155043 155044 157951`): Prerequisite 12836 (`123, comparison 4, objectId
////   952, value 1`) is the CasterCast of Spell4 28296, 12837 (objectId 953) that of 28450,
////   30916 (comparison 4 on objects 2620 to 2622, values 2, 17 and 0) that of 72279 and 37856
////   (`123, comparison 3, objectId 4864, value 0`) that of 80293. Spell4 62962 holds 20268
////   (`188, comparison 1, value 15` and two type 118 conditions) as its CasterCast and 26195
////   (`123, comparison 1, objectId 1576, value 0`) as its Runner00; its effect rows 155043
////   and 155044 are Proxies behind 26195 and 26196 (the same with value 1); 157951 (Spell4
////   63093) is behind the persistence gate 26239 (flags 1: comparison 1 on objects 2475 and
////   2476, value 1).

import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/shared/quest/prerequisite.{Fails, Passes}
import genesis_prime/shared/spell/spell_plan
import gleam/int
import gleam/list
import gleam/option.{None}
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

/// The CasterCast gate the plan builds for a Spell4 row, by the plan's own function.
fn cast_gate_of(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> prerequisite.Prerequisite {
  let label = "Spell4 " <> int.to_string(spell4_id)
  let assert Ok(row) = spell4.get(tables:, id: Spell4Id(spell4_id))
    as { label <> " is in the tables" }
  let assert Ok(spell_plan.CastGate(prerequisite: gate)) =
    spell_plan.caster_cast_of(
      prerequisite_id: row.prerequisite_id_caster_cast,
      property_flags: row.property_flags,
      requirement_block: #(
        row.caster_innate_requirement0,
        row.caster_innate_requirement1,
        row.target_begin_innate_requirement,
      ),
      lookups: prerequisite.lookups_of(tables:),
    )
    as { label <> " has a CasterCast gate" }
  gate
}

pub fn type_123_caster_cast_gates_refuse_by_the_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  // Spell4 28296, 28450, 72279 (three conditions, all of which must hold: 2620 at least 2 and
  // 2621 at least 17 fail, 2622 at least 0 holds) and 80293.
  let spells = [
    #(28_296, 12_836),
    #(28_450, 12_837),
    #(72_279, 30_916),
    #(80_293, 37_856),
  ]
  list.each(spells, fn(spell) {
    let #(spell4_id, gate_id) = spell
    let label = "Spell4 " <> int.to_string(spell4_id)
    let gate = cast_gate_of(tables:, spell4_id:)
    assert gate == gate_of(tables:, id: gate_id)
      as { label <> " is gated by Prerequisite " <> int.to_string(gate_id) }
    assert prerequisite.unread_types(prerequisite: gate) == []
      as {
        label <> ": its CasterCast reads whole, a type 123 condition included"
      }
    assert prerequisite.check(prerequisite: gate, subject: caster()) == Fails
      as {
        label
        <> ": every objective counts 0, so the press is refused by the rule, not as not read"
      }
  })
}

pub fn type_123_spells_with_another_unread_type_stay_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let gate = cast_gate_of(tables:, spell4_id: 62_962)
  assert gate == gate_of(tables:, id: 20_268)
    as "Spell4 62962 is gated by Prerequisite 20268"
  assert prerequisite.unread_types(prerequisite: gate) == [188]
    as "its CasterCast stays refused for type 188, the type 123 beside it in its Runner00 gate being read"
  assert prerequisite.unread_types(prerequisite: gate_of(tables:, id: 26_195))
    == []
    as "its Runner00 gate 26195 (type 123) reads whole"
}

pub fn type_123_effect_rows_load_by_the_comparison_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  // Each row: Spell4Effects id, the Prerequisite behind it (caster apply, or for 157951 the
  // target persistence), and whether that gate passes against a count of 0.
  let rows = [
    #(155_043, 26_195, Passes),
    #(155_044, 26_196, Fails),
    #(157_951, 26_239, Fails),
  ]
  list.each(rows, fn(row) {
    let #(effect_id, gate_id, expected) = row
    let label = "Spell4Effects " <> int.to_string(effect_id)
    let effect = spell_tables.effect_row_in(tables:, id: effect_id)
    assert effect.prerequisite_id_caster_apply == gate_id
      || effect.prerequisite_id_target_persistence == gate_id
      as { label <> " is behind Prerequisite " <> int.to_string(gate_id) }
    let assert Ok(_) =
      spell_plan.read_row(
        tables:,
        sources: spell_plan.sources_of(tables:),
        place: spell_tables.pressed,
        effect:,
      )
      as { label <> " loads: its gate is read" }
    assert prerequisite.check(
        prerequisite: gate_of(tables:, id: gate_id),
        subject: caster(),
      )
      == expected
      as {
        label <> ": its gate decides by the comparison against a count of 0"
      }
  })
}
