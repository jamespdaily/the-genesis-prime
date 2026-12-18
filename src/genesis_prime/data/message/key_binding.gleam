//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one input action's binding in a key set:
//// the InputAction id, then twelve 32-bit values, the device, the key code and
//// the modifier of each of the action's three inputs, and three values the
//// client writes as 0 and never reads. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x56f` names the
//// record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type KeyBinding {
  KeyBinding(
    action_id: Int,
    device_1: Int,
    device_2: Int,
    device_3: Int,
    code_1: Int,
    code_2: Int,
    code_3: Int,
    modifier_1: Int,
    modifier_2: Int,
    modifier_3: Int,
    unread_10: Int,
    unread_11: Int,
    unread_12: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: KeyBinding) -> Writer {
  writer
  |> bit_stream.write_unsigned("action_id", record.action_id, 14)
  |> bit_stream.write_unsigned("device_1", record.device_1, 32)
  |> bit_stream.write_unsigned("device_2", record.device_2, 32)
  |> bit_stream.write_unsigned("device_3", record.device_3, 32)
  |> bit_stream.write_unsigned("code_1", record.code_1, 32)
  |> bit_stream.write_unsigned("code_2", record.code_2, 32)
  |> bit_stream.write_unsigned("code_3", record.code_3, 32)
  |> bit_stream.write_unsigned("modifier_1", record.modifier_1, 32)
  |> bit_stream.write_unsigned("modifier_2", record.modifier_2, 32)
  |> bit_stream.write_unsigned("modifier_3", record.modifier_3, 32)
  |> bit_stream.write_unsigned("unread_10", record.unread_10, 32)
  |> bit_stream.write_unsigned("unread_11", record.unread_11, 32)
  |> bit_stream.write_unsigned("unread_12", record.unread_12, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(KeyBinding, Reader), DecodeError) {
  use #(action_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(device_1, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(device_2, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(device_3, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(code_1, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(code_2, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(code_3, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(modifier_1, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(modifier_2, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(modifier_3, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(unread_10, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(unread_11, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(unread_12, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    KeyBinding(
      action_id:,
      device_1:,
      device_2:,
      device_3:,
      code_1:,
      code_2:,
      code_3:,
      modifier_1:,
      modifier_2:,
      modifier_3:,
      unread_10:,
      unread_11:,
      unread_12:,
    ),
    reader,
  ))
}
