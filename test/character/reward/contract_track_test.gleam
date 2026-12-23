//// The two reward tracks of the Contracts window (`genesis_prime/character/reward/contract_track`).
//// Expected values come from these places.
//// - The committed rows of RewardTrack: id 4 is type 0 (PvP) with costs 1000, 2000, 3000 and id 5 is
////   type 1 (PvE) with costs 1000 to 5000, both with no parent; the other 30 rows are types 2, 3
////   and 4 (8, 21 and 1 rows). The client keeps a track's costs up to the first 0, never lower
////   than the one before, at least one and at most ten (0x1404d2150).
//// - The committed rows of RewardTrackRewards: a row is a candidate for milestone `i` when its
////   `rewardPointFlags` holds bit `i`; the final milestone is the `flags` bit 0 row with
////   prerequisite 0. Its prerequisite is the committed Prerequisite row: type 3 (class) with
////   the class in value0, and type 250 (base faction) with the Faction2 id in value1.
//// - The client drops a track whose reward id has no RewardTrackRewards row (0x1404d1230).
//// - The pick among the equal rows is the server's own guess (Jim 2026-12-03): the character's
////   number modulo the count of candidates.

import genesis_prime/character/reward/contract_track.{
  type TrackOwner, AlreadyClaimed, ChoiceNotRead, ChosenItem, Claim,
  CostBelowThePrevious, CostNotReached, MoreThanTenCosts, NoFirstCost,
  NoSuchChoice, NoSuchReward, NotSentToThisCharacter, TrackOwner,
}
import genesis_prime/data/gap
import genesis_prime/data/message/reward_track_entry.{
  type RewardTrackEntry, RewardTrackEntry,
}
import genesis_prime/data/table/id.{
  PrerequisiteId, RewardTrackId, RewardTrackRewardsId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/quest2
import genesis_prime/data/table/reward_track
import genesis_prime/data/table/reward_track_rewards
import genesis_prime/platform/store/store.{type HeldRewardTrack, HeldRewardTrack}
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/unit/faction_level
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import support/fixture_tables
import support/planted_table.{type Cell, Integer}
import tools/owned_test
import unitest

/// The two reward tracks of the Contracts window: the PvP track and the PvE track.
const pvp_track = 4

const pve_track = 5

const factions = [faction_level.exile_faction, faction_level.dominion_faction]

/// Whether the committed Prerequisite row of a RewardTrackRewards row passes for a class and a base
/// faction: every condition it holds is a class (type 3) or a base faction (type 250) one.
fn passes(
  tables tables: table_store.Tables,
  prerequisite_id prerequisite_id: Int,
  class_id class_id: Int,
  faction_id faction_id: Int,
) -> Bool {
  case prerequisite_id {
    0 -> True
    _ -> {
      let assert Ok(row) =
        prerequisite.get(tables:, id: PrerequisiteId(prerequisite_id))
        as "the committed Prerequisite row of a candidate reward"
      list.all(
        [
          #(row.prerequisite_type_id0, row.value0),
          #(row.prerequisite_type_id1, row.value1),
          #(row.prerequisite_type_id2, row.value2),
        ],
        fn(condition) {
          case condition {
            #(0, _) -> True
            #(3, class) -> class == class_id
            #(250, faction) -> faction == faction_id
            #(other, _) ->
              panic as {
                "a reward row's prerequisite holds the type "
                <> int.to_string(other)
              }
          }
        },
      )
    }
  }
}

/// The RewardTrackRewards ids a milestone of a track may give a class and faction, in id order.
fn expected_candidates(
  tables tables: table_store.Tables,
  reward_track_id reward_track_id: Int,
  milestone milestone: Int,
  class_id class_id: Int,
  faction_id faction_id: Int,
) -> List(Int) {
  reward_track_rewards.all(tables)
  |> list.filter(fn(row) {
    row.reward_track_id == reward_track_id
    && int.bitwise_and(
      row.reward_point_flags,
      int.bitwise_shift_left(1, milestone),
    )
    != 0
    && passes(
      tables:,
      prerequisite_id: row.prerequisite_id,
      class_id:,
      faction_id:,
    )
  })
  |> list.map(fn(row) { row.id })
  |> list.sort(int.compare)
}

/// The entries a character is sent with no held row.
fn fresh_entries(
  tables tables: table_store.Tables,
  number number: Int,
  class_id class_id: Int,
  faction_id faction_id: Int,
) -> List(RewardTrackEntry) {
  entries_of(
    tables:,
    owner: TrackOwner(character_number: number, class_id:, faction_id:),
    held: [],
  )
}

/// The entries of a character the tables prove a candidate for.
fn entries_of(
  tables tables: table_store.Tables,
  owner owner: TrackOwner,
  held held: List(HeldRewardTrack),
) -> List(RewardTrackEntry) {
  let assert Ok(entries) = contract_track.entries(tables:, owner:, held:)
    as "the load proved a candidate for every class and faction a player can make"
  entries
}

type Edit {
  Remove(table: String, id: Int)
  Change(table: String, id: Int, cells: List(#(String, Cell)))
}

pub fn reward_tracks_load_and_a_missing_row_fails_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  assert list.map([pvp_track, pve_track], fn(track) {
      reward_track.get(tables:, id: RewardTrackId(track))
      |> result.map(fn(row) { row.reward_track_type_enum })
    })
    == [Ok(0), Ok(1)]
    as "RewardTrack 4 is type 0 and 5 is type 1 in the client's table"
  // The ids the removals below name come from the committed rows: the Quest2 rows of a group, and
  // the candidate rows of the first milestone of the PvP track for an Exile Warrior.
  let quest_ids_of_group = fn(group) {
    quest2.all(tables)
    |> list.filter(fn(row) { row.periodic_quest_group_id == group })
    |> list.map(fn(row) { Remove("Quest2", row.id) })
  }
  let warrior_candidates =
    expected_candidates(
      tables:,
      reward_track_id: pvp_track,
      milestone: 0,
      class_id: 1,
      faction_id: faction_level.exile_faction,
    )
  // The edits, the name of the derived value that fails and the words its reason holds, with why.
  let rows = [
    #(
      [Remove("RewardTrack", 5)],
      "ContractTracks",
      ["RewardTrack 5"],
      "the window needs the PvE track: a table without row 5 fails the load naming the record",
    ),
    #(
      [Remove("RewardTrack", 4)],
      "ContractTracks",
      ["RewardTrack 4"],
      "the window needs the PvP track: a table without row 4 fails the load naming the record",
    ),
    #(
      [Change("RewardTrack", 4, [#("rewardPointCost01", Integer(500))])],
      "ContractTracks",
      ["RewardTrack 4"],
      "0x1404d2150: a cost below the one before it fails the client's reader, so the load fails",
    ),
    #(
      quest_ids_of_group(49),
      "GoodContractPools",
      ["PeriodicQuestGroup 49"],
      "the PvP Good contract is a Quest2 row of group 49 (contract type 1, quality 1): none fails the load",
    ),
    #(
      quest_ids_of_group(52),
      "GoodContractPools",
      ["PeriodicQuestGroup 52"],
      "the PvE Good contract is a Quest2 row of group 52 (contract type 2, quality 1): none fails the load",
    ),
    #(
      list.map(warrior_candidates, Remove("RewardTrackRewards", _)),
      "ContractTracks",
      ["RewardTrack 4", "milestone 0", "class 1", "faction 167"],
      "an Exile Warrior with no candidate row for the first milestone of the PvP track fails the load, not the client at a login",
    ),
  ]
  list.each(rows, fn(row) {
    let #(edits, name, words, why) = row
    let rows =
      list.fold(edits, fixture_tables.rows(), fn(rows, edit) {
        let edited = case edit {
          Remove(table:, id:) -> fixture_tables.remove(rows:, table:, id:)
          Change(table:, id:, cells:) ->
            fixture_tables.change(rows:, table:, id:, with: cells)
        }
        let assert Ok(rows) = edited as "the fixture holds the row to edit"
        rows
      })
    let assert Error(table_store.DerivationFailed(name: failed, reason:)) =
      fixture_tables.load(rows:)
      as why
    assert failed == name as why
    list.each(words, fn(word) {
      assert string.contains(reason, word)
        as { why <> ": the reason names " <> word <> ", it is: " <> reason }
    })
  })
}

