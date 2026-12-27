//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one entry of the 0x03A4 list: the
//// friendship, the character and the zone it is in. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3a4` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type AccountFriendZone {
  AccountFriendZone(
    friendship_id: Int,
    realm_id: Int,
    character_id: Int,
    world_zone_id: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: AccountFriendZone,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("friendship_id", record.friendship_id, 64)
  |> bit_stream.write_unsigned("realm_id", record.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", record.character_id, 64)
  |> bit_stream.write_unsigned("world_zone_id", record.world_zone_id, 15)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(AccountFriendZone, Reader), DecodeError) {
  use #(friendship_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(world_zone_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    15,
  ))
  Ok(#(
    AccountFriendZone(friendship_id:, realm_id:, character_id:, world_zone_id:),
    reader,
  ))
}
