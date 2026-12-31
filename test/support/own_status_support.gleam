//// What the tests of the player's own status share: a player with a status held, the client's
//// six requests as the unit forwards them, the store's answers, and the frames and saves of a
//// step. The frames are built with the generated codecs, whose layouts the message tests check
//// against the client's.

import character/character_take_support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ask}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/chat/chat
import genesis_prime/character/friendship/own_status
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/data/message/account_display_name
import genesis_prime/data/message/account_presence
import genesis_prime/data/message/account_privacy_flags
import genesis_prime/data/message/account_public_note
import genesis_prime/data/message/account_set_auto_replies.{
  AccountSetAutoReplies,
}
import genesis_prime/data/message/account_set_display_name.{
  AccountSetDisplayName,
}
import genesis_prime/data/message/account_set_ignore_strangers.{
  AccountSetIgnoreStrangers,
}
import genesis_prime/data/message/account_set_presence.{AccountSetPresence}
import genesis_prime/data/message/account_set_public_note.{AccountSetPublicNote}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/character_flags
import genesis_prime/data/message/client_request
import genesis_prime/data/message/friend_window_asked.{type FriendWindowAsked}
import genesis_prime/data/message/friendship_presence.{type FriendshipPresence}
import genesis_prime/data/message/friendship_result
import genesis_prime/data/message/friendship_set_lock.{FriendshipSetLock}
import genesis_prime/data/message/holomark_visibility.{HolomarkVisibility}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{type Option, None, Some}
import support/facts_support

/// The number of the account the rules serve.
pub fn account(rules: Rules) -> Int {
  let store.AccountId(id) = rules.account_id
  id
}

/// The store's row of an account: its defaults, with these changed.
pub fn social() -> store.AccountSocial {
  store.no_own_status.social
}

/// The player holding the presence `now`, the store holding `stored`, and both replies typed.
/// Its chat speaker carries the same presence, as every join and state change leaves it.
pub fn holding(
  state state: State,
  now now: FriendshipPresence,
  stored stored: store.AccountSocial,
) -> State {
  character.State(
    ..state,
    chat: chat.presence_set(chat: state.chat, presence: now),
    status: own_status.State(
      stored: store.OwnStatus(
        social: stored,
        friend_requests_blocked: False,
        holomark: store.no_holomark_choice,
        nameplate_guild: None,
      ),
      presence: now,
      away_reply: Some("Away"),
      busy_reply: Some("Later"),
      ignores_duels: False,
    ),
  )
}

/// One of the client's requests, as the unit forwards it.
pub fn forwarded(asked: FriendWindowAsked) -> character_message.Message {
  character_take_support.forwarded(
    intent: intent_character.AfterUnit(client_request.FriendWindow(asked:)),
    facts: facts_support.none(),
  )
}

/// The step on one of the client's requests.
pub fn asked(
  state state: State,
  rules rules: Rules,
  asked asked: FriendWindowAsked,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: forwarded(asked),
  )
}

/// The step on the store's answer to the save the character asked.
pub fn answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.OwnStatusAnswer,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Answered(
      outcome: character_ask.Answered(answer: store.ForOwnStatus(answer:)),
    ),
  )
}

/// The client's 0x3A7 with this number.
pub fn presence(number: Int) -> FriendWindowAsked {
  friend_window_asked.AccountSetPresence(
    message: AccountSetPresence(presence: friendship_presence.from_value(number)),
  )
}

pub fn replies(away away: String, busy busy: String) -> FriendWindowAsked {
  friend_window_asked.AccountSetAutoReplies(message: AccountSetAutoReplies(
    away_reply: away,
    busy_reply: busy,
  ))
}

pub fn nickname(name: String) -> FriendWindowAsked {
  friend_window_asked.AccountSetDisplayName(message: AccountSetDisplayName(
    name:,
  ))
}

pub fn note(note: String) -> FriendWindowAsked {
  friend_window_asked.AccountSetPublicNote(message: AccountSetPublicNote(note:))
}

pub fn strangers(ignores: Int) -> FriendWindowAsked {
  friend_window_asked.AccountSetIgnoreStrangers(
    message: AccountSetIgnoreStrangers(ignore_strangers: ignores),
  )
}

pub fn lock(blocked: Int) -> FriendWindowAsked {
  friend_window_asked.FriendshipSetLock(message: FriendshipSetLock(blocked:))
}

/// The client's 0x10C with these four flags: the left, the right and the back mark hidden, and
/// the near distance (`0x1403cc480`).
pub fn holomark(flags flags: #(Int, Int, Int, Int)) -> FriendWindowAsked {
  let #(hide_left, hide_right, hide_back, near) = flags
  friend_window_asked.HolomarkVisibility(message: HolomarkVisibility(
    hide_left:,
    hide_right:,
    hide_back:,
    near:,
  ))
}

/// The saves the outs ask, in order.
pub fn saves(outs: List(Out)) -> List(store.OwnStatusRequest) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(request: store.OwnStatusWrite(request:), ..) -> Ok(request)
      _ -> Error(Nil)
    }
  })
}

/// The row each save of the account writes, as its presence and busy reply.
pub fn kept(outs: List(Out)) -> List(#(FriendshipPresence, Option(String))) {
  list.map(saves(outs), fn(save) {
    let assert store.SaveAccountSocial(social:, ..) = save
      as "a save of the account's row"
    #(social.presence, social.busy_reply)
  })
}

/// The 0x3AA of this state.
pub fn presence_frame(rules: Rules, number: Int) -> Frame {
  Frame(
    message_id: account_presence.message_id,
    body: bit_stream.must(
      account_presence.AccountPresence(
        account_id: account(rules),
        presence: friendship_presence.from_value(number),
      ),
      account_presence.encode,
    ),
  )
}

pub fn name_frame(rules: Rules, name: String) -> Frame {
  Frame(
    message_id: account_display_name.message_id,
    body: bit_stream.must(
      account_display_name.AccountDisplayName(account_id: account(rules), name:),
      account_display_name.encode,
    ),
  )
}

pub fn note_frame(rules: Rules, note: String) -> Frame {
  Frame(
    message_id: account_public_note.message_id,
    body: bit_stream.must(
      account_public_note.AccountPublicNote(account_id: account(rules), note:),
      account_public_note.encode,
    ),
  )
}

pub fn flags_frame(word: Int) -> Frame {
  Frame(
    message_id: character_flags.message_id,
    body: bit_stream.must(
      character_flags.CharacterFlags(flags: word),
      character_flags.encode,
    ),
  )
}

pub fn privacy_frame(word: Int) -> Frame {
  Frame(
    message_id: account_privacy_flags.message_id,
    body: bit_stream.must(
      account_privacy_flags.AccountPrivacyFlags(flags: word),
      account_privacy_flags.encode,
    ),
  )
}

/// The 0x3C4 of a refusal of `text`.
pub fn refusal_frame(text: String, result: Int) -> Frame {
  Frame(
    message_id: friendship_result.message_id,
    body: bit_stream.must(
      friendship_result.FriendshipResult(name: text, result:),
      friendship_result.encode,
    ),
  )
}