pub fn milestones_are_read_as_the_client_reads_them_test() -> Nil {
  use <- owned_test.run(60_000)
  let ten =
    list.index_map(list.repeat(0, 10), fn(_, index) { { index + 1 } * 100 })
  // The costs, the milestones read and why.
  let rows = [
    #(
      [1000, 2000, 3000, 0, 0, 0, 0, 0, 0, 0],
      Ok([1000, 2000, 3000]),
      "RewardTrack 4: the costs up to the first 0",
    ),
    #(
      [1000, 2000, 3000, 4000, 5000, 0, 0, 0, 0, 0],
      Ok([1000, 2000, 3000, 4000, 5000]),
      "RewardTrack 5: five costs",
    ),
    #(
      [1000, 0, 5000],
      Ok([1000]),
      "0x1404d2150: the client stops at the first 0",
    ),
    #(ten, Ok(ten), "ten costs are the most the client keeps"),
    #(
      [1000, 1000, 2000],
      Ok([1000, 1000, 2000]),
      "a cost equal to the one before is not lower",
    ),
    #(
      [3000, 2000, 1000],
      Error(CostBelowThePrevious(index: 1)),
      "a descending list is refused at the first cost below the one before",
    ),
    #(
      [0, 1000, 2000],
      Error(NoFirstCost),
      "a first cost of 0 leaves the track no milestone",
    ),
    #(
      list.index_map(list.repeat(0, 11), fn(_, index) { { index + 1 } * 100 }),
      Error(MoreThanTenCosts),
      "more than ten costs are more than the client's reader keeps",
    ),
  ]
  list.each(rows, fn(row) {
    let #(costs, expected, why) = row
    assert contract_track.milestones_of(costs:) == expected as why
  })
  let tables = fixture_tables.shared()
  assert contract_track.milestone_costs(tables:, reward_track_id: pvp_track)
    == [1000, 2000, 3000]
    as "RewardTrack 4 holds the costs 1000, 2000 and 3000"
  assert contract_track.milestone_costs(tables:, reward_track_id: pve_track)
    == [1000, 2000, 3000, 4000, 5000]
    as "RewardTrack 5 holds the costs 1000 to 5000"
}

