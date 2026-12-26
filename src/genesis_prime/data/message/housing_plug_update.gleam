//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0510 (housing_plug_update), client to server: a change of a
//// plot's plug: the residence, the plot's HousingPlotInfo id, the plug, the
//// facing, 32 bits the client leaves 0, the operation (1 places or replaces, 2
//// removes, 4 pays into a plug) and five contributions of 20 bytes, whose
//// first four are each cost row's price (opcode.0x510). Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x510` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0510

/// The body of message 0x0510, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HousingPlugUpdate {
  HousingPlugUpdate(
    residence_realm: Int,
    residence_id: Int,
    plot_info_id: Int,
    plug_item_id: Int,
    plug_facing: Int,
    unused: Int,
    operation: Int,
    contribution_0: BitArray,
    contribution_1: BitArray,
    contribution_2: BitArray,
    contribution_3: BitArray,
    contribution_4: BitArray,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: HousingPlugUpdate) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("residence_realm", message.residence_realm, 14)
  |> bit_stream.write_unsigned("residence_id", message.residence_id, 64)
  |> bit_stream.write_unsigned("plot_info_id", message.plot_info_id, 32)
  |> bit_stream.write_unsigned("plug_item_id", message.plug_item_id, 32)
  |> bit_stream.write_unsigned("plug_facing", message.plug_facing, 32)
  |> bit_stream.write_unsigned("unused", message.unused, 32)
  |> bit_stream.write_unsigned("operation", message.operation, 8)
  |> bit_stream.write_raw_bytes("contribution_0", message.contribution_0, 20)
  |> bit_stream.write_raw_bytes("contribution_1", message.contribution_1, 20)
  |> bit_stream.write_raw_bytes("contribution_2", message.contribution_2, 20)
  |> bit_stream.write_raw_bytes("contribution_3", message.contribution_3, 20)
  |> bit_stream.write_raw_bytes("contribution_4", message.contribution_4, 20)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HousingPlugUpdate, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(residence_realm, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(residence_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(plot_info_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(plug_item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(plug_facing, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(unused, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(operation, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  use #(contribution_0, reader) <- result.try(bit_stream.read_raw_bytes(
    reader,
    20,
  ))
  use #(contribution_1, reader) <- result.try(bit_stream.read_raw_bytes(
    reader,
    20,
  ))
  use #(contribution_2, reader) <- result.try(bit_stream.read_raw_bytes(
    reader,
    20,
  ))
  use #(contribution_3, reader) <- result.try(bit_stream.read_raw_bytes(
    reader,
    20,
  ))
  use #(contribution_4, reader) <- result.try(bit_stream.read_raw_bytes(
    reader,
    20,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HousingPlugUpdate(
    residence_realm:,
    residence_id:,
    plot_info_id:,
    plug_item_id:,
    plug_facing:,
    unused:,
    operation:,
    contribution_0:,
    contribution_1:,
    contribution_2:,
    contribution_3:,
    contribution_4:,
  ))
}
