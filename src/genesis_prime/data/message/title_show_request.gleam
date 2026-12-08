//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x078E (title_show_request), client to server: the client asks to
//// show a title, 0 for no title: the client sends a nonzero title only when it
//// is in the player's owned list and held, and its Lua call sends 0 for nil,
//// for no player or for an unknown title; its sender sets no title locally
//// (read from the decompile, not run, opcode.0x189), and the client sets its
//// own active title only through 0x0189; its writer takes 14 bits, so every
//// title of 0 to 16383 can arrive. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x78e` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x078E

/// The body of message 0x078E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TitleShowRequest {
  TitleShowRequest(title_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TitleShowRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("title_id", message.title_id, 14)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TitleShowRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(title_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TitleShowRequest(title_id:))
}
