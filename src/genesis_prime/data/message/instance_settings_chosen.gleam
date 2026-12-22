//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0163 (instance_settings_chosen), client to server: the player
//// pressed Enter in the instance settings dialog; the client checks only that
//// the difficulty is 0 or 1, and can send a unit id of 0. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x163` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0163

/// The body of message 0x0163, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type InstanceSettingsChosen {
  InstanceSettingsChosen(
    unit_id: Int,
    difficulty: Int,
    prime_level: Int,
    flags: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: InstanceSettingsChosen,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_unsigned("difficulty", message.difficulty, 2)
  |> bit_stream.write_unsigned("prime_level", message.prime_level, 8)
  |> bit_stream.write_unsigned("flags", message.flags, 11)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(InstanceSettingsChosen, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(difficulty, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use #(prime_level, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  use #(flags, reader) <- result.try(bit_stream.read_unsigned(reader, 11))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(InstanceSettingsChosen(unit_id:, difficulty:, prime_level:, flags:))
}
