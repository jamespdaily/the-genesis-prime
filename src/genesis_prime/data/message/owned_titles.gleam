//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x018B (owned_titles), server to client: the character's owned
//// titles: a 32-bit count, then one entry for each; the client writes each
//// entry into its owned-title set, which the one prerequisite of type 288
//// reads, and raises the Lua event PlayerTitleUpdate. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x18b` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/owned_title_entry.{type OwnedTitleEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x018B

/// The body of message 0x018B, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type OwnedTitles {
  OwnedTitles(entries: List(OwnedTitleEntry))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: OwnedTitles) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "entries",
    message.entries,
    32,
    owned_title_entry.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(OwnedTitles, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entries, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    owned_title_entry.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(OwnedTitles(entries:))
}
