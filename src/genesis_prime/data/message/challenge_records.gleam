//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00C7 (challenge_records), server to client: the player's
//// challenge records: the client replaces or adds each record, lists in the
//// Challenge log the ones whose unlocked or active flag is set and have a
//// Challenge row, and makes an active one its type's active challenge; it is
//// the only message that adds a challenge to the client's list. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0xc7` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/challenge_record.{type ChallengeRecord}
import gleam/result

/// The message's number.
pub const message_id = 0x00C7

/// The body of message 0x00C7, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChallengeRecords {
  ChallengeRecords(records: List(ChallengeRecord))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ChallengeRecords) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "records",
    message.records,
    32,
    challenge_record.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ChallengeRecords, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(records, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    challenge_record.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ChallengeRecords(records:))
}
