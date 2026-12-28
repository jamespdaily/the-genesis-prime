//// What the tests of the friend invites share (`friendship_invite_rule_test`,
//// `game_connection_friend_invite_test`, `connection_state_test`): the senders and tells the
//// rule is given, the held and pending invites it is started with, the invite effects the
//// character's outs carry and the 0x03BA, 0x03BB and 0x03C4 frames it writes read back into
//// their fields.
//// Expected values come from `opcode.0x3ba`, `opcode.0x3bb`, `opcode.0x3bc` and `opcode.0x3c4`
//// (the layouts the generated codecs hold) and from the tests' own choices, which each test names.

import bots/bot_frames
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ask, Invited}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/friendship
import genesis_prime/character/message as character_message
import genesis_prime/data/message/friendship_invite.{type FriendshipInvite}
import genesis_prime/data/message/friendship_invite_answer.{
  type FriendshipInviteAnswer,
}
import genesis_prime/data/message/friendship_invite_removed
import genesis_prime/data/message/friendship_invite_response.{
  FriendshipInviteResponse,
}
import genesis_prime/data/message/friendship_invites_received
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store
import genesis_prime/shared/friendship/friend_tell
import gleam/int
import gleam/list
import support/character_rule_driver_support as driver
import support/friendship_support

/// The invite id the first invite a character holds gets.
pub const first_invite_id = 1

/// The watch number the first invite a character sends gets (`friend_invite.none`).
pub const first_watch = 1_000_000_000

/// The most invites a character holds, and the most it has sent and not seen answered: the
/// server's own guesses.
pub const held_limit = 100

pub const pending_limit = 20

/// The result numbers the rule sends, from `lua.FriendshipLib.FriendshipResult`.
pub const declined = 2

pub const already_friend = 3

pub const player_offline = 4

pub const request_not_found = 7

pub const invite_timed_out = 8

pub const too_many_invites = 9

pub const friend_list_full = 11

pub const friend_invited = 17

pub const too_many_requests = 16

/// The sender the tests' invites carry: the character `number` named `name`, of the tests'
/// realm, the account 5 and its first login epoch.
pub fn sender(number number: Int, name name: String) -> friend_tell.Sender {
  let assert Ok(epoch) = store.session_epoch(number: 1)
    as "1 is a login epoch the store can give"
  friend_tell.Sender(
    realm_id: friendship_support.realm(),
    character_id: number,
    name:,
    class_id: 4,
    path_id: 1,
    level: 12,
    account_id: store.AccountId(5),
    epoch:,
  )
}

/// The invite the connection 8 tells the invitee `invitee`: the sender's own watch number, its
/// character, the note.
pub fn invite_tell(
  sender sender: friend_tell.Sender,
  watch watch: Int,
  invitee invitee: Int,
  note note: String,
) -> friend_tell.Tell {
  friend_tell.Invite(from: ConnectionId(8), watch:, invitee:, sender:, note:)
}

/// The invite `id`, held by the character, sent by `sender` through the connection 8 on the
/// watch `watch` for the invitee `invitee`.
pub fn held_invite(
  id id: Int,
  sender sender: friend_tell.Sender,
  watch watch: Int,
  invitee invitee: Int,
  note note: String,
) -> friend_invite.Held {
  friend_invite.Held(
    id:,
    from: ConnectionId(8),
    watch:,
    invitee:,
    sender:,
    note:,
  )
}

/// The invites of a character that holds `held` and has sent `pending`, the next invite id
/// `next_id` and the next watch `first_watch` plus the count of what it sent.
pub fn invites(
  held held: List(friend_invite.Held),
  pending pending: List(friend_invite.Pending),
  next_id next_id: Int,
) -> friend_invite.Invites {
  friend_invite.Invites(
    held:,
    pending:,
    next_id:,
    next_watch: first_watch + list.length(pending),
  )
}

/// The pending invite on the watch `watch` to the character `target` named `name`, asked in the
/// tests' realm.
pub fn pending_invite(
  watch watch: Int,
  target target: Int,
  name name: String,
) -> friend_invite.Pending {
  friend_invite.Pending(
    watch:,
    realm: friendship_support.realm(),
    target:,
    name:,
  )
}

/// The character holding these invites.
pub fn holding(
  state state: State,
  invites invites: friend_invite.Invites,
) -> State {
  character.State(..state, invites:)
}

/// The rule's step on the friend tell `tell`.
pub fn told(
  state state: State,
  rules rules: Rules,
  tell tell: friend_tell.Tell,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.FriendTold(tell:),
  )
}

/// The rule's step on the client's answer to the invite `id`: the client's 0x03BC.
pub fn answered(
  state state: State,
  rules rules: Rules,
  id id: Int,
  answer answer: FriendshipInviteAnswer,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  friendship_support.taken_asked(
    state:,
    rules:,
    asked: friendship.AnswersInvite(message: FriendshipInviteResponse(
      invite_id: id,
      response: answer,
    )),
    own_realm:,
  )
}

