//// Whether a change of a guild's members may be written, and what it writes. The store runs
//// this on the facts it reads under the guild's row lock, in the change's own transaction, so
//// of two changes that race each sees what the other committed.

import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/platform/store/store.{
  type CharacterId, type GuildChange, type GuildId,
}
import gleam/option.{type Option}

/// The most members a guild holds, a guess the server makes.
pub const member_cap = 500

/// The rank a new member takes, the lowest: a guess the server makes.
pub const joining_rank = 9

/// A character's place in a guild: the guild, its rank there and the rank's permission bits.
pub type Membership {
  Membership(
    guild: GuildId,
    character: CharacterId,
    rank_index: Int,
    permissions: Int,
  )
}

/// What the store read for a change.
pub type Facts {
  Facts(
    /// The asker's membership, in whatever guild.
    actor: Option(Membership),
    /// The members of the guild the change names, 0 for a guild that is gone.
    member_count: Int,
    /// The other character the change turns on: a join's inviter, in whatever guild, or the
    /// member of the named guild that a kick names.
    other: Option(Membership),
  )
}

/// What an allowed change writes.
pub type Write {
  Insert(guild: GuildId, rank_index: Int)
  Remove(guild: GuildId, member: CharacterId)
  Delete(guild: GuildId)
}

/// Whether a rank with these permission bits may invite.
pub fn may_invite(permissions permissions: Int) -> Bool {
  permissions < 0
}

/// What the change writes, or the result its asker is told.
pub fn decide(
  facts facts: Facts,
  change change: GuildChange,
) -> Result(Write, GuildResult) {
  Error(guild_result.UnableToProcess)
}