pub fn each_class_and_faction_gets_one_reward_per_milestone_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each(class_resource.playable_class_ids(), fn(class_id) {
    list.each(factions, fn(faction_id) {
      let who =
        "class "
        <> int.to_string(class_id)
        <> " faction "
        <> int.to_string(faction_id)
      let entries = fresh_entries(tables:, number: 1, class_id:, faction_id:)
      assert list.map(entries, fn(entry) { entry.reward_track_id })
        == [pvp_track, pve_track]
        as { who <> ": the two tracks, the PvP one first" }
      list.each(entries, fn(entry) {
        let milestones =
          contract_track.milestone_costs(
            tables:,
            reward_track_id: entry.reward_track_id,
          )
          |> list.length
        assert list.length(entry.reward_ids) == milestones
          as { who <> ": one reward for each milestone" }
        assert list.length(entry.reward_ids)
          == case entry.reward_track_id {
            4 -> 3
            _ -> 5
          }
          as { who <> ": track 4 gives 3 ids and track 5 gives 5" }
        list.index_map(entry.reward_ids, fn(reward_id, milestone) {
          let candidates =
            expected_candidates(
              tables:,
              reward_track_id: entry.reward_track_id,
              milestone:,
              class_id:,
              faction_id:,
            )
          assert list.contains(candidates, reward_id)
            as {
              who
              <> ": the reward of milestone "
              <> int.to_string(milestone)
              <> " of track "
              <> int.to_string(entry.reward_track_id)
              <> " is a row of that track and milestone whose prerequisite the class and faction pass"
            }
          assert result.is_ok(reward_track_rewards.get(
            tables:,
            id: RewardTrackRewardsId(reward_id),
          ))
            as "0x1404d1230 drops a track whose reward id has no RewardTrackRewards row"
        })
      })
    })
  })
}

pub fn the_pick_among_equal_rows_is_stable_and_marked_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // The pick among equal rows is the server's guess (Jim 2026-12-03): the character's number
  // modulo the count of candidates, so a character sees the same rewards at every login.
  list.each([1, 2, 3, 4, 5, 7, 11, 1000], fn(number) {
    list.each(class_resource.playable_class_ids(), fn(class_id) {
      list.each(factions, fn(faction_id) {
        let again = fn() {
          fresh_entries(tables:, number:, class_id:, faction_id:)
        }
        let first = again()
        assert first == again()
          as "the same character gets the same ids at every login"
        assert list.map(first, fn(entry) { entry.reward_track_id }) == [4, 5]
          as "the pick is made for both tracks, so the loops below judge something"
        list.each(first, fn(entry) {
          list.index_map(entry.reward_ids, fn(reward_id, milestone) {
            let candidates =
              expected_candidates(
                tables:,
                reward_track_id: entry.reward_track_id,
                milestone:,
                class_id:,
                faction_id:,
              )
            let assert Ok(picked) =
              list.drop(candidates, number % list.length(candidates))
              |> list.first
            assert reward_id == picked
              as {
                "character "
                <> int.to_string(number)
                <> " takes the candidate at its number modulo the count of candidates"
              }
          })
        })
      })
    })
  })
}

