//// The character bank and the account's shared realm bank on the real store, against a
//// migrated database of the test's own (`test/support/database_support.gleam`). Expected
//// values come from these places.
//// - The game's rules: an item in a bank stays there through a relog, every character of the
////   account shares the realm bank (location 10), no other account sees it, and an item that
////   has run out is gone at the next login.
//// - The store's contract in the doc comment of `MoveItems`
////   (`genesis_prime/platform/store/store`): the moves are saved all or none, only while the
////   character's epoch is the request's and every item is held where its move leaves it, and
////   an item keeps its guid.

import genesis_prime/data/message/item_place
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/item_gives
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type ItemMove,
  CharacterCreated, CharacterLoaded, DeleteItem, ForItems, ForWorld, ItemMade,
  ItemMove, ItemPlace, Items, ItemsNotSaved, ItemsSaved, LoadCharacter,
  MergeItems, MoveItems, NewItem, SpendItem, SplitItem, World,
}
import genesis_prime/shared/item/item_lookup
import gleam/dynamic/decode
import gleam/int
import gleam/list
import platform/store/account_store_support.{type Store}
import pog
import tools/owned_test

/// A stack that no rule of the store treats differently: the store reads no item table.
const item2 = 14_781

/// The inventory, the character bank and the realm bank (`CodeEnumInventoryLocation`).
const bags = 1

const bank = 2

const realm = 10

/// A character of the account holding one stack at each of these inventory indexes.
fn character(
  store store: Store,
  account account: AccountId,
  name name: String,
  indexes indexes: List(Int),
) -> CharacterId {
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name:,
      slots: 2,
      items: list.map(indexes, fn(index) {
        NewItem(
          item2_id: Item2Id(item2),
          location: bags,
          bag_index: index,
          stack_count: index + 1,
          charges: 0,
        )
      }),
    )
    as "a character holding the stacks"
  character_id
}

fn held(
  store store: Store,
  account account: AccountId,
  character_id character_id: CharacterId,
) -> List(HeldItem) {
  account_store_support.held_by(store:, account:, character_id:)
}

fn at(
  items items: List(HeldItem),
  location location: Int,
  index index: Int,
) -> Result(HeldItem, Nil) {
  item_lookup.held_at(
    items:,
    place: item_place.ItemPlace(location:, bag_index: index),
  )
}

fn move(
  item item: HeldItem,
  location location: Int,
  index index: Int,
) -> ItemMove {
  ItemMove(
    item_guid: item.item_guid,
    from: ItemPlace(location: item.location, bag_index: item.bag_index),
    to: ItemPlace(location:, bag_index: index),
    flags_set: 0,
    durability_lost: 0,
  )
}

fn moved_under(
  store store: Store,
  account account: AccountId,
  character_id character_id: CharacterId,
  epoch epoch: store.SessionEpoch,
  moves moves: List(ItemMove),
) -> store.ItemsAnswer {
  answered(
    store:,
    request: MoveItems(
      account_id: account,
      character_id:,
      session_epoch: epoch,
      moves:,
    ),
  )
}

fn answered(
  store store: Store,
  request request: store.ItemsRequest,
) -> store.ItemsAnswer {
  let assert ForItems(answer) =
    account_store_support.ask(store:, request: Items(request))
    as "an items request is answered with the answer of the items"
  answer
}

