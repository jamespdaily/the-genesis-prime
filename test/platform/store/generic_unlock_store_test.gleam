//// The account's generic unlock entries on the real store against a migrated database of the
//// test's own (`test/support/database_support.gleam`), and the world entry that lists them.
//// Expected values come from these places.
//// - The contract of `SpendItem` and `DeleteItem` (`genesis_prime/platform/store/store`): the
////   transaction stores the `unlock` entries only when the spend matched, so the item's use and
////   the account's entries are saved together or not at all; an entry held already is kept.
//// - `priv/migrations/0082_account_generic_unlock.sql`: the check
////   `account_generic_unlock_entry_is_positive` refuses the entry id 0, which this test plants
////   to make the insert fail.
//// - `0x140452d90` (the client's 0x0981 handler): the list is a 32-bit count then that many
////   entry ids, each marked unlocked; a play sends it for the entries the account holds, and
////   a join from inside the world sends none (the client keeps them).
//// - Item2 29004 holds GenericUnlockSet 101, whose one entry is GenericUnlockEntry 101.

import character/world_entry_support
import genesis_prime/data/message/generic_unlock_list
import genesis_prime/platform/store/item_gives
import genesis_prime/platform/store/store.{
  CharacterLoaded, DeleteItem, ForItems, ItemsNotSaved, ItemsSaved, SaveRefused,
}
import gleam/dynamic/decode
import gleam/list
import platform/store/account_store_support.{type Stored}
import pog
import shared/item/item_charge_support
import support/character_tables
import tools/owned_test

const single_dye = 29_004

const entry_check = "account_generic_unlock_entry_is_positive"

fn deleting(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  item item: store.HeldItem,
  unlock unlock: List(Int),
) -> store.Request {
  store.Items(DeleteItem(
    account_id: stored.account,
    character_id: stored.character_id,
    session_epoch: epoch,
    item:,
    gives: item_gives.ItemGives(..item_gives.nothing, account_unlocks: unlock),
  ))
}

fn account_rows(stored stored: Stored) -> List(Int) {
  let assert Ok(returned) =
    pog.query(
      "select generic_unlock_entry_id from account_generic_unlock order by 1",
    )
    |> pog.returning({
      use id <- decode.field(0, decode.int)
      decode.success(id)
    })
    |> pog.execute(stored.store.pool)
    as "the account's entries were read"
  returned.rows
}

pub fn account_unlocks_are_listed_on_world_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored =
    account_store_support.stored_holding(worn: [], items: [
      item_charge_support.bag_item(
        item2: single_dye,
        bag_index: 0,
        count: 1,
        charges: 1,
      ),
    ])
  let #(number, items) = item_charge_support.loaded(stored:)
  let assert Ok(epoch) = store.session_epoch(number) as "a login's epoch"
  let assert [dye] = items as "the character holds the dye"
  // A refused entry id rolls the delete back with it.
  assert account_store_support.ask(
      store: stored.store,
      request: deleting(stored:, epoch:, item: dye, unlock: [101, 0]),
    )
    == ForItems(SaveRefused(constraint: entry_check))
    as "the check refuses the entry id 0"
  assert account_rows(stored:) == []
    as "no entry row, though the first id was fine"
  let #(_, still_held) = item_charge_support.loaded(stored:)
  assert list.length(still_held) == 1 as "the dye is still held"
  // The commit: the dye is gone and the account holds the entry.
  let #(number, items) = item_charge_support.loaded(stored:)
  let assert Ok(epoch) = store.session_epoch(number) as "a login's epoch"
  let assert [dye] = items
  assert account_store_support.ask(
      store: stored.store,
      request: deleting(stored:, epoch:, item: dye, unlock: [101]),
    )
    == ForItems(ItemsSaved)
  assert account_rows(stored:) == [101]
  // The same delete again does not match (the item is gone): the entry is kept once, and the
  // answer is that nothing was saved.
  assert account_store_support.ask(
      store: stored.store,
      request: deleting(stored:, epoch:, item: dye, unlock: [101, 210]),
    )
    == ForItems(ItemsNotSaved)
    as "an item no longer held saves nothing"
  assert account_rows(stored:) == [101]
    as "a spend that did not match gives the account nothing"
  // A relog lists the entry: the load gives it, and the play sends it in a 0x0981.
  let answer =
    account_store_support.load_character(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
    )
  let assert CharacterLoaded(generic_unlocks:, ..) = answer
  assert generic_unlocks == [101] as "the load gives the account's entries"
  let #(effects, _) =
    world_entry_support.entry_after_the_stored_load(
      tables: character_tables.shared(),
      answer:,
    )
  let lists =
    list.filter_map(world_entry_support.frames_of(effects:), fn(frame) {
      case frame.message_id == generic_unlock_list.message_id {
        True -> {
          let assert Ok(message) = generic_unlock_list.decode(frame.body)
          Ok(message.entry_ids)
        }
        False -> Error(Nil)
      }
    })
  assert lists == [[101]] as "the play sends one 0x0981 with the entry"
  account_store_support.stop(stored.store)
}
