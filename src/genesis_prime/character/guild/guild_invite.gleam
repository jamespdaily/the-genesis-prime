//// The guild invite a character sends and the one it holds, one of each at most. The invitee's
//// connection holds an invite with a timer and shows it (0x0491, answered by 0x0490); the
//// inviter's connection watches the invitee's only until it hears whether the invite is held
//// (`shared/guild/guild_tell`). A pure rule: `character/guild/guild` checks what the inviter's
//// view allows, and carries these effects out.

import genesis_prime/character/character_name
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/platform/step/step.{
  type Address, type ConnectionId, type WatchId, WatchId,
}
import genesis_prime/platform/store/store.{type CharacterId, type GuildId}
import genesis_prime/shared/guild/guild_tell.{type Invitation, type Tell}
import gleam/bool
import gleam/list
import gleam/option.{type Option, None, Some}

/// How long a held invite waits for its answer, in milliseconds: a guess the server makes.
pub const timeout_ms = 120_000

/// The watch number of a connection's first invite, above the group watches and below the
/// friend invites'.
pub const first_watch = 750_000_000

/// The invite sent and not heard about: its watch, the name as typed and the guild.
pub type Sent {
  Sent(watch: Int, name: String, guild: GuildId)
}

/// The invite held: its number, which its timer is known by, and the invited character's name.
pub type Holding {
  Holding(number: Int, invitation: Invitation, invitee: String)
}

/// A connection numbers its invites sent and held for its whole life, so that an old watch or
/// timer never meets a later invite.
pub type Invites {
  Invites(sent: Option(Sent), held: Option(Holding), next_number: Int)
}

/// What the connection's shell carries out for the invites.
pub type ShellEffect {
  Watch(watch: WatchId, target: Address)
  Unwatch(watch: WatchId)
  TellWatched(watch: WatchId, tell: Tell)
  Tell(to: ConnectionId, tell: Tell)
  StartsTimer(invite: Int, after_ms: Int)
  CancelsTimer(invite: Int)
}

pub type Effect {
  Shell(effect: ShellEffect)
  /// 0x4C9: a result about the player or guild `name`.
  Said(guild: GuildId, name: String, result: GuildResult)
  /// 0x0491: the invite the player is to answer.
  Shown(invitation: Invitation)
}

/// What the invited character is, as far as its own connection knows.
pub type Invitee {
  Invitee(
    name: String,
    /// Its view holds the guild or circle it is invited to.
    member: Bool,
    /// Its view holds as many of the invitation's kind as a character may be in.
    full: Bool,
    /// Its view holds what the guilds service holds.
    settled: Bool,
    /// Its ignore list names the inviter.
    ignores: Bool,
  )
}

/// What the client's answer to the held invite leaves to do.
pub type Answered {
  /// Nothing is held: the invite ran out or was answered.
  NothingHeld
  Accepted(held: Holding)
  Declined
}

/// A connection that has had no invite.
pub fn first_number() -> Int {
  0
}

/// No invite sent or held, numbered on from `next_number`.
pub fn starting(next_number next_number: Int) -> Invites {
  Invites(sent: None, held: None, next_number:)
}

/// The invite to the character named `name`, told to whatever connection plays it.
pub fn start(
  invites invites: Invites,
  from from: ConnectionId,
  inviter inviter: CharacterId,
  inviter_name inviter_name: String,
  guild guild: GuildId,
  kind kind: guild_kind.Kind,
  guild_name guild_name: String,
  name name: String,
) -> #(Invites, List(Effect)) {
  let watch = first_watch + invites.next_number
  let invitation =
    guild_tell.Invitation(
      from:,
      watch:,
      inviter:,
      inviter_name:,
      guild:,
      kind:,
      guild_name:,
    )
  #(
    Invites(
      ..invites,
      sent: Some(Sent(watch:, name:, guild:)),
      next_number: invites.next_number + 1,
    ),
    [
      Shell(Watch(
        watch: WatchId(watch),
        target: step.CharacterNamed(folded_name: character_name.fold(name:)),
      )),
      Shell(TellWatched(
        watch: WatchId(watch),
        tell: guild_tell.Invite(invitation:, invitee: name),
      )),
    ],
  )
}

