//// What a character holds of a currency and the 0x919 that sets it (`genesis_prime/character/item/currency`).
//// Expected values come from these places.
//// - `0x1403b59f0`, `GetCurrencyCap.entitlement_14`: every character holds entitlement 14, so
////   the cap of a currency type is its CurrencyType row's capAmount, and where that is 0 or
////   there is no row it is 9,223,372,036,854,775,807.
//// - `opcode.0x919`: the message sets the client's amount of the currency of kind type - 1 to
////   the total; its two 32-bit fields are 0.
//// - `opcode.0xdd`: the message prints "You receive X" for the amount in its second field, in
////   the currency type of its first (4 bits, the type id itself); an amount of 0 or less does
////   nothing, and its third field is the Signature part, 0 from the server.
//// - `opcode.0xdd.with_0x919`: 0xdd changes no total, so one 0xdd beside the 0x919 counts
////   nothing twice.

import genesis_prime/character/item/currency
import genesis_prime/data/message/currency_changed.{CurrencyChanged}
import genesis_prime/data/message/currency_gained.{CurrencyGained}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import qcheck
import support/character_tables
import tools/owned_test

/// The client's number for a currency with no cap (`0x1403b59f0`).
const no_cap = 9_223_372_036_854_775_807

pub fn the_cap_of_a_currency_is_its_row_or_the_clients_no_cap_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  // Credits, Renown, Elder Gems and Glory have capAmount 0; type 8 has no CurrencyType row.
  list.each([1, 2, 3, 7, 8], fn(currency_type_id) {
    assert currency.cap(tables:, currency_type_id:) == no_cap
      as "0x1403b59f0: a capAmount of 0, or no CurrencyType row, is 9223372036854775807"
  })
  // Prestige, Shade's Eve and Triploons.
  list.each([#(5, 12_000), #(6, 5000), #(10, 200)], fn(row) {
    let #(currency_type_id, cap) = row
    assert currency.cap(tables:, currency_type_id:) == cap
      as "0x1403b59f0: a row with a capAmount gives it"
  })
}

pub fn a_gain_stops_at_the_cap_and_never_lowers_a_total_test() -> Nil {
  use <- owned_test.run(60_000)
  // A number near 0 or near the client's no-cap number, so a sum can pass any cap drawn.
  let amount =
    qcheck.from_generators(qcheck.bounded_int(from: 0, to: 1_000_000), [
      qcheck.map(qcheck.bounded_int(from: 0, to: 1_000_000), fn(below) {
        no_cap - below
      }),
    ])
  use #(held, paid, cap) <- qcheck.given(qcheck.tuple3(amount, amount, amount))
  let total = currency.added(held:, paid:, cap:)
  assert total >= held as "a total is never lowered, even one above the cap"
  assert total <= int.max(held, cap) as "a gain does not pass the cap"
  case held + paid <= cap {
    True -> {
      assert total == held + paid as "a gain that fits is paid whole"
    }
    False -> {
      assert total == int.max(held, cap)
        as "a gain that does not fit stops at the cap"
    }
  }
}

pub fn a_0x919_for_a_currency_carries_kind_type_minus_1_and_the_new_total_test() -> Nil {
  use <- owned_test.run(10_000)
  let frame = currency.changed_frame(currency_type_id: 7, total: 160)
  assert frame.message_id == currency_changed.message_id
  assert currency_changed.decode(frame.body)
    == Ok(CurrencyChanged(kind: 6, total: 160, field_3: 0, field_4: 0))
    as "opcode.0x919: Glory is currency type 7, so kind 6; the total is the new amount held, and both 32-bit fields are 0"
  let above_32_bits =
    currency.changed_frame(currency_type_id: 1, total: 5_000_000_000)
  assert currency_changed.decode(above_32_bits.body)
    == Ok(CurrencyChanged(kind: 0, total: 5_000_000_000, field_3: 0, field_4: 0))
    as "opcode.0x919: the total is 64 bits, so credits above 32 bits are carried whole"
}

