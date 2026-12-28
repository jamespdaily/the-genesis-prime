//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00D9 (costume_list), server to client: the player's costumes,
//// each kept as message 0xd8 keeps one. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0xd9` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/costume_entry.{type CostumeEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x00D9

/// The body of message 0x00D9, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CostumeList {
  CostumeList(costumes: List(CostumeEntry))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CostumeList) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "costumes",
    message.costumes,
    32,
    costume_entry.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CostumeList, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(costumes, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    costume_entry.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CostumeList(costumes:))
}