/// Each row of the realm bank: the item's guid and `xmin`, the transaction that wrote the row,
/// which changes when the row is rewritten.
fn realm_row_writers(store: Store) -> List(#(Int, String)) {
  let row = {
    use item_guid <- decode.field(0, decode.int)
    use written_by <- decode.field(1, decode.string)
    decode.success(#(item_guid, written_by))
  }
  let assert Ok(pog.Returned(rows:, ..)) =
    pog.query(
      "select item_guid, xmin::text from realm_bank_item order by item_guid",
    )
    |> pog.returning(row)
    |> pog.execute(on: store.pool)
  rows
}

/// The store's answer to a move, asked under the epoch of a login of its own.
fn moved(
  store store: Store,
  account account: AccountId,
  character_id character_id: CharacterId,
  moves moves: List(ItemMove),
) -> store.ItemsAnswer {
  let epoch = account_store_support.login_epoch(store:, account:, character_id:)
  moved_under(store:, account:, character_id:, epoch:, moves:)
}

/// The same item at another place.
fn placed(item: HeldItem, location: Int, index: Int) -> HeldItem {
  store.HeldItem(..item, location:, bag_index: index)
}

pub fn bank_contents_survive_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let character_id =
    character(store:, account:, name: "Ab Cd", indexes: [0, 1, 2])
  let before = held(store:, account:, character_id:)
  let assert Ok(first) = at(before, bags, 0)
  let assert Ok(second) = at(before, bags, 1)
  let assert Ok(third) = at(before, bags, 2)
  assert moved(store:, account:, character_id:, moves: [
      move(first, bank, 0),
      move(second, bank, 37),
      move(third, realm, 19),
    ])
    == ItemsSaved
    as "the deposits are saved"
  let after = held(store:, account:, character_id:)
  assert list.length(after) == 3 as "no item is made or lost"
  assert at(after, bank, 0) == Ok(placed(first, bank, 0))
  assert at(after, bank, 37) == Ok(placed(second, bank, 37))
  assert at(after, realm, 19) == Ok(placed(third, realm, 19))
    as "each is where the next login finds it, under its guid and with its count"
  // And back to the bags.
  let assert Ok(banked) = at(after, realm, 19)
  assert moved(store:, account:, character_id:, moves: [move(banked, bags, 5)])
    == ItemsSaved
  let after = held(store:, account:, character_id:)
  assert at(after, bags, 5) == Ok(placed(third, bags, 5))
  assert at(after, realm, 19) == Error(Nil) as "the item is in one place only"
  account_store_support.stop(store)
}

pub fn realm_bank_is_shared_by_two_characters_of_one_account_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let giver = character(store:, account:, name: "Ab Cd", indexes: [0])
  let taker = character(store:, account:, name: "Ef Gh", indexes: [])
  let assert Ok(item) = at(held(store:, account:, character_id: giver), bags, 0)
  assert moved(store:, account:, character_id: giver, moves: [
      move(item, realm, 3),
    ])
    == ItemsSaved
  let assert Ok(shared) =
    at(held(store:, account:, character_id: taker), realm, 3)
    as "the other character of the account is told the item"
  assert shared == placed(item, realm, 3)
  assert moved(store:, account:, character_id: taker, moves: [
      move(shared, bags, 4),
    ])
    == ItemsSaved
    as "and takes it"
  assert held(store:, account:, character_id: taker) == [placed(item, bags, 4)]
  assert held(store:, account:, character_id: giver) == []
    as "the item is the taker's now, and nowhere else"
  account_store_support.stop(store)
}

pub fn a_character_of_another_account_cannot_see_the_realm_bank_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let owner =
    account_store_support.insert_account(store:, login_name: "login-1")
  let stranger =
    account_store_support.insert_account(store:, login_name: "login-2")
  let giver = character(store:, account: owner, name: "Ab Cd", indexes: [0])
  let other = character(store:, account: stranger, name: "Ef Gh", indexes: [])
  let assert Ok(item) =
    at(held(store:, account: owner, character_id: giver), bags, 0)
  assert moved(store:, account: owner, character_id: giver, moves: [
      move(item, realm, 0),
    ])
    == ItemsSaved
    as "the owner's deposit is saved"
  assert held(store:, account: stranger, character_id: other) == []
    as "another account's character is told no item of it"
  assert moved(store:, account: stranger, character_id: other, moves: [
      move(placed(item, realm, 0), bags, 0),
    ])
    == ItemsNotSaved
    as "and cannot take one by its guid"
  assert held(store:, account: owner, character_id: giver)
    == [placed(item, realm, 0)]
  account_store_support.stop(store)
}

