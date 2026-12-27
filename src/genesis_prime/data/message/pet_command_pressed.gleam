//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0073 (pet_command_pressed), client to server: a press of a pet
//// command button on an action bar: the bar, then the slot on it, 0 to 11; the
//// command is not sent, the server reads it from the set it put on the bar.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x73` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0073

/// The body of message 0x0073, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PetCommandPressed {
  PetCommandPressed(bar: Int, slot: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PetCommandPressed) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("bar", message.bar, 32)
  |> bit_stream.write_unsigned("slot", message.slot, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PetCommandPressed, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(bar, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(slot, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PetCommandPressed(bar:, slot:))
}
