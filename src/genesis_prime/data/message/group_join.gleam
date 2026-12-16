//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0427 (group_join), server to client: the player joins a group: an
//// identity the client keeps and the whole group; the client makes the group
//// object, keeps its largest size and raises Group_Join. Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x427` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_info.{type GroupInfo}
import gleam/result

/// The message's number.
pub const message_id = 0x0427

/// The body of message 0x0427, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupJoin {
  GroupJoin(
    /// Open: Whose identity is this? The reader reads a realm id and a
    /// character id before the group and the handler's use of them was not
    /// traced.
    realm_id: Int,
    /// Open: Whose identity is this? The reader reads a realm id and a
    /// character id before the group and the handler's use of them was not
    /// traced.
    character_id: Int,
    group: GroupInfo,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupJoin) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> group_info.write(message.group)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupJoin, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(group, reader) <- result.try(group_info.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupJoin(realm_id:, character_id:, group:))
}
