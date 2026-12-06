//// The account currency messages, 0x0967 (one total changed) and 0x0966 (every total), against
//// the client's readers. Expected values come from these places.
//// - `opcode.0x967` (reader `0x140082110`, `ReadAccountCurrencySet`): the AccountCurrencyType id
////   in 5 bits, then three 64-bit words (the new total, the Signature bonus, a second bonus
////   word), 197 bits in all.
//// - `opcode.0x966` (reader `0x1400a0430`, `ReadAccountCurrencyList`): a count in 32 bits, then
////   per entry an id in 5 bits and a total in 64 bits, 69 bits an entry.
//// - The id is never bounds-checked by the client's handlers: an id above 18 writes outside its 19
////   totals (`opcode.0x967`, `opcode.0x966`), so the schema bounds the id below 19.
//// - No emulator vector exists for either message (the fact file holds no `vector.opcode.0x967.body`
////   or `vector.opcode.0x966.body`). The vectors below are packed by hand, field by field in the
////   reader's order and widths (`message_support.packed`), sharing no code with the codec under test.

import genesis_prime/data/message/account_currency_list.{AccountCurrencyList}
import genesis_prime/data/message/account_currency_set.{AccountCurrencySet}
import genesis_prime/data/message/account_currency_total.{AccountCurrencyTotal}
import genesis_prime/data/message/bit_stream
import support/message_support
import tools/owned_test

/// A total above 2^32, so the vectors pin the width of a total at 64 bits.
const above_32_bits = 5_000_000_000

pub fn a_0x967_frame_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(10_000)
  assert account_currency_set.message_id == 0x0967
    as "opcode.0x967: message 0x967 (2407)"
  message_support.assert_codec(
    name: "opcode.0x967: id 18 in 5 bits, a total above 2^32 and two bonus words of 0",
    body: message_support.packed([
      #(5, 18),
      #(64, above_32_bits),
      #(64, 0),
      #(64, 0),
    ]),
    value: AccountCurrencySet(
      account_currency_type_id: 18,
      total: above_32_bits,
      signature_bonus: 0,
      field_4: 0,
    ),
    encode: account_currency_set.encode,
    decode: account_currency_set.decode,
  )
  message_support.assert_codec(
    name: "opcode.0x967: the three words in the reader's order, the total, the Signature bonus, then the second bonus word",
    body: message_support.packed([#(5, 6), #(64, 11), #(64, 22), #(64, 33)]),
    value: AccountCurrencySet(
      account_currency_type_id: 6,
      total: 11,
      signature_bonus: 22,
      field_4: 33,
    ),
    encode: account_currency_set.encode,
    decode: account_currency_set.decode,
  )
  assert account_currency_set.encode(AccountCurrencySet(
      account_currency_type_id: 19,
      total: 1,
      signature_bonus: 0,
      field_4: 0,
    ))
    == Error(bit_stream.ValueAtOrAboveLimit(
      field: "account_currency_type_id",
      limit: 19,
      value: 19,
    ))
    as "opcode.0x967: an id above 18 writes outside the client's 19 totals, so it is never written"
  assert account_currency_set.decode(
      message_support.packed([#(5, 19), #(64, 1), #(64, 0), #(64, 0)]),
    )
    == Error(bit_stream.UnexpectedValue("account_currency_type_id", 19))
    as "opcode.0x967: a body that names an id above 18 is no message of this server"
}

pub fn a_0x966_frame_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(10_000)
  assert account_currency_list.message_id == 0x0966
    as "opcode.0x966: message 0x966 (2406)"
  message_support.assert_codec(
    name: "opcode.0x966: a count of 0 and no entry",
    body: message_support.packed([#(32, 0)]),
    value: AccountCurrencyList(entries: []),
    encode: account_currency_list.encode,
    decode: account_currency_list.decode,
  )
  message_support.assert_codec(
    name: "opcode.0x966: a count of 1, then an id in 5 bits and a total in 64",
    body: message_support.packed([#(32, 1), #(5, 6), #(64, 1)]),
    value: AccountCurrencyList(entries: [
      AccountCurrencyTotal(account_currency_type_id: 6, total: 1),
    ]),
    encode: account_currency_list.encode,
    decode: account_currency_list.decode,
  )
  message_support.assert_codec(
    name: "opcode.0x966: a count of 2, the entries in the order given, id 18 with a total above 2^32",
    body: message_support.packed([
      #(32, 2),
      #(5, 15),
      #(64, 100),
      #(5, 18),
      #(64, above_32_bits),
    ]),
    value: AccountCurrencyList(entries: [
      AccountCurrencyTotal(account_currency_type_id: 15, total: 100),
      AccountCurrencyTotal(account_currency_type_id: 18, total: above_32_bits),
    ]),
    encode: account_currency_list.encode,
    decode: account_currency_list.decode,
  )
  assert account_currency_list.encode(
      AccountCurrencyList(entries: [
        AccountCurrencyTotal(account_currency_type_id: 6, total: 1),
        AccountCurrencyTotal(account_currency_type_id: 19, total: 1),
      ]),
    )
    == Error(bit_stream.ValueAtOrAboveLimit(
      field: "account_currency_type_id",
      limit: 19,
      value: 19,
    ))
    as "opcode.0x966: an id above 18 writes outside the client's 19 totals, so it is never written"
}
