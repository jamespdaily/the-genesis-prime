//// The friend invites a character sends and holds: the invitee's connection holds an invite
//// with a timer and shows it in the friends window (0x03BA, 0x03BB), the sender's connection holds a
//// watch on the invitee's connection while the invite is open, and the two tell each other what
//// happened (genesis_prime/shared/friendship/friend_tell). A pure rule: the character's rule
//// carries the effects out, and the connection's rule turns the shell's events (a tell, a timer,
//// the end of a watch) into the inputs here.

import genesis_prime/character/character_name
import genesis_prime/character/friendship/friendship
import genesis_prime/character/residence/neighbour_invite
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/friendship_invite.{FriendshipInvite}
import genesis_prime/data/message/friendship_invite_answer
import genesis_prime/data/message/friendship_invite_removed.{
  FriendshipInviteRemoved,
}
import genesis_prime/data/message/friendship_invite_response.{
  type FriendshipInviteResponse,
}
import genesis_prime/data/message/friendship_invites_received.{
  FriendshipInvitesReceived,
}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  type Address, type ConnectionId, type LogLevel, type WatchId, LogError,
  LogWarning, WatchId,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/friendship/friend_tell
import gleam/int
import gleam/list

/// How long an invite waits for its answer, in milliseconds: five minutes. The client holds no
/// length (it shows the days the server sends), so this is the server's own guess.
pub const timeout_ms = 300_000

/// The most invites a character holds at once: the server's own guess, as the friend list's limit
/// is (the client holds none).
pub const held_limit = 100

/// The most invites a character has sent and not seen answered: the server's own guess.
pub const pending_limit = 20

/// The invite ids stay below this bound, so each timer (`connection/state` `invite_timer`) is
/// below the report deadlines' range.
pub const id_bound = 1_000_000_000

/// The watch number the first invite a character sends gets: above the whispers' watch numbers
/// (`character/chat/chat`), which the host takes as the chat's.
pub const first_watch = 1_000_000_000

/// The watch of one tell that awaits no answer, released as soon as it is sent.
const neighbour_watch = WatchId(81)

/// An invite the character holds, as its player sees it in the friends window.
pub type Held {
  Held(
    id: Int,
    from: ConnectionId,
    watch: Int,
    invitee: Int,
    sender: friend_tell.Sender,
    note: String,
  )
}

/// An invite the character sent and has no answer to: the watch of the invitee's connection, the realm
/// the client asked in and the invited character.
pub type Pending {
  Pending(watch: Int, realm: Int, target: Int, name: String)
}

/// The invites a character holds and has sent.
pub type Invites {
  Invites(
    held: List(Held),
    pending: List(Pending),
    next_id: Int,
    next_watch: Int,
  )
}

/// What a connection counts its invites by: the next invite id and the next watch number. They
/// count for the connection's life, so a reply to an invite of an earlier play never meets an
/// invite of a later one.
pub type Numbers {
  Numbers(next_id: Int, next_watch: Int)
}

/// What the rule carries out, in order: the frames and lines are the character's own to write, the
/// rest is the shell's.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
  Shell(effect: ShellEffect)
}

/// What the shell carries out for the invites: the connection's watches, tells and timers.
pub type ShellEffect {
  Watch(watch: WatchId, target: Address)
  Unwatch(watch: WatchId)
  TellWatched(watch: WatchId, tell: friend_tell.Tell)
  Tell(to: ConnectionId, tell: friend_tell.Tell)
  StartsTimer(invite: Int)
  CancelsTimer(invite: Int)
}

/// What a tell leaves: the invites, the held list and the effects.
pub type Decided {
  Decided(
    invites: Invites,
    friendships: List(store.HeldFriendship),
    effects: List(Effect),
  )
}

/// What the client's answer to an invite leaves.
pub type Answer {
  /// The answer is carried out by the rule alone: the invites and the effects.
  Settled(invites: Invites, effects: List(Effect))
  /// The player accepted: the invite is out of the held list and its timer is cancelled by
  /// `effects`, and the store is asked to write the friendship of the two characters. `accepted`
  /// carries the store's answer on.
  Accepting(invites: Invites, held: Held, effects: List(Effect))
}