pub fn held_rows_become_the_entries_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let owner =
    TrackOwner(
      character_number: 1,
      class_id: 1,
      faction_id: faction_level.exile_faction,
    )
  let fresh = entries_of(tables:, owner:, held: [])
  // The held rows, the points and claimed mask of each track's entry, and why.
  let rows = [
    #([], [#(0, 0), #(0, 0)], "no held row: 0 points and nothing claimed"),
    #(
      [HeldRewardTrack(reward_track_id: 4, points: 1500, claimed_mask: 1)],
      [#(1500, 1), #(0, 0)],
      "a held row of the PvP track gives its points and mask, the PvE track stays empty",
    ),
    #(
      [
        HeldRewardTrack(
          reward_track_id: 5,
          points: 4_294_967_295,
          claimed_mask: 31,
        ),
      ],
      [#(0, 0), #(4_294_967_295, 31)],
      "a held row of the PvE track, at the most a 32-bit word holds",
    ),
    #(
      [
        HeldRewardTrack(reward_track_id: 5, points: 7, claimed_mask: 2),
        HeldRewardTrack(reward_track_id: 4, points: 3000, claimed_mask: 7),
      ],
      [#(3000, 7), #(7, 2)],
      "both held: the entries keep the track order, not the order of the rows",
    ),
  ]
  list.each(rows, fn(row) {
    let #(held, expected, why) = row
    let entries = entries_of(tables:, owner:, held:)
    assert list.map(entries, fn(entry) {
        #(entry.points, entry.claimed_milestones)
      })
      == expected
      as why
    assert list.all(entries, fn(entry) { entry.active == 1 })
      as "both tracks are always active: each kind has exactly one track"
    assert list.map(entries, fn(entry) { entry.reward_ids })
      == list.map(fresh, fn(entry) { entry.reward_ids })
      as "the rewards do not depend on the held rows"
    assert list.all(entries, fn(entry: reward_track_entry.RewardTrackEntry) {
      entry.field_5 == 0
    })
      as "the value of the entry is sent as 0, open"
  })
  let assert [RewardTrackEntry(reward_track_id: 4, ..), ..] = fresh
    as "the PvP track is first"
  Nil
}

/// The owner the claim rows use: character 1, class 1, Exile.
fn claim_owner() -> TrackOwner {
  TrackOwner(
    character_number: 1,
    class_id: 1,
    faction_id: faction_level.exile_faction,
  )
}

/// The reward id the server sends `claim_owner` for a milestone of a track.
fn sent_reward(
  tables tables: table_store.Tables,
  track_id track_id: Int,
  milestone milestone: Int,
) -> Int {
  let entries = entries_of(tables:, owner: claim_owner(), held: [])
  let assert Ok(entry) =
    list.find(entries, fn(entry) { entry.reward_track_id == track_id })
    as "the entry of a contract track"
  let assert Ok(reward_id) =
    list.drop(entry.reward_ids, milestone) |> list.first
    as "the reward id of the milestone"
  reward_id
}

