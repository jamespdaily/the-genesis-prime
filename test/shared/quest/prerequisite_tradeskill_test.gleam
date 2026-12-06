//// Prerequisite type 19, a tradeskill tier (`genesis_prime/shared/quest/prerequisite`):
//// the tier the checker holds in a tradeskill against the tier of a TradeskillTier row.
//// Rows are held in memory. Expected values come from these places:
//// - `0x14049f0f0` (`Prerequisite.prerequisiteTypeId.19`): the objectId names a
////   TradeskillTier row, whose tradeSkillId (offset 4) picks the player's entry in that
////   tradeskill and whose tier (offset 8) is the number the check compares against; the
////   measured tier is the entry's word 0x54, or 0 when the player has no entry in the
////   tradeskill; an objectId with no row (0 included) is false before any entry is read;
////   the units and the value column are never read.
//// - `0x1404a2090`: the comparison reads both numbers as unsigned 32 bits: 1 equal, 2 not
////   equal, 3 greater, 4 at least, 5 less, 6 at most, any other code is false.
//// - `Prerequisite.prerequisiteTypeId.11` (`0x1404a2100`): a nested row is evaluated whole
////   and comparison 2 negates its result.
//// - The planted TradeskillTier rows (`prerequisite_support.planted_tiers`): row 2 is
////   tradeskill 1 at tier 2, row 9 is tradeskill 12 at tier 1, row 77 (planted in the
////   load tests only) is tradeskill 5 at tier 4.
//// - The server's load rule (CLAUDE.md): a missing row fails the load; the client reads an
////   objectId 0 as no row and decides false.

import genesis_prime/shared/quest/prerequisite.{
  type Subject, Fails, NoTradeskillTierRow, NotRead, Passes,
}
import gleam/int
import gleam/list
import gleam/option.{None}
import shared/quest/prerequisite_support as support
import tools/owned_test

