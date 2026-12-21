//// What the server's spell plans say about each row the sweep presses: planned, or left out and
//// listed with the sentence that says why. A row that is neither contradicts the plans and fails
//// the part. The raw rows say what the server must do (`expect`); this says what the server
//// built, so the sweep can tell a refusal the plans explain from one they do not.

import bots/spell_sweep/expect.{type Expected}
import genesis_prime/data/table/id.{Spell4BaseId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/spell_tier
import gleam/dict.{type Dict}
import gleam/list

/// What the plans hold of one row.
pub type Status {
  /// A plan is built for the row: the server casts it.
  Planned
  /// The plans leave the row out, with the sentence that says what the server does not build.
  Unplanned(sentence: String)
  /// The row is neither planned nor listed: the plans contradict themselves.
  Unlisted
}

/// The plans and the lists of what they leave out, read from the tables once.
pub opaque type Plan {
  Plan(
    tiers: spell_tier.SpellTiers,
    plans: spell_plan.Plans,
    tier_plans: spell_plan.TierPlans,
    left_out: Dict(Int, String),
    tiers_left_out: Dict(Int, String),
  )
}

/// The plan of the tables. A table set whose plans cannot be built has no sweep: the load of the
/// tables already fails for such a set, so it is a crash here.
pub fn of_tables(tables tables: table_store.Tables) -> Plan {
  let left_out = case
    spell_plan.unplanned(tables:, area_checked: spell_area.checker)
  {
    Ok(left_out) -> left_out
    Error(error) ->
      panic as {
        "the plans of the client's tables build: "
        <> spell_plan.describe(error:)
      }
  }
  Plan(
    tiers: spell_tier.tiers(tables:),
    plans: spell_plan.plans_with_later(tables:),
    tier_plans: spell_plan.tier_plans(tables:),
    left_out: sentences(
      list.map(left_out, fn(one) { #(one.spell4_id, one.error) }),
    ),
    tiers_left_out: sentences(
      list.map(spell_plan.unplanned_tiers(tables:), fn(one) {
        #(one.spell4_id, one.error)
      }),
    ),
  )
}

fn sentences(errors: List(#(Int, spell_plan.PlanError))) -> Dict(Int, String) {
  list.map(errors, fn(entry) { #(entry.0, spell_plan.describe(error: entry.1)) })
  |> dict.from_list
}

/// The status of the row, which is `tier` of its ability: tier 1 is the ability's own row, and
/// a row of a tier above 1 has the tier's Spell4 id in `spell4_id`. A tier of an ability the
/// plans leave out is unplanned with its ability's sentence.
pub fn status(plan plan: Plan, row row: Expected, tier tier: Int) -> Status {
  let base = Spell4BaseId(row.spell4_base_id)
  let in_plans = spell_plan.in_plans(plans: plan.plans, base:) != Error(Nil)
  case tier, in_plans {
    1, True -> Planned
    1, False -> listed(in: plan.left_out, spell4_id: row.spell4_id)
    _, False ->
      case spell_tier.spell4_id(tiers: plan.tiers, base:, tier: 1) {
        Ok(Spell4Id(first)) -> listed(in: plan.left_out, spell4_id: first)
        Error(Nil) -> Unlisted
      }
    _, True ->
      case
        spell_plan.in_tier_plans(
          tier_plans: plan.tier_plans,
          spell4_id: Spell4Id(row.spell4_id),
        )
      {
        Ok(_) -> Planned
        Error(Nil) -> listed(in: plan.tiers_left_out, spell4_id: row.spell4_id)
      }
  }
}

fn listed(in left_out: Dict(Int, String), spell4_id spell4_id: Int) -> Status {
  case dict.get(left_out, spell4_id) {
    Ok(sentence) -> Unplanned(sentence:)
    Error(Nil) -> Unlisted
  }
}

/// Whether the plans hold the row.
pub fn is_planned(plan plan: Plan, row row: Expected, tier tier: Int) -> Bool {
  status(plan:, row:, tier:) == Planned
}
