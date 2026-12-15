//// The end of a refund window, taken by the character's rule (`character_rule`: the item
//// timer's firing). Expected values come from these places.
//// - `0x1403d8bc0`: the client reads a refund as closed once bit 3 of the item's flags is set,
////   and `opcode.0x567` is the message that tells it, so at the end of a window the server
////   sends 0x567 with the byte that holds bit 3.
//// - Jim's answer, 2026-12-13: the server sends 0x567 with bit 3 at the window end, and the
////   stored row keeps its refund and its flags: the sale and the load read the end moment
////   (`item_refund.open`), so nothing is written to the store.
//// - Failure table of the step: the window-end event for a stack already sold, moved or
////   deleted sends nothing.
//// - The player is the character of `character_rule_driver_support.a_player_with`, whose
////   Novice set is held; the item that carries the refund is the first of it, given the
////   refund the case needs.

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_rule
import genesis_prime/character/message as character_message
import genesis_prime/data/message/item_flags_changed.{ItemFlagsChanged}
import genesis_prime/platform/socket/frame
import genesis_prime/platform/store/store
import genesis_prime/shared/item/item_refund
import genesis_prime/shared/unit/copy
import genesis_prime/unit/message as unit_message
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/item/item_charge_support
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import tools/owned_test

/// The Unix milliseconds the tests' firings are taken at.
fn now_unix_ms() -> Int {
  world_entry_support.saved_at_entry()
}

/// The item given a refund that ends `after_ms` after the firing, and the flags byte
/// `item_flags`.
fn with_refund(
  item item: store.HeldItem,
  after_ms after_ms: Int,
  item_flags item_flags: Int,
) -> store.HeldItem {
  store.HeldItem(
    ..item,
    words: store.ItemWords(
      ..item.words,
      item_flags:,
      expires_at_unix_ms: None,
      refund: Some(store.Refund(
        until_unix_ms: now_unix_ms() + after_ms,
        unit_price: 67,
        currency_type_id: 1,
      )),
    ),
  )
}

/// The player's state with its first item holding a refund that ends `after_ms` after the
/// firing, and the flags byte `item_flags`.
fn refunding(
  state state: character.State,
  after_ms after_ms: Int,
  item_flags item_flags: Int,
) -> #(character.State, store.HeldItem) {
  let assert [first, ..rest] = state.items as "the Novice set is held"
  let item = with_refund(item: first, after_ms:, item_flags:)
  #(character.State(..state, items: [item, ..rest]), item)
}

/// What a firing of the item timer sent the unit: the items copy's frames written first, as
/// (message id, body), and the items it carries.
fn copies(
  outs outs: List(character_rule.Out),
) -> List(#(List(#(Int, BitArray)), List(store.HeldItem))) {
  list.filter_map(outs, fn(out) {
    case out {
      character_rule.ToUnit(unit_message.Copy(
        change: copy.ItemsChanged(items:, ..),
        before:,
        ..,
      )) ->
        Ok(#(
          list.map(before, fn(each) {
            let frame.Frame(message_id:, body:) = each
            #(message_id, body)
          }),
          items,
        ))
      _ -> Error(Nil)
    }
  })
}

fn asks_the_store(outs outs: List(character_rule.Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      character_rule.Ask(..) -> True
      _ -> False
    }
  })
}

pub fn a_due_refund_end_sends_0x567_with_bit_3_and_writes_nothing_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(player, rules) = driver.a_player_with(quests: [])
  let facts = facts_support.none()
  // The byte the item held, and the byte its 0x567 carries: bit 3 added to what was held.
  let rows = [
    #("an item whose byte was 0", 0, 8),
    #("an item that was soulbound", 1, 9),
  ]
  list.each(rows, fn(row) {
    let #(why, held, sent) = row
    let #(state, item) =
      refunding(state: player.character, after_ms: 0, item_flags: held)
    let #(ended, outs) =
      driver.steps(state:, rules:, messages: [
        character_message.Expiring(facts:),
      ])
    assert !asks_the_store(outs)
      as {
        why <> ": nothing is written, the end moment is what the sale reads"
      }
    assert list.map(copies(outs:), fn(sent) {
        list.map(sent.0, fn(each) { each.0 })
      })
      == [[0x0567]]
      as { why <> ": the items copy writes one 0x567 first" }
    let assert [#([#(_, body)], items)] = copies(outs:)
    assert item_flags_changed.decode(body)
      == Ok(ItemFlagsChanged(item_guid: item.item_guid, item_flags: sent))
      as { why <> ": the 0x567 carries the whole byte with bit 3" }
    let assert Ok(after) =
      list.find(ended.items, fn(each) { each.item_guid == item.item_guid })
    assert after.words.item_flags == sent
      as { why <> ": the held item holds bit 3" }
    assert after.words.refund == item.words.refund
      as { why <> ": the refund is kept as it was" }
    assert items == ended.items
      as { why <> ": the unit is given the items held" }
    // The timer fired once: a second firing finds the bit set and sends nothing.
    let #(_, again) =
      driver.steps(state: ended, rules:, messages: [
        character_message.Expiring(facts:),
      ])
    assert copies(outs: again) == []
      as { why <> ": a second firing sends no second 0x567" }
  })
  // Before the end the firing sends nothing.
  let #(waiting, item) =
    refunding(state: player.character, after_ms: 1, item_flags: 0)
  let #(still, outs) =
    driver.steps(state: waiting, rules:, messages: [
      character_message.Expiring(facts:),
    ])
  assert copies(outs:) == []
    as "a refund that ends a millisecond ahead sends nothing yet"
  assert still.items == waiting.items && item.words.refund != None
    as "and changes no item"
}

