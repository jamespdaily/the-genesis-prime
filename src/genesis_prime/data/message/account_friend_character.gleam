//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one online character of an account friend.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x3a3` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type AccountFriendCharacter {
  AccountFriendCharacter(
    name: String,
    realm_id: Int,
    character_id: Int,
    class_id: Int,
    race_id: Int,
    path_id: Int,
    level: Int,
    world_zone_id: Int,
    faction_id: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: AccountFriendCharacter,
) -> Writer {
  writer
  |> bit_stream.write_wide_text("name", record.name)
  |> bit_stream.write_unsigned("realm_id", record.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", record.character_id, 64)
  |> bit_stream.write_unsigned("class_id", record.class_id, 14)
  |> bit_stream.write_unsigned("race_id", record.race_id, 14)
  |> bit_stream.write_unsigned("path_id", record.path_id, 32)
  |> bit_stream.write_unsigned("level", record.level, 32)
  |> bit_stream.write_unsigned("world_zone_id", record.world_zone_id, 15)
  |> bit_stream.write_unsigned("faction_id", record.faction_id, 14)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(AccountFriendCharacter, Reader), DecodeError) {
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(class_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(race_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(path_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(level, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(world_zone_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    15,
  ))
  use #(faction_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  Ok(#(
    AccountFriendCharacter(
      name:,
      realm_id:,
      character_id:,
      class_id:,
      race_id:,
      path_id:,
      level:,
      world_zone_id:,
      faction_id:,
    ),
    reader,
  ))
}
