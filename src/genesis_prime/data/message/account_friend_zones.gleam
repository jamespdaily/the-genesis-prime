//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03A4 (account_friend_zones), server to client: the zones of
//// characters of account friends: the client stores each on the friend's
//// character. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x3a4` names the message.

import genesis_prime/data/message/account_friend_zone.{type AccountFriendZone}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03A4

/// The body of message 0x03A4, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountFriendZones {
  AccountFriendZones(zones: List(AccountFriendZone))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AccountFriendZones) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "zones",
    message.zones,
    16,
    account_friend_zone.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountFriendZones, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(zones, reader) <- result.try(bit_stream.read_array(
    reader,
    16,
    account_friend_zone.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountFriendZones(zones:))
}
