//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03B1 (account_friend_last_online), server to client: an account
//// friend's last-online time: 0.0 shows the friend online, any other value
//// takes the friend offline and drops its characters. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3b1` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03B1

/// The body of message 0x03B1, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountFriendLastOnline {
  AccountFriendLastOnline(account_id: Int, days_since_online: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: AccountFriendLastOnline,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("account_id", message.account_id, 32)
  |> bit_stream.write_float32_bits(
    "days_since_online",
    message.days_since_online,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountFriendLastOnline, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(account_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(days_since_online, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountFriendLastOnline(account_id:, days_since_online:))
}
