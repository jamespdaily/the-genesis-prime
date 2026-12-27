//// A path reward's claim on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - The contract of `ClaimPathReward` in `genesis_prime/platform/store/store`: the ledger row
////   and the item are stored together, once for each character and PathReward row, and only by
////   the current login.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type AccountId, type SessionEpoch, ForPathMissions,
}
import gleam/dynamic/decode
import gleam/option.{None}
import platform/store/account_store_support.{type Store}
import pog
import tools/owned_test

fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> #(SessionEpoch, List(Int)) {
  let assert store.CharacterLoaded(session_epoch:, path_rewards:, ..) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: store.character_id(character_id),
    )
    as "the account has the character"
  #(session_epoch, path_rewards)
}

fn claimed(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: SessionEpoch,
  reward reward: Int,
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: store.PathMissions(store.ClaimPathReward(
      account_id: account,
      character_id: store.character_id(character_id),
      session_epoch: epoch,
      path_reward_id: reward,
      placed: store.Placed(item2_id: Item2Id(12_886), grow: [], make: [
        store.NewStack(
          location: 1,
          bag_index: 7,
          stack_count: 1,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
            crafted: None,
          ),
        ),
      ]),
    )),
  )
}

/// The ledger rows and the items' Item2 ids the database holds for the character.
fn stored(
  store store: Store,
  character_id character_id: Int,
) -> #(List(Int), List(Int)) {
  let column = fn(sql) {
    let assert Ok(returned) =
      pog.query(sql)
      |> pog.parameter(pog.int(character_id))
      |> pog.returning({
        use value <- decode.field(0, decode.int)
        decode.success(value)
      })
      |> pog.execute(store.pool)
      as "the rows were read"
    returned.rows
  }
  #(
    column(
      "select path_reward_id from character_path_reward where character_id = $1 order by 1",
    ),
    column(
      "select item2_id from character_item where character_id = $1 and item2_id = 12886",
    ),
  )
}

pub fn a_reward_and_its_item_are_stored_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, held) = loaded(store:, account:, character_id: mine)
  assert held == [] as "a new character was given none"
  let assert ForPathMissions(store.PathRewardPaid(made: [made])) =
    claimed(store:, account:, character_id: mine, epoch:, reward: 32)
    as "the claim is paid, with the stack made"
  assert made.item2_id == Item2Id(12_886)
  assert stored(store:, character_id: mine) == #([32], [12_886])
  let #(_, held) = loaded(store:, account:, character_id: mine)
  assert held == [32] as "the next play reads the ledger"
}

pub fn a_reward_is_paid_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  let assert ForPathMissions(store.PathRewardPaid(..)) =
    claimed(store:, account:, character_id: mine, epoch:, reward: 32)
  assert claimed(store:, account:, character_id: mine, epoch:, reward: 32)
    == ForPathMissions(store.PathMissionsAlreadyStored)
    as "the key stops the second claim"
  assert stored(store:, character_id: mine) == #([32], [12_886])
    as "and no second item is made"
}

pub fn a_claim_by_an_older_login_writes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(old_epoch, _) = loaded(store:, account:, character_id: mine)
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  assert old_epoch != epoch
  assert claimed(
      store:,
      account:,
      character_id: mine,
      epoch: old_epoch,
      reward: 32,
    )
    == ForPathMissions(store.PathMissionsNotHeld)
  assert stored(store:, character_id: mine) == #([], [])
}
