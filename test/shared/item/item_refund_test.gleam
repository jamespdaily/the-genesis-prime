//// The refund window of a stack bought from a vendor (`genesis_prime/shared/item/item_refund`)
//// and the 0x111 that carries it. Expected values come from these places.
//// - `0x140569d30`: the client's reader of the 0x111 record: a nonzero refund window (the
////   record's +0x4c, milliseconds) makes the item's deadline the client clock plus the
////   window; entries from +0x58 are read as (kind, value a, value b), kind 2 being an amount
////   a in the currency type b; a window of 0 keeps no entry and no deadline.
//// - `0x1403d8bc0`: the milliseconds a held item has left to return: the deadline less the
////   clock when the flags byte's bit 3 is clear and the difference is above 0, else 0.
//// - `0x1403d8cb0`: a price record holds a price only when an amount is above 0, so an entry of
////   amount 0 is no refund.
//// - `opcode.0x567`: bit 3 of the flags byte is "no refund".
//// - The deadline is the purchase moment plus the `refund_window_ms` game number (a server
////   choice, 2 hours: `GameFormula` 1205 is the only table value of that length and the client
////   never reads it).
//// - The moments are Unix milliseconds the tests pass.

import genesis_prime/data/message/item_added
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/table/currency_type
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{CurrencyTypeId, GameFormulaId, Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{HeldItem, ItemWords, Refund}
import genesis_prime/shared/item/item_expiry
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_refund.{Offer}
import genesis_prime/shared/item/sent_words
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import support/character_tables
import support/client_tables
import support/fact_file
import support/item_builder
import tools/owned_test
import unitest

const two_hours_ms = 7_200_000

/// The currency type of Credits (`CurrencyType` 1).
const credits = 1

/// A moment in 2023 (Unix milliseconds), where the tests judge a window.
const now = 1_700_000_000_000

/// Words with the refund and the flags byte given.
fn refundable(
  refund refund: option.Option(store.Refund),
  item_flags item_flags: Int,
) -> store.ItemWords {
  ItemWords(..store.plain_words, item_flags:, refund:)
}

fn refund_until(until_unix_ms: Int) -> option.Option(store.Refund) {
  Some(Refund(until_unix_ms:, unit_price: 67, currency_type_id: credits))
}

/// The decoded 0x111 of a frame.
fn shared_item_of(frame: Frame) -> SharedItem {
  let assert Ok(added) = item_added.decode(frame.body) as "the 0x111 decodes"
  added.held_item.item
}

pub fn refund_records_match_the_client_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  // GameFormula 1205 holds 7,200,000 (2 hours) in its first integer and zero elsewhere, and is
  // the only row with any integer of that value: the client never reads it, so it is only the
  // lead for the server's own choice.
  let assert Ok(formula) = game_formula.get(tables:, id: GameFormulaId(1205))
    as "GameFormula 1205 is in the client's table"
  assert #(
      formula.dataint0,
      formula.dataint01,
      formula.dataint02,
      formula.dataint03,
      formula.dataint04,
    )
    == #(two_hours_ms, 0, 0, 0, 0)
    as "table_rows -- GameFormula 1205"
  let holding_two_hours =
    list.filter(game_formula.all(tables), fn(row) {
      list.contains(
        [
          row.dataint0,
          row.dataint01,
          row.dataint02,
          row.dataint03,
          row.dataint04,
        ],
        two_hours_ms,
      )
    })
    |> list.map(fn(row) { row.id })
  assert holding_two_hours == [1205]
    as "no other GameFormula row holds 2 hours in milliseconds"
  // The refund entry's currency type is a CurrencyType id; 15 is the reader's marker for an
  // exchange part and is no row (0x140569d30).
  let name_of = fn(type_id) {
    currency_type.get(tables:, id: CurrencyTypeId(type_id))
    |> result_description
  }
  assert name_of(1) == "Credits" as "CurrencyType 1"
  assert name_of(5) == "Prestige" as "CurrencyType 5, the restocking fee's"
  assert name_of(15) == "no row"
    as "type 15 is the reader's marker, with no CurrencyType row"
  // Item2 12078 has its sell price cleared (0x1403d6a10 refuses to sell it), and the refund
  // entries are what 0x1406756d0 shows in its place.
  let assert Ok(cleared) = item2.get(tables:, id: Item2Id(12_078))
    as "Item2 12078 is in the client's table"
  assert #(
      cleared.currency_amount0_sell_to_vendor,
      cleared.currency_amount1_sell_to_vendor,
    )
    == #(0, 0)
    as "table_rows -- Item2 12078: no sell price"
  // The flags byte's bit 3 is the no-refund bit (0x1403d8bc0 reads it as (flags >> 3) & 1).
  assert item_refund.no_refund_bit == 8 as "bit 3 of the flags byte"
  // Each client fact the refund tests and code cite is a record of the fact file.
  list.each(
    [
      "0x14066fb50",
      "0x140569d30.refund",
      "0x1406756d0",
      "0x1403d8bc0",
      "0x1403d8cb0",
      "GameFormula.1205",
      "ToolTips.lua.refund_line",
    ],
    fn(record) {
      assert fact_file.statement(record:) |> result.is_ok
        as { record <> " is a record of the fact file" }
    },
  )
  // The record of the close rule says what the code does: a time left only while bit 3 is
  // clear, so a refund is closed once bit 3 is set.
  let assert Ok(closing) = fact_file.statement(record: "0x1403d8bc0")
  assert string.contains(
    closing,
    "only while bit 3 of the item's flags byte is clear",
  )
    as "0x1403d8bc0 states that bit 3 closes the refund"
}

