//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00C9 (residence_privacy_request), client to server: the player
//// sets the privacy of its own home, from any map; the message names no
//// residence (opcode.0xc9). Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0xc9` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel,
}
import gleam/result

/// The message's number.
pub const message_id = 0x00C9

/// The body of message 0x00C9, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ResidencePrivacyRequest {
  ResidencePrivacyRequest(level: ResidencePrivacyLevel)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: ResidencePrivacyRequest,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "level",
    residence_privacy_level.to_value(message.level),
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ResidencePrivacyRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(level, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  let level = residence_privacy_level.from_value(level)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ResidencePrivacyRequest(level:))
}