/// The numbers of a connection that has had no invite.
pub fn first_numbers() -> Numbers {
  Numbers(next_id: 1, next_watch: first_watch)
}

/// The numbers `invites` has counted to.
pub fn numbers_of(invites invites: Invites) -> Numbers {
  Numbers(next_id: invites.next_id, next_watch: invites.next_watch)
}

/// The invites of a play that begins with none held or sent, counting on from `numbers`.
pub fn starting(numbers numbers: Numbers) -> Invites {
  Invites(
    held: [],
    pending: [],
    next_id: numbers.next_id,
    next_watch: numbers.next_watch,
  )
}

/// The invites of a character that holds none and has sent none, on a connection that has had
/// no invite.
pub fn none() -> Invites {
  starting(numbers: first_numbers())
}

/// The client's results (`lua.FriendshipLib.FriendshipResult`) the rule sends or tells. The client
/// names each result's text; which result answers which case is the server's own choice where the
/// doc of the constant says so, and `friendship.gaps` lists each.
///
/// The result for a decline (the client's answer 2 names it), and, as a guess, for an ignore or
/// rival the player adds for the sender.
const declined = 2

/// The client's result for a player who blocks friend requests
/// (`lua.FriendshipLib.FriendshipResult`).
pub const player_blocks_requests = 26

/// The result for a sender the invited player lists as a friend when the list changes: a guess.
const already_friend = 3

/// The result for an accept the store refused for the sender's side or the pair, or whose write
/// the database refused, and for an invite the sender can no longer stand behind: the client has no
/// result for it, so the server picks 7 (`FriendshipRequestNotFound`), a guess.
pub const request_not_found = 7

/// The result for an invite to a player who left the world or whose connection ended, and for a
/// sender the invited player ignores, who must not learn that the player is in the world: both
/// guesses.
const player_offline = 4

/// The result for an invite whose timer ended: a guess.
pub const timed_out = 8

/// The result for a sender with `pending_limit` invites that wait, and for an id at `id_bound`:
/// both a guess.
const too_many_invites = 9

/// The result for a second invite to a target whose first is waiting, and for an invited player
/// who holds `held_limit` invites: both a guess.
pub const too_many_requests = 16

/// The result sent to the sender once the invited side holds the invite: a guess.
pub const friend_invited = 17

/// The state value of a new invite: the client reads only whether it is 0 (its table's bIsNew).
const state_new = 0

/// The invite the player sends to the character `other`: the checks the sender's list makes (an
/// invite to the same character still waiting, the most invites waiting), then a watch on the
/// invitee's connection and the invite told through it. The client is told nothing until the
/// invitee's connection answers.
pub fn start(
  invites invites: Invites,
  sender sender: friend_tell.Sender,
  from from: ConnectionId,
  name name: String,
  note note: String,
  other other: store.CharacterId,
) -> #(Invites, List(Effect)) {
  let target = store.character_id_number(id: other)
  let waiting = list.any(invites.pending, fn(sent) { sent.target == target })
  case waiting, list.length(invites.pending) >= pending_limit {
    True, _ -> #(invites, [result(name:, number: too_many_requests)])
    False, True -> #(invites, [result(name:, number: too_many_invites)])
    False, False -> {
      let watch = invites.next_watch
      #(
        Invites(
          ..invites,
          pending: list.append(invites.pending, [
            Pending(watch:, realm: sender.realm_id, target:, name:),
          ]),
          next_watch: watch + 1,
        ),
        [
          Shell(Watch(
            watch: WatchId(watch),
            target: step.CharacterNamed(folded_name: character_name.fold(name:)),
          )),
          Shell(TellWatched(
            watch: WatchId(watch),
            tell: friend_tell.Invite(
              from:,
              watch:,
              invitee: target,
              sender:,
              note:,
            ),
          )),
        ],
      )
    }
  }
}

