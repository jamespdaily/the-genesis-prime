//// What the store keeps of an item's rune slots: the slot word and the rune ids of the
//// filled item, by its guid. Expected values are the values the test itself saves: the
//// store reads no item table.
////
//// The rune row, the rune stacks taken and the host's flags are one write. The row stays
//// with the guid, so a login and a buy-back read it again.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type HeldItem, HeldItem, ItemRunes, ItemWords,
}
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/store/account_store_support
import platform/store/stack_store_support
import pog
import support/mail_store_support.{type Cast} as db
import tools/owned_test

/// The host's and the runes' Item2 rows: the store reads neither.
const host_item2 = 81_404

const rune_item2 = 78_320

/// The bags (`CodeEnumInventoryLocation`).
const bags = 1

/// The host's flags before the fill, a bit other than soulbound, and the soulbound bit.
const flags_before = 8

const soulbound = 1

/// What the filled item sells for, and buys back for.
const price = 1530

/// The slot word the rule sends and the ids in slot order, 0 in an empty slot.
fn filled() -> store.ItemRunes {
  ItemRunes(slot_word: 2_229_634, rune_item_ids: [rune_item2, 0])
}

/// The host in the bags' slot 0, one rune in slot 1 and three in one stack in slot 2, as
/// loaded: a fill takes the first whole, as each rune of the client's table is, and two of the
/// stack.
fn holding(cast cast: Cast) -> #(HeldItem, List(HeldItem)) {
  stack_store_support.practised(cast:)
  let stack = fn(item2, bag_index, stack_count, item_flags) {
    store.Placed(item2_id: Item2Id(item2), grow: [], make: [
      store.NewStack(
        location: bags,
        bag_index:,
        stack_count:,
        words: ItemWords(..store.plain_words, item_flags:),
      ),
    ])
  }
  let assert store.StacksMade(..) =
    stack_store_support.craft(cast:, experience: 0, placed: [
      stack(host_item2, 0, 1, flags_before),
      stack(rune_item2, 1, 1, 0),
      stack(rune_item2, 2, 3, 0),
    ])
    as "the craft is saved"
  #(at(cast:, bag_index: 0), [
    at(cast:, bag_index: 1),
    at(cast:, bag_index: 2),
  ])
}

fn at(cast cast: Cast, bag_index bag_index: Int) -> HeldItem {
  stack_store_support.loaded_at(
    cast:,
    character_id: cast.mine,
    location: bags,
    bag_index:,
  )
}

/// The request that fills `host`, taking one of the first of `runes` and two of the second,
/// which it names as holding `held_count`, under `epoch`.
fn change(
  cast cast: Cast,
  epoch epoch: store.SessionEpoch,
  host host: HeldItem,
  runes runes: List(HeldItem),
  held_count held_count: Int,
) -> store.ItemsRequest {
  store.ChangeItemRunes(
    account_id: cast.account,
    character_id: store.character_id(cast.mine),
    session_epoch: epoch,
    item: host,
    flags_set: soulbound,
    runes: filled(),
    taken: list.map2(runes, [#(1, 1), #(held_count, 2)], fn(rune, counts) {
      store.SoldStack(
        item_guid: rune.item_guid,
        location: bags,
        held_count: counts.0,
        sold_count: counts.1,
      )
    }),
  )
}

/// Fills `host` from the runes, saved.
fn fill(
  cast cast: Cast,
  host host: HeldItem,
  runes runes: List(HeldItem),
) -> Nil {
  let epoch = stack_store_support.epoch(cast:, character_id: cast.mine)
  let answer =
    stack_store_support.items(
      cast:,
      request: change(cast:, epoch:, host:, runes:, held_count: 3),
    )
  assert answer == store.ItemsSaved as "the fill is saved"
}

