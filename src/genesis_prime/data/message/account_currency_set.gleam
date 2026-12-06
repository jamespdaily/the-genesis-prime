//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0967 (account_currency_set), server to client: one account
//// currency's new total (a total, not a change): the client stores it, and for
//// a greater total raises its own Currency loot event for the gain (new total
//// minus held), so no 0x00DD goes with it; the two bonus words only name a
//// Signature part and an essence part in that line, and 0 in both means none.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x967` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0967

/// The body of message 0x0967, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountCurrencySet {
  AccountCurrencySet(
    account_currency_type_id: Int,
    total: Int,
    signature_bonus: Int,
    /// Open: What does the second bonus word mean on its own? The client uses
    /// it only added to the Signature word, and 0 in both means no bonus text
    /// (opcode.0x967).
    /// Safe by `opcode.0x967`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_4: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AccountCurrencySet) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned_below(
    "account_currency_type_id",
    message.account_currency_type_id,
    5,
    19,
  )
  |> bit_stream.write_unsigned("total", message.total, 64)
  |> bit_stream.write_unsigned("signature_bonus", message.signature_bonus, 64)
  |> bit_stream.write_unsigned("field_4", message.field_4, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountCurrencySet, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(account_currency_type_id, reader) <- result.try(
    bit_stream.read_unsigned_below(reader, "account_currency_type_id", 5, 19),
  )
  use #(total, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(signature_bonus, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(field_4, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountCurrencySet(
    account_currency_type_id:,
    total:,
    signature_bonus:,
    field_4:,
  ))
}
