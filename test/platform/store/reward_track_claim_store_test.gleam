//// A reward track claim on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - The store's contract in the doc comments of `ClaimRewardTrack` and `ItemsAnswer`
////   (`genesis_prime/platform/store/store`): a claim sets the track's row to the claim's row,
////   makes the stacks and sets the credits in one transaction, only while the login is the
////   character's current one, the row's `claimed_mask` is the request's (a missing row reads as
////   0) and the credits are as held; a claim whose mask moved first changes nothing and answers
////   the stored row.
//// - The credits of the 2,500,000 final reward stop at the cap of 500,000 (GameFormula 1115):
////   the rule gives the store the total after, which the store sets.
//// A claim does not raise the epoch, a load does, so the rows are read straight from the tables.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  ClaimRewardTrack, ForItems, HeldRewardTrack, Items, ItemsNotSaved, Placed,
  RewardTrackAlreadyClaimed, RewardTrackClaimed, StackGrowth,
}
import gleam/dynamic/decode
import platform/store/account_store_support.{type Store}
import pog
import tools/owned_test

const pve_track = 5

const reward_item = 90_844

/// The reward of one stack of the test's item made at a place of the bags.
fn item_at(bag_index bag_index: Int) -> store.TrackReward {
  store.TrackItem(account_store_support.one_new_stack(
    item2: reward_item,
    bag_index:,
  ))
}

/// The credits the character holds, read straight from the table, 0 for no row.
fn credits_of(store store: Store, character_id character_id: Int) -> Int {
  let assert Ok(returned) =
    pog.query(
      "select amount from character_currency where character_id = $1 and currency_type_id = 1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use amount <- decode.field(0, decode.int)
      decode.success(amount)
    })
    |> pog.execute(store.pool)
    as "the credits row was read"
  case returned.rows {
    [amount] -> amount
    _ -> 0
  }
}

fn claim(
  store store: Store,
  account account: store.AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  expected expected: Int,
  row row: store.HeldRewardTrack,
  reward reward: store.TrackReward,
  credits_held credits_held: Int,
  credits_after credits_after: Int,
) -> store.ItemsAnswer {
  let assert ForItems(answer) =
    account_store_support.ask(
      store:,
      request: Items(ClaimRewardTrack(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        expected_claimed_mask: expected,
        row:,
        reward:,
        credits_held:,
        credits_after:,
      )),
    )
    as "a claim is answered with the answer of the items"
  answer
}