/// A subject whose checker holds these tiers, as (tradeskill id, tier), and nothing else.
fn holding(tiers tiers: List(#(Int, Int))) -> Subject {
  support.holding(held: [], second_unit: None)
  |> support.taught(tiers:)
}

/// What the one condition of type 19, with this comparison, objectId and value, gives.
fn verdict(
  comparison comparison: Int,
  object_id object_id: Int,
  value value: Int,
  subject subject: Subject,
) -> prerequisite.Verdict {
  support.verdict(condition: #(19, comparison, object_id, value), subject:)
}

fn described(comparison comparison: Int, measured measured: Int) -> String {
  "type 19, comparison "
  <> int.to_string(comparison)
  <> ", measured tier "
  <> int.to_string(measured)
  <> " against tier 2"
}

pub fn a_tradeskill_tier_condition_compares_the_tier_held_in_its_tradeskill_with_the_rows_tier_test() -> Nil {
  use <- owned_test.run(5000)
  the_six_comparisons_read_both_numbers_by_0x1404a2090()
  a_comparison_outside_1_to_6_never_passes()
  the_value_column_changes_nothing()
  only_the_tier_held_in_the_rows_own_tradeskill_is_measured()
  a_subject_with_no_checker_leaves_the_condition_not_read()
  the_first_unit_changes_nothing()
}

fn the_six_comparisons_read_both_numbers_by_0x1404a2090() -> Nil {
  // Row 2 is tradeskill 1 at tier 2. Each case: comparison, then whether it passes at
  // the measured tiers 0 (no entry), 2 (the row's tier) and 3 (above it).
  let cases = [
    #(1, [Fails, Passes, Fails]),
    #(2, [Passes, Fails, Passes]),
    #(3, [Fails, Fails, Passes]),
    #(4, [Fails, Passes, Passes]),
    #(5, [Passes, Fails, Fails]),
    #(6, [Passes, Passes, Fails]),
  ]
  list.each(cases, fn(case_) {
    let #(comparison, expected) = case_
    list.each(list.zip([0, 2, 3], expected), fn(measured_and_verdict) {
      let #(tier, expected_verdict) = measured_and_verdict
      let tiers = case tier {
        0 -> []
        held -> [#(1, held)]
      }
      assert verdict(
          comparison:,
          object_id: 2,
          value: 0,
          subject: holding(tiers:),
        )
        == expected_verdict
        as described(comparison:, measured: tier)
    })
  })
}

fn a_comparison_outside_1_to_6_never_passes() -> Nil {
  list.each([0, 7, 8, 255], fn(comparison) {
    list.each([0, 2, 3], fn(tier) {
      assert verdict(
          comparison:,
          object_id: 2,
          value: 0,
          subject: holding(tiers: [#(1, tier)]),
        )
        == Fails
        as {
          described(comparison:, measured: tier) <> ": 0x1404a2090 gives false"
        }
    })
  })
}

fn the_value_column_changes_nothing() -> Nil {
  list.each([1, 4, 5], fn(comparison) {
    list.each([0, 2, 3], fn(tier) {
      let subject = holding(tiers: [#(1, tier)])
      assert verdict(comparison:, object_id: 2, value: 5, subject:)
        == verdict(comparison:, object_id: 2, value: 0, subject:)
        as {
          described(comparison:, measured: tier)
          <> ": the check reads the row's tier, not the value 5"
        }
    })
  })
}

fn only_the_tier_held_in_the_rows_own_tradeskill_is_measured() -> Nil {
  // Row 2 is tradeskill 1; the checker holds tier 2 in tradeskill 12 alone.
  let elsewhere = holding(tiers: [#(12, 2)])
  assert verdict(comparison: 1, object_id: 2, value: 0, subject: elsewhere)
    == Fails
    as "a tier held only in another tradeskill leaves tradeskill 1 at 0: not equal to 2"
  assert verdict(comparison: 4, object_id: 2, value: 0, subject: elsewhere)
    == Fails
    as "and not at least 2"
  assert verdict(comparison: 5, object_id: 2, value: 0, subject: elsewhere)
    == Passes
    as "and less than 2"
  // Row 9 is tradeskill 12 at tier 1: the same entry measures there.
  assert verdict(comparison: 4, object_id: 9, value: 0, subject: elsewhere)
    == Passes
    as "tier 2 in tradeskill 12 is at least tier 1 of row 9"
  assert verdict(
      comparison: 4,
      object_id: 9,
      value: 0,
      subject: holding(tiers: [#(1, 3)]),
    )
    == Fails
    as "tier 3 in tradeskill 1 does not count in tradeskill 12"
}

fn a_subject_with_no_checker_leaves_the_condition_not_read() -> Nil {
  let unchecked = support.holding(held: [], second_unit: None)
  list.each([1, 2, 3, 4, 5, 6], fn(comparison) {
    assert verdict(comparison:, object_id: 2, value: 0, subject: unchecked)
      == NotRead(prerequisite_type: 19)
      as {
        described(comparison:, measured: 0)
        <> ": a creature-side or world-entry subject holds no tradeskill list"
      }
  })
}

fn the_first_unit_changes_nothing() -> Nil {
  let units = [
    prerequisite.TheChecker,
    prerequisite.OtherPlayer,
    prerequisite.NonPlayer(creature2_id: 6999),
    prerequisite.UnknownUnit,
  ]
  list.each(units, fn(unit) {
    let of = fn(tiers) { support.of_unit(subject: holding(tiers:), unit:) }
    assert verdict(
        comparison: 1,
        object_id: 2,
        value: 0,
        subject: of([#(1, 2)]),
      )
      == Passes
      as "the client reads the local player's list for any first unit (0x14049f0f0 never reads its units): tier 2 is held"
    assert verdict(comparison: 1, object_id: 2, value: 0, subject: of([]))
      == Fails
      as "and no tier is held"
  })
}

pub fn a_nested_row_holding_a_tradeskill_tier_condition_follows_the_nesting_test() -> Nil {
  use <- owned_test.run(5000)
  let inner = fn(flags, conditions) { support.row(id: 2, flags:, conditions:) }
  let nesting = fn(comparison) {
    support.row(id: 1, flags: 0, conditions: [#(11, comparison, 2, 0)])
  }
  let verdict_of = fn(comparison, inner_row, tiers) {
    prerequisite.check(
      prerequisite: support.loaded(id: 1, rows: [nesting(comparison), inner_row]),
      subject: holding(tiers:),
    )
  }
  // The nested row is "tier 2 in tradeskill 1" (row 2, comparison 1).
  let tier_two = inner(0, [#(19, 1, 2, 0)])
  assert verdict_of(1, tier_two, []) == Fails
    as "comparison 1 gives the nested result: no tier held, the nested row fails"
  assert verdict_of(1, tier_two, [#(1, 2)]) == Passes
    as "and passes at the row's tier"
  assert verdict_of(2, tier_two, []) == Passes
    as "comparison 2 inverts it: the nested row fails at tier 0"
  assert verdict_of(2, tier_two, [#(1, 2)]) == Fails
    as "and fails at the row's tier"
  // The nested row's own flags decide inside it: a second condition on tradeskill 12.
  let both = [#(19, 1, 2, 0), #(19, 1, 9, 0)]
  assert verdict_of(1, inner(0, both), [#(1, 2)]) == Fails
    as "the nested row is AND (flags 0): the tier in tradeskill 12 is missing"
  assert verdict_of(1, inner(1, both), [#(1, 2)]) == Passes
    as "the nested row is OR (flags 1): one condition passes, whatever the outer flags"
  assert verdict_of(1, inner(1, both), []) == Fails
    as "and neither passes at tier 0"
  // No checker: the nested condition is not read, and negating what is unknown keeps it.
  list.each([1, 2], fn(comparison) {
    assert prerequisite.check(
        prerequisite: support.loaded(id: 1, rows: [
          nesting(comparison),
          tier_two,
        ]),
        subject: support.holding(held: [], second_unit: None),
      )
      == NotRead(prerequisite_type: 19)
      as "a subject with no checker leaves the nested type 19 not read, whatever the negation"
  })
}

pub fn a_tradeskill_tier_row_loads_with_the_condition_and_a_missing_row_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let row = fn(object_id) {
    support.row(id: 1, flags: 0, conditions: [#(19, 1, object_id, 0)])
  }
  // The row the condition names is the one the lookup finds: row 77 is tradeskill 5, tier 4.
  let planted = [support.tier_row(id: 77, tradeskill: 5, tier: 4)]
  let assert Ok(loaded) =
    support.load_with_tiers(id: 1, rows: [row(77)], tiers: planted)
    as "a nonzero objectId whose TradeskillTier row exists loads"
  assert prerequisite.check(
      prerequisite: loaded,
      subject: holding(tiers: [#(5, 4)]),
    )
    == Passes
    as "the loaded condition compares the tier held in the row's tradeskill 5 with the row's tier 4"
  assert prerequisite.check(
      prerequisite: loaded,
      subject: holding(tiers: [#(5, 3)]),
    )
    == Fails
    as "tier 3 in tradeskill 5 is not tier 4"
  // A nonzero objectId with no row fails the load.
  assert support.load_with_tiers(id: 1, rows: [row(78)], tiers: planted)
    == Error(NoTradeskillTierRow(id: 78))
    as "0x140246480 finds no row 78; no row of the game's table names one but 0, so the load refuses it"
  let nested = [
    support.row(id: 2, flags: 0, conditions: [#(11, 1, 1, 0)]),
    row(78),
  ]
  assert support.load_with_tiers(id: 2, rows: nested, tiers: planted)
    == Error(NoTradeskillTierRow(id: 78))
    as "the same through a nested type 11 row"
  assert prerequisite.describe_load_error(error: NoTradeskillTierRow(id: 78))
    == "the table TradeskillTier has no row 78"
    as "the logged sentence names the table and the id"
  // objectId 0 loads and decides false.
  let assert Ok(no_row) =
    support.load_with_tiers(id: 1, rows: [row(0)], tiers: planted)
    as "an objectId 0 names no row and loads, as the client reads it"
  list.each([[], [#(5, 4)], [#(1, 2), #(12, 1)]], fn(tiers) {
    assert prerequisite.check(prerequisite: no_row, subject: holding(tiers:))
      == Fails
      as "0x14049f0f0 returns false at once when no row is found, before it reads any entry"
  })
  assert prerequisite.check(
      prerequisite: no_row,
      subject: support.holding(held: [], second_unit: None),
    )
    == Fails
    as "and it needs no checker: it decides false for a subject that holds none too"
}
