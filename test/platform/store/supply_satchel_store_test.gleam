//// A character's supply satchel on the real store, against a migrated database of the test's
//// own (`test/support/database_support.gleam`). Expected values come from these places.
//// - The client keeps one count of 16 bits for each of 512 materials (`0x14008ddc0` reads the
////   count as 16 bits, `0x1403c0d70` stores an index below 0x200 only), so a character has one
////   row for each material and a count of 0 to 65535 (fact record `0x1403c0d70`).
//// - The store's contract in the doc comments of `BuyFromVendor`, `MaterialChange` and
////   `CharacterLoaded` (`genesis_prime/platform/store/store`): a take of a drop is saved whole or
////   not at all, in the transaction that makes its stacks, and writes only while the character's
////   epoch is the request's and the satchel holds the count the request was made over; a
////   refusing check is answered by its name; a load gives the character's own rows in material
////   order.
//// - Each login raises the session epoch (`loot_save_test`), and a request under an older epoch
////   is not saved.

import genesis_prime/character/item/currency
import genesis_prime/character/vendor/vendor_purchase.{Asks}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type AccountId, type HeldMaterial, Bought, CharacterLoaded, ForItems,
  HeldMaterial, ItemsNotSaved, MaterialChange, SaveRefused,
}
import genesis_prime/platform/store/worker
import gleam/list
import gleam/set
import platform/store/account_store_support.{type Store}
import support/character_support
import support/character_tables
import tools/owned_test

const stackable = 1039

const count_check = "character_supply_satchel_count_fits_16_bits"

const material_check = "character_supply_satchel_material_below_512"

/// A saved take of a drop that goes wholly to the satchel: the changes and no stack.
fn satchel_only(
  changes changes: List(store.MaterialChange),
) -> vendor_purchase.Purchase {
  let tables = character_tables.shared()
  let assert Ok(Asks(purchase:, ..)) =
    vendor_purchase.looted(
      item2_id: Item2Id(stackable),
      count: 1,
      materials: [],
      items: [],
      currencies: currency.from_held(held: []),
      tables:,
      now_unix_ms: 1_745_526_400_000,
      logged: set.new(),
    )
    as "the bags have room for the drop"
  let purchase = vendor_purchase.rolled(purchase:, tables:, entropy: <<>>)
  vendor_purchase.Purchase(..purchase, grow: [], make: [], satchel: changes)
}

/// The same take with a stack made beside the changes.
fn with_a_stack(
  changes changes: List(store.MaterialChange),
) -> vendor_purchase.Purchase {
  let tables = character_tables.shared()
  let assert Ok(Asks(purchase:, ..)) =
    vendor_purchase.looted(
      item2_id: Item2Id(stackable),
      count: 1,
      materials: [],
      items: [],
      currencies: currency.from_held(held: []),
      tables:,
      now_unix_ms: 1_745_526_400_000,
      logged: set.new(),
    )
    as "the bags have room for the drop"
  let purchase = vendor_purchase.rolled(purchase:, tables:, entropy: <<>>)
  vendor_purchase.Purchase(..purchase, satchel: changes)
}

fn asked(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: Int,
  purchase purchase: vendor_purchase.Purchase,
) -> store.ItemsAnswer {
  let assert ForItems(answer) =
    account_store_support.ask(
      store:,
      request: vendor_purchase.request(
        purchase:,
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: character_support.epoch(epoch),
      ),
    )
    as "a purchase is answered with the answer of the items"
  answer
}

/// The counts a load of the character gives.
fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> List(HeldMaterial) {
  let assert CharacterLoaded(materials:, ..) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: store.character_id(character_id),
    )
  materials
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

pub fn the_saved_counts_come_back_at_the_next_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  assert loaded(store:, account:, character_id: mine) == []
    as "a character with no row loads no counts"
  let epoch = login(store:, account:, character_id: mine)
  let assert Bought(..) =
    asked(
      store:,
      account:,
      character_id: mine,
      epoch:,
      purchase: satchel_only(changes: [
        MaterialChange(material_id: 11, held: 0, after: 40),
        MaterialChange(material_id: 1, held: 0, after: 250),
      ]),
    )
    as "the first take is saved"
  assert loaded(store:, account:, character_id: mine)
    == [
      HeldMaterial(material_id: 1, count: 250),
      HeldMaterial(material_id: 11, count: 40),
    ]
    as "the next login's load gives each count, in material order"
  let assert Bought(..) =
    asked(
      store:,
      account:,
      character_id: mine,
      epoch: login(store:, account:, character_id: mine),
      purchase: satchel_only(changes: [
        MaterialChange(material_id: 11, held: 40, after: 45),
      ]),
    )
    as "a later take raises a count it held"
  assert loaded(store:, account:, character_id: mine)
    == [
      HeldMaterial(material_id: 1, count: 250),
      HeldMaterial(material_id: 11, count: 45),
    ]
    as "the raised count replaces the old one"
  assert loaded(store:, account:, character_id: theirs) == []
    as "another character's satchel is its own"
  account_store_support.stop(store)
}

