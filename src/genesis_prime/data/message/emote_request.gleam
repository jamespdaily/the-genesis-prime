//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x037E (emote_request), client to server: the player plays or ends
//// an emote: the Emotes row (0 ends it), the random seed, the target unit,
//// whether it has a target and whether it is silent; the client sends every
//// field 0 to end an emote it started, and sends a sit emote 366 to 370 after
//// it sits. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x37e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x037E

/// The body of message 0x037E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type EmoteRequest {
  EmoteRequest(
    emote_id: Int,
    seed: Int,
    target_unit_id: Int,
    has_target: Int,
    silent: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: EmoteRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("emote_id", message.emote_id, 14)
  |> bit_stream.write_unsigned("seed", message.seed, 32)
  |> bit_stream.write_unsigned("target_unit_id", message.target_unit_id, 32)
  |> bit_stream.write_unsigned("has_target", message.has_target, 1)
  |> bit_stream.write_unsigned("silent", message.silent, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(EmoteRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(emote_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(seed, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(target_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(has_target, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(silent, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(EmoteRequest(emote_id:, seed:, target_unit_id:, has_target:, silent:))
}
