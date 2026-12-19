//// A contract turn-in's track points on the real store, against a migrated database of the
//// test's own (`test/support/database_support.gleam`). Expected values come from these places.
//// - The contract in the doc comments of `TurnInQuest` and `RewardTrackPoints`
////   (`genesis_prime/platform/store/store`): the turn-in's quest, rewards and the points of a
////   reward track are saved together, all or none, only while the character's epoch is the
////   request's; the points are set to `after` only while the stored points are `held.points` (a
////   missing row reads as 0 points), and the stored claimed mask is kept.
//// - `priv/migrations/0059_character_reward_track.sql`: one row for each character and track,
////   with the points 0 to 4294967295 and the claimed mask.
//// A turn-in does not raise the epoch, a load does, so the rows are read straight from the tables.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type AccountId, CompletedRow, ForItems, HeldRewardTrack, ItemsNotSaved, Placed,
  RewardTrackPoints, StackGrowth, TurnedIn,
}
import gleam/dynamic/decode
import gleam/list
import gleam/option.{Some}
import platform/store/account_store_support.{type Store}
import pog
import support/character_support
import tools/owned_test

const pvp_track = 4

/// A contract quest of the fixture tables (Good, PvP).
const quest_id = 9884

const reward_item = 90_844

/// The row the character holds for a track, read straight from the table, or `Error(Nil)`.
fn track_row(
  store store: Store,
  character_id character_id: Int,
  track track: Int,
) -> Result(store.HeldRewardTrack, Nil) {
  let assert Ok(returned) =
    pog.query(
      "select points, claimed_mask from character_reward_track where character_id = $1 and reward_track_id = $2",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(track))
    |> pog.returning({
      use points <- decode.field(0, decode.int)
      use claimed_mask <- decode.field(1, decode.int)
      decode.success(HeldRewardTrack(
        reward_track_id: track,
        points:,
        claimed_mask:,
      ))
    })
    |> pog.execute(store.pool)
    as "the track row was read"
  list.first(returned.rows)
}

/// The count of each stack of an Item2 the character holds, in guid order.
fn stacks_of(
  store store: Store,
  character_id character_id: Int,
  item2 item2: Int,
) -> List(Int) {
  let assert Ok(returned) =
    pog.query(
      "select stack_count from character_item where character_id = $1 and item2_id = $2 order by item_guid",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(item2))
    |> pog.returning({
      use stack_count <- decode.field(0, decode.int)
      decode.success(stack_count)
    })
    |> pog.execute(store.pool)
    as "the item rows were read"
  returned.rows
}

/// A turn-in of the contract under the login's epoch and the save sequence, making these stacks
/// and setting the points of the PvP track from `held` to `after`.
fn turn_in(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: Int,
  sequence sequence: Int,
  placed placed: store.Placed,
  held held: store.HeldRewardTrack,
  after after: Int,
) -> store.Answer {
  let request =
    account_store_support.turn_in_request(
      account:,
      character_id: store.character_id(character_id),
      epoch:,
      sequence:,
      quests: [CompletedRow(quest_id:, at: 1_700_000_000)],
      action_sets: limited_action_set.rows(saved: limited_action_set.none()),
      credits_held: 0,
      credits_after: 0,
      currencies: [],
      placed: [placed],
      reputations: [],
      account_currencies: [],
      tradeskills: [],
      achievements: [],
      path_experience: character_support.no_path_experience,
    )
  let assert store.Items(store.TurnInQuest(..) as turn_in) = request
    as "the request is a turn-in"
  account_store_support.ask(
    store:,
    request: store.Items(
      store.TurnInQuest(
        ..turn_in,
        track_points: Some(RewardTrackPoints(held:, after:)),
      ),
    ),
  )
}

