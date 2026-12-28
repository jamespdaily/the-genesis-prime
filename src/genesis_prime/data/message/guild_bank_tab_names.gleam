//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0479 (guild_bank_tab_names), server to client: the names of a
//// guild's bank tabs, ten texts in the order of the tabs; the client stores
//// those of the tabs it has and raises GuildBankTabRename. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x479` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0479

/// The body of message 0x0479, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildBankTabNames {
  GuildBankTabNames(
    realm_id: Int,
    guild_id: Int,
    name_1: String,
    name_2: String,
    name_3: String,
    name_4: String,
    name_5: String,
    name_6: String,
    name_7: String,
    name_8: String,
    name_9: String,
    name_10: String,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildBankTabNames) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_wide_text("name_1", message.name_1)
  |> bit_stream.write_wide_text("name_2", message.name_2)
  |> bit_stream.write_wide_text("name_3", message.name_3)
  |> bit_stream.write_wide_text("name_4", message.name_4)
  |> bit_stream.write_wide_text("name_5", message.name_5)
  |> bit_stream.write_wide_text("name_6", message.name_6)
  |> bit_stream.write_wide_text("name_7", message.name_7)
  |> bit_stream.write_wide_text("name_8", message.name_8)
  |> bit_stream.write_wide_text("name_9", message.name_9)
  |> bit_stream.write_wide_text("name_10", message.name_10)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildBankTabNames, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(name_1, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(name_2, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(name_3, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(name_4, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(name_5, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(name_6, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(name_7, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(name_8, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(name_9, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(name_10, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildBankTabNames(
    realm_id:,
    guild_id:,
    name_1:,
    name_2:,
    name_3:,
    name_4:,
    name_5:,
    name_6:,
    name_7:,
    name_8:,
    name_9:,
    name_10:,
  ))
}
