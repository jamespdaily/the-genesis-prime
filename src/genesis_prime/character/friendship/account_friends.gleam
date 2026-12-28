//// Friends kept for the whole account: the client's 0x0397, 0x0398, 0x039D, 0x03A1, 0x03A2 and
//// 0x03AF, the add by name of the type 8, and the read of the account's list. A pure rule: the
//// character's rule asks the store, carries the effects out, tells the characters of the other
//// account and reads the list again.
////
//// ```
//// 0x0397, 0x0398, add by name ─▶ asked ─▶ Settled(effects)      a refusal, no ask
//// 0x039D, 0x03A1, 0x03A2,     ─▶       └▶ Writes(request, sent) ─ the store writes ─▶ written
////   0x03AF
////   written ─▶ Done: the result, the note or what is gone (0x03C4, 0x03AE, 0x03A0, 0x03B0),
////              the names to tell, and whether the list is read again
//// entry, a tell, an own write ─ the store reads ─▶ listed ─▶ gone: 0x03B0, 0x03A0
////                                                        └▶ then new: 0x03A3, 0x039F
//// ```
////
//// - What the client was told is held by friendship id and invite id, so a read sends only what
////   differs from it. The client passes over an account friend it holds (`opcode.0x3a3.adds`), so
////   what is gone goes first. What changes of a friend it holds is the round's
////   (genesis_prime/character/friendship/account_status).
//// - A private note is stored on the player's own side of the friendship, at most 64 units with
////   no line break (`0x1403e0b60.account_rules`), and the client is told what the store holds.
////   A 0x039D with a number other than 2 is logged as unhandled (`opcode.0x39d`).
//// - A map change keeps what is held (`0x1405dd5a0.lists_map_change`); an entry from character
////   select starts with nothing held (`0x1405dd5a0.lists_lifetime`).
//// - An email is 5 to 250 units with no space, and the note beside it at most 128
////   (`0x1403e0b60.account_rules`, `0x1403e0b60.rule_21_and_22`).
//// - An invite by email never tells whether an account has the address (`invite_result`), and no
////   ask kind or log line holds the address (`Sent`).
//// - A friend is shown offline by a time of last play other than 0 (`0x1405dcee0.offline`).

import genesis_prime/character/character_name
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/friendship
import genesis_prime/data/gap
import genesis_prime/data/message/account_friend.{
  type AccountFriend, AccountFriend,
}
import genesis_prime/data/message/account_friend_invite.{
  type AccountFriendInvite, AccountFriendInvite,
}
import genesis_prime/data/message/account_friend_invite_answer.{
  type AccountFriendInviteAnswer,
}
import genesis_prime/data/message/account_friend_invite_by_email.{
  type AccountFriendInviteByEmail,
}
import genesis_prime/data/message/account_friend_invite_by_friend.{
  type AccountFriendInviteByFriend,
}
import genesis_prime/data/message/account_friend_invite_removed.{
  AccountFriendInviteRemoved,
}
import genesis_prime/data/message/account_friend_invite_seen.{
  type AccountFriendInviteSeen,
}
import genesis_prime/data/message/account_friend_invites_received.{
  AccountFriendInvitesReceived,
}
import genesis_prime/data/message/account_friend_private_note.{
  AccountFriendPrivateNote,
}
import genesis_prime/data/message/account_friend_private_note_set.{
  type AccountFriendPrivateNoteSet, AccountFriendPrivateNoteSet,
}
import genesis_prime/data/message/account_friend_remove.{
  type AccountFriendRemove,
}
import genesis_prime/data/message/account_friend_removed.{AccountFriendRemoved}
import genesis_prime/data/message/account_friends_received.{
  AccountFriendsReceived,
}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/text_rule
import genesis_prime/platform/last_online
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogInfo, LogWarning}
import genesis_prime/platform/store/store.{type AccountId}
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/option
import gleam/string

/// The most account friends an account holds.
pub const friend_limit = 100

/// The most invites that wait for an account.
pub const invite_limit = 10

/// How long an invite waits for its answer, in seconds.
pub const invite_wait_seconds = 604_800

