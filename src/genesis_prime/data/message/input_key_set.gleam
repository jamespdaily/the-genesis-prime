//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x056F (input_key_set), either direction: an input key set, the
//// player's key bindings: the server sends it as the answer to message 0x570,
//// and the client sends it to save its bindings; the bindings, then the key
//// set id, 0 for the account's set and the character's id for the character's
//// set. Its fields are listed in `schema.toml` with the client's evidence, and
//// the fact file's `opcode.0x56f` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/key_binding.{type KeyBinding}
import gleam/result

/// The message's number.
pub const message_id = 0x056F

/// The body of message 0x056F, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type InputKeySet {
  InputKeySet(bindings: List(KeyBinding), key_set_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: InputKeySet) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array("bindings", message.bindings, 32, key_binding.write)
  |> bit_stream.write_unsigned("key_set_id", message.key_set_id, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(InputKeySet, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(bindings, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    key_binding.read,
  ))
  use #(key_set_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(InputKeySet(bindings:, key_set_id:))
}