/// The host's runes and flags, and the slot and count of each stack of runes, as the next login
/// loads them.
fn kept(cast cast: Cast) -> #(Option(store.ItemRunes), Int, List(#(Int, Int))) {
  let host = at(cast:, bag_index: 0)
  let runes =
    account_store_support.held_by(
      store: cast.store,
      account: cast.account,
      character_id: store.character_id(cast.mine),
    )
    |> list.filter(fn(item) { item.item2_id == Item2Id(rune_item2) })
    |> list.map(fn(item) { #(item.bag_index, item.stack_count) })
  #(host.words.runes, host.words.item_flags, runes)
}

pub fn a_filled_slot_is_saved_whole_or_not_at_all_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let #(host, runes) = holding(cast:)
  let refused = fn(request, what) {
    assert account_store_support.ask(
        store: cast.store,
        request: store.Items(request:),
      )
      == store.ForItems(store.ItemsNotSaved)
      as what
    assert kept(cast:) == #(None, flags_before, [#(1, 1), #(2, 3)]) as what
  }
  // Each refusal's epoch is read just before it: a login raises it.
  let epoch = stack_store_support.epoch(cast:, character_id: cast.mine)
  refused(
    change(cast:, epoch:, host:, runes:, held_count: 2),
    "a stack not held as named",
  )
  let stale = stack_store_support.epoch(cast:, character_id: cast.mine)
  let newer = stack_store_support.epoch(cast:, character_id: cast.mine)
  assert newer != stale as "a later login raised the epoch"
  refused(
    change(cast:, epoch: stale, host:, runes:, held_count: 3),
    "a stale epoch",
  )
  let epoch = stack_store_support.epoch(cast:, character_id: cast.mine)
  refused(
    change(
      cast:,
      epoch:,
      host: HeldItem(
        ..host,
        words: ItemWords(..host.words, runes: Some(filled())),
      ),
      runes:,
      held_count: 3,
    ),
    "an item that holds other runes than named",
  )
  fill(cast:, host:, runes:)
  let after = #(Some(filled()), flags_before + soulbound, [#(2, 1)])
  assert kept(cast:) == after
    as "the rune taken whole is gone and the stack is lowered"
  // The host as it was held before the fill, and the one rune the stack still holds.
  let epoch = stack_store_support.epoch(cast:, character_id: cast.mine)
  let again =
    store.ChangeItemRunes(
      account_id: cast.account,
      character_id: store.character_id(cast.mine),
      session_epoch: epoch,
      item: host,
      flags_set: soulbound,
      runes: ItemRunes(..filled(), rune_item_ids: [0, rune_item2]),
      taken: [],
    )
  assert account_store_support.ask(
      store: cast.store,
      request: store.Items(request: again),
    )
    == store.ForItems(store.ItemsNotSaved)
    as "stored runes are not replaced by a copy that lacks them"
  assert kept(cast:) == after
}

pub fn a_filled_item_is_the_same_after_a_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let #(host, runes) = holding(cast:)
  fill(cast:, host:, runes:)
  assert at(cast:, bag_index: 0).words.runes == Some(filled())
    as "the word and the ids"
  // An item saved before the charges column holds none recorded, and loads apart from
  // the others.
  let assert Ok(_) =
    pog.query("update character_item set charges = null where item_guid = $1")
    |> pog.parameter(pog.int(host.item_guid))
    |> pog.execute(cast.store.pool)
    as "the host holds no charges"
  let assert store.CharacterLoaded(unset:, ..) =
    account_store_support.load_character(
      store: cast.store,
      account: cast.account,
      character_id: store.character_id(cast.mine),
    )
  let assert [unset] =
    list.filter(unset, fn(item) { item.item_guid == host.item_guid })
    as "the host loads with none recorded"
  assert unset.runes == Some(filled())
}

pub fn a_filled_item_sold_and_bought_back_keeps_its_runes_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let #(host, runes) = holding(cast:)
  fill(cast:, host:, runes:)
  let credits = db.credits_of(store: cast.store, character_id: cast.mine)
  let assert store.Sold(words: [sold], ..) =
    stack_store_support.items(
      cast:,
      request: store.SellToVendor(
        account_id: cast.account,
        character_id: store.character_id(cast.mine),
        session_epoch: stack_store_support.epoch(cast:, character_id: cast.mine),
        currency_type_id: 1,
        held: credits,
        after: credits + price,
        sold: [
          store.SoldStack(
            item_guid: host.item_guid,
            location: bags,
            held_count: 1,
            sold_count: 1,
          ),
        ],
      ),
    )
  assert sold.words.runes == Some(filled())
    as "the sale answers with the runes the buyback entry shows"
  let assert store.Bought(made: [bought], ..) =
    stack_store_support.items(
      cast:,
      request: store.BuyFromVendor(
        account_id: cast.account,
        character_id: store.character_id(cast.mine),
        session_epoch: stack_store_support.epoch(cast:, character_id: cast.mine),
        currency_type_id: 1,
        held: credits + price,
        cost: price,
        grow: [],
        make: [
          store.NewStack(
            location: bags,
            bag_index: 0,
            stack_count: 1,
            words: sold.words,
          ),
        ],
        satchel: [],
        item2_id: Item2Id(host_item2),
        reuse_item_guid: Some(host.item_guid),
      ),
    )
  assert #(bought.item_guid, bought.words.runes)
    == #(host.item_guid, Some(filled()))
    as "the purchase answers with them"
  assert at(cast:, bag_index: 0).words.runes == Some(filled())
    as "a later login"
}
