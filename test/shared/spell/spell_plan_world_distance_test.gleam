//// The rows behind an apply prerequisite that holds a type 16 condition (the player's distance
//// to a map place, `Prerequisite.prerequisiteTypeId.16`, `0x14049e490`). Expected values come
//// from these places.
//// - `Spell4Effects.prerequisiteIdCasterApply` and `prerequisiteIdTargetApply`: a row lands
////   only where its prerequisite passes, so a row whose prerequisite the server cannot read
////   fails the load, naming what is not read.
//// - The whole table, in the nightly sweep: 17 effect rows reach type 16 in a caster apply
////   column (nested rows followed; 16 of them were refused as not read under type 16 and one,
////   Spell4Effects 194526, a Proxy, loaded) and 30 in a target apply column (27 of them area
////   rows and 3 of effectType 3, Spell4Effects 87205, 180905 and 180906, refused as not read
////   under type 16); none in a persistence column of Spell4Effects.
//// - The client tests type 16 for a player's own cast (`Spell4` CasterCast, `Spell4Effects`
////   CasterApply) and not in a target apply column, so a target gate holding it stays refused.
//// - The client's rows (`gleam run -m tools/table_rows -- Prerequisite 12904 18863`, `--
////   Spell4Effects 81838 105266`): Prerequisite 12904 is the caster apply of row 81838 (Spell4
////   38274, effectType 81, targetFlags 1) and 18863 the target apply of row 105266 (Spell4
////   45273, effectType 81, targetFlags 4). The tests below change their conditions.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4_effects.{type Spell4Effects}
import genesis_prime/shared/spell/spell_plan
import gleam/list
import gleam/result
import shared/quest/prerequisite_support as support
import support/client_tables
import support/fixture_tables
import support/planted_table
import support/spell_tables
import support/whole_data
import tools/owned_test
import unitest

fn refused_for(
  found: List(
    #(Spell4Effects, Result(spell_plan.RowReading, spell_plan.PlanError)),
  ),
  type_id: Int,
) -> List(Int) {
  list.filter_map(found, fn(one) {
    case one.1 {
      Error(spell_plan.ApplyPrerequisiteNotRead(prerequisite_type:, ..))
        if prerequisite_type == type_id
      -> Ok({ one.0 }.id)
      _ -> Error(Nil)
    }
  })
}

pub fn type_16_caster_apply_effect_rows_load_and_target_apply_rows_stay_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let caster_rows =
    spell_tables.rows_read_where(tables:, keep: fn(effect) {
      support.reaches(
        tables:,
        type_id: 16,
        row_id: effect.prerequisite_id_caster_apply,
      )
    })
  let target_rows =
    spell_tables.rows_read_where(tables:, keep: fn(effect) {
      support.reaches(
        tables:,
        type_id: 16,
        row_id: effect.prerequisite_id_target_apply,
      )
    })
  assert list.length(caster_rows) == 17
    as "17 effect rows reach type 16 in a caster apply column"
  assert list.length(target_rows) == 30
    as "30 effect rows reach type 16 in a target apply column"
  assert refused_for(caster_rows, 16) == []
    as "no caster apply row is refused as not read under type 16: 16 were"
  assert list.all(caster_rows, fn(one) { result.is_ok(one.1) })
    as "every caster apply row that reaches type 16 loads"
  assert refused_for(target_rows, 16) == [87_205, 180_905, 180_906]
    as "the 3 target apply rows of effectType 3 stay refused under type 16, the client not testing a target apply gate"
}

// Kept edits: Prerequisite 12904 (the caster gate of row 81838, effectType 81, targetFlags 1)
// and 18863 (the target gate of row 105266, effectType 81, targetFlags 4), made conditions of
// type 16 (comparison 6, objectId 51596, value 10) and, in the first, a second condition of type
// 24, which the server does not read.
fn distance_condition() -> List(#(String, planted_table.Cell)) {
  [
    #("prerequisiteTypeId0", planted_table.Integer(16)),
    #("prerequisiteComparisonId0", planted_table.Integer(6)),
    #("objectId0", planted_table.Integer(51_596)),
    #("value0", planted_table.Integer(10)),
  ]
}

fn read_row_of(
  tables: table_store.Tables,
  effect_id: Int,
) -> Result(spell_plan.RowReading, spell_plan.PlanError) {
  spell_plan.read_row(
    tables:,
    sources: spell_plan.sources_of(tables:),
    place: spell_tables.pressed,
    effect: spell_tables.effect_row_in(tables:, id: effect_id),
  )
}

pub fn a_caster_gate_of_type_16_alone_loads_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changed(
    table: "Prerequisite",
    id: 12_904,
    with: distance_condition(),
  )
  let assert Ok(spell_plan.Applied(_)) = read_row_of(tables, 81_838)
    as "a row behind a caster gate of type 16 alone plans"
  Nil
}

pub fn a_caster_gate_of_type_16_and_another_unread_type_is_refused_for_the_other_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changed(
    table: "Prerequisite",
    id: 12_904,
    with: list.append(distance_condition(), [
      #("prerequisiteTypeId1", planted_table.Integer(24)),
      #("prerequisiteComparisonId1", planted_table.Integer(2)),
      #("objectId1", planted_table.Integer(0)),
      #("value1", planted_table.Integer(0)),
    ]),
  )
  assert read_row_of(tables, 81_838)
    == Error(spell_plan.ApplyPrerequisiteNotRead(
      spell4_id: 38_274,
      effect_id: 81_838,
      prerequisite_type: 24,
    ))
    as "the row is refused for type 24, which the server does not read, and not for 16"
}

pub fn a_target_gate_of_type_16_stays_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changed(
    table: "Prerequisite",
    id: 18_863,
    with: distance_condition(),
  )
  assert read_row_of(tables, 105_266)
    == Error(spell_plan.ApplyPrerequisiteNotRead(
      spell4_id: 45_273,
      effect_id: 105_266,
      prerequisite_type: 16,
    ))
    as "a row behind a target gate of type 16 is refused: the client tests none"
}
