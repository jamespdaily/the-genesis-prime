//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0571 (input_key_set_select), client to server: the client selects
//// which input key set it uses: 3 for the account's set and 4 for the
//// character's (GameLib.CodeEnumInputSets); the client sends whatever number
//// its Lua passes, and its stock window passes only those two. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x571` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0571

/// The body of message 0x0571, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type InputKeySetSelect {
  InputKeySetSelect(kind: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: InputKeySetSelect) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("kind", message.kind, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(InputKeySetSelect, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(kind, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(InputKeySetSelect(kind:))
}