pub fn claiming_a_milestone_stores_the_bit_the_item_and_the_credits_in_one_transaction_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert account_store_support.plant_reward_track(
      store:,
      character_id: mine,
      reward_track_id: pve_track,
      points: 5000,
      claimed_mask: 0,
    )
    == Ok(Nil)
  let after =
    HeldRewardTrack(reward_track_id: pve_track, points: 5000, claimed_mask: 16)
  let assert RewardTrackClaimed(made: [made], credits: 500_000, row:, ..) =
    claim(
      store:,
      account:,
      character_id: mine,
      epoch:,
      expected: 0,
      row: after,
      reward: item_at(0),
      credits_held: 0,
      credits_after: 500_000,
    )
    as "the claim is saved and gives the stack it made and the credits held after"
  assert made.item2_id == Item2Id(reward_item)
    as "the made stack is the reward's"
  assert row == after as "the answer carries the row after the claim"
  assert account_store_support.reward_track_row(
      store:,
      character_id: mine,
      track: pve_track,
    )
    == Ok(after)
    as "the row holds the points and the bit"
  assert account_store_support.stack_counts_of(
      store:,
      character_id: mine,
      item2: reward_item,
    )
    == [1]
    as "the character holds the stack"
  assert credits_of(store:, character_id: mine) == 500_000
    as "the credits are set"
  // A claim whose stack cannot be raised (no such stack) changes nothing: the bit, the credits
  // and the stacks stay as the first claim left them, as one transaction.
  let later =
    HeldRewardTrack(reward_track_id: pve_track, points: 5000, claimed_mask: 24)
  assert claim(
      store:,
      account:,
      character_id: mine,
      epoch:,
      expected: 16,
      row: later,
      reward: store.TrackItem(
        Placed(
          item2_id: Item2Id(reward_item),
          grow: [
            StackGrowth(item_guid: 987_654_321, held_count: 1, new_count: 2),
          ],
          make: [],
        ),
      ),
      credits_held: 500_000,
      credits_after: 500_000,
    )
    == ItemsNotSaved
    as "a stack that is not the character's refuses the whole claim"
  assert account_store_support.reward_track_row(
      store:,
      character_id: mine,
      track: pve_track,
    )
    == Ok(after)
    as "the row is as the first claim left it"
  assert account_store_support.stack_counts_of(
      store:,
      character_id: mine,
      item2: reward_item,
    )
    == [1]
    as "no stack was made"
  // The credits are not as held: nothing is saved.
  assert claim(
      store:,
      account:,
      character_id: mine,
      epoch:,
      expected: 16,
      row: later,
      reward: item_at(1),
      credits_held: 100,
      credits_after: 500_000,
    )
    == ItemsNotSaved
    as "credits other than the store holds refuse the claim"
  assert account_store_support.reward_track_row(
      store:,
      character_id: mine,
      track: pve_track,
    )
    == Ok(after)
    as "the row is unchanged"
  assert account_store_support.stack_counts_of(
      store:,
      character_id: mine,
      item2: reward_item,
    )
    == [1]
    as "no stack was made"
  // A claim that pays no credits (the total stays) and a track with no stored row (read as 0).
  let assert RewardTrackClaimed(credits: 500_000, ..) =
    claim(
      store:,
      account:,
      character_id: mine,
      epoch:,
      expected: 16,
      row: later,
      reward: item_at(1),
      credits_held: 500_000,
      credits_after: 500_000,
    )
    as "a claim that pays no credits is saved with the credits as held"
  assert account_store_support.stack_counts_of(
      store:,
      character_id: mine,
      item2: reward_item,
    )
    == [1, 1]
    as "the second stack is made"
  let pvp = HeldRewardTrack(reward_track_id: 4, points: 1000, claimed_mask: 1)
  let assert RewardTrackClaimed(row: stored, ..) =
    claim(
      store:,
      account:,
      character_id: mine,
      epoch:,
      expected: 0,
      row: pvp,
      reward: item_at(2),
      credits_held: 500_000,
      credits_after: 500_000,
    )
    as "a track with no row reads as an empty mask and the row is made"
  assert stored == pvp
  assert account_store_support.reward_track_row(
      store:,
      character_id: mine,
      track: 4,
    )
    == Ok(pvp)
    as "the row of the PvP track is stored"
  // A choice of an account item puts an entry in the account's inventory with the bit.
  let chosen =
    HeldRewardTrack(reward_track_id: 3, points: 1000, claimed_mask: 2)
  let entry_of = store.TrackAccountItem(account_item_id: 2486)
  assert account_store_support.account_items_of(store:, account:) == []
    as "an item choice adds no entry"
  let assert RewardTrackClaimed(made: [], row: stored, held_items:, ..) =
    claim(
      store:,
      account:,
      character_id: mine,
      epoch:,
      expected: 0,
      row: chosen,
      reward: entry_of,
      credits_held: 500_000,
      credits_after: 500_000,
    )
    as "the account item claim is saved and makes no stack"
  assert stored == chosen
  let assert [entry] = held_items as "the answer carries the entry with its id"
  assert entry.account_item_id == 2486
  assert account_store_support.account_items_of(store:, account:) == [entry]
  // Credits other than held refuse the claim, and no entry is added.
  assert claim(
      store:,
      account:,
      character_id: mine,
      epoch:,
      expected: 2,
      row: HeldRewardTrack(..chosen, claimed_mask: 6),
      reward: entry_of,
      credits_held: 100,
      credits_after: 500_000,
    )
    == ItemsNotSaved
  assert account_store_support.account_items_of(store:, account:) == [entry]
  account_store_support.stop(store)
}

