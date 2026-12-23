//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x084A (tradeskill_additive_add), client to server: the player adds
//// one additive to the current grid craft: the station unit id, the additive's
//// Item2 id and a catalyst's Item2 id, 0 for none; the additive is bought with
//// credits as it is added. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x84a` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x084A

/// The body of message 0x084A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillAdditiveAdd {
  TradeskillAdditiveAdd(
    station_unit_id: Int,
    additive_item2_id: Int,
    catalyst_item2_id: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TradeskillAdditiveAdd) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("station_unit_id", message.station_unit_id, 32)
  |> bit_stream.write_unsigned(
    "additive_item2_id",
    message.additive_item2_id,
    17,
  )
  |> bit_stream.write_unsigned(
    "catalyst_item2_id",
    message.catalyst_item2_id,
    18,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillAdditiveAdd, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(station_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(additive_item2_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    17,
  ))
  use #(catalyst_item2_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    18,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeskillAdditiveAdd(
    station_unit_id:,
    additive_item2_id:,
    catalyst_item2_id:,
  ))
}
