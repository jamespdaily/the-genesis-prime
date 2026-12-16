//// The client's Challenge table as the server joins and scopes it (`genesis_prime/character/challenge/challenge`).
//// Expected values come from these places.
//// - The client's table and its tiers: a row names up to three ChallengeTier rows
////   (`challengeTierId00` to `02`, 0 for none), whose `count` is the tier's goal, a reward track
////   (`rewardTrackId`, 0 for none) and a TargetGroup (`target`). The tests count each group of
////   the real table's 643 rows from the table itself, not from the module under test.
//// - The first scope is Combat (type 0) with no flags and every tier counting above 0. Another
////   type (1 Ability, 2 General, 4 Item, 5, 7 ChecklistActivate), a Combat row with flags set
////   and a Combat row with a tier that counts 0 are named in the gaps with their row counts.

import genesis_prime/character/challenge/challenge
import genesis_prime/data/gap
import genesis_prime/data/table/challenge as challenge_table
import genesis_prime/data/table/challenge_tier
import genesis_prime/data/table/id.{
  ChallengeTierId, RewardTrackId, TargetGroupId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/reward_track
import genesis_prime/data/table/target_group
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test
import unitest

/// The tier ids a row names, without the 0 of an absent tier.
fn tier_ids(row: challenge_table.Challenge) -> List(Int) {
  [row.challenge_tier_id00, row.challenge_tier_id01, row.challenge_tier_id02]
  |> list.filter(fn(id) { id != 0 })
}

/// The counts of the row's tiers.
fn goals(
  tables tables: table_store.Tables,
  row row: challenge_table.Challenge,
) -> List(Int) {
  list.map(tier_ids(row), fn(id) {
    let assert Ok(tier) = challenge_tier.get(tables:, id: ChallengeTierId(id))
      as "the table's load requires each tier row"
    tier.count
  })
}

pub fn the_real_challenge_rows_join_their_tiers_and_reward_tracks_and_the_types_outside_the_scope_are_in_the_gaps_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  // A tier, a reward track or a target that has no row fails the load.
  let planted = fn(column, id) {
    let assert Ok(rows) =
      fixture_tables.change(
        rows: fixture_tables.rows(),
        table: "Challenge",
        id: 220,
        with: [#(column, Integer(id))],
      )
    let assert Error(table_store.RowMissing(
      from_table:,
      column: named,
      to_table:,
      id: missing,
    )) = fixture_tables.load(rows:)
      as { "a Challenge row whose " <> column <> " has no row fails the load" }
    #(from_table, named, to_table, missing)
  }
  assert planted("challengeTierId01", 999_999)
    == #("Challenge", "challengeTierId01", "ChallengeTier", 999_999)
  assert planted("rewardTrackId", 999_999)
    == #("Challenge", "rewardTrackId", "RewardTrack", 999_999)
  assert planted("target", 999_999)
    == #("Challenge", "target", "TargetGroup", 999_999)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows = challenge_table.all(tables)
  assert list.length(rows) == 643
    as "the client's Challenge table holds 643 rows"
  assert list.all(rows, fn(row) {
    list.all(tier_ids(row), fn(id) {
      result.is_ok(challenge_tier.get(tables:, id: ChallengeTierId(id)))
    })
    && {
      row.reward_track_id == 0
      || result.is_ok(reward_track.get(
        tables:,
        id: RewardTrackId(row.reward_track_id),
      ))
    }
    && {
      row.target == 0
      || row.challenge_type_enum != 0
      || result.is_ok(target_group.get(tables:, id: TargetGroupId(row.target)))
    }
  })
    as "every row's tiers and reward track have a row, and so does a type 0 row's target, where 0 names none"
  assert list.all(challenge.requirements(), fn(requirement) {
    requirement.missing(tables) == []
  })
    as "the requirements the load checks hold on the real tables"
  // The groups, counted from the table.
  let combat = list.filter(rows, fn(row) { row.challenge_type_enum == 0 })
  let plain = list.filter(combat, fn(row) { row.challenge_flags == 0 })
  let zero_tier = fn(row) { list.contains(goals(tables:, row:), 0) }
  let counted = list.filter(plain, fn(row) { !zero_tier(row) })
  assert list.length(counted) == 113
    as "113 Combat rows have no flags and only tiers that count above 0"
  assert list.length(
      list.filter(rows, fn(row) {
        challenge.scope(tables, row) == challenge.First
      }),
    )
    == 113
    as "the first scope is those 113 rows"
  let outside =
    list.filter(rows, fn(row) {
      challenge.scope(tables, row) != challenge.First
    })
  assert list.length(outside) == 643 - 113
  assert list.all(outside, fn(row) {
    case challenge.scope(tables, row) {
      challenge.Outside(challenge.OfType(challenge_type: kind)) ->
        kind == row.challenge_type_enum && kind != 0
      challenge.Outside(challenge.OfFlags) ->
        row.challenge_type_enum == 0 && row.challenge_flags != 0
      challenge.Outside(challenge.ZeroTier) ->
        row.challenge_type_enum == 0
        && row.challenge_flags == 0
        && zero_tier(row)
      challenge.First -> False
    }
  })
    as "each row outside the scope has the reason it is outside for"
  // The gaps name each group with its count.
  let text =
    challenge.gaps()
    |> list.map(fn(entry: gap.Entry) { entry.missing })
    |> string.join("\n")
  let of_type = fn(kind) {
    list.count(rows, fn(row) { row.challenge_type_enum == kind })
  }
  let needles =
    list.append(
      list.map([1, 2, 4, 5, 7], fn(kind) {
        int.to_string(of_type(kind)) <> " rows of type " <> int.to_string(kind)
      }),
      [
        int.to_string(list.length(combat) - list.length(plain))
          <> " rows of type 0 with flags set",
        int.to_string(list.length(plain) - list.length(counted))
          <> " rows of type 0 with a tier that counts 0",
      ],
    )
  list.each(needles, fn(needle) {
    assert string.contains(text, needle)
      as { "the gaps say \"" <> needle <> "\"" }
  })
  list.each(["now", "yet", "no longer", "used to", "so far", "still"], fn(word) {
    assert !string.contains(" " <> text <> " ", " " <> word <> " ")
      as { "the gaps do not use the word " <> word }
  })
}
