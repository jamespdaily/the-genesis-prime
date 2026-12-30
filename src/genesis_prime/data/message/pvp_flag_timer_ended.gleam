//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x013D (pvp_flag_timer_ended), server to client: the PvP flag no
//// longer goes off: the client ends the time shown; its body is empty. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x13d` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x013D

/// The body of message 0x013D, which is empty.
pub type PvpFlagTimerEnded {
  PvpFlagTimerEnded
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: PvpFlagTimerEnded) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PvpFlagTimerEnded, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(PvpFlagTimerEnded)
}
