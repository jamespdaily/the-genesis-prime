//// The friend invites a character sends and holds: the invitee's connection holds an invite
//// with a timer and shows it in the friends window (0x03BA, 0x03BB), the sender's connection holds a
//// watch on the invitee's connection while the invite is open, and the two tell each other what
//// happened (genesis_prime/shared/friendship/friend_tell). A pure rule: the character's rule
//// carries the effects out, and the connection's rule turns the shell's events (a tell, a timer,
//// the end of a watch) into the inputs here.

import genesis_prime/data/message/friendship_invite_response.{
  type FriendshipInviteResponse,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type Address, type ConnectionId, type LogLevel, type WatchId,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/friendship/friend_tell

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

/// What the rule carries out, in order.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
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

/// The invites of a character that holds none and has sent none.
pub fn none() -> Invites {
  Invites(held: [], pending: [], next_id: 1, next_watch: first_watch)
}

/// The invite the player sends to the character `other`.
pub fn start(
  invites invites: Invites,
  sender sender: friend_tell.Sender,
  from from: ConnectionId,
  name name: String,
  note note: String,
  other other: store.CharacterId,
) -> #(Invites, List(Effect)) {
  let _ = #(sender, from, name, note, other)
  #(invites, [])
}

/// What an invite's reply (`Held`, `Refused`, `Accepted`) leaves on the sender's side.
pub fn sender_told(
  invites invites: Invites,
  friendships friendships: List(store.HeldFriendship),
  own own: Int,
  tell tell: friend_tell.Tell,
) -> Decided {
  let _ = #(own, tell)
  Decided(invites:, friendships:, effects: [])
}

/// What an invite sent to this character leaves.
pub fn invitee_told(
  invites invites: Invites,
  friendships friendships: List(store.HeldFriendship),
  tell tell: friend_tell.Tell,
) -> #(Invites, List(Effect)) {
  let _ = #(friendships, tell)
  #(invites, [])
}

/// What the client's answer to an invite leaves.
pub fn answered(
  invites invites: Invites,
  message message: FriendshipInviteResponse,
) -> #(Invites, List(Effect)) {
  let _ = message
  #(invites, [])
}

/// What the timer of the invite `invite` leaves.
pub fn due(
  invites invites: Invites,
  invite invite: Int,
) -> #(Invites, List(Effect)) {
  let _ = invite
  #(invites, [])
}

/// What the entries a change added to the held list leave of the invites.
pub fn entries_changed(
  invites invites: Invites,
  before before: List(store.HeldFriendship),
  after after: List(store.HeldFriendship),
) -> #(Invites, List(Effect)) {
  let _ = #(before, after)
  #(invites, [])
}

/// What a camp leaves: both sides' invites closed.
pub fn left(invites invites: Invites) -> #(Invites, List(Effect)) {
  #(invites, [])
}

/// What the end of a watch leaves, or `Error` when the watch is none of the invites'.
pub fn watch_ended(
  invites invites: Invites,
  watch watch: WatchId,
) -> Result(#(Invites, List(Effect)), Nil) {
  let _ = #(invites, watch)
  Error(Nil)
}

/// The effects for an invite that reached a connection with no player in the world.
pub fn offline(tell tell: friend_tell.Tell) -> List(Effect) {
  let _ = tell
  []
}
