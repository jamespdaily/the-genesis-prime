//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05D3 (finder_disband_vote_start), client to server: a vote to
//// disband the match starts; an empty body. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x5d3` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x05D3

/// The body of message 0x05D3, which is empty.
pub type FinderDisbandVoteStart {
  FinderDisbandVoteStart
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  _message: FinderDisbandVoteStart,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderDisbandVoteStart, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(FinderDisbandVoteStart)
}
