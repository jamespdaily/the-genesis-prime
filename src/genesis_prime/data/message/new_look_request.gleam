//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0144 (new_look_request), client to server: the client buys a new
//// look at a stylist: the race, the sex, the whole look as its labels and
//// their values, the bone values and whether to pay in service tokens. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x144` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0144

/// The body of message 0x0144, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type NewLookRequest {
  NewLookRequest(
    race_id: Int,
    sex: Int,
    customisation_labels: List(Int),
    customisation_values: List(Int),
    bone_values: List(Int),
    service_token: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: NewLookRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("race_id", message.race_id, 5)
  |> bit_stream.write_unsigned("sex", message.sex, 2)
  |> bit_stream.write_unsigned_array(
    "customisation_labels",
    message.customisation_labels,
    32,
    32,
  )
  |> bit_stream.write_unsigned_array_like(
    "customisation_values",
    message.customisation_values,
    message.customisation_labels,
    32,
  )
  |> bit_stream.write_float32_array("bone_values", message.bone_values, 32)
  |> bit_stream.write_unsigned("service_token", message.service_token, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(NewLookRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(race_id, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  use #(sex, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use #(customisation_labels, reader) <- result.try(
    bit_stream.read_unsigned_array(reader, 32, 32),
  )
  use #(customisation_values, reader) <- result.try(
    bit_stream.read_unsigned_array_like(reader, customisation_labels, 32),
  )
  use #(bone_values, reader) <- result.try(bit_stream.read_float32_array(
    reader,
    32,
  ))
  use #(service_token, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(NewLookRequest(
    race_id:,
    sex:,
    customisation_labels:,
    customisation_values:,
    bone_values:,
    service_token:,
  ))
}
