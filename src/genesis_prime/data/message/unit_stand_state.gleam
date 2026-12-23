//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x093C (unit_stand_state), server to client: a unit's stand state
//// changes: the unit's id, the state, which the client refuses above 13, and
//// the Emotes id it keeps beside the state, 0 for none; the client does
//// nothing for an unknown unit or an unchanged pair, and a door's prop opens
//// or closes by the state. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x93c` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x093C

/// The body of message 0x093C, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type UnitStandState {
  UnitStandState(unit_id: Int, stand_state: Int, emote_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: UnitStandState) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_unsigned("stand_state", message.stand_state, 4)
  |> bit_stream.write_unsigned("emote_id", message.emote_id, 14)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(UnitStandState, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(stand_state, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(emote_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(UnitStandState(unit_id:, stand_state:, emote_id:))
}
