//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03CA (friendship_online_changed), server to client: a friend came
//// online or went offline: the client marks the held entry of that identity
//// and asks a fresh 0x597, whose answer says which; an identity it does not
//// hold changes nothing. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x3ca` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03CA

/// The body of message 0x03CA, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipOnlineChanged {
  FriendshipOnlineChanged(
    realm_id: Int,
    character_id: Int,
    last_online_days: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: FriendshipOnlineChanged,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 16)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_float32_bits("last_online_days", message.last_online_days)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FriendshipOnlineChanged, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(last_online_days, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipOnlineChanged(realm_id:, character_id:, last_online_days:))
}
