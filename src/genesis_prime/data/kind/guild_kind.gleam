//// The client's guild types (`GuildLib.GuildType_Guild`), shared by the character and the unit,
//// and the one table of what differs between those the server has.

import genesis_prime/data/message/guild_result.{type GuildResult}

/// One guild type and what differs by it.
pub type Kind {
  Kind(
    guild_type: Int,
    /// The most members one holds.
    member_cap: Int,
    /// The most of them a character is in.
    memberships: Int,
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

pub const guild =
  Kind(
    guild_type: 1,
    member_cap: 500,
    memberships: 1,
    rights: 0x28003ffc,
    second_rank_rights: 0x20003bc0,
    lowest_rank_rights: 0x800,
    full_at_founding: guild_result.AtMaxGuildCount,
    full_at_joining: guild_result.CharacterCannotJoinMoreGuilds,
    holds_things: True,
  )

pub const circle =
  Kind(
    guild_type: 2,
    member_cap: 500,
    memberships: 1,
    rights: 0x28003ffc,
    second_rank_rights: 0x20003bc0,
    lowest_rank_rights: 0x800,
    full_at_founding: guild_result.AtMaxGuildCount,
    full_at_joining: guild_result.CharacterCannotJoinMoreGuilds,
    holds_things: True,
  )

/// The kind of the guild type, for a type the server has.
pub fn of(guild_type guild_type: Int) -> Result(Kind, Nil) {
  case guild_type {
    1 -> Ok(guild)
    2 -> Ok(circle)
    _ -> Error(Nil)
  }
}
