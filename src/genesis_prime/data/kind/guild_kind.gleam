//// The client's guild types (`GuildLib.GuildType_Guild`), shared by the character and the unit,
//// and the one table of what differs between those the server has.

import genesis_prime/data/message/guild_result.{type GuildResult}
import gleam/int
import gleam/list

/// One guild type and what differs by it.
pub type Kind {
  Kind(
    guild_type: Int,
    /// The most members one holds.
    member_cap: Int,
    /// The most of them a character is in.
    memberships: Int,
    /// The ChatChannel rows its members talk on under its id: Guild and GuildOfficer for a
    /// guild (`0x14057b840`), Society for a circle (`chat.society_channel`).
    chat_channels: List(Int),
    /// The bits (`permission.bits`) a rank of it can have.
    rights: Int,
    /// The bits its second and its lowest rank start with.
    second_rank_rights: Int,
    lowest_rank_rights: Int,
    /// What a character at the limit is told when it founds one, and when it joins one.
    full_at_founding: GuildResult,
    full_at_joining: GuildResult,
    /// It has a bank, influence, perks, a banner, a tax, news and texts, and is founded at a
    /// registrar with a level and a price.
    holds_things: Bool,
  )
}

/// The most members of either kind is a guess the server makes, and so are the rights the
/// second and the lowest rank start with: the council's are member chat, invite, kick and
/// change of a member's rank, the rights to name a bank tab and to read the bank's logs
/// (`permission.bits`).
pub const guild =
  Kind(
    guild_type: 1,
    member_cap: 500,
    memberships: 1,
    chat_channels: [15, 16],
    rights: 0x28003ffc,
    second_rank_rights: 0x20003bc0,
    lowest_rank_rights: 0x800,
    full_at_founding: guild_result.AtMaxGuildCount,
    full_at_joining: guild_result.CharacterCannotJoinMoreGuilds,
    holds_things: True,
  )

/// A circle's rights are the rows of the client's GuildPermission that carry its type's bit:
/// 2, 3, 5, 6, 7, 8, 9 and 11 (`GuildPermission.circle`). Its second rank starts with the
/// guild's second rank's bits cut to those, a guess the server makes.
pub const circle =
  Kind(
    guild_type: 2,
    member_cap: 500,
    memberships: 5,
    chat_channels: [17],
    rights: 0xBEC,
    second_rank_rights: 0xBC0,
    lowest_rank_rights: 0x800,
    full_at_founding: guild_result.AtMaxCircleCount,
    full_at_joining: guild_result.AtMaxCircleCount,
    holds_things: False,
  )

/// Every kind the server has.
pub const all = [guild, circle]

/// The kind of the guild type, for a type the server has.
pub fn of(guild_type guild_type: Int) -> Result(Kind, Nil) {
  list.find(all, fn(kind) { kind.guild_type == guild_type })
}

/// Whether a character in guilds of these kinds is in as many of `kind` as it may be.
pub fn full(kind kind: Kind, held held: List(Kind)) -> Bool {
  list.count(held, fn(one) { one == kind }) >= kind.memberships
}

/// The most guilds of every kind a character is in together.
pub fn most_memberships() -> Int {
  int.sum(list.map(all, fn(kind) { kind.memberships }))
}
