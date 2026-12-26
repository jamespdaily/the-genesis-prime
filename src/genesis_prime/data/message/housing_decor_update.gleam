//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x050B (housing_decor_update), client to server: every change of
//// decor the player makes: the operation (0 buys, 1 changes, 2 destroys), a
//// 32-bit count, the decor, then one bit for each that says whether a colour
//// is paid with service tokens (opcode.0x50b). Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x50b` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/decor_entry.{type DecorEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x050B

/// The body of message 0x050B, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HousingDecorUpdate {
  HousingDecorUpdate(
    operation: Int,
    entries: List(DecorEntry),
    pay_with_tokens: List(Int),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: HousingDecorUpdate) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("operation", message.operation, 3)
  |> bit_stream.write_length("entry_count", message.entries, 32)
  |> bit_stream.write_array_like(
    "entries",
    message.entries,
    message.entries,
    decor_entry.write,
  )
  |> bit_stream.write_unsigned_array_like(
    "pay_with_tokens",
    message.pay_with_tokens,
    message.entries,
    1,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HousingDecorUpdate, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(operation, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(entry_count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(entries, reader) <- result.try(bit_stream.read_array_counted(
    reader,
    entry_count,
    decor_entry.read,
  ))
  use #(pay_with_tokens, reader) <- result.try(
    bit_stream.read_unsigned_array_like(reader, entries, 1),
  )
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HousingDecorUpdate(operation:, entries:, pay_with_tokens:))
}
