//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04E1 (housing_plots), server to client: the plots of one
//// residence: the realm, the residence id, a 32-bit count and one record per
//// plot; with no residence of that realm and id the client only raises
//// HousingPlotsRecieved, on a first fill it makes one part per plot in message
//// order and shows its build stage, a later fill updates the plugs, and a
//// count of 0 on a first fill leaves no part, so the residence is never ready
//// (opcode.0x4e1). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x4e1` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/housing_plot.{type HousingPlot}
import gleam/result

/// The message's number.
pub const message_id = 0x04E1

/// The body of message 0x04E1, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HousingPlots {
  HousingPlots(realm: Int, residence_id: Int, plots: List(HousingPlot))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: HousingPlots) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm", message.realm, 14)
  |> bit_stream.write_unsigned("residence_id", message.residence_id, 64)
  |> bit_stream.write_array("plots", message.plots, 32, housing_plot.write)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HousingPlots, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(residence_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(plots, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    housing_plot.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HousingPlots(realm:, residence_id:, plots:))
}
