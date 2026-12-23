//// A dropped item saved by the real store, as the character's rule asks it and reads its
//// answer (`genesis_prime/character/vendor/vendor_purchase` `looted`). Expected values come from
//// these places.
//// - The store's one request for items (`BuyFromVendor`) makes the stacks in one transaction,
////   so a dropped item is saved whole or not at all (`account_store_test`: a buy takes the
////   credits and adds the items in one statement).
//// - `Item.CodeEnumItemUpdateReason` 15 is Loot: the answer's frames carry it, not the Cheat
////   reason 4 of a development command's item (`opcode.0x111.reason_cheat`).
//// - Item2 1039 is a stackable item the store tests use; Item2 48169 has three kind-2 entries
////   and the entropy `vendor_purchase_test` gives, which roll the word 0x0100000000050401.
//// - Each login raises the session epoch, and a request under an older epoch is not saved
////   (`account_store_test`), so a request asked again after the connection that made it ended
////   cannot add a second item.

import genesis_prime/character/item/currency
import genesis_prime/character/vendor/vendor_purchase.{Asks}
import genesis_prime/character/vendor/vendor_trade.{Send}
import genesis_prime/data/message/item_added
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type HeldItem, Bought, ForItems, ItemsNotSaved, SaveRefused,
}
import genesis_prime/shared/item/buyback.{Buyback}
import gleam/list
import gleam/set
import platform/store/account_store_support
import support/character_support
import support/character_tables
import tools/owned_test

const stackable = 1039

const bracer = 48_169

const loot_reason = 15

const bracer_entropy = <<
  0x00000000:size(32),
  0x80000000:size(32),
  0xFD70A3D7:size(32),
>>

/// The purchase of a dropped item over the items the character holds.
fn looted(
  item2 item2: Int,
  held held: List(HeldItem),
  entropy entropy: BitArray,
) -> vendor_purchase.Purchase {
  let tables = character_tables.shared()
  let assert Ok(Asks(purchase:, ..)) =
    vendor_purchase.looted(
      item2_id: Item2Id(item2),
      count: 1,
      materials: [],
      items: held,
      currencies: currency.from_held(held: []),
      tables:,
      now_unix_ms: 1_745_526_400_000,
      logged: set.new(),
    )
    as "the bags have room for the drop"
  vendor_purchase.rolled(purchase:, tables:, entropy:)
}

fn asked(
  stored stored: account_store_support.Stored,
  purchase purchase: vendor_purchase.Purchase,
  epoch epoch: Int,
) -> store.Answer {
  account_store_support.ask(
    store: stored.store,
    request: vendor_purchase.request(
      purchase:,
      account_id: stored.account,
      character_id: stored.character_id,
      session_epoch: character_support.epoch(epoch),
    ),
  )
}

fn held_of(
  stored stored: account_store_support.Stored,
  item2 item2: Int,
) -> List(HeldItem) {
  list.filter(
    account_store_support.held_by(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
    ),
    fn(item) { item.item2_id == Item2Id(item2) },
  )
}

pub fn a_looted_item_is_saved_in_one_transaction_with_reason_15_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored =
    account_store_support.stored_holding_credits(
      worn: [],
      items: [],
      starting_credits: 0,
    )
  let #(epoch, held) =
    account_store_support.login(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
    )
  // A stackable item and a gear item with a rolled random-stat word, each dropped by one
  // request.
  let stack = looted(item2: stackable, held:, entropy: <<>>)
  let assert ForItems(Bought(amount: 0, made: [stack_made])) =
    asked(stored:, purchase: stack, epoch:)
    as "the stackable item is saved for no cost"
  let gear =
    looted(item2: bracer, held: [stack_made, ..held], entropy: bracer_entropy)
  let assert ForItems(Bought(amount: 0, made: [gear_made])) =
    asked(stored:, purchase: gear, epoch:)
    as "the gear item is saved"
  assert gear_made.words.random_stats == 0x0100000000050401
    as "the rolled word is saved with the item"
  // The frames of each answer carry reason 15 and nothing that reads as a purchase or a gift.
  list.each([#(stack, stack_made), #(gear, gear_made)], fn(row) {
    let #(purchase, item) = row
    let vendor_purchase.Answered(effects:, ..) =
      vendor_purchase.answered(
        tables: character_tables.shared(),
        purchase:,
        items: [],
        currencies: currency.from_held(held: []),
        buyback: Buyback(next_id: 1, entries: []),
        materials: [],
        answer: Bought(amount: 0, made: [item]),
        now_unix_ms: 1_745_526_400_000,
      )
    let assert [Send(frame:)] = effects
      as "one 0x111 and no 0x919 and no system line"
    assert frame.message_id == item_added.message_id
    let assert Ok(added) = item_added.decode(frame.body)
    assert added.held_item.reason == loot_reason
      as "the loot reason 15, not the Cheat reason 4"
  })
  // The connection ends between the draw and the answer: the answer is never read. The
  // next login finds the item saved, once.
  assert list.length(held_of(stored:, item2: stackable)) == 1
    as "the item is saved once"
  assert list.length(held_of(stored:, item2: bracer)) == 1
  // The player logs in again and the old connection's request is asked once more: the new
  // epoch fences it out, and the same request under the new epoch meets the slot the first
  // one made. Neither saves a second item.
  let #(next_epoch, _) =
    account_store_support.login(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
    )
  let assert ForItems(old) = asked(stored:, purchase: stack, epoch:)
    as "the old request is answered"
  assert old == ItemsNotSaved || is_refused(old)
    as "the old epoch's request saves nothing"
  let assert ForItems(replayed) =
    asked(stored:, purchase: stack, epoch: next_epoch)
  assert replayed == ItemsNotSaved || is_refused(replayed)
    as "the same request under the new epoch meets a held slot and saves nothing"
  assert list.length(held_of(stored:, item2: stackable)) == 1 as "never doubled"
}

fn is_refused(answer: store.ItemsAnswer) -> Bool {
  case answer {
    SaveRefused(..) -> True
    _ -> False
  }
}
