//// The player's own status in the friends window.

import genesis_prime/data/message/account_set_auto_replies.{
  type AccountSetAutoReplies,
}
import genesis_prime/data/message/account_set_display_name.{
  type AccountSetDisplayName,
}
import genesis_prime/data/message/account_set_ignore_strangers.{
  type AccountSetIgnoreStrangers,
}
import genesis_prime/data/message/account_set_presence.{type AccountSetPresence}
import genesis_prime/data/message/account_set_public_note.{
  type AccountSetPublicNote,
}
import genesis_prime/data/message/friendship_presence.{type FriendshipPresence}
import genesis_prime/data/message/friendship_set_lock.{type FriendshipSetLock}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type SessionEpoch,
}
import gleam/option.{type Option, None}

/// What is stored, as last saved, and what is only of this play.
pub type State {
  State(
    stored: store.OwnStatus,
    presence: FriendshipPresence,
    away_reply: Option(String),
    busy_reply: Option(String),
  )
}

/// What the client asked of the player's own status.
pub type Asked {
  SetsPresence(message: AccountSetPresence)
  SetsReplies(message: AccountSetAutoReplies)
  SetsDisplayName(message: AccountSetDisplayName)
  SetsPublicNote(message: AccountSetPublicNote)
  SetsIgnoreStrangers(message: AccountSetIgnoreStrangers)
  SetsLock(message: FriendshipSetLock)
}

/// A save the rule asks, named by the value it changes.
pub type Write {
  WritesPresence(social: store.AccountSocial)
  WritesDisplayName(social: store.AccountSocial)
  WritesPublicNote(social: store.AccountSocial)
  WritesStrangers(social: store.AccountSocial)
  WritesBlock(blocked: Bool)
}

/// What the rule carries out, in order.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
  Save(write: Write)
}

/// The status of a play, from what the store holds.
pub fn loaded(stored stored: store.OwnStatus) -> State {
  State(
    stored:,
    presence: friendship_presence.Available,
    away_reply: None,
    busy_reply: None,
  )
}

/// What the client's request leaves.
pub fn asked(
  state state: State,
  asked _asked: Asked,
  account_id _account_id: Int,
) -> #(State, List(Effect)) {
  #(state, [])
}

/// What the store's answer to a save leaves.
pub fn saved(
  state state: State,
  write _write: Write,
  answer _answer: store.OwnStatusAnswer,
  account_id _account_id: Int,
) -> #(State, List(Effect)) {
  #(state, [])
}

/// The request that saves `write` for the login that holds the character.
pub fn request(
  write write: Write,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: SessionEpoch,
) -> store.Request {
  store.OwnStatusWrite(case write {
    WritesPresence(social:)
    | WritesDisplayName(social:)
    | WritesPublicNote(social:)
    | WritesStrangers(social:) ->
      store.SaveAccountSocial(
        account_id:,
        character_id:,
        session_epoch:,
        social:,
      )
    WritesBlock(blocked:) ->
      store.SaveFriendRequestsBlocked(
        account_id:,
        character_id:,
        session_epoch:,
        blocked:,
      )
  })
}

/// The frames of the player's own status for a play.
pub fn play_frames(state _state: State) -> List(Frame) {
  []
}

/// The text the player answers a whisper with by itself, when its state has one held.
pub fn reply(state _state: State) -> Option(String) {
  None
}