/// One friend the client was told: the friendship's id and the other account.
pub type HeldFriend {
  HeldFriend(friendship_id: Int, account_id: AccountId)
}

/// One invite the client was told: its id, the inviting account and whether it was seen.
pub type HeldInvite {
  HeldInvite(invite_id: Int, account_id: AccountId, seen: Bool)
}

/// What the client was told of the account's friends and invites.
pub type State {
  /// Before the entry's first read: the client holds nothing, and a tell is dropped.
  NotRead
  Read(friends: List(HeldFriend), invites: List(HeldInvite))
}

/// What the client, or the friendship rule, asked of the account's friends.
pub type Asked {
  /// 0x0397.
  InvitesByEmail(message: AccountFriendInviteByEmail)
  /// 0x0398.
  InvitesFriend(message: AccountFriendInviteByFriend)
  /// 0x03B4 of the type 8, whose checks the friendship rule made.
  InvitesByName(name: String, note: String)
  /// 0x03A1.
  Answers(message: AccountFriendInviteAnswer)
  /// 0x03A2.
  Sees(message: AccountFriendInviteSeen)
  /// 0x03AF.
  Removes(message: AccountFriendRemove)
  /// 0x039D.
  SetsNote(message: AccountFriendPrivateNoteSet)
}

/// The three ways an invite names the invited account.
pub type Way {
  ByEmail
  ByName
  ByFriend
}

/// The write a rule asked, with what the store's answer does not carry. It is an ask kind, which
/// log lines hold, so it never holds a typed email: an invite's `name` is empty for one.
pub type Sent {
  Inviting(way: Way, name: String)
  Accepting(invite_id: Int)
  Declining(invite_id: Int)
  Seeing(invite_id: Int)
  Removing(friendship_id: Int)
  /// The note itself is in the store's answer, so no ask kind holds it.
  Noting(friendship_id: Int)
}

/// What the rule carries out, in order.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
}

/// What the rule does with a request.
pub type Plan {
  /// The request is answered or logged here: nothing is asked.
  Settled(state: State, effects: List(Effect))
  /// The store is asked to write.
  Writes(state: State, request: store.AccountFriendsRequest, sent: Sent)
}

/// What the answer to the read of the account's list leaves: what the client holds, the frames
/// and the friends the list has.
pub type Listed {
  Listed(
    state: State,
    effects: List(Effect),
    friends: List(store.AccountFriend),
  )
}

/// The friendship id of each account friend the client was told of.
pub fn held_friendships(state state: State) -> List(Int) {
  list.map(held_friends(state), fn(held) { held.friendship_id })
}

/// What the store's answer to a write leaves: what the client holds, the effects, the characters
/// to tell and whether the account's list is read again.
pub type Done {
  Done(state: State, effects: List(Effect), tell: List(String), reads: Bool)
}

/// The client's result for an invite to a player whose inviter's list is full
/// (`lua.FriendshipLib.FriendshipResult`): a guess.
const inviter_full = 14

/// The client's result for an address its own rule 21 refuses.
const invalid_email = 34

/// The client's result for an account that ignores the requests of strangers: a guess.
const refuses_strangers = 36

/// The units of an email by the client's text rule 21 (`0x1403e0b60.account_rules`).
const email_least_units = 5

const email_most_units = 250

/// The units of an invite's note by the client's text rule 22.
const note_units = 128

/// The units of a private note by the client's text rule 19 (`0x1403e0b60.account_rules`).
const private_note_units = 64

/// The one number a 0x039D that sets a note carries (`opcode.0x39d`).
const note_kind = 2

/// The client's answer bit that accepts an invite (`opcode.0x3a1`).
const accepts = 1

/// The name a 0x03C4 carries for an invite by email, and for an answer or a removal: none, as
/// the client prints the result's text alone (`opcode.0x3c4.empty_name`).
const no_name = ""