fn result_description(row: Result(currency_type.CurrencyType, e)) -> String {
  row
  |> result.map(fn(row) { row.description })
  |> result.unwrap(or: "no row")
}

pub fn a_refund_window_gives_a_deadline_from_the_purchase_time_test() -> Nil {
  use <- owned_test.run(10_000)
  // #(the purchase moment, why)
  let cases = [
    #(0, "a purchase at the epoch"),
    #(now, "a purchase now"),
    #(9_000_000_000_000, "a purchase at a large moment"),
  ]
  list.each(cases, fn(row) {
    let #(purchase, why) = row
    assert item_refund.deadline(now_unix_ms: purchase, window_ms: two_hours_ms)
      == purchase + two_hours_ms
      as {
        why <> ": the deadline is the purchase plus the window (0x140569d30)"
      }
    assert item_refund.stamped(
        now_unix_ms: purchase,
        window_ms: two_hours_ms,
        unit_price: 67,
        currency_type_id: credits,
      )
      == Some(Refund(
        until_unix_ms: purchase + two_hours_ms,
        unit_price: 67,
        currency_type_id: credits,
      ))
      as {
        why <> ": the stack is stamped with the deadline and the unit price"
      }
  })
}

pub fn a_refund_is_open_only_before_its_deadline_and_with_bit_3_clear_test() -> Nil {
  use <- owned_test.run(10_000)
  // #(the deadline less now, the flags byte, whether the refund is open, why); 0x1403d8bc0
  // answers a time left only for a difference above 0 and a clear bit 3.
  let cases = [
    #(-1, 0, False, "a deadline 1 ms past"),
    #(0, 0, False, "a deadline that is now"),
    #(1, 0, True, "a deadline 1 ms ahead"),
    #(two_hours_ms, 0, True, "the whole window left"),
    #(1, 8, False, "bit 3 set, 1 ms ahead"),
    #(two_hours_ms, 8, False, "bit 3 set with the whole window left"),
    #(1, 1, True, "the soulbound bit alone leaves the refund open"),
    #(1, 9, False, "bit 3 among other bits"),
  ]
  list.each(cases, fn(row) {
    let #(left, item_flags, open, why) = row
    let refund = refund_until(now + left)
    let words = refundable(refund:, item_flags:)
    let expected = case open {
      True -> refund
      False -> None
    }
    assert item_refund.open(words:, now_unix_ms: now) == expected as why
  })
  assert item_refund.open(words: store.plain_words, now_unix_ms: now) == None
    as "a stack with no refund has none open"
}

