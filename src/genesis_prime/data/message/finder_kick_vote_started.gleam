//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0614 (finder_kick_vote_started), server to client: a vote to kick
//// starts: who started it and whom it is about. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x614` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0614

/// The body of message 0x0614, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FinderKickVoteStarted {
  FinderKickVoteStarted(
    starter_realm_id: Int,
    starter_character_id: Int,
    target_realm_id: Int,
    target_character_id: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FinderKickVoteStarted) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("starter_realm_id", message.starter_realm_id, 14)
  |> bit_stream.write_unsigned(
    "starter_character_id",
    message.starter_character_id,
    64,
  )
  |> bit_stream.write_unsigned("target_realm_id", message.target_realm_id, 14)
  |> bit_stream.write_unsigned(
    "target_character_id",
    message.target_character_id,
    64,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderKickVoteStarted, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(starter_realm_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(starter_character_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(target_realm_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(target_character_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FinderKickVoteStarted(
    starter_realm_id:,
    starter_character_id:,
    target_realm_id:,
    target_character_id:,
  ))
}