/// What the account friends leave to build.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "ten accounts working together can fill a player's waiting invites by email and then read 16 by the player's character name, which ties the email to the name",
      "a read of the list that fails at the entry: the player sees no account friends and no reason, until the next map change, tell, own accept, decline or removal, or login",
      "the client's word filter, which the server does not apply to the note of an invite",
      "the report of an account friend invite (report source 9), which is logged as unhandled",
      "the type of an account friend invite, sent as 0",
      "the results 38 and 40, which are never sent",
      "gifts to account friends (0x03F1)",
      "a typed text that holds half of a surrogate pair: the client's text rule passes it, but the decoded value is a string that cannot hold it, so the connection ends at the decode",
      "the server's own choices, marked guesses: which result answers which case of an invite; 17 for an invite the invited player's character ignores and for one that waits; 26 for an invite by name only; 14 for the inviter's full list; the inviter hears nothing of a decline; the name shown for an account with no character; the limits of 100 friends and 10 waiting invites; an invite waits 7 days",
    ],
    fn(missing) { gap.Entry(area: "Account friends", missing:) },
  )
}

/// The client's result for the case the store judged of an invite sent this way. By email, every
/// case that would tell whether an account has the address reads as invited.
pub fn invite_result(
  judged judged: store.AccountInviteCase,
  way way: Way,
) -> Int {
  let told_of = fn(result) {
    case way {
      ByEmail -> friend_invite.friend_invited
      ByName | ByFriend -> result
    }
  }
  case judged {
    store.JudgedOwnFriendsFull -> number(friendship.MaxFriends)
    store.JudgedNobodyFound -> told_of(number(friendship.PlayerNotFound))
    store.JudgedOwnAccount -> number(friendship.CannotInviteSelf)
    store.JudgedAlreadyFriends ->
      told_of(number(friendship.PlayerAlreadyFriend))
    store.JudgedCharacterBlocks -> told_of(friend_invite.player_blocks_requests)
    store.JudgedRefusesStrangers -> told_of(refuses_strangers)
    store.JudgedInvitesFull -> told_of(friend_invite.too_many_requests)
    store.JudgedInviteWaits | store.JudgedIgnored | store.JudgedStored ->
      friend_invite.friend_invited
  }
}

fn number(refusal: friendship.Refusal) -> Int {
  friendship.result_number(refusal:)
}

fn result(name name: String, result result: Int) -> Effect {
  Send(frame: friendship.result_frame_of(name:, result:))
}

/// What the request `asked` leads to, for the character `actor` holding these friend entries,
/// on the realm `own_realm`. `friend_name` is the name of a held friend by its character id.
pub fn asked(
  state state: State,
  asked asked: Asked,
  actor actor: store.AcceptParty,
  own_realm own_realm: Int,
  friendships friendships: List(store.HeldFriendship),
  friend_name friend_name: fn(Int) -> String,
) -> Plan {
  case asked {
    InvitesByEmail(message:) -> {
      let email = message.email
      use <- bool.guard(
        when: !text_rule.fits(
          text: email,
          least: email_least_units,
          most: email_most_units,
          line_breaks_allowed: False,
        )
          || string.contains(email, " "),
        return: Settled(state:, effects: [
          result(name: no_name, result: invalid_email),
        ]),
      )
      invited_with_note(
        state:,
        actor:,
        invitee: store.InviteeByEmail(email:),
        note: message.note,
        way: ByEmail,
        name: no_name,
      )
    }
    InvitesFriend(message:) -> {
      let character_id = message.character_id
      use <- bool.guard(
        when: message.realm_id != own_realm,
        return: Settled(state:, effects: [
          result(name: no_name, result: number(friendship.RealmNotFound)),
        ]),
      )
      case friendship.held_friend(held: friendships, number: character_id) {
        Error(Nil) ->
          Settled(state:, effects: [
            result(name: no_name, result: number(friendship.FriendshipNotFound)),
          ])
        Ok(held) ->
          invited_with_note(
            state:,
            actor:,
            invitee: store.InviteeByCharacter(character_id: held),
            note: message.note,
            way: ByFriend,
            name: friend_name(character_id),
          )
      }
    }
    InvitesByName(name:, note:) ->
      writes_invite(
        state:,
        actor:,
        invitee: store.InviteeByName(folded_name: character_name.fold(name:)),
        note:,
        way: ByName,
        name:,
      )
    Answers(message:) -> answers(state:, actor:, message:)
    Sees(message:) -> sees(state:, actor:, invite_id: message.invite_id)
    Removes(message:) ->
      removes(state:, actor:, friendship_id: message.friendship_id)
    SetsNote(message:) -> sets_note(state:, actor:, message:)
  }
}

