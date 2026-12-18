//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0833 (suggestion), client to server: the player's suggestion from
//// the slash command: the text as typed, empty when no argument was typed; the
//// client expects no answer and checks neither the text's length nor that it
//// is not empty. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x833` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0833

/// The body of message 0x0833, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type Suggestion {
  Suggestion(text: String)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: Suggestion) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_wide_text("text", message.text)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(Suggestion, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(text, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(Suggestion(text:))
}