pub fn a_refund_end_sends_the_0x567_of_each_closed_stack_in_guid_order_and_leaves_the_others_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(player, rules) = driver.a_player_with(quests: [])
  let facts = facts_support.none()
  // Four stacks held with the highest guid first: the first and the last close together,
  // the second is still inside its window, the third was forfeited (bit 3 set) before.
  let assert [one, two, three, four, ..rest] =
    list.sort(player.character.items, fn(first, second) {
      int.compare(second.item_guid, first.item_guid)
    })
    as "the Novice set holds at least four items"
  let closing_first = with_refund(item: one, after_ms: 0, item_flags: 0)
  let waiting = with_refund(item: two, after_ms: 60_000, item_flags: 0)
  let forfeited = with_refund(item: three, after_ms: 0, item_flags: 8)
  let closing_last = with_refund(item: four, after_ms: 0, item_flags: 1)
  let state =
    character.State(..player.character, items: [
      closing_first,
      waiting,
      forfeited,
      closing_last,
      ..rest
    ])
  let #(ended, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.Expiring(facts:),
    ])
  let assert [#(frames, items)] = copies(outs:)
  assert list.map(frames, fn(each) {
      let assert Ok(flags) = item_flags_changed.decode(each.1)
      #(each.0, flags)
    })
    == [
      #(
        0x0567,
        ItemFlagsChanged(item_guid: closing_last.item_guid, item_flags: 9),
      ),
      #(
        0x0567,
        ItemFlagsChanged(item_guid: closing_first.item_guid, item_flags: 8),
      ),
    ]
    as "one 0x567 for each stack that closed, the lowest guid first, and none for the others"
  assert items == ended.items as "the unit is given the items held"
  assert ended.items
    == [
      store.HeldItem(
        ..closing_first,
        words: store.ItemWords(..closing_first.words, item_flags: 8),
      ),
      waiting,
      forfeited,
      store.HeldItem(
        ..closing_last,
        words: store.ItemWords(..closing_last.words, item_flags: 9),
      ),
      ..rest
    ]
    as "the two that closed hold bit 3, in their places; the open and the forfeited are as they were"
}

pub fn a_refund_end_for_a_stack_already_sold_or_moved_sends_nothing_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(player, rules) = driver.a_player_with(quests: [])
  let facts = facts_support.none()
  let #(holding, item) =
    refunding(state: player.character, after_ms: 0, item_flags: 0)
  let rows = [
    #(
      "a stack sold or deleted is no longer held",
      character.State(
        ..holding,
        items: list.filter(holding.items, fn(each) {
          each.item_guid != item.item_guid
        }),
      ),
    ),
    #(
      "a stack equipped holds bit 3 already, as the move set it",
      character.State(
        ..holding,
        items: list.map(holding.items, fn(each) {
          case each.item_guid == item.item_guid {
            True ->
              store.HeldItem(
                ..each,
                words: store.ItemWords(..each.words, item_flags: 8),
              )
            False -> each
          }
        }),
      ),
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, state) = row
    let #(after, outs) =
      driver.steps(state:, rules:, messages: [
        character_message.Expiring(facts:),
      ])
    assert copies(outs:) == [] as { why <> ": no copy and no 0x567" }
    assert !asks_the_store(outs) as { why <> ": nothing is written" }
    assert after.items == state.items as { why <> ": no item changes" }
  })
}

/// A load closes in memory the refund that ended at or before the entry (`0x1403d8bc0`, bit 3 of
/// the flags), so that the entry, which sends it a window of 0, does not also send a 0x567 for it
/// when the item timer is set (`item_refund.ends_at`): the stack that ended is held with bit 3
/// set, the stack still inside its window and the stack that holds none are held as saved.
pub fn an_entry_after_a_refunds_end_holds_it_closed_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let held = fn(guid, bag_index, until) {
    let item =
      item_charge_support.held(
        guid:,
        item2: 14_838,
        location: 1,
        bag_index:,
        count: 3,
        charges: 1,
      )
    store.HeldItem(
      ..item,
      words: store.ItemWords(
        ..item.words,
        refund: option.map(until, fn(until_unix_ms) {
          store.Refund(until_unix_ms:, unit_price: 67, currency_type_id: 1)
        }),
      ),
    )
  }
  let entry =
    item_charge_support.entry_of(
      tables:,
      held: [
        held(901, 40, Some(now_unix_ms() - 1)),
        held(902, 41, Some(now_unix_ms() + 60_000)),
        held(903, 42, None),
      ],
      unset: [],
    )
  assert list.filter_map(entry.items, fn(item) {
      case item.item_guid >= 901 && item.item_guid <= 903 {
        True -> Ok(#(item.item_guid, item_refund.forfeited(words: item.words)))
        False -> Error(Nil)
      }
    })
    == [#(901, True), #(902, False), #(903, False)]
    as "only the stack whose window ended before the entry is held closed"
}
