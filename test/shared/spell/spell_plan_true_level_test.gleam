//// The crowd-control rows behind a caster apply prerequisite that holds a type 177 condition
//// (the unit's true level, `Prerequisite.prerequisiteTypeId.177`, `0x1404a2100` case 0xb1).
//// Expected values come from these places.
//// - `Spell4Effects.prerequisiteIdCasterApply`: a row lands only where its prerequisite
////   passes, so a row whose prerequisite the server cannot read fails the load.
//// - The client's rows (`gleam run -m tools/table_rows -- Spell4Effects`, rows of effectType 4
////   whose caster apply is Prerequisite 27883, one condition: type 177, comparison 4 (at
////   least), value 30): the first test counts them over the whole table, in the nightly
////   sweep. The second keeps the fixture's CCStateSet row 99347 (Spell4 43131, caster apply
////   3286) and edits Prerequisite 3286 into that one condition, as no row behind 27883 is in
////   the fixture.

import genesis_prime/data/table/id.{PrerequisiteId}
import genesis_prime/shared/quest/prerequisite.{
  type Subject, Fails, Passes, Player, Subject,
}
import genesis_prime/shared/spell/spell_plan.{GatedOnCaster}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support as support
import support/client_tables
import support/fixture_tables
import support/planted_table
import support/spell_tables
import support/whole_data
import tools/owned_test
import unitest

/// The caster's subject: a player whose true level is this.
fn caster_of_true_level(true_level true_level: Int) -> Subject {
  Subject(
    ..support.holding(held: [], second_unit: None),
    player: Some(Player(..support.player(), true_level:)),
  )
}

pub fn rows_behind_true_level_plan_without_the_not_read_refusal_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  // Every CCStateSet row whose caster apply is, or nests, a row with a type 177 condition.
  let behind =
    list.filter(spell_tables.rows_read(tables:, effect_type: 4), fn(found) {
      let #(effect, _) = found
      support.reaches(
        tables:,
        type_id: 177,
        row_id: effect.prerequisite_id_caster_apply,
      )
    })
  assert list.length(behind) == 49
    as "49 CCStateSet rows of the client's tables sit behind a type 177 caster gate"
  assert list.any(behind, fn(found) {
    let #(effect, _) = found
    effect.id == 57_103
  })
    as "Spell4Effects 57103, behind Prerequisite 27883, is one of them"
  list.each(behind, fn(found) {
    let #(effect, reading) = found
    assert case reading {
      Error(spell_plan.ApplyPrerequisiteNotRead(..)) -> False
      _ -> True
    }
      as {
        "Spell4Effects "
        <> int.to_string(effect.id)
        <> " plans without the not-read refusal"
      }
  })
}

pub fn a_true_level_30_gate_applies_the_effect_at_level_30_test() -> Nil {
  use <- owned_test.run(60_000)
  // Kept edit: Prerequisite 3286, the caster gate of CCStateSet row 99347, made the one
  // condition of Prerequisite 27883: type 177, comparison 4, value 30.
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 3286, with: [
    #("prerequisiteTypeId0", planted_table.Integer(177)),
    #("prerequisiteComparisonId0", planted_table.Integer(4)),
    #("value0", planted_table.Integer(30)),
  ])
  let control =
    spell_tables.control_in(tables:, spell4_id: 43_131, effect_id: 99_347)
  let assert GatedOnCaster(gates: [gate]) = control.condition
    as "Spell4Effects.99347 is behind one caster apply prerequisite only"
  assert prerequisite.id(gate) == PrerequisiteId(3286)
    as "Spell4Effects.99347: prerequisiteIdCasterApply 3286"
  list.each([1, 29], fn(true_level) {
    assert prerequisite.check(
        prerequisite: gate,
        subject: caster_of_true_level(true_level:),
      )
      == Fails
      as { "true level " <> int.to_string(true_level) <> " is below 30" }
  })
  list.each([30, 31, 50], fn(true_level) {
    assert prerequisite.check(
        prerequisite: gate,
        subject: caster_of_true_level(true_level:),
      )
      == Passes
      as { "true level " <> int.to_string(true_level) <> " is at least 30" }
  })
  // The override does not lift it: a formula level of 50 over a true level of 29 fails.
  let overridden =
    Subject(
      ..caster_of_true_level(true_level: 29),
      player: Some(Player(..support.player(), level: 50, true_level: 29)),
    )
  assert prerequisite.check(prerequisite: gate, subject: overridden) == Fails
    as "a level override of 50 over a true level of 29 does not pass"
}
