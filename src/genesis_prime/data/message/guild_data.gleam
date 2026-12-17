//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a guild's data as the client keeps it: id,
//// name, flags, type, ten ranks (slots with an empty name and permissions 0x1
//// are unused), standard, member and online counts, influence, money, war
//// coins, ten bank tab names, perks, message of the day, info message, queue
//// state, the guild's PvP wins, losses, draws and rating and creation date.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `0x140090840` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/guild_perk.{type GuildPerk}
import genesis_prime/data/message/guild_rank.{type GuildRank}
import genesis_prime/data/message/guild_standard.{type GuildStandard}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GuildData {
  GuildData(
    guild_id: Int,
    name: String,
    flags: Int,
    guild_type: Int,
    rank_1: GuildRank,
    rank_2: GuildRank,
    rank_3: GuildRank,
    rank_4: GuildRank,
    rank_5: GuildRank,
    rank_6: GuildRank,
    rank_7: GuildRank,
    rank_8: GuildRank,
    rank_9: GuildRank,
    rank_10: GuildRank,
    standard: GuildStandard,
    member_count: Int,
    online_count: Int,
    influence: Int,
    bonus_influence_remaining: Int,
    money: Int,
    war_coins: Int,
    bank_tab_count: Int,
    bank_tab_name_1: String,
    bank_tab_name_2: String,
    bank_tab_name_3: String,
    bank_tab_name_4: String,
    bank_tab_name_5: String,
    bank_tab_name_6: String,
    bank_tab_name_7: String,
    bank_tab_name_8: String,
    bank_tab_name_9: String,
    bank_tab_name_10: String,
    /// Open: What do the two 64-bit values mean? The client keeps them at guild
    /// offsets 0x210 and 0x218 and no use was traced (0x140090840).
    field_33: BitArray,
    perks: List(GuildPerk),
    message_of_the_day: String,
    info_message: String,
    queue_state: Int,
    pvp_wins: Int,
    pvp_losses: Int,
    pvp_draws: Int,
    pvp_rating: Int,
    /// Open: What do the last two of the six 32-bit values mean? The client's
    /// guild copy keeps the first four (wins, losses, draws and rating) and
    /// copies neither of these, and no other reader of them was found
    /// (0x140090790).
    field_42: BitArray,
    creation_date_days: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GuildData) -> Writer {
  writer
  |> bit_stream.write_unsigned("guild_id", record.guild_id, 64)
  |> bit_stream.write_wide_text("name", record.name)
  |> bit_stream.write_unsigned("flags", record.flags, 32)
  |> bit_stream.write_unsigned("guild_type", record.guild_type, 4)
  |> guild_rank.write(record.rank_1)
  |> guild_rank.write(record.rank_2)
  |> guild_rank.write(record.rank_3)
  |> guild_rank.write(record.rank_4)
  |> guild_rank.write(record.rank_5)
  |> guild_rank.write(record.rank_6)
  |> guild_rank.write(record.rank_7)
  |> guild_rank.write(record.rank_8)
  |> guild_rank.write(record.rank_9)
  |> guild_rank.write(record.rank_10)
  |> guild_standard.write(record.standard)
  |> bit_stream.write_unsigned("member_count", record.member_count, 32)
  |> bit_stream.write_unsigned("online_count", record.online_count, 32)
  |> bit_stream.write_unsigned("influence", record.influence, 32)
  |> bit_stream.write_unsigned(
    "bonus_influence_remaining",
    record.bonus_influence_remaining,
    32,
  )
  |> bit_stream.write_unsigned("money", record.money, 64)
  |> bit_stream.write_unsigned("war_coins", record.war_coins, 32)
  |> bit_stream.write_unsigned("bank_tab_count", record.bank_tab_count, 32)
  |> bit_stream.write_wide_text("bank_tab_name_1", record.bank_tab_name_1)
  |> bit_stream.write_wide_text("bank_tab_name_2", record.bank_tab_name_2)
  |> bit_stream.write_wide_text("bank_tab_name_3", record.bank_tab_name_3)
  |> bit_stream.write_wide_text("bank_tab_name_4", record.bank_tab_name_4)
  |> bit_stream.write_wide_text("bank_tab_name_5", record.bank_tab_name_5)
  |> bit_stream.write_wide_text("bank_tab_name_6", record.bank_tab_name_6)
  |> bit_stream.write_wide_text("bank_tab_name_7", record.bank_tab_name_7)
  |> bit_stream.write_wide_text("bank_tab_name_8", record.bank_tab_name_8)
  |> bit_stream.write_wide_text("bank_tab_name_9", record.bank_tab_name_9)
  |> bit_stream.write_wide_text("bank_tab_name_10", record.bank_tab_name_10)
  |> bit_stream.write_raw_bytes("field_33", record.field_33, 16)
  |> bit_stream.write_array("perks", record.perks, 32, guild_perk.write)
  |> bit_stream.write_wide_text("message_of_the_day", record.message_of_the_day)
  |> bit_stream.write_wide_text("info_message", record.info_message)
  |> bit_stream.write_unsigned("queue_state", record.queue_state, 3)
  |> bit_stream.write_unsigned("pvp_wins", record.pvp_wins, 32)
  |> bit_stream.write_unsigned("pvp_losses", record.pvp_losses, 32)
  |> bit_stream.write_unsigned("pvp_draws", record.pvp_draws, 32)
  |> bit_stream.write_unsigned("pvp_rating", record.pvp_rating, 32)
  |> bit_stream.write_raw_bytes("field_42", record.field_42, 8)
  |> bit_stream.write_float32_bits(
    "creation_date_days",
    record.creation_date_days,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GuildData, Reader), DecodeError) {
  use #(guild_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(flags, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(guild_type, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(rank_1, reader) <- result.try(guild_rank.read(reader))
  use #(rank_2, reader) <- result.try(guild_rank.read(reader))
  use #(rank_3, reader) <- result.try(guild_rank.read(reader))
  use #(rank_4, reader) <- result.try(guild_rank.read(reader))
  use #(rank_5, reader) <- result.try(guild_rank.read(reader))
  use #(rank_6, reader) <- result.try(guild_rank.read(reader))
  use #(rank_7, reader) <- result.try(guild_rank.read(reader))
  use #(rank_8, reader) <- result.try(guild_rank.read(reader))
  use #(rank_9, reader) <- result.try(guild_rank.read(reader))
  use #(rank_10, reader) <- result.try(guild_rank.read(reader))
  use #(standard, reader) <- result.try(guild_standard.read(reader))
  use #(member_count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(online_count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(influence, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(bonus_influence_remaining, reader) <- result.try(
    bit_stream.read_unsigned(reader, 32),
  )
  use #(money, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(war_coins, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(bank_tab_count, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(bank_tab_name_1, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(bank_tab_name_2, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(bank_tab_name_3, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(bank_tab_name_4, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(bank_tab_name_5, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(bank_tab_name_6, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(bank_tab_name_7, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(bank_tab_name_8, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(bank_tab_name_9, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(bank_tab_name_10, reader) <- result.try(bit_stream.read_wide_text(
    reader,
  ))
  use #(field_33, reader) <- result.try(bit_stream.read_raw_bytes(reader, 16))
  use #(perks, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    guild_perk.read,
  ))
  use #(message_of_the_day, reader) <- result.try(bit_stream.read_wide_text(
    reader,
  ))
  use #(info_message, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(queue_state, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(pvp_wins, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(pvp_losses, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(pvp_draws, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(pvp_rating, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_42, reader) <- result.try(bit_stream.read_raw_bytes(reader, 8))
  use #(creation_date_days, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  Ok(#(
    GuildData(
      guild_id:,
      name:,
      flags:,
      guild_type:,
      rank_1:,
      rank_2:,
      rank_3:,
      rank_4:,
      rank_5:,
      rank_6:,
      rank_7:,
      rank_8:,
      rank_9:,
      rank_10:,
      standard:,
      member_count:,
      online_count:,
      influence:,
      bonus_influence_remaining:,
      money:,
      war_coins:,
      bank_tab_count:,
      bank_tab_name_1:,
      bank_tab_name_2:,
      bank_tab_name_3:,
      bank_tab_name_4:,
      bank_tab_name_5:,
      bank_tab_name_6:,
      bank_tab_name_7:,
      bank_tab_name_8:,
      bank_tab_name_9:,
      bank_tab_name_10:,
      field_33:,
      perks:,
      message_of_the_day:,
      info_message:,
      queue_state:,
      pvp_wins:,
      pvp_losses:,
      pvp_draws:,
      pvp_rating:,
      field_42:,
      creation_date_days:,
    ),
    reader,
  ))
}