pub fn the_remaining_window_is_clamped_to_one_through_two_to_the_31_minus_one_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client keeps its clock plus the window and reads the difference as a signed 32-bit
  // number (0x140569d30), so the window sent is never above 2^31 - 1; an open refund has at
  // least 1 ms left, the same clamp as a timed item's time left.
  // #(the deadline less now, the window sent)
  let cases = [
    #(1, 1),
    #(two_hours_ms, two_hours_ms),
    #(2_147_483_647, 2_147_483_647),
    #(2_147_483_648, 2_147_483_647),
    #(9_000_000_000, 2_147_483_647),
  ]
  list.each(cases, fn(row) {
    let #(left, sent) = row
    let words = refundable(refund: refund_until(now + left), item_flags: 0)
    assert item_refund.offer(words:, now_unix_ms: now)
      == Some(Offer(window_ms: sent, unit_price: 67, currency_type_id: credits))
      as "the window sent is the time left, clamped"
    assert item_expiry.time_left_ms(
        expires_at_unix_ms: Some(now + left),
        now_unix_ms: now,
      )
      == sent
      as "it is the clamp of the timed item's time left"
  })
}

/// A stack of 5 of Item2 14838.
fn stack_with(words words: store.ItemWords) -> store.HeldItem {
  HeldItem(
    ..item_builder.held_item(),
    item_guid: 20,
    item2_id: Item2Id(14_838),
    stack_count: 5,
    words:,
  )
}

pub fn a_bought_stack_in_its_window_sends_the_remaining_window_and_a_credit_entry_test() -> Nil {
  use <- owned_test.run(10_000)
  let item =
    stack_with(words: refundable(
      refund: refund_until(now + 3_600_000),
      item_flags: 0,
    ))
  let sent =
    shared_item_of(item_frame.held_item_frame(
      tables: character_tables.shared(),
      item:,
      now_unix_ms: now,
      reason: 7,
    ))
  assert sent.refund_window_ms == 3_600_000
    as "the window is the milliseconds left (0x140569d30: the client counts from receipt)"
  assert #(
      sent.refund_cost_0_kind,
      sent.refund_cost_0_value_a,
      sent.refund_cost_0_value_b,
    )
    == #(2, 67, credits)
    as "entry 0 is kind 2: an amount of the unit price in the currency type"
  assert #(
      sent.refund_cost_1_kind,
      sent.refund_cost_1_value_a,
      sent.refund_cost_1_value_b,
    )
    == #(0, 0, 0)
    as "entry 1 is kind 0, empty"
}

pub fn a_stack_with_no_refund_or_a_closed_one_sends_window_zero_and_no_entries_test() -> Nil {
  use <- owned_test.run(10_000)
  // A window of 0 keeps neither a deadline nor an entry (0x140569d30).
  // #(the words, why)
  let cases = [
    #(store.plain_words, "a stack with no refund"),
    #(refundable(refund: refund_until(now - 1), item_flags: 0), "an ended one"),
    #(refundable(refund: refund_until(now), item_flags: 0), "one ending now"),
    #(
      refundable(refund: refund_until(now + 60_000), item_flags: 8),
      "one with bit 3 set",
    ),
  ]
  // The same stack with its window open and bit 3 clear does send one, so the zeros below
  // are the closing and not a field that is never written.
  let open_one =
    shared_item_of(item_frame.held_item_frame(
      tables: character_tables.shared(),
      item: stack_with(words: refundable(
        refund: refund_until(now + 60_000),
        item_flags: 0,
      )),
      now_unix_ms: now,
      reason: 0,
    ))
  assert open_one.refund_window_ms == 60_000
    as "an open window is sent, so the cases below differ from it"
  list.each(cases, fn(row) {
    let #(words, why) = row
    let sent =
      shared_item_of(item_frame.held_item_frame(
        tables: character_tables.shared(),
        item: stack_with(words:),
        now_unix_ms: now,
        reason: 0,
      ))
    assert #(
        sent.refund_window_ms,
        sent.refund_cost_0_kind,
        sent.refund_cost_0_value_a,
        sent.refund_cost_0_value_b,
        sent.refund_cost_1_kind,
        sent.refund_cost_1_value_a,
        sent.refund_cost_1_value_b,
      )
      == #(0, 0, 0, 0, 0, 0, 0)
      as why
  })
}