fn sets_note(
  state state: State,
  actor actor: store.AcceptParty,
  message message: AccountFriendPrivateNoteSet,
) -> Plan {
  let AccountFriendPrivateNoteSet(friendship_id:, private_data_kind:, note:) =
    message
  use <- bool.guard(
    when: private_data_kind != note_kind,
    return: Settled(state:, effects: [
      Log(
        LogInfo,
        "unhandled: a private data change of an account friend of the kind "
          <> int.to_string(private_data_kind),
      ),
    ]),
  )
  use <- bool.guard(
    when: !text_rule.fits(
      text: note,
      least: 0,
      most: private_note_units,
      line_breaks_allowed: False,
    ),
    return: Settled(state:, effects: [
      result(name: no_name, result: number(friendship.InvalidNote)),
    ]),
  )
  case list.contains(held_friendships(state), friendship_id) {
    False ->
      Settled(state:, effects: [
        result(name: no_name, result: number(friendship.FriendshipNotFound)),
      ])
    True ->
      Writes(
        state:,
        request: store.SetAccountFriendNote(actor:, friendship_id:, note:),
        sent: Noting(friendship_id:),
      )
  }
}

/// The invite once its note passes the client's rule 22.
fn invited_with_note(
  state state: State,
  actor actor: store.AcceptParty,
  invitee invitee: store.AccountInvitee,
  note note: String,
  way way: Way,
  name name: String,
) -> Plan {
  use <- bool.guard(
    when: !text_rule.fits(
      text: note,
      least: 0,
      most: note_units,
      line_breaks_allowed: False,
    ),
    return: Settled(state:, effects: [
      result(name:, result: number(friendship.InvalidNote)),
    ]),
  )
  writes_invite(state:, actor:, invitee:, note:, way:, name:)
}

fn writes_invite(
  state state: State,
  actor actor: store.AcceptParty,
  invitee invitee: store.AccountInvitee,
  note note: String,
  way way: Way,
  name name: String,
) -> Plan {
  Writes(
    state:,
    request: store.InviteAccountFriend(
      actor:,
      invitee:,
      note:,
      friend_limit:,
      invite_limit:,
      wait_seconds: invite_wait_seconds,
    ),
    sent: Inviting(way:, name:),
  )
}

fn held_invites(state: State) -> List(HeldInvite) {
  case state {
    NotRead -> []
    Read(invites:, ..) -> invites
  }
}

fn held_friends(state: State) -> List(HeldFriend) {
  case state {
    NotRead -> []
    Read(friends:, ..) -> friends
  }
}

/// The invite the client was told under this id, if it holds one.
fn held_invite(state: State, invite_id: Int) -> Result(HeldInvite, Nil) {
  list.find(held_invites(state), fn(held) { held.invite_id == invite_id })
}

fn answers(
  state state: State,
  actor actor: store.AcceptParty,
  message message: AccountFriendInviteAnswer,
) -> Plan {
  let invite_id = message.invite_id
  case held_invite(state, invite_id) {
    Error(Nil) ->
      Settled(state:, effects: [
        result(name: no_name, result: friend_invite.request_not_found),
      ])
    Ok(held) ->
      case message.accept == accepts {
        True ->
          Writes(
            state:,
            request: store.AcceptAccountInvite(
              actor:,
              invite_id:,
              inviter: held.account_id,
              friend_limit:,
            ),
            sent: Accepting(invite_id:),
          )
        False ->
          Writes(
            state:,
            request: store.DeclineAccountInvite(
              actor:,
              invite_id:,
              inviter: held.account_id,
            ),
            sent: Declining(invite_id:),
          )
      }
  }
}

