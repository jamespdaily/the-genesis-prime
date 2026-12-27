//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0531 (visit_home_request), client to server: asks to visit a
//// home: a 64-bit value every sender leaves 0, then four targets of which a
//// sender fills one, a character identity, a character name, a community
//// identity and a community name (opcode.0x531). Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x531` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0531

/// The body of message 0x0531, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type VisitHomeRequest {
  VisitHomeRequest(
    unused: Int,
    character_realm: Int,
    character_id: Int,
    character_name: String,
    community_realm: Int,
    community_id: Int,
    community_name: String,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: VisitHomeRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unused", message.unused, 64)
  |> bit_stream.write_unsigned("character_realm", message.character_realm, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_wide_text("character_name", message.character_name)
  |> bit_stream.write_unsigned("community_realm", message.community_realm, 14)
  |> bit_stream.write_unsigned("community_id", message.community_id, 64)
  |> bit_stream.write_wide_text("community_name", message.community_name)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(VisitHomeRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unused, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(character_realm, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(character_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(community_realm, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(community_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(community_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(VisitHomeRequest(
    unused:,
    character_realm:,
    character_id:,
    character_name:,
    community_realm:,
    community_id:,
    community_name:,
  ))
}