/// The character, the watch and the invited character a tell of a friend invite names; a tell
/// of the neighbour links names no watch.
fn named(tell tell: friend_tell.Tell) -> Result(#(Int, Int, Int), Nil) {
  case tell {
    friend_tell.Held(watch:, inviter:, invitee:)
    | friend_tell.Refused(watch:, inviter:, invitee:, ..)
    | friend_tell.Accepted(watch:, inviter:, invitee:, ..)
    | friend_tell.Invite(
        watch:,
        invitee:,
        sender: friend_tell.Sender(character_id: inviter, ..),
        ..,
      ) -> Ok(#(inviter, watch, invitee))
    friend_tell.Neighbour(..)
    | friend_tell.HomeChanged(..)
    | friend_tell.AccountFriendsChanged -> Error(Nil)
  }
}

/// The text a log line gives for a tell: the watch and the two characters it names.
fn described(tell tell: friend_tell.Tell) -> String {
  case named(tell:) {
    Ok(#(inviter, watch, invitee)) ->
      "watch "
      <> int.to_string(watch)
      <> ", inviter "
      <> int.to_string(inviter)
      <> ", invitee "
      <> int.to_string(invitee)
    Error(Nil) ->
      "a tell of a neighbour link, of a home or of the account's friends"
  }
}

/// The invite the sent invite `pending` is, when a reply names it: the reply's character, watch
/// and invited character are the invite's.
fn pending_for(
  invites invites: Invites,
  own own: Int,
  tell tell: friend_tell.Tell,
) -> Result(Pending, Nil) {
  case named(tell:) {
    Ok(#(inviter, watch, invitee)) if inviter == own ->
      list.find(invites.pending, fn(sent) {
        sent.watch == watch && sent.target == invitee
      })
    Ok(_) | Error(Nil) -> Error(Nil)
  }
}

/// What an invite's reply (`Held`, `Refused`, `Accepted`) leaves on the sender's side. A reply
/// that names no invite the character sent (it camped, or the watch ended first) is logged and
/// leaves everything as it was.
pub fn sender_told(
  invites invites: Invites,
  friendships friendships: List(store.HeldFriendship),
  own own: Int,
  tell tell: friend_tell.Tell,
) -> Decided {
  case pending_for(invites:, own:, tell:), tell {
    Ok(sent), friend_tell.Held(..) ->
      Decided(invites:, friendships:, effects: [
        result(name: sent.name, number: friend_invited),
      ])
    Ok(sent), friend_tell.Refused(result: number, ..) ->
      Decided(
        invites: without_pending(invites:, watch: sent.watch),
        friendships:,
        effects: [
          result(name: sent.name, number:),
          Shell(Unwatch(watch: WatchId(sent.watch))),
        ],
      )
    Ok(sent), friend_tell.Accepted(entry:, ..) -> {
      let added =
        !list.any(friendships, fn(held) {
          held.friendship_id == entry.friendship_id
        })
      let listed = case added {
        True -> list.append(friendships, [entry])
        False -> friendships
      }
      // A held invite from the character now listed as a friend is closed, as after any change of
      // the list: the two crossed invites, one accepted, leave the one entry.
      let #(invites, closing) =
        entries_changed(
          invites: without_pending(invites:, watch: sent.watch),
          before: friendships,
          after: listed,
        )
      Decided(invites:, friendships: listed, effects: [
        Shell(Unwatch(watch: WatchId(sent.watch))),
        ..list.append(
          case added {
            True -> [
              Send(frame: friendship.added_frame(entry:, realm_id: sent.realm)),
            ]
            False -> []
          },
          closing,
        )
      ])
    }
    Ok(_), friend_tell.Invite(..)
    | Ok(_), friend_tell.Neighbour(..)
    | Ok(_), friend_tell.HomeChanged(..)
    | Ok(_), friend_tell.AccountFriendsChanged
    | Error(Nil), _
    ->
      Decided(invites:, friendships:, effects: [
        Log(
          level: LogWarning,
          text: "a reply to a friend invite names no invite this character sent: "
            <> described(tell:),
        ),
      ])
  }
}

fn without_pending(invites invites: Invites, watch watch: Int) -> Invites {
  Invites(
    ..invites,
    pending: list.filter(invites.pending, fn(sent) { sent.watch != watch }),
  )
}

fn without_held(invites invites: Invites, id id: Int) -> Invites {
  Invites(
    ..invites,
    held: list.filter(invites.held, fn(held) { held.id != id }),
  )
}

/// What an invite sent to this character leaves: a refusal for a sender the character ignores,
/// for a character that blocks friend requests, for a full list of invites (unless the invite
/// replaces one held) or for an id at its bound, else the invite held, shown, timed and told
/// held. An invite of the same sender held already is closed first, as the new one replaces it.
pub fn invitee_told(
  invites invites: Invites,
  friendships friendships: List(store.HeldFriendship),
  blocked blocked: Bool,
  tell tell: friend_tell.Tell,
) -> #(Invites, List(Effect)) {
  case tell {
    friend_tell.Invite(from:, watch:, invitee:, sender:, note:) -> {
      let ignored =
        list.any(friendships, fn(entry) {
          friendship.is_ignored(entry:)
          && entry.other_character_id == sender.character_id
        })
      // A sender whose invite is held replaces it, so the list does not grow: the limit does not
      // refuse the replace.
      let replaces =
        list.any(invites.held, fn(held) {
          held.sender.character_id == sender.character_id
        })
      let refusal = case
        ignored,
        blocked,
        !replaces && list.length(invites.held) >= held_limit,
        invites.next_id >= id_bound
      {
        True, _, _, _ -> Ok(player_offline)
        False, True, _, _ -> Ok(player_blocks_requests)
        False, False, True, _ -> Ok(too_many_requests)
        False, False, False, True -> Ok(too_many_invites)
        False, False, False, False -> Error(Nil)
      }
      case refusal {
        Ok(number) -> #(invites, [
          Shell(Tell(
            to: from,
            tell: friend_tell.Refused(
              watch:,
              inviter: sender.character_id,
              invitee:,
              result: number,
            ),
          )),
        ])
        Error(Nil) ->
          holding(
            invites:,
            held: Held(
              id: invites.next_id,
              from:,
              watch:,
              invitee:,
              sender:,
              note:,
            ),
          )
      }
    }
    friend_tell.Held(..)
    | friend_tell.Refused(..)
    | friend_tell.Accepted(..)
    | friend_tell.Neighbour(..)
    | friend_tell.HomeChanged(..)
    | friend_tell.AccountFriendsChanged -> #(invites, [
      Log(
        level: LogWarning,
        text: "a reply to a friend invite reached the invited side: "
          <> described(tell:),
      ),
    ])
  }
}

