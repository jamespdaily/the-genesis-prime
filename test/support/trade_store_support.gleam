//// Two traders on the real store, for the tests of the swap: each a new character of an account
//// of its own, and what a login of it finds, which is what its connection holds.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type SessionEpoch,
  CharacterCreated, CharacterLoaded, NewItem,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support.{type Store}

/// A stack that no rule of the store treats differently: the store reads no item table.
const item2 = 14_781

/// The inventory (`CodeEnumInventoryLocation`).
const bags = 1

pub type Who {
  Who(account: AccountId, character_id: CharacterId)
}

pub type Holding {
  Holding(who: Who, epoch: SessionEpoch, items: List(HeldItem), credits: Int)
}

/// A new character, with 1,000 credits, holding one stack at each of these inventory indexes.
pub fn character(
  store store: Store,
  name name: String,
  indexes indexes: List(Int),
) -> Who {
  let account = account_store_support.insert_account(store:, login_name: name)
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
  Who(account:, character_id:)
}

/// The character buys one stack for nothing, with this refund, into its first inventory slot.
pub fn buys(
  store store: Store,
  who who: Who,
  refund refund: store.Refund,
) -> Nil {
  let held = holding(store:, who:)
  let assert store.ForItems(store.Bought(..)) =
    account_store_support.ask(
      store:,
      request: store.Items(store.BuyFromVendor(
        account_id: who.account,
        character_id: who.character_id,
        session_epoch: held.epoch,
        currency_type_id: 1,
        held: held.credits,
        cost: 0,
        grow: [],
        make: [
          store.NewStack(
            location: bags,
            bag_index: 0,
            stack_count: 5,
            words: store.ItemWords(..store.plain_words, refund: Some(refund)),
          ),
        ],
        satchel: [],
        item2_id: Item2Id(item2),
        reuse_item_guid: None,
      )),
    )
    as "the stack is bought"
  Nil
}

/// A login of the character, which raises its epoch; the stacks in the order of their indexes.
pub fn holding(store store: Store, who who: Who) -> Holding {
  let assert CharacterLoaded(session_epoch:, items:, currencies:, ..) =
    account_store_support.load_character(
      store:,
      account: who.account,
      character_id: who.character_id,
    )
    as "the trader loads"
  let assert [store.HeldCurrency(currency_type_id: 1, amount: credits)] =
    currencies
  let items =
    list.sort(items, fn(one, other) {
      int.compare(one.bag_index, other.bag_index)
    })
  Holding(who:, epoch: session_epoch, items:, credits:)
}
