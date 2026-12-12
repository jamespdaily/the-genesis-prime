//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x01AD (loot_vacuum), client to server: the player asks to take
//// every loot in reach, with an empty body: the message names no loot and no
//// range (opcode.0x1ad). Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x1ad` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x01AD

/// The body of message 0x01AD, which is empty.
pub type LootVacuum {
  LootVacuum
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: LootVacuum) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(LootVacuum, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(LootVacuum)
}