/// The invite `new` held, shown, timed and told held. An invite of the same sender held already is
/// closed first, as the new one replaces it.
fn holding(
  invites invites: Invites,
  held new: Held,
) -> #(Invites, List(Effect)) {
  let #(replaced, kept) =
    list.partition(invites.held, fn(held) {
      held.sender.character_id == new.sender.character_id
    })
  #(
    Invites(..invites, held: list.append(kept, [new]), next_id: new.id + 1),
    list.flatten([
      list.flat_map(replaced, fn(old) {
        [
          Send(frame: removed_frame(id: old.id)),
          Shell(CancelsTimer(invite: old.id)),
        ]
      }),
      [
        Send(frame: shown_frame(held: new)),
        Shell(StartsTimer(invite: new.id)),
        Shell(Tell(
          to: new.from,
          tell: friend_tell.Held(
            watch: new.watch,
            inviter: new.sender.character_id,
            invitee: new.invitee,
          ),
        )),
      ],
    ]),
  )
}

/// What the client's answer to an invite leaves: a decline closes the invite and tells its
/// sender; an accept closes it and has the store asked to write both rows, unless the player's list
/// of friends is full and holds no entry about the sender, which is refused with the result 11 and
/// no ask; the other answers are logged as unhandled and the invite stays held.
pub fn answered(
  invites invites: Invites,
  friendships friendships: List(store.HeldFriendship),
  message message: FriendshipInviteResponse,
) -> Answer {
  let id = message.invite_id
  case list.find(invites.held, fn(held) { held.id == id }) {
    Error(Nil) ->
      Settled(invites:, effects: [
        Log(
          level: LogWarning,
          text: "the answer to the friend invite "
            <> int.to_string(id)
            <> " is unhandled: this character holds no such invite, so nothing is sent",
        ),
      ])
    Ok(held) ->
      case message.response {
        friendship_invite_answer.Decline ->
          Settled(
            invites: without_held(invites:, id:),
            effects: closed(held:, result: declined),
          )
        friendship_invite_answer.Mutual ->
          case
            friendship.takes_no_friend_about(
              held: friendships,
              other: held.sender.character_id,
            )
          {
            True ->
              Settled(invites: without_held(invites:, id:), effects: [
                Shell(CancelsTimer(invite: id)),
                ..refused_accept(
                  held:,
                  number: friendship.result_number(
                    refusal: friendship.MaxFriends,
                  ),
                )
              ])
            False ->
              Accepting(invites: without_held(invites:, id:), held:, effects: [
                Shell(CancelsTimer(invite: id)),
              ])
          }
        friendship_invite_answer.Accept
        | friendship_invite_answer.Ignore
        | friendship_invite_answer.Other(..) ->
          Settled(invites:, effects: [
            Log(
              level: LogWarning,
              text: "the answer "
                <> int.to_string(friendship_invite_answer.to_value(
                message.response,
              ))
                <> " to the friend invite "
                <> int.to_string(id)
                <> " is unhandled: the server does not carry it out, so the invite stays held",
            ),
          ])
      }
  }
}