fn sees(
  state state: State,
  actor actor: store.AcceptParty,
  invite_id invite_id: Int,
) -> Plan {
  case held_invite(state, invite_id) {
    Error(Nil) ->
      Settled(state:, effects: [
        Log(
          LogInfo,
          "an account friend invite the player does not hold was marked seen: "
            <> int.to_string(invite_id),
        ),
      ])
    Ok(HeldInvite(seen: True, ..)) -> Settled(state:, effects: [])
    Ok(held) ->
      Writes(
        state: Read(
          friends: held_friends(state),
          invites: list.map(held_invites(state), fn(each) {
            case each.invite_id == invite_id {
              True -> HeldInvite(..each, seen: True)
              False -> each
            }
          }),
        ),
        request: store.SeeAccountInvite(
          actor:,
          invite_id:,
          inviter: held.account_id,
        ),
        sent: Seeing(invite_id:),
      )
  }
}

fn removes(
  state state: State,
  actor actor: store.AcceptParty,
  friendship_id friendship_id: Int,
) -> Plan {
  case
    list.find(held_friends(state), fn(held) {
      held.friendship_id == friendship_id
    })
  {
    Error(Nil) ->
      Settled(state:, effects: [
        result(name: no_name, result: number(friendship.FriendshipNotFound)),
      ])
    Ok(held) ->
      Writes(
        state:,
        request: store.RemoveAccountFriend(
          actor:,
          friendship_id:,
          friend: held.account_id,
        ),
        sent: Removing(friendship_id:),
      )
  }
}

/// What the store's answer to the write `sent` leaves, or `Error` when the answer is none it has.
pub fn written(
  state state: State,
  sent sent: Sent,
  answer answer: store.AccountFriendsAnswer,
  account_id account_id: AccountId,
) -> Result(Done, Nil) {
  let done = fn(state, effects, tell, reads) {
    Ok(Done(state:, effects:, tell:, reads:))
  }
  let refused = fn(number) { [result(name: no_name, result: number)] }
  // An invite that cannot be accepted any more is taken away, with the result that says why.
  let refused_and_gone = fn(invite_id, number) {
    let #(state, gone) = invite_gone(state:, invite_id:, account_id:)
    done(state, list.append(refused(number), gone), [], False)
  }
  case sent, answer {
    _, store.AccountFriendsNotHeld ->
      done(
        state,
        [
          Log(
            LogWarning,
            "a write of the account's friends changed nothing: the character's login has moved on",
          ),
        ],
        [],
        False,
      )
    Inviting(way:, name:), store.AccountInviteJudged(judged:, other_names:) ->
      done(
        state,
        [result(name:, result: invite_result(judged:, way:))],
        // Only a stored invite has anything for the other account to read.
        bool.guard(
          when: judged != store.JudgedStored,
          return: [],
          otherwise: fn() { other_names },
        ),
        False,
      )
    Accepting(invite_id:), store.AccountInviteAccepted(other_names:) -> {
      let #(state, gone) = invite_gone(state:, invite_id:, account_id:)
      done(state, gone, other_names, True)
    }
    Accepting(..), store.AccountInviteOwnFull ->
      done(state, refused(number(friendship.MaxFriends)), [], False)
    Accepting(..), store.AccountInviteInviterFull ->
      done(state, refused(inviter_full), [], False)
    Accepting(invite_id:), store.AccountInviteRanOut ->
      refused_and_gone(invite_id, friend_invite.timed_out)
    Accepting(invite_id:), store.AccountInviteMissing ->
      refused_and_gone(invite_id, friend_invite.request_not_found)
    Declining(invite_id:), store.AccountInviteDeclined -> {
      let #(state, gone) = invite_gone(state:, invite_id:, account_id:)
      done(state, gone, [], True)
    }
    Seeing(..), store.AccountInviteSeen -> done(state, [], [], False)
    Removing(friendship_id:), store.AccountFriendRemoved(other_names:) -> {
      let #(state, gone) = friend_gone(state:, friendship_id:)
      done(state, gone, other_names, True)
    }
    Removing(friendship_id:), store.AccountFriendMissing -> {
      let #(state, gone) = friend_gone(state:, friendship_id:)
      done(state, gone, [], True)
    }
    Noting(friendship_id:), store.AccountFriendNoted(note:) ->
      done(state, [note_frame(friendship_id:, note:)], [], False)
    // The friendship was removed as the note was written: the next read says so.
    Noting(..), store.AccountFriendMissing ->
      done(state, refused(number(friendship.FriendshipNotFound)), [], False)
    // An answer of another write, or of the read.
    _, store.AccountFriendsListed(..)
    | _, store.AccountInviteJudged(..)
    | _, store.AccountInviteAccepted(..)
    | _, store.AccountInviteOwnFull
    | _, store.AccountInviteInviterFull
    | _, store.AccountInviteRanOut
    | _, store.AccountInviteMissing
    | _, store.AccountInviteDeclined
    | _, store.AccountInviteSeen
    | _, store.AccountFriendRemoved(..)
    | _, store.AccountFriendMissing
    | _, store.AccountFriendNoted(..)
    -> Error(Nil)
  }
}