/// The final milestone of the PvE track (milestone 4, cost 5,000) and of the PvP track
/// (milestone 2, cost 3,000) each have one row, RewardTrackRewards 69 and 270, with no
/// prerequisite: three Item2 choices and 2,500,000 credits of currency 1, of which an empty
/// purse keeps the 500,000 the cap (GameFormula 1115) allows.
pub fn a_claim_with_the_cost_reached_gives_the_chosen_item_and_sets_the_bit_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  assert sent_reward(tables:, track_id: pve_track, milestone: 4) == 69
  assert sent_reward(tables:, track_id: pvp_track, milestone: 2) == 270
  // The reward, the cost, the held row, the choice and the Item2 row it gives, and why.
  let rows = [
    #(69, 5000, pve_track, 0, 90_844, "PvE final, choice 0"),
    #(69, 5000, pve_track, 1, 90_845, "PvE final, choice 1"),
    #(69, 5000, pve_track, 2, 72_417, "PvE final, choice 2"),
    #(270, 3000, pvp_track, 0, 91_013, "PvP final, choice 0"),
    #(270, 3000, pvp_track, 1, 91_014, "PvP final, choice 1"),
  ]
  list.each(rows, fn(row) {
    let #(reward_id, cost, track_id, choice_index, item2_id, why) = row
    let held = [
      HeldRewardTrack(reward_track_id: track_id, points: cost, claimed_mask: 0),
    ]
    let milestone = case track_id {
      4 -> 2
      _ -> 4
    }
    assert contract_track.claim(
        tables:,
        owner: claim_owner(),
        held:,
        reward_id:,
        choice_index:,
        credits_held: 0,
      )
      == Ok(Claim(
        expected_mask: 0,
        row: HeldRewardTrack(
          reward_track_id: track_id,
          points: cost,
          claimed_mask: int.bitwise_shift_left(1, milestone),
        ),
        choice: ChosenItem(item2_id:, amount: 1),
        credits_after: 500_000,
      ))
      as why
  })
}

pub fn a_claim_sets_only_the_bit_of_its_milestone_and_keeps_the_points_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // The track, the milestone, the claimed mask held, the points held, and the mask after.
  let rows = [
    #(pve_track, 0, 0, 1000, 1),
    #(pve_track, 1, 1, 9000, 3),
    #(pve_track, 2, 0b11, 4_294_967_295, 0b111),
    #(pve_track, 3, 0b10111, 4000, 0b11111),
    #(pvp_track, 1, 0b100, 2000, 0b110),
  ]
  list.each(rows, fn(row) {
    let #(track_id, milestone, claimed_mask, points, after) = row
    let reward_id = sent_reward(tables:, track_id:, milestone:)
    let assert Ok(reward) =
      reward_track_rewards.get(tables:, id: RewardTrackRewardsId(reward_id))
      as "the committed row of a sent reward"
    let assert Ok(claim) =
      contract_track.claim(
        tables:,
        owner: claim_owner(),
        held: [
          HeldRewardTrack(reward_track_id: track_id, points:, claimed_mask:),
        ],
        reward_id:,
        choice_index: 1,
        credits_held: 7,
      )
      as "a milestone whose cost the points reach and whose bit is clear"
    assert claim.row
      == HeldRewardTrack(
        reward_track_id: track_id,
        points:,
        claimed_mask: after,
      )
      as "the row keeps the points and gains the one bit of the milestone"
    assert claim.expected_mask == claimed_mask
      as "the store saves only over the mask this claim read"
    assert claim.choice
      == ChosenItem(
        item2_id: reward.reward_choice_id01,
        amount: reward.reward_choice_count01,
      )
      as "choice 1 gives the Item2 of the second slot, as many as its count"
    assert claim.credits_after == 7 as "a row with no currency pays no credits"
  })
}

pub fn credits_of_a_claim_stop_at_the_cap_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // The credits held and the credits after the 2,500,000 of the final row, under the cap of
  // 500,000 (GameFormula 1115, dataint0).
  let rows = [
    #(0, 500_000, "empty purse: the reward stops at the cap"),
    #(123, 500_000, "a small purse: the reward stops at the cap"),
    #(500_000, 500_000, "a purse at the cap stays"),
  ]
  list.each(rows, fn(row) {
    let #(credits_held, credits_after, why) = row
    let assert Ok(claim) =
      contract_track.claim(
        tables:,
        owner: claim_owner(),
        held: [
          HeldRewardTrack(
            reward_track_id: pve_track,
            points: 5000,
            claimed_mask: 0,
          ),
        ],
        reward_id: 69,
        choice_index: 0,
        credits_held:,
      )
      as why
    assert claim.credits_after == credits_after as why
  })
}

