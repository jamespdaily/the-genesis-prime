//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00E3 (client_default_attack), client to server: the client's
//// click on the auto attack: one bit, 1 for the key going down; the sender
//// (0x140397850) sends it once per click, with no release message and no
//// repeat, and makes no pending cast, so no 0x7fd is expected for it. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0xe3` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00E3

/// The body of message 0x00E3, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ClientDefaultAttack {
  ClientDefaultAttack(button_pressed: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ClientDefaultAttack) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("button_pressed", message.button_pressed, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ClientDefaultAttack, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(button_pressed, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ClientDefaultAttack(button_pressed:))
}