/// An invite that reached this connection, for the name `name`: refused with the first reason
/// that holds, else held, shown, timed and told held.
pub fn invited(
  invites invites: Invites,
  invitation invitation: Invitation,
  name name: String,
  invitee invitee: Invitee,
) -> #(Invites, List(Effect)) {
  let refusal = {
    use <- bool.guard(
      character_name.fold(name:) != character_name.fold(name: invitee.name),
      Some(guild_result.UnknownCharacter),
    )
    // Ahead of every other reason, and as for a name no connection holds: the inviter must not
    // learn that a player who ignores it is in the world (the server's choice).
    use <- bool.guard(invitee.ignores, Some(guild_result.UnknownCharacter))
    use <- bool.guard(invitee.member, Some(guild_result.AlreadyAMember))
    use <- bool.guard(
      invitee.full,
      Some(guild_result.CharacterCannotJoinMoreGuilds),
    )
    use <- bool.guard(
      option.is_some(invites.held),
      Some(guild_result.CharacterAlreadyHasAGuildInvite),
    )
    // A view that is not settled may yet name more. No faction is tested: a guild takes
    // players of both (the client's one sender of an invite tests none, `0x14057e7b0`).
    use <- bool.guard(!invitee.settled, Some(guild_result.UnableToProcess))
    None
  }
  case refusal {
    Some(result) -> #(invites, [
      Shell(Tell(
        to: invitation.from,
        tell: guild_tell.Refused(
          watch: invitation.watch,
          inviter: invitation.inviter,
          invitee: name,
          result:,
        ),
      )),
    ])
    None -> {
      let number = invites.next_number
      let held = Holding(number:, invitation:, invitee: invitee.name)
      #(Invites(..invites, held: Some(held), next_number: number + 1), [
        Shown(invitation),
        Shell(StartsTimer(invite: number, after_ms: timeout_ms)),
        Shell(Tell(
          to: invitation.from,
          tell: guild_tell.Held(
            watch: invitation.watch,
            inviter: invitation.inviter,
            invitee: invitee.name,
          ),
        )),
      ])
    }
  }
}

/// A reply that reached this connection while it plays `own`. One about another character's
/// invite, or about an invite no longer waited for, does nothing.
pub fn replied(
  invites invites: Invites,
  own own: CharacterId,
  tell tell: Tell,
) -> #(Invites, List(Effect)) {
  case tell {
    guild_tell.Held(watch:, inviter:, invitee:) if inviter == own ->
      answered_watch(invites, watch, invitee, guild_result.InviteSent)
    guild_tell.Refused(watch:, inviter:, invitee:, result:) if inviter == own ->
      answered_watch(invites, watch, invitee, result)
    guild_tell.Declined(inviter:, invitee:, guild:) if inviter == own -> #(
      invites,
      [Said(guild:, name: invitee, result: guild_result.InviteDeclined)],
    )
    guild_tell.Expired(inviter:, invitee:, guild:) if inviter == own -> {
      // PendingInviteExpired closes the client's window of a guild invitation, whatever guild
      // it names, and InviteDeclined closes none (`lua.GuildMain.invite_expired`): one who
      // holds an invitation is told the second, the server's choice.
      let result = case invites.held {
        Some(_) -> guild_result.InviteDeclined
        None -> guild_result.PendingInviteExpired
      }
      #(invites, [Said(guild:, name: invitee, result:)])
    }
    guild_tell.Invite(..)
    | guild_tell.Held(..)
    | guild_tell.Refused(..)
    | guild_tell.Declined(..)
    | guild_tell.Expired(..) -> #(invites, [])
  }
}

