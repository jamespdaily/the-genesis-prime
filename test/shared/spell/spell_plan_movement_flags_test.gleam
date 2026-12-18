//// The rows behind an apply prerequisite that holds a type 86 or 87 condition (the unit's jump
//// and move flags, `Prerequisite.prerequisiteTypeId.86` and `.87`, `0x1404a2100` cases 86 and
//// 87). Expected values come from these places.
//// - `Spell4Effects.prerequisiteIdCasterApply` and `prerequisiteIdTargetApply`: a row lands
////   only where its prerequisite passes, so a row whose prerequisite the server cannot read
////   fails the load, naming what is not read.
//// - The client's rows (`gleam run -m tools/table_rows -- Prerequisite 18863 24214`, `--
////   Spell4Effects 105266 122821`): Prerequisite 18863 is the target apply of row 105266
////   (Spell4 45273, effectType 81, targetFlags 4) and Prerequisite 24214 the target apply of
////   CCStateSet row 122821 (Spell4 51989, targetFlags 4, the area). The tests below change their
////   conditions to type 86.
//// - The whole table, in the nightly sweep: 26 effect rows are refused as not read under type
////   86 and 11 under type 87, 37 distinct (2 hold both); all of them hold the type in a target
////   or a caster apply column and none in a persistence column.
//// - A creature holds no jump flag (the server sends none): the creature checks a gate on
////   bit 0x40 of a word of 0, so a gate asking for the flag set fails it and one asking for it
////   clear passes it.

import genesis_prime/data/table/id.{PrerequisiteId, Spell4EffectsId}
import genesis_prime/data/table/spell4_effects.{type Spell4Effects}
import genesis_prime/shared/quest/prerequisite.{Fails, Passes}
import genesis_prime/shared/spell/spell_plan.{AimsAtArea, Always}
import gleam/list
import shared/quest/prerequisite_support as support
import support/client_tables
import support/fixture_tables
import support/planted_table
import support/spell_tables
import support/whole_data
import tools/owned_test
import unitest

pub fn rows_behind_type_86_and_87_load_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let behind = fn(type_id) {
    spell_tables.rows_read_where(tables:, keep: fn(effect) {
      support.reaches(
        tables:,
        type_id:,
        row_id: effect.prerequisite_id_caster_apply,
      )
      || support.reaches(
        tables:,
        type_id:,
        row_id: effect.prerequisite_id_target_apply,
      )
    })
  }
  let not_read = fn(
    found: List(#(Spell4Effects, Result(_, spell_plan.PlanError))),
    type_id,
  ) {
    list.filter_map(found, fn(one) {
      case one.1 {
        Error(spell_plan.ApplyPrerequisiteNotRead(prerequisite_type:, ..))
          if prerequisite_type == type_id
        -> Ok({ one.0 }.id)
        _ -> Error(Nil)
      }
    })
  }
  let with_86 = behind(86)
  let with_87 = behind(87)
  assert list.length(with_86) == 59
    as "59 effect rows hold type 86 in an apply column, nested rows followed"
  assert list.length(with_87) == 28
    as "28 effect rows hold type 87 in an apply column"
  assert not_read(with_86, 86) == []
    as "no row is refused as an apply prerequisite not read under type 86: 26 were"
  assert not_read(with_87, 87) == [] as "none under type 87: 11 were"
}

pub fn a_gate_on_jump_alone_on_a_struck_creature_is_accepted_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Prerequisite 18863, the target gate of row 105266 (Spell4 45273), made two
  // conditions of type 86 (comparison 2, objectId 0, value 0): a gate of type 86 alone.
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 18_863, with: [
    #("prerequisiteTypeId0", planted_table.Integer(86)),
    #("prerequisiteTypeId1", planted_table.Integer(86)),
    #("prerequisiteComparisonId0", planted_table.Integer(2)),
    #("prerequisiteComparisonId1", planted_table.Integer(2)),
    #("objectId0", planted_table.Integer(0)),
    #("objectId1", planted_table.Integer(0)),
    #("value0", planted_table.Integer(0)),
    #("value1", planted_table.Integer(0)),
  ])
  let assert Ok(spell_plan.Applied(spell_plan.ReadEffects(effects: [planned]))) =
    spell_plan.read_row(
      tables:,
      sources: spell_plan.sources_of(tables:),
      place: spell_tables.pressed,
      effect: spell_tables.effect_row_in(tables:, id: 105_266),
    )
    as "a row behind a target gate of type 86 alone plans"
  let assert spell_plan.LastingEffect(lasting:) = planned.kind
    as "the row is a lasting row"
  assert lasting.condition == Always
    as "its condition holds none of the gate: the creature the strike reaches checks it"
  let assert Ok(gate) = support.from_tables(tables:, row: 18_863)
    as "Prerequisite 18863 loads"
  assert prerequisite.checked_by_creature(prerequisite: gate)
    as "a creature checks a gate of type 86 alone from its own word"
  assert prerequisite.unread_on_a_struck_unit(prerequisite: gate) == []
    as "a struck unit the caster's picture shows holds a word: the gate is read"
  assert prerequisite.unread_on_a_player(prerequisite: gate) == []
    as "a player the picture shows is read too"
  assert prerequisite.check(
      prerequisite: gate,
      subject: prerequisite.of_creature(support.creature_facts()),
    )
    == Passes
    as "the creature holds no jump bit: a gate asking for it clear passes"
}

pub fn an_area_gate_on_jump_selects_by_the_units_word_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Prerequisite 24214, the target gate of CCStateSet row 122821 (targetFlags 4, the
  // area), made one condition of type 86 on the comparison asked.
  let gate_of = fn(comparison: Int) {
    use tables <- fixture_tables.changed(
      table: "Prerequisite",
      id: 24_214,
      with: [
        #("prerequisiteTypeId0", planted_table.Integer(86)),
        #("prerequisiteComparisonId0", planted_table.Integer(comparison)),
        #("objectId0", planted_table.Integer(0)),
        #("value0", planted_table.Integer(0)),
      ],
    )
    let assert Ok(spell) =
      spell_tables.planned_alone(tables:, spell4_id: 51_989)
      as "a state behind a gate on each creature's own jump bit plans"
    let assert Ok(control) =
      list.find(
        spell_plan.payloads(spell:, as_kind: spell_plan.as_control),
        fn(row) { row.effect_id == Spell4EffectsId(122_821) },
      )
      as "the plan lists the row among the spell's states"
    assert control.condition == Always
      as "the strike checks no gate of the row itself: the creature it names does"
    let assert Ok(gate) =
      list.find(spell.struck_gates, fn(gate) {
        gate.effect_id == Spell4EffectsId(122_821)
      })
      as "the spell tells the row's gate to the creatures its strike reaches"
    assert prerequisite.id(gate.prerequisite) == PrerequisiteId(24_214)
      as "Spell4Effects.122821: prerequisiteIdTargetApply 24214"
    assert gate.aim == AimsAtArea
      as "Spell4Effects.122821: targetFlags 4, the area"
    prerequisite.check(
      prerequisite: gate.prerequisite,
      subject: prerequisite.of_creature(support.creature_facts()),
    )
  }
  assert gate_of(2) == Passes
    as "a creature whose word holds no jump bit is selected by a gate asking it clear"
  assert gate_of(1) == Fails as "and not by a gate asking it set"
}
