//// How the sweep reads what the server answered to one buy or one sale: the frames inside the
//// reply, each decoded as the client's reader decodes it. The frames are built with the
//// server's own frame builders, so a field the sweep reads is one the wire carries.

import bots/item_bot
import bots/vendor_sweep/answer.{
  Bought, Mismatch, NoAnswer, NotOffered, Refused, Sold,
}
import genesis_prime/data/message/float32
import genesis_prime/data/message/vendor_item.{type VendorItem, VendorItem}
import genesis_prime/data/message/vendor_items.{type VendorItems, VendorItems}
import genesis_prime/data/message/vendor_price_slot.{VendorPriceSlot}
import genesis_prime/platform/socket/frame.{type Frame}
import support/vendor_sweep_support as support
import tools/owned_test

/// The credits a character holds before an action.
const before = 1000

/// Item2 14838, a stimpack the seven vendors list.
const item = 14_838

fn reply(frames frames: List(Frame)) -> item_bot.Answer {
  item_bot.answer_in(frames:)
}

/// A row of the window as the server writes it: named by its position, price slots of kind 0.
fn a_window_row(item2_id item2_id: Int) -> VendorItem {
  VendorItem(
    unique_id: 1,
    kind: 0,
    entry_id: item2_id,
    currency_type_id: 0,
    stock_count: 0,
    prerequisite_id: 0,
    amount: 0,
    tab_id: 0,
    flags: 0,
    field_10: 0,
    field_11: 0,
    price_slot_1: VendorPriceSlot(kind: 0, amount: 0, currency_id: 0),
    price_slot_2: VendorPriceSlot(kind: 0, amount: 0, currency_id: 0),
  )
}

/// A buy the server answers with the credits' new total and the item added is `bought`, and
/// the credits it spent are the drop of the total.
pub fn buy_with_credits_and_item_is_bought_with_the_drop_test() -> Nil {
  use <- owned_test.run(10_000)
  let frames = [
    support.credits_frame(total: before - 67),
    support.added_frame(item2_id: item, count: 1),
  ]
  let result =
    answer.buy(answer: reply(frames:), credits_before: before, shown: 67)
  assert result == Bought(spent: 67) as "the total fell by 67 and the item came"
  assert answer.spent(answer: result) == 67
  assert answer.word(answer: result) == "bought"
}

/// A buy the server answers with a 0x106 of code 20 (not enough cash) is `refused 20`.
pub fn buy_with_error_20_is_refused_20_test() -> Nil {
  use <- owned_test.run(10_000)
  let result =
    answer.buy(
      answer: reply(frames: [support.error_frame(code: 20)]),
      credits_before: before,
      shown: 67,
    )
  assert result == Refused(code: 20)
  assert answer.word(answer: result) == "refused 20"
  assert answer.spent(answer: result) == 0 as "a refusal moved no credits"
}

/// A buy answered by a 0x106 of code 27 (inventory full) is `refused 27`.
pub fn buy_with_error_27_is_refused_27_test() -> Nil {
  use <- owned_test.run(10_000)
  let result =
    answer.buy(
      answer: reply(frames: [support.error_frame(code: 27)]),
      credits_before: before,
      shown: 67,
    )
  assert result == Refused(code: 27)
  assert answer.word(answer: result) == "refused 27"
}

/// A buy with no frame before the pong has `no answer`.
pub fn buy_with_no_frame_is_no_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  let result =
    answer.buy(answer: reply(frames: []), credits_before: before, shown: 67)
  assert result == NoAnswer
  assert answer.word(answer: result) == "no answer"
}

/// A sale answered by the credits' new total and a Buyback entry is `sold`, and the credits
/// gained are the rise of the total, which equals the entry's amount.
pub fn sale_with_credits_and_buyback_entry_is_sold_with_the_rise_test() -> Nil {
  use <- owned_test.run(10_000)
  let frames = [
    support.credits_frame(total: before + 10),
    support.buyback_frame(item2_id: item, quantity: 1, amount: 10),
  ]
  let result = answer.sale(answer: reply(frames:), credits_before: before)
  assert result == Sold(gained: 10) as "the total rose by 10, the entry says 10"
  assert answer.gained(answer: result) == 10
  assert answer.word(answer: result) == "sold"
}

/// A sale answered by a 0x106 of code 23 (not sellable) is `refused 23`.
pub fn sale_with_error_23_is_refused_23_test() -> Nil {
  use <- owned_test.run(10_000)
  let result =
    answer.sale(
      answer: reply(frames: [support.error_frame(code: 23)]),
      credits_before: before,
    )
  assert result == Refused(code: 23)
  assert answer.word(answer: result) == "refused 23"
}

/// An item that no row of the window names is `not offered`; one a row names is found, with
/// its row.
pub fn an_item_absent_from_the_window_is_not_offered_test() -> Nil {
  use <- owned_test.run(10_000)
  let window =
    VendorItems(..vendor_items_empty(), items: [a_window_row(item2_id: item)])
  assert answer.offered(window:, item2_id: 12_078) == Error(NotOffered)
    as "no row of the window holds Item2 12078"
  assert answer.offered(window:, item2_id: item)
    == Ok(a_window_row(item2_id: item))
  assert answer.word(answer: NotOffered) == "not offered"
}

/// The window's price slots hold no amount, so the price a buy is held to is the shown price
/// times the lot given to `buy`; credits that fell by another amount make a `mismatch`, which
/// the gate ranks below bought (its word is not `bought`).
pub fn credits_that_differ_from_the_shown_price_are_a_mismatch_test() -> Nil {
  use <- owned_test.run(10_000)
  let frames = [
    support.credits_frame(total: before - 70),
    support.added_frame(item2_id: item, count: 1),
  ]
  let result =
    answer.buy(answer: reply(frames:), credits_before: before, shown: 67)
  assert result == Mismatch(paid: 70, shown: 67)
  assert answer.word(answer: result) == "mismatch"
  assert answer.spent(answer: result) == 0
    as "only a bought answer holds credits spent"
}

fn vendor_items_empty() -> VendorItems {
  VendorItems(
    unit_id: 1,
    tabs: [],
    items: [],
    buy_multiplier: float32.to_bits(1.0),
    sell_multiplier: float32.to_bits(1.0),
    open: 1,
    full_list: 1,
    refuse: 0,
  )
}
