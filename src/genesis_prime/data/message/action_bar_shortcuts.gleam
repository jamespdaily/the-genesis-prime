//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x016C (action_bar_shortcuts), server to client: put an
//// ActionBarShortcutSet on an action bar: the client fills the bar's 12 slots
//// from the set's row, and a set id of 0 empties them (opcode.0x16c). Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x16c` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x016C

/// The body of message 0x016C, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ActionBarShortcuts {
  ActionBarShortcuts(bar: Int, shortcut_set_id: Int, value: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ActionBarShortcuts) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("bar", message.bar, 4)
  |> bit_stream.write_unsigned("shortcut_set_id", message.shortcut_set_id, 14)
  |> bit_stream.write_unsigned("value", message.value, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ActionBarShortcuts, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(bar, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(shortcut_set_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(value, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ActionBarShortcuts(bar:, shortcut_set_id:, value:))
}
