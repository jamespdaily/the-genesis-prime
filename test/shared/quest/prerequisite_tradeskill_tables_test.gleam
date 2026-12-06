//// Prerequisite type 19, a tradeskill tier, against the client's own Prerequisite and
//// TradeskillTier tables. Expected values come from these places:
//// - `0x14049f0f0` (`Prerequisite.prerequisiteTypeId.19`): the objectId names a
////   TradeskillTier row, whose tradeSkillId and tier the check compares the player's tier
////   in that tradeskill against, by the row's comparison (`0x1404a2090`); an objectId with
////   no row (0 included) is false.
//// - `Prerequisite.prerequisiteTypeId.11`: a nested row is loaded whole, so a type 19
////   condition in a nested row is loaded too.
//// - The client's tables: `table_rows -- Prerequisite 8252` is type 19, comparison 4,
////   objectId 1, and `TradeskillTier 1` is tradeskill 1 at tier 1; `Prerequisite 8170` is
////   type 19, comparison 1, objectId 9, and `TradeskillTier 9` is tradeskill 12 at tier 1;
////   `Prerequisite 126` is type 19, comparison 1, objectId 0. 243 Prerequisite rows hold a
////   type 19 condition themselves and 20 more only through a nested row, counted on the
////   client's table.

import genesis_prime/data/table/id.{PrerequisiteId, TradeskillTierId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/shared/quest/prerequisite.{type Prerequisite, Fails, Passes}
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/result
import shared/quest/prerequisite_support as support
import support/client_tables
import tools/owned_test
import unitest

const tradeskill_type = 19

/// The row `row_id` as the loaded client tables give it.
fn loaded(
  tables tables: table_store.Tables,
  row_id row_id: Int,
) -> Result(Prerequisite, prerequisite.LoadError) {
  prerequisite.load(
    id: PrerequisiteId(row_id),
    rows: prerequisite.table_rows(tables:),
    arcs: prerequisite.table_arcs(tables:),
    quests: prerequisite.table_quests(tables:),
    tiers: prerequisite.table_tiers(tables:),
  )
}

/// What the prerequisite gives for a subject whose checker holds these tiers, as
/// (tradeskill id, tier).
fn held(
  prerequisite prerequisite: Prerequisite,
  tiers tiers: List(#(Int, Int)),
) -> prerequisite.Verdict {
  prerequisite.check(
    prerequisite:,
    subject: support.holding(held: [], second_unit: None)
      |> support.taught(tiers:),
  )
}

pub fn the_real_prerequisite_table_loads_every_tradeskill_tier_condition_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = prerequisite_table.all(tables)
  let direct =
    list.filter(rows, fn(row) {
      list.any(prerequisite.kept_conditions(row:), fn(condition) {
        condition.0 == tradeskill_type
      })
    })
  let through_nesting =
    list.filter(rows, fn(row) {
      !list.contains(direct, row)
      && support.reaches(tables:, type_id: tradeskill_type, row_id: row.id)
    })
  assert list.length(direct) == 243
    as "243 Prerequisite rows of the client's table hold a type 19 condition themselves"
  assert list.length(through_nesting) == 20
    as "20 more reach one only through a type 11 row"
  list.each(list.append(direct, through_nesting), fn(row) {
    assert loaded(tables:, row_id: row.id) |> result.is_ok
      as {
        "Prerequisite "
        <> int.to_string(row.id)
        <> " loads: its TradeskillTier row is in the table"
      }
  })
  the_row_8252_reads_tradeskill_1_at_least_tier_1(tables:)
  the_row_8170_reads_tradeskill_12_exactly_tier_1(tables:)
  the_row_126_names_no_tier_row_and_decides_false(tables:)
}

fn the_row_8252_reads_tradeskill_1_at_least_tier_1(
  tables tables: table_store.Tables,
) -> Nil {
  let assert Ok(tier) = tradeskill_tier.get(tables:, id: TradeskillTierId(1))
    as "the client's table holds TradeskillTier 1"
  assert #(tier.trade_skill_id, tier.tier) == #(1, 1)
    as "TradeskillTier 1 is tradeskill 1 at tier 1"
  let assert Ok(row) = loaded(tables:, row_id: 8252)
    as "Prerequisite 8252 loads"
  assert held(prerequisite: row, tiers: []) == Fails
    as "no entry in tradeskill 1 measures 0, below tier 1"
  assert held(prerequisite: row, tiers: [#(1, 1)]) == Passes
    as "tier 1 in tradeskill 1 is at least tier 1 (comparison 4)"
  assert held(prerequisite: row, tiers: [#(1, 2)]) == Passes
    as "tier 2 in tradeskill 1 is at least tier 1"
  assert held(prerequisite: row, tiers: [#(12, 1)]) == Fails
    as "tier 1 in tradeskill 12 does not count toward tradeskill 1"
  Nil
}

fn the_row_8170_reads_tradeskill_12_exactly_tier_1(
  tables tables: table_store.Tables,
) -> Nil {
  let assert Ok(tier) = tradeskill_tier.get(tables:, id: TradeskillTierId(9))
    as "the client's table holds TradeskillTier 9"
  assert #(tier.trade_skill_id, tier.tier) == #(12, 1)
    as "TradeskillTier 9 is tradeskill 12 at tier 1"
  let assert Ok(row) = loaded(tables:, row_id: 8170)
    as "Prerequisite 8170 loads"
  assert held(prerequisite: row, tiers: []) == Fails
    as "no entry in tradeskill 12 measures 0, not equal to tier 1"
  assert held(prerequisite: row, tiers: [#(12, 1)]) == Passes
    as "tier 1 in tradeskill 12 equals tier 1 (comparison 1)"
  assert held(prerequisite: row, tiers: [#(12, 2)]) == Fails
    as "tier 2 in tradeskill 12 is not equal to tier 1"
  assert held(prerequisite: row, tiers: [#(1, 1)]) == Fails
    as "tier 1 in tradeskill 1 does not count toward tradeskill 12"
  Nil
}

fn the_row_126_names_no_tier_row_and_decides_false(
  tables tables: table_store.Tables,
) -> Nil {
  let assert Ok(row) = loaded(tables:, row_id: 126)
    as "Prerequisite 126 names objectId 0, which loads"
  assert prerequisite.check(
      prerequisite: row,
      subject: support.holding(held: [], second_unit: None),
    )
    == Fails
    as "objectId 0 is no TradeskillTier row: 0x14049f0f0 is false for a subject with no checker"
  assert held(prerequisite: row, tiers: [#(1, 1), #(12, 1)]) == Fails
    as "and for a subject holding every tier"
  Nil
}
