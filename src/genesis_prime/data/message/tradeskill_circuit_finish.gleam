//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x084F (tradeskill_circuit_finish), client to server: the player
//// finishes the current circuit craft: the client has started its own cast of
//// the craft spell and names its id for the cast, the station unit id, the
//// TradeskillSchematic2 id, the property word (byte i holds the property of
//// ItemStat entry i plus 1), the power core's Item2 id (0 for none), the step
//// of the Assault and Support split and five charges, one for each entry, read
//// signed. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x84f` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x084F

/// The body of message 0x084F, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillCircuitFinish {
  TradeskillCircuitFinish(
    client_cast_id: Int,
    station_unit_id: Int,
    schematic_id: Int,
    property_word: Int,
    core_item2_id: Int,
    split_step: Int,
    charges: List(Int),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: TradeskillCircuitFinish,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("client_cast_id", message.client_cast_id, 32)
  |> bit_stream.write_unsigned("station_unit_id", message.station_unit_id, 32)
  |> bit_stream.write_unsigned("schematic_id", message.schematic_id, 32)
  |> bit_stream.write_unsigned("property_word", message.property_word, 64)
  |> bit_stream.write_unsigned("core_item2_id", message.core_item2_id, 18)
  |> bit_stream.write_unsigned("split_step", message.split_step, 32)
  |> bit_stream.write_unsigned_array("charges", message.charges, 3, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillCircuitFinish, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(client_cast_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(station_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(schematic_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(property_word, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(core_item2_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    18,
  ))
  use #(split_step, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(charges, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    3,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeskillCircuitFinish(
    client_cast_id:,
    station_unit_id:,
    schematic_id:,
    property_word:,
    core_item2_id:,
    split_step:,
    charges:,
  ))
}
