//// The client's Challenge table as the server joins and scopes it (`genesis_prime/character/challenge/challenge`).
//// Expected values come from these places.
//// - The client's table and its tiers: a row names up to three ChallengeTier rows
////   (`challengeTierId00` to `02`, 0 for none), whose `count` is the tier's goal, a reward track
////   (`rewardTrackId`, 0 for none) and a TargetGroup (`target`). The tests count each group of
////   the real table's 643 rows from the table itself, not from the module under test.
//// - The first scope is Combat (type 0) with no flags, every tier counting above 0, a target and no
////   trigger volume restriction. Another type (1 Ability, 2 General, 4 Item, 5, 7
////   ChecklistActivate), a Combat row with flags set, a Combat row with a tier that counts 0, one
////   with no target (the kill count reads the target group) and one with a trigger volume
////   restriction (the rule reads no position) are named in the gaps with their row counts.
//// - A row's reward track with no RewardTrackRewards row cannot give the player a 0x07CD entry
////   (`contract_track.challenge_entry`), so the rows that name one are counted in the gaps.

import genesis_prime/character/challenge/challenge
import genesis_prime/data/gap
import genesis_prime/data/table/challenge as challenge_table
import genesis_prime/data/table/challenge_tier
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  ChallengeTierId, RewardTrackId, TargetGroupId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/reward_track
import genesis_prime/data/table/reward_track_rewards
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

/// The ids of the rows, comma separated.
fn int_list(rows: List(challenge_table.Challenge)) -> String {
  list.map(rows, fn(row) { int.to_string(row.id) }) |> string.join(", ")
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
  // The reward points are read from GameFormula 1268, so a load without the row fails.
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "GameFormula",
      id: 1268,
    )
    as "the client's table holds the row"
  assert fixture_tables.edited(
      rows:,
      entries: [
        game_formula.entry(),
        challenge_table.entry(),
        challenge_tier.entry(),
        reward_track.entry(),
        target_group.entry(),
      ],
      requirements: challenge.requirements(),
      derivations: [],
    )
    == Error(table_store.RowMissing(
      from_table: "the challenge's reward points",
      column: "GameFormula id",
      to_table: "GameFormula",
      id: 1268,
    ))
    as "a completion's points are GameFormula 1268's integers, so a load without the row fails"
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
  let no_target = list.filter(counted, fn(row) { row.target == 0 })
  let in_volume =
    list.filter(counted, fn(row) {
      row.target != 0 && row.trigger_volume2_id_restriction != 0
    })
  assert list.map(no_target, fn(row) { row.id }) == [750]
    as "one of the 113 names no target group, so no kill can count for it"
  assert list.map(in_volume, fn(row) { row.id }) == [248]
    as "one of the other 112 holds a trigger volume restriction, which the rule does not read"
  let first =
    list.filter(rows, fn(row) {
      challenge.scope(tables, row) == challenge.First
    })
  assert list.length(first) == 111
    as "the first scope is those 113 rows less the two"
  let outside =
    list.filter(rows, fn(row) {
      challenge.scope(tables, row) != challenge.First
    })
  assert list.length(outside) == 643 - 111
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
      challenge.Outside(challenge.NoTarget) -> list.contains(no_target, row)
      challenge.Outside(challenge.InTriggerVolume) ->
        list.contains(in_volume, row)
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
  // The first scope's rows whose reward track has no reward row complete with no 0x07CD.
  let rewardless =
    list.filter(first, fn(row) {
      row.reward_track_id != 0
      && !list.any(reward_track_rewards.all(tables), fn(reward) {
        reward_track_rewards.reward_track_id(reward)
        == RewardTrackId(row.reward_track_id)
      })
    })
  let tracks =
    list.map(rewardless, fn(row) { row.reward_track_id })
    |> list.unique
    |> list.sort(int.compare)
    |> list.map(int.to_string)
    |> string.join(", ")
  let needles =
    list.append(needles, [
      int.to_string(list.length(rewardless))
        <> " rows of the first scope name a reward track with no reward row (tracks "
        <> tracks
        <> ")",
      int.to_string(list.length(no_target) + list.length(in_volume))
        <> " rows of type 0 with no flags and tiers above 0 are left out",
      "no target (row " <> int_list(no_target) <> ")",
      "a trigger volume restriction (row " <> int_list(in_volume) <> ")",
    ])
  list.each(needles, fn(needle) {
    assert string.contains(text, needle)
      as { "the gaps say \"" <> needle <> "\"" }
  })
  list.each(["now", "yet", "no longer", "used to", "so far", "still"], fn(word) {
    assert !string.contains(" " <> text <> " ", " " <> word <> " ")
      as { "the gaps do not use the word " <> word }
  })
}