pub fn a_realm_bank_swap_that_loses_a_row_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let character_id = character(store:, account:, name: "Ab Cd", indexes: [0, 1])
  let start = held(store:, account:, character_id:)
  let assert Ok(first) = at(start, bags, 0)
  let assert Ok(second) = at(start, bags, 1)
  assert moved(store:, account:, character_id:, moves: [move(first, realm, 0)])
    == ItemsSaved
  let before = held(store:, account:, character_id:)
  let banked = placed(first, realm, 0)
  // The bag item's move names a place it has left: the other half must not happen.
  list.each(
    [
      [move(banked, bags, 1), move(placed(second, bags, 7), realm, 0)],
      [move(placed(banked, realm, 9), bags, 1), move(second, realm, 0)],
    ],
    fn(moves) {
      assert moved(store:, account:, character_id:, moves:) == ItemsNotSaved
        as "a swap with a row that is not as held is not saved"
      assert held(store:, account:, character_id:) == before
        as "both items stay where they were"
    },
  )
  assert moved(store:, account:, character_id:, moves: [
      move(banked, bags, 1),
      move(second, realm, 0),
    ])
    == ItemsSaved
    as "the swap over the rows as held is saved whole"
  let after = held(store:, account:, character_id:)
  assert at(after, bags, 1) == Ok(placed(first, bags, 1))
  assert at(after, realm, 0) == Ok(placed(second, realm, 0))
  assert list.length(after) == 2 as "each item is in one place"
  account_store_support.stop(store)
}

pub fn a_stale_session_moves_nothing_to_the_realm_bank_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let character_id = character(store:, account:, name: "Ab Cd", indexes: [0, 1])
  let start = held(store:, account:, character_id:)
  let assert Ok(first) = at(start, bags, 0)
  let assert Ok(second) = at(start, bags, 1)
  let stale = account_store_support.login_epoch(store:, account:, character_id:)
  let current =
    account_store_support.login_epoch(store:, account:, character_id:)
  assert moved_under(store:, account:, character_id:, epoch: current, moves: [
      move(first, realm, 0),
    ])
    == ItemsSaved
    as "the current login deposits"
  let before = held(store:, account:, character_id:)
  list.each(
    [
      [move(second, realm, 1)],
      [move(placed(first, realm, 0), bags, 5)],
      [move(placed(first, realm, 0), realm, 2)],
    ],
    fn(moves) {
      assert moved_under(store:, account:, character_id:, epoch: stale, moves:)
        == ItemsNotSaved
        as "an older login's move into, out of or inside the realm bank is not saved"
      assert held(store:, account:, character_id:) == before
    },
  )
  account_store_support.stop(store)
}

pub fn an_expired_realm_bank_item_is_deleted_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let character_id = character(store:, account:, name: "Ab Cd", indexes: [0, 1])
  let start = held(store:, account:, character_id:)
  let assert Ok(timed) = at(start, bags, 0)
  let assert Ok(kept) = at(start, bags, 1)
  let assert Ok(_) =
    pog.query(
      "update character_item set expires_at_unix_ms = 5000 where item_guid = "
      <> int.to_string(timed.item_guid),
    )
    |> pog.execute(on: store.pool)
  let assert Ok(timed) = at(held(store:, account:, character_id:), bags, 0)
  assert moved(store:, account:, character_id:, moves: [
      move(timed, realm, 0),
      move(kept, realm, 1),
    ])
    == ItemsSaved
  // A login before the moment finds both; one at it finds only the item that does not run out.
  assert at(held(store:, account:, character_id:), realm, 0)
    == Ok(placed(timed, realm, 0))
    as "the deposit keeps the item's moment"
  let assert ForWorld(CharacterLoaded(items:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, character_id, 5000)),
    )
    as "the character loads"
  assert items == [placed(kept, realm, 1)]
  assert held(store:, account:, character_id:) == [placed(kept, realm, 1)]
    as "the row that ran out is deleted, not only left out"
  account_store_support.stop(store)
}