pub fn a_claim_of_a_bit_already_stored_changes_nothing_and_says_so_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  // The stored mask is 16 where the claim read 0: another claim got there first.
  assert account_store_support.plant_reward_track(
      store:,
      character_id: mine,
      reward_track_id: pve_track,
      points: 5000,
      claimed_mask: 16,
    )
    == Ok(Nil)
  let stored =
    HeldRewardTrack(reward_track_id: pve_track, points: 5000, claimed_mask: 16)
  assert claim(
      store:,
      account:,
      character_id: mine,
      epoch:,
      expected: 0,
      row: stored,
      reward: item_at(0),
      credits_held: 0,
      credits_after: 500_000,
    )
    == RewardTrackAlreadyClaimed(row: stored)
    as "the claim finds the mask moved and answers the stored row"
  assert account_store_support.reward_track_row(
      store:,
      character_id: mine,
      track: pve_track,
    )
    == Ok(stored)
    as "the row is unchanged"
  assert account_store_support.stack_counts_of(
      store:,
      character_id: mine,
      item2: reward_item,
    )
    == []
    as "no stack was made"
  assert credits_of(store:, character_id: mine) == 0 as "no credits were paid"
  // The stored mask holds another milestone's bit (1) where the claim read 0 and sets bit 16:
  // the milestone of this claim is not the one stored, so no claim is told as already made.
  assert account_store_support.plant_reward_track(
      store:,
      character_id: mine,
      reward_track_id: 4,
      points: 1000,
      claimed_mask: 1,
    )
    == Ok(Nil)
  assert claim(
      store:,
      account:,
      character_id: mine,
      epoch:,
      expected: 0,
      row: HeldRewardTrack(reward_track_id: 4, points: 1000, claimed_mask: 16),
      reward: item_at(0),
      credits_held: 0,
      credits_after: 0,
    )
    == ItemsNotSaved
    as "a mask that moved by another milestone's bit is not an already made claim"
  // Nor does an account item choice of the claimed bit add an entry.
  assert claim(
      store:,
      account:,
      character_id: mine,
      epoch:,
      expected: 0,
      row: stored,
      reward: store.TrackAccountItem(account_item_id: 2486),
      credits_held: 0,
      credits_after: 500_000,
    )
    == RewardTrackAlreadyClaimed(row: stored)
  assert account_store_support.account_items_of(store:, account:) == []
  account_store_support.stop(store)
}

pub fn a_claim_after_the_login_is_not_current_is_not_saved_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let old_epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  // A later login of the character raises the epoch past the claim's.
  let newer =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert account_store_support.plant_reward_track(
      store:,
      character_id: mine,
      reward_track_id: pve_track,
      points: 5000,
      claimed_mask: 0,
    )
    == Ok(Nil)
  assert claim(
      store:,
      account:,
      character_id: mine,
      epoch: old_epoch,
      expected: 0,
      row: HeldRewardTrack(
        reward_track_id: pve_track,
        points: 5000,
        claimed_mask: 16,
      ),
      reward: item_at(0),
      credits_held: 0,
      credits_after: 500_000,
    )
    == ItemsNotSaved
    as "a login that is not the current one saves nothing"
  assert account_store_support.reward_track_row(
      store:,
      character_id: mine,
      track: pve_track,
    )
    == Ok(HeldRewardTrack(
      reward_track_id: pve_track,
      points: 5000,
      claimed_mask: 0,
    ))
    as "the bit is still clear"
  assert account_store_support.stack_counts_of(
      store:,
      character_id: mine,
      item2: reward_item,
    )
    == []
    as "no stack was made"
  assert credits_of(store:, character_id: mine) == 0 as "no credits were paid"
  // The newer login stored the same bit: the old login still saves nothing and is not told the
  // bit was already claimed, as the stored mask is another login's and its own is stale.
  let stored =
    HeldRewardTrack(reward_track_id: 4, points: 1000, claimed_mask: 16)
  assert account_store_support.plant_reward_track(
      store:,
      character_id: mine,
      reward_track_id: 4,
      points: 1000,
      claimed_mask: 16,
    )
    == Ok(Nil)
  assert claim(
      store:,
      account:,
      character_id: mine,
      epoch: old_epoch,
      expected: 0,
      row: stored,
      reward: item_at(0),
      credits_held: 0,
      credits_after: 0,
    )
    == ItemsNotSaved
    as "a login that is not the current one is not told the bit is claimed"
  // The control: the same claim under the current login is saved.
  let assert RewardTrackClaimed(made: [_], credits: 500_000, ..) =
    claim(
      store:,
      account:,
      character_id: mine,
      epoch: newer,
      expected: 0,
      row: HeldRewardTrack(
        reward_track_id: pve_track,
        points: 5000,
        claimed_mask: 16,
      ),
      reward: item_at(0),
      credits_held: 0,
      credits_after: 500_000,
    )
    as "the current login saves the same claim"
  assert account_store_support.stack_counts_of(
      store:,
      character_id: mine,
      item2: reward_item,
    )
    == [1]
    as "the stack is made"
  account_store_support.stop(store)
}
