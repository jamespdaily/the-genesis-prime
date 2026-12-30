//// What one game connection tells another about a guild invite, with no answer awaited
//// (`platform/step` `Tell`). The invite is held by the invited player's connection, so the two
//// connections never wait on each other. `character/guild/guild_invite` decides what each
//// does.
////
//// ```
//// inviter conn ── Invite ──────────────▶ the invitee's conn (CharacterNamed, through a watch)
//// invitee conn ── Held | Refused ──────▶ the inviter's conn (Connection), which stops watching
//// invitee conn ── Declined | Expired ──▶ the inviter's conn, later
//// ```

import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/platform/step/step.{type ConnectionId}
import genesis_prime/platform/store/store.{type CharacterId, type GuildId}

/// An invite as its sender makes it: the connection the answers go to, the sender's number of
/// it, who invites and to which guild or circle.
pub type Invitation {
  Invitation(
    from: ConnectionId,
    watch: Int,
    inviter: CharacterId,
    inviter_name: String,
    guild: GuildId,
    kind: guild_kind.Kind,
    guild_name: String,
  )
}

/// A tell about an invite. A reply names the inviting character, so one that arrives after that
/// connection went on to play another is dropped. `invitee` is the invited character's name.
pub type Tell {
  Invite(invitation: Invitation, invitee: String)
  /// The invitee's connection holds the invite and showed it to its player.
  Held(watch: Int, inviter: CharacterId, invitee: String)
  /// The invitee's connection did not take the invite.
  Refused(
    watch: Int,
    inviter: CharacterId,
    invitee: String,
    result: GuildResult,
  )
  /// The player declined a held invite.
  Declined(inviter: CharacterId, invitee: String, guild: GuildId)
  /// A held invite ran out, or its player left the world.
  Expired(inviter: CharacterId, invitee: String, guild: GuildId)
}