pub fn a_final_milestone_pays_its_credits_with_the_chosen_item_test() -> Nil {
  use <- owned_test.run(60_000)
  // The credits come from the row's currency amount: under a cap changed to 3,000,000 (the
  // GameFormula row 1115's dataint0) the whole 2,500,000 is added.
  fixture_tables.changed(
    table: "GameFormula",
    id: 1115,
    with: [#("dataint0", Integer(3_000_000))],
    body: fn(tables) {
      // The credits held and the credits after, under a cap of 3,000,000.
      let rows = [#(0, 2_500_000), #(400_000, 2_900_000), #(600_000, 3_000_000)]
      list.each(rows, fn(row) {
        let #(credits_held, credits_after) = row
        let assert Ok(claim) =
          contract_track.claim(
            tables:,
            owner: claim_owner(),
            held: [
              HeldRewardTrack(
                reward_track_id: pve_track,
                points: 5000,
                claimed_mask: 0,
              ),
            ],
            reward_id: 69,
            choice_index: 0,
            credits_held:,
          )
        assert claim.credits_after == credits_after
          as "the credits stop at the cap the table gives"
      })
    },
  )
}

pub fn a_claim_the_client_would_not_send_is_refused_and_writes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let held_with = fn(points, claimed_mask) {
    [HeldRewardTrack(reward_track_id: pve_track, points:, claimed_mask:)]
  }
  let another_track_row = case
    list.find(reward_track_rewards.all(tables), fn(row) {
      row.reward_track_id != pvp_track && row.reward_track_id != pve_track
    })
  {
    Ok(row) -> row.id
    Error(Nil) ->
      panic as "a RewardTrackRewards row of a track that is not a contract one"
  }
  // The held rows, the reward id, the choice, the refusal, and why.
  let rows = [
    #(
      held_with(5000, 0),
      16_383,
      0,
      NoSuchReward(reward_id: 16_383),
      "an id no row holds",
    ),
    #(
      held_with(5000, 0),
      another_track_row,
      0,
      NoSuchReward(reward_id: another_track_row),
      "a row of a track that is not a contract one",
    ),
    #([], 69, 0, CostNotReached(points: 0, cost: 5000), "no row held: 0 points"),
    #(
      held_with(4999, 0),
      69,
      0,
      CostNotReached(points: 4999, cost: 5000),
      "one point below the cost",
    ),
    #(
      held_with(5000, 16),
      69,
      0,
      AlreadyClaimed(milestone: 4),
      "the bit is set",
    ),
    #(
      held_with(5000, 31),
      69,
      1,
      AlreadyClaimed(milestone: 4),
      "every bit is set",
    ),
    #(
      held_with(5000, 0),
      69,
      3,
      NoSuchChoice(choice_index: 3, choices: 3),
      "an index past the three choices",
    ),
    #(
      held_with(5000, 0),
      69,
      4_294_967_295,
      NoSuchChoice(choice_index: 4_294_967_295, choices: 3),
      "the client sends 0xFFFFFFFF only for a reward with no choices",
    ),
  ]
  list.each(rows, fn(row) {
    let #(held, reward_id, choice_index, refusal, why) = row
    assert contract_track.claim(
        tables:,
        owner: claim_owner(),
        held:,
        reward_id:,
        choice_index:,
        credits_held: 0,
      )
      == Error(refusal)
      as why
  })
  // Slot kinds 0 (Item2) and 1 (AccountItem) are given. The planted kind is 2, not 1, since
  // an AccountItem choice now goes to the account's inventory.
  fixture_tables.changed(
    table: "RewardTrackRewards",
    id: 69,
    with: [#("rewardTrackRewardTypeEnum02", Integer(2))],
    body: fn(tables) {
      assert contract_track.claim(
          tables:,
          owner: claim_owner(),
          held: held_with(5000, 0),
          reward_id: 69,
          choice_index: 2,
          credits_held: 0,
        )
        == Error(ChoiceNotRead(kind: 2))
        as "a choice of a kind the server does not give is refused"
    },
  )
}

