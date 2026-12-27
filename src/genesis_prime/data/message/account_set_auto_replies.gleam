//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03B7 (account_set_auto_replies), client to server: the client
//// sets the two automatic replies, each after text rule 7: the away text and
//// the busy text. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x3b7` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03B7

/// The body of message 0x03B7, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountSetAutoReplies {
  AccountSetAutoReplies(away_reply: String, busy_reply: String)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AccountSetAutoReplies) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_wide_text("away_reply", message.away_reply)
  |> bit_stream.write_wide_text("busy_reply", message.busy_reply)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountSetAutoReplies, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(away_reply, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(busy_reply, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountSetAutoReplies(away_reply:, busy_reply:))
}
