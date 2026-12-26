//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04DE (housing_decor), server to client: decor of one residence: a
//// 32-bit count, the number of messages that follow with more, then the decor;
//// a remaining above 0 holds the loading screen, and a count of 0 must not be
//// sent (opcode.0x4de.count_zero). Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x4de` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/decor_entry.{type DecorEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x04DE

/// The body of message 0x04DE, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HousingDecor {
  HousingDecor(messages_remaining: Int, decor: List(DecorEntry))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: HousingDecor) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_length("decor_count", message.decor, 32)
  |> bit_stream.write_unsigned(
    "messages_remaining",
    message.messages_remaining,
    32,
  )
  |> bit_stream.write_array_like(
    "decor",
    message.decor,
    message.decor,
    decor_entry.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HousingDecor, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(decor_count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(messages_remaining, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(decor, reader) <- result.try(bit_stream.read_array_counted(
    reader,
    decor_count,
    decor_entry.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HousingDecor(messages_remaining:, decor:))
}