/// The rule's step on the timer of the invite `id`.
pub fn timer_fired(
  state state: State,
  rules rules: Rules,
  id id: Int,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Timer(timer: character_message.InviteTimer(
      invite: id,
    )),
  )
}

/// The invite effects the outs carry, in order.
pub fn effects_of(outs outs: List(Out)) -> List(friend_invite.ShellEffect) {
  list.filter_map(outs, fn(out) {
    case out {
      Invited(effect:) -> Ok(effect)
      _ -> Error(Nil)
    }
  })
}

/// The tells the outs make, each with where it goes: the watch it goes through, or the connection.
pub fn tells_of(outs outs: List(Out)) -> List(friend_tell.Tell) {
  list.filter_map(effects_of(outs:), fn(effect) {
    case effect {
      friend_invite.TellWatched(tell:, ..) | friend_invite.Tell(tell:, ..) ->
        Ok(tell)
      _ -> Error(Nil)
    }
  })
}

/// The watches the outs make, each with the address it watches.
pub fn watches_of(outs outs: List(Out)) -> List(#(Int, step.Address)) {
  list.filter_map(effects_of(outs:), fn(effect) {
    case effect {
      friend_invite.Watch(watch: step.WatchId(number), target:) ->
        Ok(#(number, target))
      _ -> Error(Nil)
    }
  })
}

/// The watches the outs end.
pub fn unwatched_of(outs outs: List(Out)) -> List(Int) {
  list.filter_map(effects_of(outs:), fn(effect) {
    case effect {
      friend_invite.Unwatch(watch: step.WatchId(number)) -> Ok(number)
      _ -> Error(Nil)
    }
  })
}

/// The invites whose timers the outs start.
pub fn timers_started_of(outs outs: List(Out)) -> List(Int) {
  list.filter_map(effects_of(outs:), fn(effect) {
    case effect {
      friend_invite.StartsTimer(invite:) -> Ok(invite)
      _ -> Error(Nil)
    }
  })
}

/// The invites whose timers the outs cancel.
pub fn timers_cancelled_of(outs outs: List(Out)) -> List(Int) {
  list.filter_map(effects_of(outs:), fn(effect) {
    case effect {
      friend_invite.CancelsTimer(invite:) -> Ok(invite)
      _ -> Error(Nil)
    }
  })
}

/// The invites of each 0x03BA the outs write, in order.
pub fn shown_of(outs outs: List(Out)) -> List(FriendshipInvite) {
  list.flat_map(
    bot_frames.decoded(
      friendship_support.written(outs:),
      friendship_invites_received.message_id,
      friendship_invites_received.decode,
    ),
    fn(received) { received.invites },
  )
}

/// The invite id of each 0x03BB the outs write, in order.
pub fn removed_invites_of(outs outs: List(Out)) -> List(Int) {
  list.map(
    bot_frames.decoded(
      friendship_support.written(outs:),
      friendship_invite_removed.message_id,
      friendship_invite_removed.decode,
    ),
    fn(removed) { removed.invite_id },
  )
}

/// The ids of the frames the outs write.
pub fn written_ids(outs outs: List(Out)) -> List(Int) {
  driver.written_ids(outs:)
}

/// The numbers 1 up to `to`.
pub fn counting(to to: Int) -> List(Int) {
  int.range(from: 1, to: to + 1, with: [], run: fn(numbers, number) {
    [number, ..numbers]
  })
  |> list.reverse
}

/// The ask the accept of the held invite `held` makes for the character `state` under `rules`:
/// the accepter's account, character and epoch, the sender's as the invite carries them, and the
/// most friends a list holds, held as the kind `Accepting`.
pub fn accept_ask(
  state state: State,
  rules rules: Rules,
  held held: friend_invite.Held,
) -> Out {
  Ask(
    request: store.Friendships(request: store.AcceptFriendship(
      accepter: store.AcceptParty(
        account_id: rules.account_id,
        character_id: state.character_id,
        session_epoch: state.saves.session_epoch,
      ),
      inviter: store.AcceptParty(
        account_id: held.sender.account_id,
        character_id: store.character_id(number: held.sender.character_id),
        session_epoch: held.sender.epoch,
      ),
      limit: friendship_support.list_limit,
    )),
    kind: character_ask.Accepting(invite: held),
  )
}

/// The store's answer to an accept: the accepter's friend row about the sender `sender`, with the
/// friendship id `accepter_id`, and the sender's row about the accepter `own`, with
/// `inviter_id`.
pub fn accepted_rows(
  own own: Int,
  sender sender: Int,
  accepter_id accepter_id: Int,
  inviter_id inviter_id: Int,
) -> store.FriendshipsAnswer {
  store.FriendshipsAccepted(
    accepter: friendship_support.entry(
      id: accepter_id,
      other: sender,
      number: 0,
      note: "",
    ),
    inviter: friendship_support.entry(
      id: inviter_id,
      other: own,
      number: 0,
      note: "",
    ),
  )
}
