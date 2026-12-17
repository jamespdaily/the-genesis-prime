//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04C9 (guild_result_notice), server to client: the result of a
//// guild action: the guild's identity, a rank (the event gets it plus 1), a
//// name and the result; the handler raises the UI event GuildResult. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x4c9` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/guild_result.{type GuildResult}
import gleam/result

/// The message's number.
pub const message_id = 0x04C9

/// The body of message 0x04C9, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GuildResultNotice {
  GuildResultNotice(
    realm_id: Int,
    guild_id: Int,
    rank_index: Int,
    name: String,
    result: GuildResult,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GuildResultNotice) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("guild_id", message.guild_id, 64)
  |> bit_stream.write_unsigned("rank_index", message.rank_index, 32)
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.write_unsigned(
    "result",
    guild_result.to_value(message.result),
    8,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GuildResultNotice, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(rank_index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  let result = guild_result.from_value(result)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GuildResultNotice(realm_id:, guild_id:, rank_index:, name:, result:))
}