/// The invitee's connection answered the invite sent on `watch`: the watch ends.
fn answered_watch(
  invites: Invites,
  watch: Int,
  invitee: String,
  result: GuildResult,
) -> #(Invites, List(Effect)) {
  case invites.sent {
    Some(sent) if sent.watch == watch -> #(Invites(..invites, sent: None), [
      Said(guild: sent.guild, name: invitee, result:),
      Shell(Unwatch(watch: WatchId(watch))),
    ])
    Some(_) | None -> #(invites, [])
  }
}

/// The client's answer to the invite it holds (0x0490), which is then held no more.
pub fn answered(
  invites invites: Invites,
  accepted accepted: Bool,
) -> #(Invites, Answered, List(Effect)) {
  case invites.held {
    None -> #(invites, NothingHeld, [])
    Some(held) -> {
      let invites = Invites(..invites, held: None)
      let cancel = Shell(CancelsTimer(invite: held.number))
      case accepted {
        True -> #(invites, Accepted(held), [cancel])
        False -> #(invites, Declined, [
          cancel,
          Shell(Tell(
            to: held.invitation.from,
            tell: guild_tell.Declined(
              inviter: held.invitation.inviter,
              invitee: held.invitee,
              guild: held.invitation.guild,
            ),
          )),
        ])
      }
    }
  }
}

/// The inviter of a held invite is told it ran out.
pub fn expired(held held: Holding) -> ShellEffect {
  Tell(
    to: held.invitation.from,
    tell: guild_tell.Expired(
      inviter: held.invitation.inviter,
      invitee: held.invitee,
      guild: held.invitation.guild,
    ),
  )
}

/// The timer of the invite `number` fired: the invite it still holds ends.
pub fn due(
  invites invites: Invites,
  number number: Int,
) -> #(Invites, List(Effect)) {
  case invites.held {
    Some(held) if held.number == number -> #(Invites(..invites, held: None), [
      Said(
        guild: held.invitation.guild,
        name: held.invitation.guild_name,
        result: guild_result.PendingInviteExpired,
      ),
      Shell(expired(held)),
    ])
    Some(_) | None -> #(invites, [])
  }
}

/// The character left the world: the invite held ends and the one sent is forgotten.
pub fn left(invites invites: Invites) -> #(Invites, List(Effect)) {
  let held = case invites.held {
    Some(held) -> [
      Shell(CancelsTimer(invite: held.number)),
      Shell(expired(held)),
    ]
    None -> []
  }
  let sent = case invites.sent {
    Some(sent) -> [Shell(Unwatch(watch: WatchId(sent.watch)))]
    None -> []
  }
  #(starting(next_number: invites.next_number), list.append(held, sent))
}

/// A watch ended; `Error(Nil)` when it is not the sent invite's. No connection plays the named
/// character, or the one that did ended before it answered.
pub fn watch_ended(
  invites invites: Invites,
  watch watch: WatchId,
) -> Result(#(Invites, List(Effect)), Nil) {
  let WatchId(number) = watch
  case invites.sent {
    Some(sent) if sent.watch == number ->
      Ok(
        #(Invites(..invites, sent: None), [
          Said(
            guild: sent.guild,
            name: sent.name,
            result: guild_result.UnknownCharacter,
          ),
        ]),
      )
    Some(_) | None -> Error(Nil)
  }
}

/// What a connection with no character in the world does with a tell: an invite is refused, so
/// that its sender's request is freed; a reply is dropped.
pub fn without_player(tell tell: Tell) -> List(ShellEffect) {
  case tell {
    guild_tell.Invite(invitation:, invitee:) -> [
      Tell(
        to: invitation.from,
        tell: guild_tell.Refused(
          watch: invitation.watch,
          inviter: invitation.inviter,
          invitee:,
          result: guild_result.UnknownCharacter,
        ),
      ),
    ]
    guild_tell.Held(..)
    | guild_tell.Refused(..)
    | guild_tell.Declined(..)
    | guild_tell.Expired(..) -> []
  }
}
