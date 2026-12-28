//// What the rule tests of the account friends share: a player, the client's requests as the unit
//// forwards them, the store's answers, and the frames, asks and tells of a step.

import bots/bot_frames
import character/character_take_support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ask, Invited}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/data/message/account_friend.{type AccountFriend}
import genesis_prime/data/message/account_friend_invite.{
  type AccountFriendInvite,
}
import genesis_prime/data/message/account_friend_invite_answer.{
  AccountFriendInviteAnswer,
}
import genesis_prime/data/message/account_friend_invite_by_email.{
  AccountFriendInviteByEmail,
}
import genesis_prime/data/message/account_friend_invite_by_friend.{
  AccountFriendInviteByFriend,
}
import genesis_prime/data/message/account_friend_invite_removed
import genesis_prime/data/message/account_friend_invite_seen.{
  AccountFriendInviteSeen,
}
import genesis_prime/data/message/account_friend_invites_received
import genesis_prime/data/message/account_friend_remove.{AccountFriendRemove}
import genesis_prime/data/message/account_friend_removed
import genesis_prime/data/message/account_friends_received
import genesis_prime/data/message/client_request
import genesis_prime/data/message/friend_window_asked.{type FriendWindowAsked}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/friendship/friend_tell
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/facts_support
import support/friendship_support

/// The first id of an account friendship and of an account friend invite (migration 0143).
pub const first_friendship = 562_949_953_421_312

pub const first_invite = 1_125_899_906_842_624

/// The server's time at the tests' steps, in Unix milliseconds.
pub fn now_ms() -> Int {
  step.unix_milliseconds(now: world_entry_support.now())
}

pub fn a_player() -> #(State, Rules) {
  friendship_support.a_player()
}

/// The player's account number.
pub fn own_account(rules rules: Rules) -> Int {
  let store.AccountId(id) = rules.account_id
  id
}

/// The character as the store's writes name it.
pub fn actor(state state: State, rules rules: Rules) -> store.AcceptParty {
  store.AcceptParty(
    account_id: rules.account_id,
    character_id: state.character_id,
    session_epoch: state.saves.session_epoch,
  )
}

/// A friend of the player's account as the store reads it, the `number`th.
pub fn friend(number number: Int) -> store.AccountFriend {
  store.AccountFriend(
    friendship_id: first_friendship + number,
    account_id: store.AccountId(1000 + number),
    name: "Friend " <> string.repeat("i", number),
    public_note: "note",
    last_played_unix_ms: Some(now_ms()),
    private_note: "",
  )
}

/// An invite waiting for the player's account, the `number`th.
pub fn invite(number number: Int) -> store.AccountInvite {
  store.AccountInvite(
    invite_id: first_invite + number,
    account_id: store.AccountId(2000 + number),
    name: "Asker",
    note: "hello",
    seen: False,
    milliseconds_left: 86_400_000 * 7,
  )
}

/// The step of the character's rule on one message.
pub fn step(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  character_rule.step(state:, rules:, now: world_entry_support.now(), message:)
}

/// The step on one of the client's requests, as the unit forwards it.
pub fn asked(
  state state: State,
  rules rules: Rules,
  asked asked: FriendWindowAsked,
) -> #(State, List(Out)) {
  step(
    state:,
    rules:,
    message: character_take_support.forwarded(
      intent: intent_character.AfterUnit(client_request.FriendWindow(asked:)),
      facts: facts_support.none(),
    ),
  )
}

pub fn by_email(email email: String, note note: String) -> FriendWindowAsked {
  friend_window_asked.AccountFriendInviteByEmail(
    message: AccountFriendInviteByEmail(email:, note:),
  )
}

pub fn by_friend(
  realm_id realm_id: Int,
  character_id character_id: Int,
  note note: String,
) -> FriendWindowAsked {
  friend_window_asked.AccountFriendInviteByFriend(
    message: AccountFriendInviteByFriend(realm_id:, character_id:, note:),
  )
}

pub fn answer_invite(
  invite_id invite_id: Int,
  accept accept: Int,
) -> FriendWindowAsked {
  friend_window_asked.AccountFriendInviteAnswer(
    message: AccountFriendInviteAnswer(invite_id:, accept:),
  )
}

pub fn seen(invite_id invite_id: Int) -> FriendWindowAsked {
  friend_window_asked.AccountFriendInviteSeen(message: AccountFriendInviteSeen(
    invite_id:,
  ))
}

pub fn remove(friendship_id friendship_id: Int) -> FriendWindowAsked {
  friend_window_asked.AccountFriendRemove(message: AccountFriendRemove(
    friendship_id:,
  ))
}

/// The step on the answer of the ask out.
pub fn outcome(
  state state: State,
  rules rules: Rules,
  outcome outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  step(state:, rules:, message: character_message.Answered(outcome:))
}

/// The step on the store's answer to the ask out.
pub fn answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.AccountFriendsAnswer,
) -> #(State, List(Out)) {
  outcome(
    state:,
    rules:,
    outcome: character_ask.Answered(answer: store.ForAccountFriends(answer:)),
  )
}