pub fn a_save_under_a_stale_session_epoch_changes_no_count_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let stale = login(store:, account:, character_id: mine)
  let current = login(store:, account:, character_id: mine)
  assert current > stale
    as "a later login raises the epoch the first one was told"
  assert asked(
      store:,
      account:,
      character_id: mine,
      epoch: stale,
      purchase: satchel_only(changes: [
        MaterialChange(material_id: 11, held: 0, after: 40),
      ]),
    )
    == ItemsNotSaved
    as "an older login's request is not saved"
  assert loaded(store:, account:, character_id: mine) == []
    as "no count changed"
  // The load above raised the epoch again, so the request is made under a login of its own.
  let fresh = login(store:, account:, character_id: mine)
  let assert Bought(..) =
    asked(
      store:,
      account:,
      character_id: mine,
      epoch: fresh,
      purchase: satchel_only(changes: [
        MaterialChange(material_id: 11, held: 0, after: 40),
      ]),
    )
    as "the same request under the current login is saved"
  assert loaded(store:, account:, character_id: mine)
    == [HeldMaterial(material_id: 11, count: 40)]
    as "only the current login's request wrote its count"
  account_store_support.stop(store)
}

pub fn a_replayed_save_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = login(store:, account:, character_id: mine)
  let take =
    satchel_only(changes: [MaterialChange(material_id: 11, held: 0, after: 40)])
  let assert Bought(..) =
    asked(store:, account:, character_id: mine, epoch:, purchase: take)
    as "the first save is stored"
  assert asked(store:, account:, character_id: mine, epoch:, purchase: take)
    == ItemsNotSaved
    as "the same request again meets a count that is no longer the one it was made over"
  assert loaded(store:, account:, character_id: mine)
    == [HeldMaterial(material_id: 11, count: 40)]
    as "the count is 40, not 80"
  account_store_support.stop(store)
}

pub fn a_save_that_fails_leaves_the_counts_and_the_drop_as_they_were_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.contains(worker.mapped_constraints(), count_check)
    as "the worker maps the count check by its name"
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = login(store:, account:, character_id: mine)
  // A take that makes a stack and changes two counts, the second one a table refuses: nothing
  // of it is saved.
  let failing =
    with_a_stack(changes: [
      MaterialChange(material_id: 1, held: 0, after: 10),
      MaterialChange(material_id: 11, held: 0, after: 70_000),
    ])
  assert asked(store:, account:, character_id: mine, epoch:, purchase: failing)
    == SaveRefused(constraint: count_check)
    as "the refused count fails the whole save"
  assert loaded(store:, account:, character_id: mine) == []
    as "the valid count of the same request is not kept"
  assert account_store_support.held_by(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
    == []
    as "the stack of the same request is not made"
  account_store_support.stop(store)
}

pub fn a_count_the_table_would_not_hold_is_refused_by_the_store_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.contains(worker.mapped_constraints(), count_check)
    as "the worker maps the count check by its name"
  assert list.contains(worker.mapped_constraints(), material_check)
    as "the worker maps the material check by its name"
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = login(store:, account:, character_id: mine)
  let refused = fn(change) {
    asked(
      store:,
      account:,
      character_id: mine,
      epoch:,
      purchase: satchel_only(changes: [change]),
    )
  }
  assert refused(MaterialChange(material_id: 5, held: 0, after: 65_536))
    == SaveRefused(constraint: count_check)
    as "a count above 16 bits"
  assert refused(MaterialChange(material_id: 5, held: 0, after: -1))
    == SaveRefused(constraint: count_check)
    as "a negative count"
  assert refused(MaterialChange(material_id: 512, held: 0, after: 1))
    == SaveRefused(constraint: material_check)
    as "a material the client's 512 counts do not hold"
  assert refused(MaterialChange(material_id: -1, held: 0, after: 1))
    == SaveRefused(constraint: material_check)
    as "a negative material"
  let assert Bought(..) =
    refused(MaterialChange(material_id: 5, held: 0, after: 65_535))
    as "the largest count of 16 bits is held"
  let assert Bought(..) =
    refused(MaterialChange(material_id: 511, held: 0, after: 1))
    as "the last of the 512 materials is held"
  assert loaded(store:, account:, character_id: mine)
    == [
      HeldMaterial(material_id: 5, count: 65_535),
      HeldMaterial(material_id: 511, count: 1),
    ]
  account_store_support.stop(store)
}
