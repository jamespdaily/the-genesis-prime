//// How a run of the sweep is held to the client: each row's three answers (the buy, the refund
//// sale inside the window, the sale after it) against the words and the credits the client's
//// tables and prices give (`vendor_sweep.off_client`). The rows are built by hand; the
//// expectation is the one of Item2 14838, a stimpack of lot 1 and stack limit 50 that costs 67
//// and sells for 10, and the sale of a stack inside its window gives back what it cost.

import bots/vendor_sweep.{type Row, Row}
import bots/vendor_sweep/answer.{
  Bought, Mismatch, NoStack, NotOffered, NotTried, Refused, Sold,
}
import bots/vendor_sweep/expect.{type Expected, Expected}
import gleam/list
import gleam/string
import tools/owned_test

/// The expectation of the stimpack at vendor 28739, position 2.
fn stimpack() -> Expected {
  Expected(
    creature_id: 28_739,
    position: 2,
    item2_id: 14_838,
    offered: True,
    lot: 1,
    stack_limit: 50,
    credit_buy: True,
    sellable: True,
    buy_due: 67,
    sell_due: 10,
  )
}

/// The row the client's tables and prices call right: bought for 67, one item in the stack,
/// refunded 67 inside the window, sold for 10 after it.
fn clean() -> Row {
  Row(
    expected: stimpack(),
    buy: Bought(spent: 67),
    stacked: 1,
    refund: Sold(gained: 67),
    sell: Sold(gained: 10),
  )
}

fn has(text text: String, part part: String) -> Bool {
  string.contains(text, part)
}

/// The one failure the row gives, which names the vendor and the item.
fn named(row row: Row) -> String {
  let assert [failure] = vendor_sweep.off_client(rows: [row])
    as "the row gives one failure"
  assert has(failure, "28739") && has(failure, "14838")
    as "the failure names the vendor and the item"
  failure
}

/// A row with the client's words and credits, and a vendor's item that is not offered, are held
/// clean.
pub fn a_row_with_the_clients_words_and_credits_is_held_clean_test() -> Nil {
  use <- owned_test.run(10_000)
  assert vendor_sweep.off_client(rows: [clean()]) == []
    as "bought 67, refunded 67, sold 10 is what the client says"
  let absent =
    Row(
      expected: Expected(..stimpack(), offered: False, sellable: False),
      buy: NotOffered,
      stacked: 0,
      refund: NotOffered,
      sell: NotOffered,
    )
  assert vendor_sweep.off_client(rows: [absent]) == []
    as "an item the client leaves out of the window is not offered, not bought or sold"
  let unsold =
    Row(
      ..clean(),
      expected: Expected(..stimpack(), sellable: False, sell_due: 0),
      refund: Refused(code: 23),
      sell: Refused(code: 23),
    )
  assert vendor_sweep.off_client(rows: [unsold]) == []
    as "an item the vendor does not buy back is refused 23 inside the window and after it"
  let skipped = Row(..unsold, sell: NotTried)
  assert vendor_sweep.off_client(rows: [skipped]) != []
    as "a sale after the window that was not tried is named, whatever the refund said"
}

/// A buy that took 68 credits where the client's price is 67 is named, with both amounts: the
/// sweep held 106 of the 150 rows to the server's own price and saw no such difference.
pub fn a_buy_that_took_other_credits_than_the_clients_price_is_named_test() -> Nil {
  use <- owned_test.run(10_000)
  let failure = named(row: Row(..clean(), buy: Mismatch(paid: 68, due: 67)))
  assert has(failure, "68") && has(failure, "67") && has(failure, "buy")
    as "the failure names the buy and both amounts"
}

/// A buy that moved 70 credits where 67 were due is one fault, not five: no stack came and no
/// sale was tried after it, so the stack and the sales say nothing the buy has not said.
pub fn a_wrong_buy_is_one_fault_and_not_the_stack_and_sales_after_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let failure =
    named(
      row: Row(
        ..clean(),
        buy: Mismatch(paid: 70, due: 67),
        stacked: 0,
        refund: NotTried,
        sell: NotTried,
      ),
    )
  assert string.split(failure, "; ") |> list.length == 1
    as { "one fault: " <> failure }
}

/// A refund that gave back 66 of the 67 the stack cost is named.
pub fn a_refund_that_gave_back_other_credits_than_were_paid_is_named_test() -> Nil {
  use <- owned_test.run(10_000)
  let failure = named(row: Row(..clean(), refund: Sold(gained: 66)))
  assert has(failure, "refund") && has(failure, "66") && has(failure, "67")
    as "the failure names the refund and both amounts"
}

/// A sale after the window that paid the price paid (67) and not the client's sell price (10)
/// is named: the refund was still open, so the window's end was not read.
pub fn a_sale_after_the_window_that_paid_the_price_paid_and_not_the_sell_price_is_named_test() -> Nil {
  use <- owned_test.run(10_000)
  let failure = named(row: Row(..clean(), sell: Sold(gained: 67)))
  assert has(failure, "sale") && has(failure, "67") && has(failure, "10")
    as "the failure names the sale and both amounts"
}

/// A bought stack of 2 where the lot is 1, and one over the stack limit, are each named.
pub fn a_bought_stack_that_is_not_one_lot_within_the_stack_limit_is_named_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = [
    #("a stack of 2 for a lot of 1", clean(), 2),
    #(
      "a lot of 5 in a limit of 2",
      Row(..clean(), expected: Expected(..stimpack(), lot: 5, stack_limit: 2)),
      5,
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, held, stacked) = row
    let failure = named(row: Row(..held, stacked:))
    assert has(failure, "stack")
      as { reason <> ": the failure names the stack: " <> failure }
  })
}

/// A row the client prices in another currency is not a credit buy, so a buy that took credits
/// for it is named: the word the client's row gives is `not a credit buy`.
pub fn a_row_not_a_credit_buy_is_expected_not_to_be_bought_test() -> Nil {
  use <- owned_test.run(10_000)
  let failure =
    named(
      row: Row(..clean(), expected: Expected(..stimpack(), credit_buy: False)),
    )
  assert has(failure, "not a credit buy") && has(failure, "bought")
    as "the failure names the client's word and the answer"
}

/// A second buy that took its credits but brought no stack is named for what happened, not as
/// the sale that the client says was sold.
pub fn a_second_buy_that_brought_no_stack_is_named_no_stack_came_test() -> Nil {
  use <- owned_test.run(10_000)
  let failure = named(row: Row(..clean(), sell: NoStack))
  assert has(failure, "sale") && has(failure, "no stack came")
    as "the failure names the sale and that no stack came"
}

/// A second buy the server refused (code 20) leaves the sale of its stack untried; the row is
/// named for the refusal and not skipped.
pub fn a_second_buy_that_is_refused_is_a_named_row_not_a_skipped_sale_test() -> Nil {
  use <- owned_test.run(10_000)
  let failure = named(row: Row(..clean(), sell: Refused(code: 20)))
  assert has(failure, "sale") && has(failure, "refused 20")
    as "the failure names the sale and its refusal"
}