fn invite_gone(
  state state: State,
  invite_id invite_id: Int,
  account_id account_id: AccountId,
) -> #(State, List(Effect)) {
  #(
    Read(
      friends: held_friends(state),
      invites: list.filter(held_invites(state), fn(held) {
        held.invite_id != invite_id
      }),
    ),
    [invite_removed_frame(account_id:, invite_id:)],
  )
}

fn friend_gone(
  state state: State,
  friendship_id friendship_id: Int,
) -> #(State, List(Effect)) {
  #(
    Read(
      friends: list.filter(held_friends(state), fn(held) {
        held.friendship_id != friendship_id
      }),
      invites: held_invites(state),
    ),
    [friend_removed_frame(friendship_id)],
  )
}

fn invite_removed_frame(
  account_id account_id: AccountId,
  invite_id invite_id: Int,
) -> Effect {
  let store.AccountId(account_id) = account_id
  Send(frame: Frame(
    message_id: account_friend_invite_removed.message_id,
    body: bit_stream.must(
      AccountFriendInviteRemoved(account_id:, invite_id:),
      account_friend_invite_removed.encode,
    ),
  ))
}

fn note_frame(friendship_id friendship_id: Int, note note: String) -> Effect {
  Send(frame: Frame(
    message_id: account_friend_private_note.message_id,
    body: bit_stream.must(
      AccountFriendPrivateNote(friendship_id:, note:),
      account_friend_private_note.encode,
    ),
  ))
}

fn friend_removed_frame(friendship_id: Int) -> Effect {
  Send(frame: Frame(
    message_id: account_friend_removed.message_id,
    body: bit_stream.must(
      AccountFriendRemoved(friendship_id:),
      account_friend_removed.encode,
    ),
  ))
}

