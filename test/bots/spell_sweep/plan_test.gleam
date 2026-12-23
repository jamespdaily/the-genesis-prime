//// What the server's spell plans say of the rows the sweep presses, on the client's real tables:
//// each swept ability, and each tier 2 to 9 row of it, is planned or listed unplanned with the
//// sentence that says why, never both and never neither, so a press the sweep sees refused as an
//// unknown spell is a row the plans list.

import bots/spell_sweep/expect.{type Expected, Expected}
import bots/spell_sweep/gate
import bots/spell_sweep/plan.{Planned, Unplanned}
import genesis_prime/data/table/id.{Spell4BaseId, Spell4Id}
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/spell_tier
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/client_tables
import support/spell_sweep_support
import tools/owned_test
import unitest

/// The abilities the sweep presses: those of the six classes at the faction of the gate's run.
fn swept() -> List(Expected) {
  list.flat_map(gate.classes, fn(class_id) {
    spell_sweep_support.expectations(
      class_id:,
      faction_id: spell_sweep_support.gate_faction,
    )
  })
}

/// Every ability the six classes' bags hold is planned or listed unplanned with its sentence,
/// never both and never neither: `spell_plan.unplanned` lists the later abilities the plans
/// leave out, and the sweep's own reading of the plans (`plan.status`) says the same.
pub fn every_swept_ability_is_planned_or_listed_unplanned_with_its_sentence_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let assert Ok(left_out) =
    spell_plan.unplanned(tables:, area_checked: spell_area.checker)
    as "the plans load"
  let plans = spell_plan.plans_with_later(tables:)
  let plan = plan.of_tables(tables)
  let rows = swept()
  assert rows != [] as "the six classes hold abilities"
  list.each(rows, fn(row) {
    let named =
      "class "
      <> int.to_string(row.class_id)
      <> " Spell4 "
      <> int.to_string(row.spell4_id)
    let planned =
      spell_plan.in_plans(plans:, base: Spell4BaseId(row.spell4_base_id))
      != Error(Nil)
    let listed =
      list.filter(left_out, fn(one) { one.spell4_id == row.spell4_id })
    assert planned != { listed != [] }
      as {
        named <> " is planned or listed unplanned, never both and never neither"
      }
    list.each(listed, fn(one) {
      assert spell_plan.describe(error: one.error) != ""
        as { named <> " is listed with the sentence that says why" }
    })
    assert plan.status(plan:, row:, tier: 1)
      == case listed {
        [one, ..] -> Unplanned(sentence: spell_plan.describe(error: one.error))
        [] -> Planned
      }
      as { named <> " has the status the plans' own lists give" }
  })
}

/// Every tier 2 to 9 row of a swept ability is planned or listed unplanned: a tier of a planned
/// ability is in `spell_plan.tier_plans` or in `spell_plan.unplanned_tiers`, never both and never
/// neither, and a tier of an unplanned ability is unplanned with its ability's sentence. An
/// ability another names as its alternate is planned inside that ability's tiers and has no tier
/// plan of its own, so it is left out of the count.
pub fn every_tier_two_to_nine_row_of_a_swept_ability_is_planned_or_listed_unplanned_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let tiers = spell_tier.tiers(tables:)
  let plans = spell_plan.plans_with_later(tables:)
  let tier_plans = spell_plan.tier_plans(tables:)
  let left_out = spell_plan.unplanned_tiers(tables:)
  let plan = plan.of_tables(tables)
  let alternates =
    list.filter_map(dict.values(plans), fn(spell) {
      case spell.alternate {
        Some(alternate) -> Ok(alternate.spell4_base_id)
        _ -> Error(Nil)
      }
    })
  let checked =
    list.filter(swept(), fn(row) {
      !list.contains(alternates, Spell4BaseId(row.spell4_base_id))
    })
  assert checked != [] as "the six classes hold abilities that name no owner"
  let tier_rows =
    list.flat_map(checked, fn(row) {
      list.map(
        spell_tier.tiers_above_1(tiers:, base: Spell4BaseId(row.spell4_base_id)),
        fn(entry) { #(row, entry.0, entry.1) },
      )
    })
  assert tier_rows != [] as "the swept abilities have tier rows"
  list.each(tier_rows, fn(entry) {
    let #(row, tier, Spell4Id(spell4_id)) = entry
    let named =
      "class "
      <> int.to_string(row.class_id)
      <> " Spell4 "
      <> int.to_string(spell4_id)
      <> " tier "
      <> int.to_string(tier)
    let status = plan.status(plan:, row: Expected(..row, spell4_id:), tier:)
    case spell_plan.in_plans(plans:, base: Spell4BaseId(row.spell4_base_id)) {
      Error(Nil) -> {
        let sentence = case status {
          Unplanned(sentence:) -> sentence
          _ -> ""
        }
        assert sentence != ""
          as { named <> " is unplanned with its ability's sentence" }
      }
      Ok(_) -> {
        let in_plans =
          spell_plan.in_tier_plans(tier_plans:, spell4_id: Spell4Id(spell4_id))
          != Error(Nil)
        let listed =
          list.filter(left_out, fn(one) { one.spell4_id == spell4_id })
        assert in_plans != { listed != [] }
          as {
            named
            <> " is planned or listed unplanned, never both and never neither"
          }
        list.each(listed, fn(one) {
          assert spell_plan.describe(error: one.error) != ""
            as { named <> " is listed with the sentence that says why" }
        })
        assert { status == Planned } == in_plans
          as { named <> " has the status the tier lists give" }
      }
    }
  })
}