pub fn a_claim_of_a_reward_id_the_server_did_not_send_this_character_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let owner = claim_owner()
  let held = [
    HeldRewardTrack(
      reward_track_id: pve_track,
      points: 4_294_967_295,
      claimed_mask: 0,
    ),
    HeldRewardTrack(
      reward_track_id: pvp_track,
      points: 4_294_967_295,
      claimed_mask: 0,
    ),
  ]
  let unsent =
    list.flat_map(
      [#(pvp_track, [0, 1, 2]), #(pve_track, [0, 1, 2, 3, 4])],
      fn(track) {
        let #(track_id, milestones) = track
        list.flat_map(milestones, fn(milestone) {
          let sent = sent_reward(tables:, track_id:, milestone:)
          expected_candidates(
            tables:,
            reward_track_id: track_id,
            milestone:,
            class_id: 1,
            faction_id: faction_level.exile_faction,
          )
          |> list.filter(fn(id) { id != sent })
          |> list.map(fn(id) { #(id, sent) })
        })
      },
    )
  assert unsent != [] as "some milestone has more than one candidate row"
  list.each(unsent, fn(pair) {
    let #(reward_id, sent) = pair
    assert contract_track.claim(
        tables:,
        owner:,
        held:,
        reward_id:,
        choice_index: 0,
        credits_held: 0,
      )
      == Error(NotSentToThisCharacter(reward_id:))
      as "a candidate row the pick did not choose is refused"
    let assert Ok(_) =
      contract_track.claim(
        tables:,
        owner:,
        held:,
        reward_id: sent,
        choice_index: 0,
        credits_held: 0,
      )
      as "the sent row is granted"
  })
  // Rows of a track for a class and faction the owner is not: the other faction's rows.
  let other_faction =
    reward_track_rewards.all(tables)
    |> list.filter(fn(row) {
      { row.reward_track_id == pve_track || row.reward_track_id == pvp_track }
      && row.prerequisite_id != 0
      && !passes(
        tables:,
        prerequisite_id: row.prerequisite_id,
        class_id: 1,
        faction_id: faction_level.exile_faction,
      )
    })
  assert other_faction != [] as "some rows are for another class or faction"
  list.each(other_faction, fn(row) {
    assert contract_track.claim(
        tables:,
        owner:,
        held:,
        reward_id: row.id,
        choice_index: 0,
        credits_held: 0,
      )
      == Error(NotSentToThisCharacter(reward_id: row.id))
      as "a row for another class or faction is refused"
  })
}

pub fn reward_track_gaps_name_what_is_unsent_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  let tables = fixture_tables.shared()
  let text =
    list.map(contract_track.gaps(), fn(entry: gap.Entry) { entry.missing })
    |> string.join("\n")
  let count_of_type = fn(type_enum) {
    reward_track.all(tables)
    |> list.count(fn(row) { row.reward_track_type_enum == type_enum })
  }
  let sent = count_of_type(0) + count_of_type(1)
  let total = list.length(reward_track.all(tables))
  // The words the gaps hold and why.
  let rows = [
    #(
      int.to_string(sent) <> " of the " <> int.to_string(total),
      "the rows of the table that are sent, counted from it",
    ),
    #(
      int.to_string(count_of_type(2)) <> " Loyalty",
      "the Loyalty tracks, counted from the table",
    ),
    #(
      int.to_string(count_of_type(3)) <> " Challenge",
      "the Challenge tracks, counted from the table",
    ),
    #(
      int.to_string(count_of_type(4)) <> " Zone",
      "the Zone track, counted from the table",
    ),
    #("0x14048a2b0", "the accept follows the client's contracts manager"),
    #(
      "reward property 37",
      "the slot limit is reward property 37, a marked guess for a held Good contract",
    ),
    #(
      "the 4 contracts that no periodic group holds are refused with code 17",
      "the contracts the client's manager refuses for every player",
    ),
    #("0x7CD", "the value of a child track"),
    #("0x7D5", "the value of a child track"),
    #("0x7D0", "the single-id message"),
    #(
      "a contract with no periodic group adds 0 points",
      "the marked guess for the 4 contracts that have no group",
    ),
    #(
      "a group of another type adds 0 points",
      "the marked guess for a group that is neither PvP nor PvE",
    ),
    #("0x7CF", "the choose message"),
    #(
      "guess",
      "the pick among equal rows and the day's Good contract are the server's guesses",
    ),
  ]
  list.each(rows, fn(row) {
    let #(words, why) = row
    assert string.contains(text, words)
      as { "contract_track.gaps() names " <> words <> ": " <> why }
  })
  assert !string.contains(text, "Excellent and Superb")
    && !string.contains(
      text,
      "does not refuse the accept of a contract outside the roll",
    )
    as "contract_track.gaps() no longer says the accept is not refused outside the roll"
  // The points of a turned-in contract are built, so the gaps no longer say they are not.
  assert !string.contains(text, "adds no points")
    && !string.contains(text, "have no source")
    as "contract_track.gaps() does not say a turned-in contract adds no points"
}
