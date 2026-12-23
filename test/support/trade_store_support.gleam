//// Two traders on the real store, for the tests of the swap: each a new character of an account
//// of its own, and what a login of it finds, which is what its connection holds.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/login/guid
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type SessionEpoch, AccountId,
  CharacterCreated, CharacterLoaded, NewItem,
}
import gleam/crypto
import gleam/int
import gleam/list
import platform/store/account_store_support.{type Store}
import support/login_support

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
  // A game account id of its own for each name.
  let assert Ok(game_account_id) =
    guid.from_wire(crypto.hash(crypto.Md5, <<name:utf8>>))
    as "a hash of 16 bytes is a GUID"
  let account =
    AccountId(login_support.insert_account(
      pool: store.pool,
      login_name: name,
      salt: <<1>>,
      verifier: <<2>>,
      game_account_id:,
    ))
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