/// A request that names no place of the realm bank leaves its rows as they are; a split, a
/// merge and a delete that name one change them.
pub fn only_a_request_that_names_the_realm_bank_rewrites_its_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let character_id = character(store:, account:, name: "Ab Cd", indexes: [4, 9])
  let start = held(store:, account:, character_id:)
  let assert Ok(deposit) = at(start, bags, 4)
  let assert Ok(carried) = at(start, bags, 9)
  // One login for every request: a load rewrites the realm bank's rows.
  let epoch = account_store_support.login_epoch(store:, account:, character_id:)
  assert moved_under(store:, account:, character_id:, epoch:, moves: [
      move(deposit, realm, 0),
    ])
    == ItemsSaved
  let written = realm_row_writers(store)
  let assert [_] = written as "the deposit is a row of the realm bank"
  // Takes two off the stack to the next slot, puts them back, and deletes the stack.
  let split_merge_delete = fn(stack: HeldItem) {
    let next = stack.bag_index + 1
    let assert ItemMade(item_guid:) =
      answered(
        store:,
        request: SplitItem(
          account_id: account,
          character_id:,
          session_epoch: epoch,
          source: stack,
          count: 2,
          to: ItemPlace(location: stack.location, bag_index: next),
        ),
      )
      as "the split is saved"
    assert answered(
        store:,
        request: MergeItems(
          account_id: account,
          character_id:,
          session_epoch: epoch,
          source: store.HeldItem(
            ..stack,
            item_guid:,
            bag_index: next,
            stack_count: 2,
          ),
          target: store.HeldItem(..stack, stack_count: stack.stack_count - 2),
          count: 2,
        ),
      )
      == ItemsSaved
      as "the merge is saved"
    assert answered(
        store:,
        request: DeleteItem(
          account_id: account,
          character_id:,
          session_epoch: epoch,
          item: stack,
          gives: item_gives.nothing,
        ),
      )
      == ItemsSaved
      as "the delete is saved"
  }
  assert moved_under(store:, account:, character_id:, epoch:, moves: [
      move(carried, bags, 1),
    ])
    == ItemsSaved
  split_merge_delete(placed(carried, bags, 1))
  assert realm_row_writers(store) == written
    as "no request of the bags alone rewrites the realm bank"
  split_merge_delete(placed(deposit, realm, 0))
  assert realm_row_writers(store) == []
    as "each request on the realm bank reaches its rows"
  account_store_support.stop(store)
}

/// The client's lookup for a generic unlock finds an item in the realm bank
/// (`generic_unlock.searched_locations`), so its use of a stack there takes one and gives the
/// account the entry.
pub fn a_use_of_a_realm_bank_stack_takes_one_and_gives_its_unlock_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let character_id = character(store:, account:, name: "Ab Cd", indexes: [4])
  let assert Ok(item) = at(held(store:, account:, character_id:), bags, 4)
  let epoch = account_store_support.login_epoch(store:, account:, character_id:)
  assert moved_under(store:, account:, character_id:, epoch:, moves: [
      move(item, realm, 0),
    ])
    == ItemsSaved
  let banked = placed(item, realm, 0)
  assert answered(
      store:,
      request: SpendItem(
        account_id: account,
        character_id:,
        session_epoch: epoch,
        item: banked,
        stack_count: banked.stack_count - 1,
        charges: banked.words.charges,
        gives: item_gives.ItemGives(..item_gives.nothing, account_unlocks: [7]),
      ),
    )
    == ItemsSaved
  let assert Ok(pog.Returned(rows:, ..)) =
    pog.query("select generic_unlock_entry_id from account_generic_unlock")
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(on: store.pool)
  assert rows == [7]
  assert held(store:, account:, character_id:)
    == [store.HeldItem(..banked, stack_count: banked.stack_count - 1)]
  account_store_support.stop(store)
}

/// Location 10 is where a transaction holds the realm bank among a character's items; a row
/// left there is never committed.
pub fn no_statement_leaves_a_realm_bank_row_in_a_characters_items_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let character_id = character(store:, account:, name: "Ab Cd", indexes: [0])
  let assert Ok(item) = at(held(store:, account:, character_id:), bags, 0)
  let assert Error(pog.PostgresqlError(code:, ..)) =
    pog.query(
      "update character_item set location = 10 where item_guid = "
      <> int.to_string(item.item_guid),
    )
    |> pog.execute(on: store.pool)
    as "the database refuses to commit the row"
  assert code == "23514" as "a check violation, raised at the commit"
  assert held(store:, account:, character_id:) == [item]
  account_store_support.stop(store)
}