pub fn a_unit_price_of_zero_sends_no_refund_test() -> Nil {
  use <- owned_test.run(10_000)
  // An entry of amount 0 is no price (0x1403d8cb0), so a stack priced 0 is stamped with no
  // refund and, were one stored, is sent none.
  assert item_refund.stamped(
      now_unix_ms: now,
      window_ms: two_hours_ms,
      unit_price: 67,
      currency_type_id: credits,
    )
    == refund_until(now + two_hours_ms)
    as "a buy at a unit price of 67 gets the refund, so the 0 below is the price's doing"
  assert item_refund.stamped(
      now_unix_ms: now,
      window_ms: two_hours_ms,
      unit_price: 0,
      currency_type_id: credits,
    )
    == None
    as "a buy at a unit price of 0 gets no refund"
  let zero =
    Some(Refund(
      until_unix_ms: now + 60_000,
      unit_price: 0,
      currency_type_id: credits,
    ))
  let sent =
    shared_item_of(item_frame.held_item_frame(
      tables: character_tables.shared(),
      item: stack_with(words: refundable(refund: zero, item_flags: 0)),
      now_unix_ms: now,
      reason: 0,
    ))
  assert #(sent.refund_window_ms, sent.refund_cost_0_kind) == #(0, 0)
    as "a stored price of 0 sends window 0 and no entry"
}

pub fn item_added_and_held_item_frames_carry_the_same_refund_fields_test() -> Nil {
  use <- owned_test.run(10_000)
  // The held item's frame and the builder every caller shares write the same body for the
  // same words: the refund fields come from one place.
  let words = refundable(refund: refund_until(now + 1_800_000), item_flags: 0)
  let item = stack_with(words:)
  let from_held =
    item_frame.held_item_frame(
      tables: character_tables.shared(),
      item:,
      now_unix_ms: now,
      reason: 7,
    )
  let from_builder =
    item_frame.item_added_frame(
      sent: sent_words.none,
      item_guid: item.item_guid,
      item_id: item.item2_id.value,
      location: item.location,
      bag_index: item.bag_index,
      stack_count: item.stack_count,
      charges: 0,
      item_flags: 0,
      time_left_ms: 0,
      refund: Some(Offer(
        window_ms: 1_800_000,
        unit_price: 67,
        currency_type_id: credits,
      )),
      durability: 1.0,
      reason: 7,
    )
  assert from_held == from_builder
    as "the same words give the same 0x111 from both"
  assert shared_item_of(from_builder).refund_window_ms == 1_800_000
    as "and the builder writes the offer it is given"
  let without =
    item_frame.item_added_frame(
      sent: sent_words.none,
      item_guid: 1,
      item_id: 14_838,
      location: 1,
      bag_index: 0,
      stack_count: 1,
      charges: 0,
      item_flags: 0,
      time_left_ms: 0,
      refund: None,
      durability: 1.0,
      reason: 0,
    )
  assert shared_item_of(without).refund_window_ms == 0 as "no offer is window 0"
}

pub fn a_load_closes_only_the_refunds_that_ended_at_or_before_it_test() -> Nil {
  use <- owned_test.run(10_000)
  // #(why, the saved flags byte, the refund's end, the flags byte the load gives)
  list.each(
    [
      #("an end after the load", 0, Some(1001), 0),
      #("an end at the load", 0, Some(1000), 8),
      #("an end before the load", 0, Some(999), 8),
      #("an end before the load, other bits kept", 1, Some(999), 9),
      #("no refund", 1, None, 1),
    ],
    fn(row) {
      let #(why, flags, until, expected) = row
      let refund = case until {
        Some(moment) -> refund_until(moment)
        None -> None
      }
      let assert [loaded] =
        item_refund.marked_at_load(
          items: [stack_with(words: refundable(refund:, item_flags: flags))],
          now_unix_ms: 1000,
        )
        as "one item in, one item out"
      assert loaded.words.item_flags == expected as { "0x1403d8bc0: " <> why }
    },
  )
}