/// What the store's answer to the accept of the invite `held` leaves, or `Error` when the answer
/// is none an accept has. The rows stored: the invitee's row is listed and sent unless the list
/// held it, the invite leaves the client's window and the sender is told the accept with its own
/// row. A refusal: the result 11 when the invitee's own list is full, else 7, then the invite
/// leaves the window and the sender is told the same result. The invite's timer was cancelled
/// when the accept began.
pub fn accept_answered(
  invites invites: Invites,
  friendships friendships: List(store.HeldFriendship),
  held held: Held,
  answer answer: store.FriendshipsAnswer,
) -> Result(Decided, Nil) {
  case answer {
    store.FriendshipsAccepted(accepter: mine, inviter: theirs) -> {
      let listed =
        list.any(friendships, fn(entry) {
          entry.friendship_id == mine.friendship_id
        })
      Ok(Decided(
        invites:,
        friendships: case listed {
          True -> friendships
          False -> list.append(friendships, [mine])
        },
        effects: list.flatten([
          case listed {
            True -> []
            False -> [
              Send(frame: friendship.added_frame(
                entry: mine,
                realm_id: held.sender.realm_id,
              )),
            ]
          },
          [
            Send(frame: removed_frame(id: held.id)),
            Shell(Tell(
              to: held.from,
              tell: friend_tell.Accepted(
                watch: held.watch,
                inviter: held.sender.character_id,
                invitee: held.invitee,
                entry: theirs,
              ),
            )),
          ],
        ]),
      ))
    }
    store.FriendshipAcceptRefused(role:, refusal:) ->
      Ok(
        Decided(invites:, friendships:, effects: [
          Log(
            level: LogWarning,
            text: "the accept of the friend invite "
              <> int.to_string(held.id)
              <> " stored nothing: the "
              <> accept_role_text(role:)
              <> " side "
              <> accept_refusal_text(refusal:),
          ),
          ..refused_accept(held:, number: case role, refusal {
            store.Accepter, store.ListFull ->
              friendship.result_number(refusal: friendship.MaxFriends)
            store.Accepter, store.SideNotHeld
            | store.Accepter, store.PairHeld
            | store.Inviter, store.SideNotHeld
            | store.Inviter, store.PairHeld
            | store.Inviter, store.ListFull
            -> request_not_found
          })
        ]),
      )
    store.FriendshipRefused(constraint:) ->
      Ok(
        Decided(invites:, friendships:, effects: [
          Log(
            level: LogError,
            text: "the database refused the accept of the friend invite "
              <> int.to_string(held.id)
              <> " by the constraint "
              <> constraint
              <> "; nothing was stored",
          ),
          ..refused_accept(held:, number: request_not_found)
        ]),
      )
    store.CharacterFound(..)
    | store.CharacterNotFound
    | store.FriendshipSaved(..)
    | store.FriendshipAlreadyStored(..)
    | store.FriendshipMissing
    | store.FriendshipNotHeld -> Error(Nil)
  }
}

