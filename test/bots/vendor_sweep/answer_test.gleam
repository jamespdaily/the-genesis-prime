//// How the sweep reads what the server answered to one buy or one sale: the frames inside the
//// reply, each decoded as the client's reader decodes it. The frames are built with the
//// server's own frame builders, so a field the sweep reads is one the wire carries.

import bots/item_bot
import bots/vendor_sweep/answer.{
  Bought, Mismatch, NoAnswer, NotOffered, Refused, Sold, WindowRefused,
}
import genesis_prime/character/character_frame
import genesis_prime/character/vendor/item_price
import genesis_prime/character/vendor/vendor.{Stocked, Vendor}
import genesis_prime/data/message/vendor_item.{type VendorItem}
import genesis_prime/data/message/vendor_items.{type VendorItems}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/vendor_sweep_support as support
import tools/owned_test

/// The credits a character holds before an action.
const before = 1000

/// Item2 14838, a stimpack the start-zone vendors list.
const item = 14_838

fn reply(frames frames: List(Frame)) -> item_bot.Answer {
  item_bot.answer_in(frames:)
}

/// The window the server writes for a vendor stocking these items from position 1, read as
/// the client reads it.
fn window_of(items items: List(Int)) -> VendorItems {
  let frame =
    character_frame.vendor_items_frame(
      unit_id: 1,
      vendor: Vendor(
        buy_multiplier: 1.0,
        sell_multiplier: 1.0,
        items: list.index_map(items, fn(item_id, index) {
          Stocked(
            position: index + 1,
            item_id: Item2Id(item_id),
            price: item_price.Price(currency_type_id: 1, amount: 0),
          )
        }),
      ),
    )
  let assert Ok(window) = vendor_items.decode(frame.body)
    as "the server's 0x90B is one the client's reader reads"
  window
}

/// The only row of a one-item window.
fn row_of(window window: VendorItems) -> VendorItem {
  let assert [row] = window.items as "the window lists one item"
  row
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
    answer.buy(answer: reply(frames:), credits_before: before, due: 67)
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
      due: 67,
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
      due: 67,
    )
  assert result == Refused(code: 27)
  assert answer.word(answer: result) == "refused 27"
}

/// A buy with no frame before the pong has `no answer`.
pub fn buy_with_no_frame_is_no_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  let result =
    answer.buy(answer: reply(frames: []), credits_before: before, due: 67)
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
  let window = window_of(items: [item])
  assert answer.offered(window:, item2_id: 12_078) == Error(NotOffered)
    as "no row of the window holds Item2 12078"
  assert answer.offered(window:, item2_id: item) == Ok(row_of(window:))
  assert answer.word(answer: NotOffered) == "not offered"
}

/// The window's price slots hold no amount, so the price a buy is held to is the client's price
/// times the lot, which `buy` is given as due; credits that fell by another amount make a
/// `mismatch`, which the gate ranks below bought (its word is not `bought`).
pub fn credits_that_differ_from_the_due_price_are_a_mismatch_test() -> Nil {
  use <- owned_test.run(10_000)
  let frames = [
    support.credits_frame(total: before - 70),
    support.added_frame(item2_id: item, count: 1),
  ]
  let result =
    answer.buy(answer: reply(frames:), credits_before: before, due: 67)
  assert result == Mismatch(paid: 70, due: 67)
  assert answer.word(answer: result) == "mismatch"
  assert answer.spent(answer: result) == 0
    as "only a bought answer holds credits spent"
}

/// An opening that no 0x106 refused and no 0x90B answered is `no answer`, not a refusal with
/// code 0; a 0x106 or a 0x56A that refused it gives its code.
pub fn a_window_with_no_error_and_no_list_is_no_answer_not_refused_0_test() -> Nil {
  use <- owned_test.run(10_000)
  let nothing = answer.window_refusal(answer: reply(frames: []))
  assert nothing == NoAnswer as "nothing came, so there is no answer"
  assert answer.word(answer: nothing) == "no answer"
  let refused =
    answer.window_refusal(
      answer: reply(frames: [support.error_frame(code: 62)]),
    )
  assert refused == WindowRefused(code: 62) as "a 0x106 of code 62 refuses it"
  assert answer.word(answer: refused) == "window refused 62"
}

/// A 0x56A is the server's refusal of an item action (its code is a GenericError code): a buy
/// and a sale answered by it are refused with its code, as a 0x106 refuses them.
pub fn an_item_refusal_0x56a_is_a_refusal_of_the_buy_and_of_the_sale_test() -> Nil {
  use <- owned_test.run(10_000)
  let frames = [support.item_refused_frame(code: 31)]
  assert answer.buy(answer: reply(frames:), credits_before: before, due: 67)
    == Refused(code: 31)
    as "the buy answered by a 0x56A of code 31 is refused 31"
  assert answer.sale(answer: reply(frames:), credits_before: before)
    == Refused(code: 31)
    as "the sale answered by a 0x56A of code 31 is refused 31"
  let nothing = [support.item_refused_frame(code: 0)]
  assert answer.buy(
      answer: reply(frames: nothing),
      credits_before: before,
      due: 67,
    )
    == NoAnswer
    as "a 0x56A of code 0 refuses nothing, as the client raises no error for it"
  assert answer.sale(answer: reply(frames: nothing), credits_before: before)
    == NoAnswer
    as "a sale answered by a 0x56A of code 0 is no answer"
  assert answer.window_refusal(answer: reply(frames: nothing)) == NoAnswer
    as "a window answered by a 0x56A of code 0 is no answer"
}
