//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x01C0 (chat_channel_members), server to client: the member list of
//// a chat channel the client holds: the names, then each one's flag word in
//// the same order, then a bit the client never reads. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x1c0` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x01C0

/// The body of message 0x01C0, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChatChannelMembers {
  ChatChannelMembers(
    channel_type: Int,
    channel_id: Int,
    names: List(String),
    member_flags: List(Int),
    /// Safe by `opcode.0x1c0`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    trailing_bit: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ChatChannelMembers) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("channel_type", message.channel_type, 13)
  |> bit_stream.write_unsigned("channel_id", message.channel_id, 64)
  |> bit_stream.write_wide_texts("names", message.names, 32)
  |> bit_stream.write_unsigned_array_like(
    "member_flags",
    message.member_flags,
    message.names,
    32,
  )
  |> bit_stream.write_unsigned("trailing_bit", message.trailing_bit, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ChatChannelMembers, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(channel_type, reader) <- result.try(bit_stream.read_unsigned(reader, 13))
  use #(channel_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(names, reader) <- result.try(bit_stream.read_wide_texts(reader, 32))
  use #(member_flags, reader) <- result.try(bit_stream.read_unsigned_array_like(
    reader,
    names,
    32,
  ))
  use #(trailing_bit, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ChatChannelMembers(
    channel_type:,
    channel_id:,
    names:,
    member_flags:,
    trailing_bit:,
  ))
}