fn login(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> Int {
  account_store_support.login(
    store:,
    account:,
    character_id: store.character_id(character_id),
  ).0
}

fn pvp(points points: Int, mask mask: Int) -> store.HeldRewardTrack {
  HeldRewardTrack(reward_track_id: pvp_track, points:, claimed_mask: mask)
}

pub fn a_contract_turn_in_stores_the_quest_the_rewards_and_the_points_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = login(store:, account:, character_id: mine)
  // The track has a stored row with a claimed bit: the turn-in sets the points and keeps the bit.
  assert account_store_support.plant_reward_track(
      store:,
      character_id: mine,
      reward_track_id: pvp_track,
      points: 200,
      claimed_mask: 5,
    )
    == Ok(Nil)
  let assert ForItems(TurnedIn(credits: 0, made: [made], account_currencies: [])) =
    turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      placed: account_store_support.one_new_stack(
        item2: reward_item,
        bag_index: 0,
      ),
      held: pvp(points: 200, mask: 5),
      after: 250,
    )
    as "the turn-in is saved and gives the stack it made"
  assert made.item2_id == Item2Id(reward_item)
    as "the made stack is the reward's"
  assert track_row(store:, character_id: mine, track: pvp_track)
    == Ok(pvp(points: 250, mask: 5))
    as "the row holds the new points and the claimed mask the turn-in kept"
  assert stacks_of(store:, character_id: mine, item2: reward_item) == [1]
    as "the character holds the reward stack"
  // A track with no stored row reads as 0 points: the row is made.
  assert track_row(store:, character_id: mine, track: 5) == Error(Nil)
    as "the PvE track has no row"
  let assert ForItems(TurnedIn(made: [_], ..)) =
    turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 2,
      placed: account_store_support.one_new_stack(
        item2: reward_item,
        bag_index: 1,
      ),
      held: HeldRewardTrack(reward_track_id: 5, points: 0, claimed_mask: 0),
      after: 150,
    )
    as "a turn-in on a track with no row is saved"
  assert track_row(store:, character_id: mine, track: 5)
    == Ok(HeldRewardTrack(reward_track_id: 5, points: 150, claimed_mask: 0))
    as "the row is made with the points and an empty mask"
  account_store_support.stop(store)
}

pub fn a_refused_contract_turn_in_adds_no_points_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = login(store:, account:, character_id: mine)
  assert account_store_support.plant_reward_track(
      store:,
      character_id: mine,
      reward_track_id: pvp_track,
      points: 200,
      claimed_mask: 5,
    )
    == Ok(Nil)
  let unchanged = Ok(pvp(points: 200, mask: 5))
  let one_stack = fn(bag_index) {
    account_store_support.one_new_stack(item2: reward_item, bag_index:)
  }
  // A stale login: a later login raised the epoch.
  let later = login(store:, account:, character_id: mine)
  assert later != epoch as "the second login raised the epoch"
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      placed: one_stack(0),
      held: pvp(points: 200, mask: 5),
      after: 250,
    )
    == ForItems(ItemsNotSaved)
    as "a stale login is refused"
  assert track_row(store:, character_id: mine, track: pvp_track) == unchanged
    as "the stale login added no points"
  // Stale held points: the stored points are not the ones the turn-in read.
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch: later,
      sequence: 1,
      placed: one_stack(0),
      held: pvp(points: 100, mask: 5),
      after: 150,
    )
    == ForItems(ItemsNotSaved)
    as "held points other than the stored ones refuse the turn-in"
  assert track_row(store:, character_id: mine, track: pvp_track) == unchanged
    as "the stale points added nothing"
  // A bag that cannot take the reward: a stack to raise that is not the character's.
  assert turn_in(
      store:,
      account:,
      character_id: mine,
      epoch: later,
      sequence: 1,
      placed: Placed(
        item2_id: Item2Id(reward_item),
        grow: [
          StackGrowth(item_guid: 987_654_321, held_count: 1, new_count: 2),
        ],
        make: [],
      ),
      held: pvp(points: 200, mask: 5),
      after: 250,
    )
    == ForItems(ItemsNotSaved)
    as "a stack that is not the character's refuses the turn-in"
  assert track_row(store:, character_id: mine, track: pvp_track) == unchanged
    as "the refused stack added no points"
  assert stacks_of(store:, character_id: mine, item2: reward_item) == []
    as "no stack was made by any refused turn-in"
  // The same request under the current login and the stored points is saved, so the refusals
  // above were by their causes only.
  let assert ForItems(TurnedIn(made: [_], ..)) =
    turn_in(
      store:,
      account:,
      character_id: mine,
      epoch: later,
      sequence: 1,
      placed: one_stack(0),
      held: pvp(points: 200, mask: 5),
      after: 250,
    )
    as "the turn-in under the current login and the stored points is saved"
  assert track_row(store:, character_id: mine, track: pvp_track)
    == Ok(pvp(points: 250, mask: 5))
    as "its points are stored"
  account_store_support.stop(store)
}
