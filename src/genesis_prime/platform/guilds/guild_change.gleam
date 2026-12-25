//// Whether a change of a guild's members may be written, and what it writes. The store runs
//// this on the facts it reads under the guild's row lock, in the change's own transaction, so
//// of two changes that race each sees what the other committed.

import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/platform/store/store.{
  type CharacterId, type GuildChange, type GuildId,
}
import gleam/bool
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/result

/// The most members a guild holds, a guess the server makes.
pub const member_cap = 500

/// The rank a new member takes, the lowest: a guess the server makes.
pub const joining_rank = 9

/// The rank of the guild's one leader. A lower number is a higher rank.
const leader_rank = 0

/// GuildPermission row 8, bInvite (`permission.bits`).
const invite_bit = 0x100

/// GuildPermission row 9, bKick.
const kick_bit = 0x200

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
    /// The named guild's ranks.
    ranks: List(store.GuildRank),
    /// The rank slots some member of the named guild holds.
    held_ranks: List(Int),
  )
}

/// What an allowed change writes.
pub type Write {
  Insert(guild: GuildId, rank_index: Int)
  Remove(guild: GuildId, member: CharacterId)
  Delete(guild: GuildId)
  InsertRank(guild: GuildId, rank: store.GuildRank)
  /// The rank of `rank`'s slot takes its name and its rights.
  SetRank(guild: GuildId, rank: store.GuildRank)
  DeleteRank(guild: GuildId, rank_index: Int)
  MoveMember(guild: GuildId, member: CharacterId, rank_index: Int)
  /// `member` becomes the leader and `former`, the leader until now, takes the second rank.
  PassLead(guild: GuildId, member: CharacterId, former: CharacterId)
  SetMessage(guild: GuildId, text: String)
  SetInfoText(guild: GuildId, text: String)
  SetMemberNote(guild: GuildId, member: CharacterId, note: String)
}

/// Whether a rank with these permission bits may invite.
pub fn may_invite(permissions permissions: Int) -> Bool {
  int.bitwise_and(permissions, invite_bit) != 0
}

/// What the change writes, or the result its asker is told. A join is checked again here
/// against what its inviter is now.
pub fn decide(
  facts facts: Facts,
  change change: GuildChange,
) -> Result(Write, GuildResult) {
  case change {
    store.Join(guild:, ..) -> joined(facts, guild)
    store.Leave(guild:) -> {
      use actor <- result.try(own(facts, guild))
      use <- bool.guard(
        actor.rank_index == leader_rank,
        Error(guild_result.GuildmasterCannotLeaveGuild),
      )
      Ok(Remove(guild:, member: actor.character))
    }
    store.Kick(guild:, ..) -> {
      use actor <- result.try(own(facts, guild))
      use <- bool.guard(
        int.bitwise_and(actor.permissions, kick_bit) == 0,
        Error(guild_result.RankLacksSufficientPermissions),
      )
      case facts.other {
        Some(target) if target.guild == guild -> {
          use <- bool.guard(
            target.rank_index <= actor.rank_index,
            Error(guild_result.CannotKickHigherOrEqualRankedMember),
          )
          Ok(Remove(guild:, member: target.character))
        }
        Some(_) | None -> Error(guild_result.CharacterNotInYourGuild)
      }
    }
    store.Disband(guild:) -> {
      use actor <- result.try(own(facts, guild))
      use <- bool.guard(
        actor.rank_index != leader_rank,
        Error(guild_result.RankLacksSufficientPermissions),
      )
      Ok(Delete(guild:))
    }
    store.AddRank(..)
    | store.RemoveRank(..)
    | store.ModifyRank(..)
    | store.RenameRank(..)
    | store.Promote(..)
    | store.Demote(..)
    | store.MakeLeader(..)
    | store.SetMessageOfTheDay(..)
    | store.SetInfo(..)
    | store.SetNote(..) -> Error(guild_result.UnableToProcess)
  }
}

/// The actor's membership in the guild a change names.
fn own(facts: Facts, guild: GuildId) -> Result(Membership, GuildResult) {
  case facts.actor {
    None -> Error(guild_result.NotInAGuild)
    Some(actor) if actor.guild == guild -> Ok(actor)
    Some(_) -> Error(guild_result.NotInThatGuild)
  }
}

fn joined(facts: Facts, guild: GuildId) -> Result(Write, GuildResult) {
  use <- bool.guard(
    option.is_some(facts.actor),
    Error(guild_result.CharacterCannotJoinMoreGuilds),
  )
  case facts.other {
    Some(inviter) if inviter.guild == guild -> {
      // The joiner reads the result, and the right it lacks is its inviter's.
      use <- bool.guard(
        !may_invite(permissions: inviter.permissions),
        Error(guild_result.PendingInviteExpired),
      )
      use <- bool.guard(
        facts.member_count >= member_cap,
        Error(guild_result.CannotInviteGuildFull),
      )
      Ok(Insert(guild:, rank_index: joining_rank))
    }
    Some(_) | None -> Error(guild_result.PendingInviteExpired)
  }
}