fn accept_role_text(role role: store.AcceptRole) -> String {
  case role {
    store.Accepter -> "invited player's"
    store.Inviter -> "sender's"
  }
}

fn accept_refusal_text(refusal refusal: store.AcceptRefusal) -> String {
  case refusal {
    store.SideNotHeld -> "is held by a later login"
    store.PairHeld -> "holds the pair as an ignore or a rival"
    store.ListFull -> "holds the most friends"
  }
}

/// The effects of an accept that ends with the result `number`: the 0x03C4 that names the sender,
/// the 0x03BB and the sender told the same result. The invite's timer is cancelled already.
fn refused_accept(held held: Held, number number: Int) -> List(Effect) {
  [
    result(name: held.sender.name, number:),
    Send(frame: removed_frame(id: held.id)),
    sender_refused(held:, number:),
  ]
}

/// What the timer of the invite `invite` leaves: a held invite is closed and its sender told it
/// timed out; a timer of an invite not held does nothing.
pub fn due(
  invites invites: Invites,
  invite invite: Int,
) -> #(Invites, List(Effect)) {
  case list.find(invites.held, fn(held) { held.id == invite }) {
    Ok(held) -> #(without_held(invites:, id: invite), [
      Send(frame: removed_frame(id: invite)),
      sender_refused(held:, number: timed_out),
    ])
    Error(Nil) -> #(invites, [])
  }
}

/// What the entries a change added or retyped in the held list leave of the invites: a held invite from the
/// character now listed is closed (result 3 for a friend, 2 for an ignore or a rival), and an
/// invite this character sent to it is dropped with its watch.
pub fn entries_changed(
  invites invites: Invites,
  before before: List(store.HeldFriendship),
  after after: List(store.HeldFriendship),
) -> #(Invites, List(Effect)) {
  // An entry is new when the list had none about that character of that type: a retype in place
  // keeps its id and makes a new entry of the other type.
  let added =
    list.filter(after, fn(entry) {
      !list.any(before, fn(old) {
        old.other_character_id == entry.other_character_id
        && old.friendship_type == entry.friendship_type
      })
    })
  list.fold(added, #(invites, []), fn(done, entry) {
    let #(invites, effects) = done
    let other = entry.other_character_id
    let number = case friendship.is_friend(entry:) {
      True -> already_friend
      False -> declined
    }
    let closing =
      list.filter(invites.held, fn(held) { held.sender.character_id == other })
    let dropping =
      list.filter(invites.pending, fn(sent) { sent.target == other })
    #(
      Invites(
        ..invites,
        held: list.filter(invites.held, fn(held) {
          held.sender.character_id != other
        }),
        pending: list.filter(invites.pending, fn(sent) { sent.target != other }),
      ),
      list.flatten([
        effects,
        list.flat_map(closing, fn(held) { closed(held:, result: number) }),
        list.map(dropping, fn(sent) {
          Shell(Unwatch(watch: WatchId(sent.watch)))
        }),
      ]),
    )
  })
}

/// What a camp leaves: each invite held is closed and its sender told the player is offline, and
/// each invite sent is dropped with its watch. The counters stay, and the connection keeps them
/// for the next play (`connection_state.Session.invite_numbers`), so the next invite never reuses
/// an id or a watch of this connection.
pub fn left(invites invites: Invites) -> #(Invites, List(Effect)) {
  #(
    Invites(..invites, held: [], pending: []),
    list.flatten([
      list.flat_map(invites.held, fn(held) {
        closed(held:, result: player_offline)
      }),
      list.map(invites.pending, fn(sent) {
        Shell(Unwatch(watch: WatchId(sent.watch)))
      }),
    ]),
  )
}

