//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0466 (group_member_stats), server to client: one group member's
//// changing values, which the client shows for a member it has no unit for: it
//// writes them into the member it holds, so a character that is not in the
//// group it names crashes the client (0x140607490). Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x466` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_stat.{type GroupStat}
import gleam/result

/// The message's number.
pub const message_id = 0x0466

/// The body of message 0x0466, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupMemberStats {
  GroupMemberStats(
    group_id: Int,
    realm_id: Int,
    character_id: Int,
    level: Int,
    effective_level: Int,
    group_finder_mask: Int,
    /// Open: What is the half float after the group finder mask? The client
    /// keeps it with the member and no reader of the kept value was found
    /// (opcode.0x466).
    unnamed_value: Int,
    /// Open: What are the five stat entries? The client keeps them with the
    /// member and no reader of the kept values was found (opcode.0x466).
    stat_1: GroupStat,
    /// Open: What are the five stat entries? The client keeps them with the
    /// member and no reader of the kept values was found (opcode.0x466).
    stat_2: GroupStat,
    /// Open: What are the five stat entries? The client keeps them with the
    /// member and no reader of the kept values was found (opcode.0x466).
    stat_3: GroupStat,
    /// Open: What are the five stat entries? The client keeps them with the
    /// member and no reader of the kept values was found (opcode.0x466).
    stat_4: GroupStat,
    /// Open: What are the five stat entries? The client keeps them with the
    /// member and no reader of the kept values was found (opcode.0x466).
    stat_5: GroupStat,
    max_health: Int,
    health: Int,
    shield: Int,
    max_shield: Int,
    interrupt_armor: Int,
    max_interrupt_armor: Int,
    absorption: Int,
    max_absorption: Int,
    mana: Int,
    max_mana: Int,
    healing_absorb: Int,
    max_healing_absorb: Int,
    phases_in: Int,
    phases_seen: Int,
    path: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupMemberStats) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("group_id", message.group_id, 64)
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_unsigned("level", message.level, 7)
  |> bit_stream.write_unsigned("effective_level", message.effective_level, 7)
  |> bit_stream.write_unsigned(
    "group_finder_mask",
    message.group_finder_mask,
    17,
  )
  |> bit_stream.write_unsigned("unnamed_value", message.unnamed_value, 16)
  |> group_stat.write(message.stat_1)
  |> group_stat.write(message.stat_2)
  |> group_stat.write(message.stat_3)
  |> group_stat.write(message.stat_4)
  |> group_stat.write(message.stat_5)
  |> bit_stream.write_unsigned("max_health", message.max_health, 16)
  |> bit_stream.write_unsigned("health", message.health, 16)
  |> bit_stream.write_unsigned("shield", message.shield, 16)
  |> bit_stream.write_unsigned("max_shield", message.max_shield, 16)
  |> bit_stream.write_unsigned("interrupt_armor", message.interrupt_armor, 16)
  |> bit_stream.write_unsigned(
    "max_interrupt_armor",
    message.max_interrupt_armor,
    16,
  )
  |> bit_stream.write_unsigned("absorption", message.absorption, 16)
  |> bit_stream.write_unsigned("max_absorption", message.max_absorption, 16)
  |> bit_stream.write_unsigned("mana", message.mana, 16)
  |> bit_stream.write_unsigned("max_mana", message.max_mana, 16)
  |> bit_stream.write_unsigned("healing_absorb", message.healing_absorb, 16)
  |> bit_stream.write_unsigned(
    "max_healing_absorb",
    message.max_healing_absorb,
    16,
  )
  |> bit_stream.write_unsigned("phases_in", message.phases_in, 32)
  |> bit_stream.write_unsigned("phases_seen", message.phases_seen, 32)
  |> bit_stream.write_unsigned("path", message.path, 3)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupMemberStats, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(group_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(level, reader) <- result.try(bit_stream.read_unsigned(reader, 7))
  use #(effective_level, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    7,
  ))
  use #(group_finder_mask, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    17,
  ))
  use #(unnamed_value, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    16,
  ))
  use #(stat_1, reader) <- result.try(group_stat.read(reader))
  use #(stat_2, reader) <- result.try(group_stat.read(reader))
  use #(stat_3, reader) <- result.try(group_stat.read(reader))
  use #(stat_4, reader) <- result.try(group_stat.read(reader))
  use #(stat_5, reader) <- result.try(group_stat.read(reader))
  use #(max_health, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(health, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(shield, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(max_shield, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(interrupt_armor, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    16,
  ))
  use #(max_interrupt_armor, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    16,
  ))
  use #(absorption, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(max_absorption, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    16,
  ))
  use #(mana, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(max_mana, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(healing_absorb, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    16,
  ))
  use #(max_healing_absorb, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    16,
  ))
  use #(phases_in, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(phases_seen, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(path, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupMemberStats(
    group_id:,
    realm_id:,
    character_id:,
    level:,
    effective_level:,
    group_finder_mask:,
    unnamed_value:,
    stat_1:,
    stat_2:,
    stat_3:,
    stat_4:,
    stat_5:,
    max_health:,
    health:,
    shield:,
    max_shield:,
    interrupt_armor:,
    max_interrupt_armor:,
    absorption:,
    max_absorption:,
    mana:,
    max_mana:,
    healing_absorb:,
    max_healing_absorb:,
    phases_in:,
    phases_seen:,
    path:,
  ))
}