fn total_of(frame frame: Frame) -> currency_changed.CurrencyChanged {
  assert frame.message_id == currency_changed.message_id
  let assert Ok(changed) = currency_changed.decode(frame.body)
    as "the frame is a 0x919 body"
  changed
}

fn gain_of(frame frame: Frame) -> currency_gained.CurrencyGained {
  assert frame.message_id == currency_gained.message_id
  let assert Ok(gained) = currency_gained.decode(frame.body)
    as "the frame is a 0xdd body"
  gained
}

pub fn a_gain_sends_the_total_then_the_gain_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert [total, gain] =
    currency.total_frames(currency_type_id: 1, before: 1000, total: 1500)
    as "opcode.0xdd.with_0x919: a gain is the 0x919 total, then one 0xdd"
  assert total_of(frame: total)
    == CurrencyChanged(kind: 0, total: 1500, field_3: 0, field_4: 0)
    as "opcode.0x919: credits are kind 0, and the total is the new amount held"
  assert gain_of(frame: gain)
    == CurrencyGained(currency_type_id: 1, amount: 500, signature_amount: 0)
    as "opcode.0xdd: the type, the amount gained (1500 - 1000) and a Signature part of 0"
}

pub fn a_gain_stopped_at_the_cap_sends_what_was_gained_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert [_, gain] =
    currency.total_frames(currency_type_id: 1, before: 499_900, total: 500_000)
    as "a gain below the cap's excess still gives a 0xdd"
  assert gain_of(frame: gain).amount == 100
    as "opcode.0xdd: the line shows the amount sent, so it is what the player gained (500,000 - 499,900), not what was offered"
}

pub fn no_gain_sends_the_total_alone_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert [total] =
    currency.total_frames(currency_type_id: 1, before: 500_000, total: 500_000)
    as "opcode.0xdd: an amount of 0 or less does nothing, so a total that did not rise gives no 0xdd"
  assert total_of(frame: total).total == 500_000
}

pub fn a_currency_set_sends_the_total_and_the_gain_when_it_is_higher_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #(0, 5000, Some(5000), "0 to 5000: the 0x919 total, then a 0xdd of 5000"),
      #(5000, 100, None, "5000 to 100: a lowering is the 0x919 alone"),
      #(100, 100, None, "100 to 100: no gain, the 0x919 alone"),
    ],
    fn(row) {
      let #(before, total, gain, why) = row
      let frames = currency.total_frames(currency_type_id: 1, before:, total:)
      let assert [first, ..rest] = frames as why
      assert total_of(frame: first).total == total
        as "opcode.0x919: the new total, whatever the old"
      assert list.map(rest, fn(frame) { gain_of(frame:).amount })
        == option.values([gain])
        as "opcode.0xdd.with_0x919: one 0xdd of the gain beside the 0x919 when the total is higher, none otherwise"
    },
  )
}

pub fn the_gain_names_the_currency_type_not_the_kind_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert [total, gain] =
    currency.total_frames(currency_type_id: 4, before: 10, total: 25)
    as "a gain of Crafting Vouchers is a total and a gain"
  assert total_of(frame: total).kind == 3
    as "opcode.0x919: the kind is the currency type - 1"
  assert gain_of(frame: gain)
    == CurrencyGained(currency_type_id: 4, amount: 15, signature_amount: 0)
    as "opcode.0xdd: the 4-bit field is the currency type id itself, not the kind"
}

pub fn currency_gained_encodes_the_clients_layout_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(body) =
    currency_gained.encode(CurrencyGained(
      currency_type_id: 1,
      amount: 500,
      signature_amount: 0,
    ))
    as "the three values fit their fields"
  // opcode.0xdd: the client reads 4 bits, then two 64-bit values, each least significant
  // bit first from bit 0 (0x14006c090). The type 1 is the low nibble of byte 0; the amount
  // 500 = 0x1F4 starts at bit 4, so byte 0 is 0x41 (0x4 above the nibble 1) and byte 1 is
  // 0x1F; the 132 bits end in the 17th byte, padded with zero bits.
  assert body == <<0x41, 0x1F, 0:size(120)>>
}