/// What the answer to the read of the account's list leaves: only what differs from what the
/// client holds is sent, the friends and invites gone first. `Error` when the answer is none a
/// read has.
pub fn listed(
  state state: State,
  answer answer: store.AccountFriendsAnswer,
  account_id account_id: AccountId,
  now_ms now_ms: Int,
) -> Result(Listed, Nil) {
  case answer {
    store.AccountFriendsListed(friends:, invites:) -> {
      let held = held_friends(state)
      let asking = held_invites(state)
      let friends_gone =
        list.filter(held, fn(each) {
          !list.any(friends, fn(friend) {
            friend.friendship_id == each.friendship_id
          })
        })
        |> list.map(fn(each) { friend_removed_frame(each.friendship_id) })
      let invites_gone =
        list.filter(asking, fn(each) {
          !list.any(invites, fn(invite) { invite.invite_id == each.invite_id })
        })
        |> list.map(fn(each) {
          invite_removed_frame(account_id:, invite_id: each.invite_id)
        })
      let new_friends =
        list.filter(friends, fn(friend) {
          !list.any(held, fn(each) {
            each.friendship_id == friend.friendship_id
          })
        })
      let new_invites =
        list.filter(invites, fn(invite) {
          !list.any(asking, fn(each) { each.invite_id == invite.invite_id })
        })
      let state =
        Read(
          friends: list.map(friends, fn(friend) {
            HeldFriend(
              friendship_id: friend.friendship_id,
              account_id: friend.account_id,
            )
          }),
          invites: list.map(invites, fn(invite) {
            HeldInvite(
              invite_id: invite.invite_id,
              account_id: invite.account_id,
              seen: invite.seen,
            )
          }),
        )
      let effects =
        list.flatten([
          friends_gone,
          invites_gone,
          friends_frames(friends: new_friends, now_ms:),
          invites_frames(invites: new_invites, account_id:),
        ])
      Ok(Listed(state:, effects:, friends:))
    }
    store.AccountInviteJudged(..)
    | store.AccountInviteAccepted(..)
    | store.AccountInviteOwnFull
    | store.AccountInviteInviterFull
    | store.AccountInviteRanOut
    | store.AccountInviteMissing
    | store.AccountInviteDeclined
    | store.AccountInviteSeen
    | store.AccountFriendRemoved(..)
    | store.AccountFriendMissing
    | store.AccountFriendNoted(..)
    | store.AccountFriendsNotHeld -> Error(Nil)
  }
}

/// One 0x03A3 of the friends the client does not hold, none when it holds them all.
fn friends_frames(
  friends friends: List(store.AccountFriend),
  now_ms now_ms: Int,
) -> List(Effect) {
  case friends {
    [] -> []
    _ -> [
      Send(frame: Frame(
        message_id: account_friends_received.message_id,
        body: bit_stream.must(
          AccountFriendsReceived(
            friends: list.map(friends, fn(friend) { entry(friend:, now_ms:) }),
          ),
          account_friends_received.encode,
        ),
      )),
    ]
  }
}

/// A friend as the client lists it before a round has read its row: offline, with the time of
/// its last play.
fn entry(
  friend friend: store.AccountFriend,
  now_ms now_ms: Int,
) -> AccountFriend {
  let store.AccountId(account_id) = friend.account_id
  let days =
    last_online.offline_days(
      last_saved_ms: option.unwrap(friend.last_played_unix_ms, now_ms),
      now_ms:,
    )
  AccountFriend(
    account_id:,
    friendship_id: friend.friendship_id,
    public_note: friend.public_note,
    days_since_online: float32.to_bits(value: days),
    private_note: friend.private_note,
    display_name: friend.name,
    presence: friendship_presence.Invisible,
    characters: [],
  )
}

/// One 0x039F of the invites the client does not hold, none when it holds them all.
fn invites_frames(
  invites invites: List(store.AccountInvite),
  account_id account_id: AccountId,
) -> List(Effect) {
  let store.AccountId(account_id) = account_id
  case invites {
    [] -> []
    _ -> [
      Send(frame: Frame(
        message_id: account_friend_invites_received.message_id,
        body: bit_stream.must(
          AccountFriendInvitesReceived(
            account_id:,
            invites: list.map(invites, shown),
          ),
          account_friend_invites_received.encode,
        ),
      )),
    ]
  }
}

/// An invite as the client lists it: its days left are above 0.
fn shown(invite: store.AccountInvite) -> AccountFriendInvite {
  let left = int.max(invite.milliseconds_left, 1)
  AccountFriendInvite(
    invite_id: invite.invite_id,
    invite_type: 0,
    inviter_name: invite.name,
    note: invite.note,
    days_until_expiry: float32.to_bits(
      value: float.negate(last_online.days_ago(left)),
    ),
    seen: case invite.seen {
      True -> 1
      False -> 0
    },
  )
}

/// Whether a tell starts a read: not before the entry's read, which shows everything.
pub fn reads_on_tell(state state: State) -> Bool {
  case state {
    NotRead -> False
    Read(..) -> True
  }
}

/// What a read that got no answer leaves: the client holds what it held, and the next tell reads
/// again.
pub fn unlisted(state state: State) -> State {
  Read(friends: held_friends(state), invites: held_invites(state))
}