/// What the end of a watch leaves, or `Error` when the watch is the chat's (below `first_watch`).
/// The invited connection ended: the invite is dropped and the client is told the player is
/// offline. The watch has ended already, so it is not released.
pub fn watch_ended(
  invites invites: Invites,
  watch watch: WatchId,
) -> Result(#(Invites, List(Effect)), Nil) {
  let WatchId(number) = watch
  case number >= first_watch {
    False -> Error(Nil)
    True ->
      case list.find(invites.pending, fn(sent) { sent.watch == number }) {
        Ok(sent) ->
          Ok(
            #(without_pending(invites:, watch: number), [
              result(name: sent.name, number: player_offline),
            ]),
          )
        Error(Nil) ->
          Ok(
            #(invites, [
              Log(
                level: LogWarning,
                text: "the watch "
                  <> int.to_string(number)
                  <> " of a friend invite ended and no invite is pending on it",
              ),
            ]),
          )
      }
  }
}

/// What tells the character this name a tell that awaits no answer (of the neighbour links or of
/// the account's friends): a watch of the name, the tell, and the watch released. A name nobody
/// plays is dropped with the watch.
pub fn neighbour_told(
  name name: String,
  tell tell: friend_tell.Tell,
) -> List(ShellEffect) {
  [
    Watch(
      watch: neighbour_watch,
      target: step.CharacterNamed(folded_name: character_name.fold(name:)),
    ),
    TellWatched(watch: neighbour_watch, tell:),
    Unwatch(watch: neighbour_watch),
  ]
}

/// The effects for a tell of an invite that reached a connection with no player in the world: an
/// invite is answered that the player is offline, a reply is dropped.
pub fn offline(tell tell: friend_tell.Tell) -> List(ShellEffect) {
  case tell {
    friend_tell.Invite(from:, watch:, invitee:, sender:, ..) -> [
      Tell(
        to: from,
        tell: friend_tell.Refused(
          watch:,
          inviter: sender.character_id,
          invitee:,
          result: player_offline,
        ),
      ),
    ]
    friend_tell.Held(..)
    | friend_tell.Refused(..)
    | friend_tell.Accepted(..)
    | friend_tell.HomeChanged(..)
    | friend_tell.AccountFriendsChanged -> []
    friend_tell.Neighbour(tell:) ->
      case neighbour_invite.not_here(tell:) {
        Ok(reply) ->
          neighbour_told(
            name: tell.from.name,
            tell: friend_tell.Neighbour(tell: reply),
          )
        Error(Nil) -> []
      }
  }
}

/// The effects of an invite the character closes: its 0x03BB, its timer and the sender told
/// `result`.
fn closed(held held: Held, result result: Int) -> List(Effect) {
  [
    Send(frame: removed_frame(id: held.id)),
    Shell(CancelsTimer(invite: held.id)),
    sender_refused(held:, number: result),
  ]
}

/// The tell that gives the sender of the held invite `held` the result `number`.
fn sender_refused(held held: Held, number number: Int) -> Effect {
  Shell(Tell(
    to: held.from,
    tell: friend_tell.Refused(
      watch: held.watch,
      inviter: held.sender.character_id,
      invitee: held.invitee,
      result: number,
    ),
  ))
}

/// The client's result `number` for the name the player typed.
fn result(name name: String, number number: Int) -> Effect {
  Send(frame: friendship.result_frame_of(name:, result: number))
}

/// The 0x03BB that removes the invite `id` from the client's list.
fn removed_frame(id id: Int) -> Frame {
  Frame(
    message_id: friendship_invite_removed.message_id,
    body: bit_stream.must(
      FriendshipInviteRemoved(invite_id: id),
      friendship_invite_removed.encode,
    ),
  )
}

/// The 0x03BA that shows the invite `held` as new. The days are the wait in days as a float32:
/// the client shows 0.0 as 'Expired' (`FriendsList.lua:1007-1012`).
fn shown_frame(held held: Held) -> Frame {
  Frame(
    message_id: friendship_invites_received.message_id,
    body: bit_stream.must(
      FriendshipInvitesReceived(invites: [
        FriendshipInvite(
          invite_id: held.id,
          realm_id: held.sender.realm_id,
          character_id: held.sender.character_id,
          state: state_new,
          days_until_expiry: float32.to_bits(
            int.to_float(timeout_ms) /. 86_400_000.0,
          ),
          note: held.note,
          character_name: held.sender.name,
          class_id: held.sender.class_id,
          path_id: held.sender.path_id,
          level: held.sender.level,
        ),
      ]),
      friendship_invites_received.encode,
    ),
  )
}