/// The character after the entry's mail listing was answered, which asks for the account's list.
pub fn entered(state state: State, rules rules: Rules) -> #(State, List(Out)) {
  let #(state, _) =
    step(
      state:,
      rules:,
      message: character_message.MailEntered(own_realm: rules.realm_id),
    )
  outcome(
    state:,
    rules:,
    outcome: character_ask.Answered(
      answer: store.ForMail(
        answer: store.DueMail(
          mails: [],
          gone: [],
          next_in_ms: None,
          destroyed: [],
        ),
      ),
    ),
  )
}

/// The character after its entry's read listed these friends and invites, and what it wrote.
pub fn holding(
  state state: State,
  rules rules: Rules,
  friends friends: List(store.AccountFriend),
  invites invites: List(store.AccountInvite),
) -> #(State, List(Out)) {
  let #(state, _) = entered(state:, rules:)
  answered(
    state:,
    rules:,
    answer: store.AccountFriendsListed(friends:, invites:),
  )
}

/// A tell that the account's friends may have changed reaches the character.
pub fn told(state state: State, rules rules: Rules) -> #(State, List(Out)) {
  step(
    state:,
    rules:,
    message: character_message.FriendTold(
      tell: friend_tell.AccountFriendsChanged,
    ),
  )
}

/// The requests of the account friends the outs ask, with the kind each is asked as.
pub fn asks(
  outs outs: List(Out),
) -> List(#(store.AccountFriendsRequest, character_ask.Kind)) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(request: store.AccountFriends(request:), kind:) ->
        Ok(#(request, kind))
      _ -> Error(Nil)
    }
  })
}

pub fn requests(outs outs: List(Out)) -> List(store.AccountFriendsRequest) {
  list.map(asks(outs:), fn(ask) { ask.0 })
}

pub fn frames(outs outs: List(Out)) -> List(Frame) {
  friendship_support.written(outs:)
}

pub fn ids(outs outs: List(Out)) -> List(Int) {
  driver.written_ids(outs:)
}

/// The name and result of each 0x03C4 written.
pub fn results(outs outs: List(Out)) -> List(#(String, Int)) {
  friendship_support.results_of(outs:)
}

/// The log lines of a step, of any level.
pub fn lines(outs outs: List(Out)) -> List(String) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.Log(level: LogInfo, text:)
      | character_out.Log(level: LogWarning, text:)
      | character_out.Log(level: LogError, text:) -> Ok(text)
      character_out.Ends(text:, ..) -> Ok(text)
      _ -> Error(Nil)
    }
  })
}

/// Each name told a change of the account's friends, in order, and a check that each was told by
/// a watch, the tell through it and the watch's end.
pub fn told_names(outs outs: List(Out)) -> List(String) {
  let effects =
    list.filter_map(outs, fn(out) {
      case out {
        Invited(effect:) -> Ok(effect)
        _ -> Error(Nil)
      }
    })
  names_of(effects, [])
}

fn names_of(
  effects: List(friend_invite.ShellEffect),
  names: List(String),
) -> List(String) {
  case effects {
    [] -> list.reverse(names)
    [
      friend_invite.Watch(watch:, target: step.CharacterNamed(folded_name:)),
      friend_invite.TellWatched(
        watch: told,
        tell: friend_tell.AccountFriendsChanged,
      ),
      friend_invite.Unwatch(watch: ended),
      ..rest
    ]
      if watch == told && told == ended
    -> names_of(rest, [folded_name, ..names])
    _ -> panic as "each name is told by a watch, the tell and the watch's end"
  }
}

pub fn friends_in(outs outs: List(Out)) -> List(AccountFriend) {
  friends_framed(frames(outs:))
}

/// The friends of each 0x03A3 among the frames.
pub fn friends_framed(frames: List(Frame)) -> List(AccountFriend) {
  bot_frames.decoded(
    frames,
    account_friends_received.message_id,
    account_friends_received.decode,
  )
  |> list.flat_map(fn(sent) { sent.friends })
}

pub fn invites_in(outs outs: List(Out)) -> List(AccountFriendInvite) {
  invites_framed(frames(outs:))
}

/// The invites of each 0x039F among the frames.
pub fn invites_framed(frames: List(Frame)) -> List(AccountFriendInvite) {
  bot_frames.decoded(
    frames,
    account_friend_invites_received.message_id,
    account_friend_invites_received.decode,
  )
  |> list.flat_map(fn(sent) { sent.invites })
}

/// The friendship id of each 0x03B0 written.
pub fn friends_gone(outs outs: List(Out)) -> List(Int) {
  friends_gone_framed(frames(outs:))
}

/// The friendship id of each 0x03B0 among the frames.
pub fn friends_gone_framed(frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(
    frames,
    account_friend_removed.message_id,
    account_friend_removed.decode,
  )
  |> list.map(fn(sent) { sent.friendship_id })
}

/// The account and invite id of each 0x03A0 written.
pub fn invites_gone(outs outs: List(Out)) -> List(#(Int, Int)) {
  invites_gone_framed(frames(outs:))
}

/// The account and invite id of each 0x03A0 among the frames.
pub fn invites_gone_framed(frames: List(Frame)) -> List(#(Int, Int)) {
  bot_frames.decoded(
    frames,
    account_friend_invite_removed.message_id,
    account_friend_invite_removed.decode,
  )
  |> list.map(fn(sent) { #(sent.account_id, sent.invite_id) })
}
