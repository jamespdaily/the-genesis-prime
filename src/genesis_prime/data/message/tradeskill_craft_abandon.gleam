//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x084D (tradeskill_craft_abandon), client to server: the player
//// abandons the current craft, with an empty body; the client clears its craft
//// only when the server answers. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x84d` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x084D

/// The body of message 0x084D, which is empty.
pub type TradeskillCraftAbandon {
  TradeskillCraftAbandon
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  _message: TradeskillCraftAbandon,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillCraftAbandon, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(TradeskillCraftAbandon)
}
