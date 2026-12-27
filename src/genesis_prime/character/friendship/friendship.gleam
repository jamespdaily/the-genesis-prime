//// The player's friend, ignore and rival entries about other characters: the client's add by name
//// (0x03B4), add by identity (0x03B3, which the client sends for `/friend` with a target), set of a note
//// by identity (0x03C7) or by name (0x03C8, `/friendNote`) and removal by identity (0x03C1) or by
//// name (0x03C2) are checked, then the store is
//// asked to find the name, to write the entry or to remove its row, and the answers become the
//// held list and the frames of the friends window (0x03B5 an entry added, 0x03CB its type
//// changed, 0x03C9 its note changed, 0x03C3 an entry removed, 0x03C4 a refusal). A pure rule: the
//// character's rule asks the store and carries the effects out. An add by name of the type 0 is
//// an invite: the checks here, then the invite rule (genesis_prime/character/friendship/friend_invite)
//// holds it, and so it takes the client's answer to an invite (0x03BC) too.
////
//// ```
//// 0x03BC ─▶ plan ─▶ Answers(message)                      the invite rule takes it
//// 0x03B4 ─▶ plan ─▶ Settled(effects)                      a refusal or a log, no ask
//// 0x03C2 ─▶      └▶ Find(then) ─ the store finds the name ─▶ found ─▶ Refused(effects)
//// 0x03C8 ─▶                                                      └▶ Write(change) ─ the store writes ─▶ listed
//// 0x03C1 ─▶      └▶ WriteAtOnce(change) ─ the held entry or the message's identity names the row
//// 0x03B3 ─▶                              ─▶ the store writes ─▶ listed
//// 0x03C7 ─▶
//// ```

import genesis_prime/character/character_name
import genesis_prime/character/chat/chat
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/friendship_add_by_identity.{
  type FriendshipAddByIdentity,
}
import genesis_prime/data/message/friendship_add_request.{
  type FriendshipAddRequest,
}
import genesis_prime/data/message/friendship_added.{FriendshipAdded}
import genesis_prime/data/message/friendship_entry.{
  type FriendshipEntry, FriendshipEntry,
}
import genesis_prime/data/message/friendship_invite_response.{
  type FriendshipInviteResponse,
}
import genesis_prime/data/message/friendship_invites_seen.{
  type FriendshipInvitesSeen,
}
import genesis_prime/data/message/friendship_note_changed.{FriendshipNoteChanged}
import genesis_prime/data/message/friendship_remove_by_identity.{
  type FriendshipRemoveByIdentity,
}
import genesis_prime/data/message/friendship_remove_by_name.{
  type FriendshipRemoveByName,
}
import genesis_prime/data/message/friendship_removed.{FriendshipRemoved}
import genesis_prime/data/message/friendship_result.{FriendshipResult}
import genesis_prime/data/message/friendship_set_note.{type FriendshipSetNote}
import genesis_prime/data/message/friendship_set_note_by_name.{
  type FriendshipSetNoteByName,
}
import genesis_prime/data/message/friendship_type_changed.{FriendshipTypeChanged}
import genesis_prime/data/text_rule
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogError, LogWarning}
import genesis_prime/platform/store/store
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list

/// The most UTF-16 units a note holds: text rule 12 takes 0 to 32 (`0x1403e0b60.rule_12.units`).
const note_units = 32

/// The most UTF-16 units a character's name holds (`FriendshipLib.AddByName.name_bound`: rule 0
/// accepts 5 to 30 units, so a longer name cannot be a character's).
const name_units = 30

/// The constraint the store names when the other character is gone (`store.FriendshipRefused`).
const other_character_gone = "character_friendship_other_character_exists"

/// The most entries of one type a character holds. The client holds no limit
/// (`GameFormula.friend_list_limit`), so this is the server's own guess.
pub const list_limit = 100

/// What the add and the removal of an ignore or rival entry leave of the client's rules.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Friend invites",
      missing: "the answers 1 and 3 to an invite (0x03BC): the rule logs each as unhandled and keeps the connection, so the invite stays held until its player declines it, accepts it or its timer ends it, and no entry is made from it. The accept (answer 0) stores one friend row for each character in one transaction; the client has no result for an accept the store refuses (the sender's login moved on, either side lists the pair as an ignore or a rival, the sender's list is full, the database refuses the write), so the server sends the result 7 to both players, naming the sender in the invited player's 0x03C4, and 11 for the invited player's own full list, marked guesses. A connection that ends while the store writes may leave both rows stored with the sender told the result 4 (offline) and its list unchanged until its next login. The invites seen (0x03BD) are taken and change nothing, as the client's code shows no use of them on the server. The server's other own choices, marked guesses: an invite waits 300 seconds; an invite to a character the sender ignores gets the result 21 and to one the sender lists as a rival the result 18; a sender whom the invited player ignores gets the result 4 (offline), so that it does not learn that the player is in the world; an invited player who holds 100 invites gets 16 sent to the sender; a second invite to a player whose first invite is waiting gets 16; a sender with 20 invites that wait gets the result 9, and so does an invite whose number is at the bound of 1,000,000,000; the sender gets 17 once the invited side holds the invite; an invite from a sender whose invite the player holds replaces it, even at 100 invites, with the removal of the old one for the client and no tell to the first invite's sender; a sender whom the player later ignores, rivals or lists as a friend loses its invite, with 2 for an ignore or rival and 3 for a friend told to that sender; the invite that waits at the end of its timer gets 8; the days of the 0x03BA are the wait in days as a float32; an invite for a player who left the world, or whose connection ended, gets the result 4",
    ),
    gap.Entry(
      area: "Friend entries",
      missing: "an add by identity (0x03B3) of the type 0 for a character the player does not list: the client sends it for the `/friend` slash command with a target (fact 0x1405e3030), and a friend needs an invite, so the server logs it as unhandled and keeps the connection, with no entry and no refusal for the client. The server's choices, marked guesses, are the result 5 (FriendshipNotFound) for a note or a removal on a friend the player does not list, the result 1 for an identity of another realm, the limit of 100 entries of a type, that a removal changes only the player's own entry, and that a note on a held entry of the type 4 or 8 is set as on any held entry, with no refusal",
    ),
    gap.Entry(
      area: "Ignore and rival by name",
      missing: "the result for a rival asked of a character already listed as a friend, a friend asked of one listed as a rival, and either asked of the type 4 (friend and rival at once) or the type 8: the client's code does not show it, so the server does not write the type 4, hands the pair to the store, lists the entry as the store holds it and sends no refusal; only an ignore becomes a friend, and a friend or rival an ignore, as the client's retype to ignore backs",
    ),
    gap.Entry(
      area: "Ignore and rival by name",
      missing: "an add by name of the types 2, 4 to 7 and 9 to 15, and an add by identity of the types 2, 4 to 8 and 9 to 15 (the type 0 of a character not listed is the line above): the server logs it as unhandled and keeps the connection, so the client gets no entry and no refusal",
    ),
    gap.Entry(
      area: "Ignore and rival by name",
      missing: "a note, a public note or an automatic reply that holds half of a surrogate pair: the client's text rule passes it, but the decoded note is a string that cannot hold it, so the connection ends at the decode",
    ),
    gap.Entry(
      area: "Ignore and rival removal",
      missing: "the result for a removal of a pair the character does not hold (no entry, an entry of the other kind, or an identity of another realm): the client raises neither 22 (Player not a Rival) nor 23 (Player not Ignored) and no retail record shows what the real server sent, so the server sends the result of the kind asked (5 for a friend), a marked guess; only a removal by name with a realm name that is not this realm's gets result 1 (Realm not found), also a guess",
    ),
    gap.Entry(
      area: "Ignore and rival removal",
      missing: "a removal of the type 8 (account friend) and of the types 2, 4 to 7 and 9 to 15, and of a friend, ignore or rival that meets the character's held entry of the type 4 or 8: the server logs it as unhandled and keeps the connection, so the entry stays listed and the client gets no 0x03C3 and no refusal",
    ),
  ]
}

/// What the client asked of its list of entries about other characters.
pub type Asked {
  /// The client's 0x03B4: add the character named in the message.
  AddByName(message: FriendshipAddRequest)
  /// The client's 0x03C1: remove the entry of the character with this realm and id.
  RemoveByIdentity(message: FriendshipRemoveByIdentity)
  /// The client's 0x03C2: remove the entry of the character with this name and realm name.
  RemoveByName(message: FriendshipRemoveByName)
  /// The client's 0x03BC: the answer to the invite with this id.
  AnswersInvite(message: FriendshipInviteResponse)
  /// The client's 0x03BD: the ids of the invites its list has shown.
  SeesInvites(message: FriendshipInvitesSeen)
  /// The client's 0x03C7: set the note of the entry of the character with this realm and id.
  SetsNote(message: FriendshipSetNote)
  /// The client's 0x03C8: set the note of the entry of the character with this name and realm
  /// name.
  SetsNoteByName(message: FriendshipSetNoteByName)
  /// The client's 0x03B3: add the character with this realm and id.
  AddsByIdentity(message: FriendshipAddByIdentity)
}

/// The kinds of entry the server adds and removes: the client's type 0, type 1 and type 3.
pub type Mark {
  Friend
  Ignore
  Rival
}

/// A request the rule took, an add or a removal: the name as the client sent it (empty for
/// a removal by identity), the mark, the note (empty for a removal) and the realm id of this
/// server. The store's answers carry none of it, so every step after the check holds the whole
/// request.
pub type Request {
  Request(name: String, mark: Mark, note: String, own_realm: Int)
}

/// What the answer to the find of the name leads to.
pub type Then {
  /// The character found is given the mark `request` names.
  AddAs(request: Request)
  /// The entry held for the character found is removed, when it is of the kind `request` names.
  RemoveAs(request: Request)
  /// The entry held for the character found takes the note of `request`, whatever its kind.
  NoteAs(request: Request)
}

/// The write the store is asked to make for the character found.
pub type Change {
  /// A new entry about `other`.
  Add(request: Request, other: store.CharacterId)
  /// The held entry `friendship_id` becomes the kind `request` names; its note stays.
  Retype(request: Request, friendship_id: Int)
  /// The held entry `friendship_id` is deleted.
  Remove(request: Request, friendship_id: Int)
  /// The held entry `friendship_id` gets the note `note`. The 0x03C4 of a refusal names nobody
  /// (`opcode.0x3c4.empty_name`).
  SetNote(note: String, friendship_id: Int)
}

/// What the rule carries out, in order.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
}

/// What the rule does with the client's request before it asks the store anything.
pub type Plan {
  /// The request is answered or logged here: nothing is asked.
  Settled(effects: List(Effect))
  /// The store is asked to find the name, and `then` says what the character found leads to.
  Find(then: Then)
  /// The held list names the entry, so the store is asked to write this change at once, with no
  /// find.
  WriteAtOnce(change: Change)
  /// The client's answer to an invite: the invite rule (genesis_prime/character/friendship/friend_invite)
  /// takes it, as only it holds the invites.
  Answers(message: FriendshipInviteResponse)
  /// An add by name of an account friend whose note, realm and name pass: the account friends
  /// rule (genesis_prime/character/friendship/account_friends) invites the account.
  InvitesAccount(name: String, note: String)
}

/// The most invite ids the client's sender puts in one 0x03BD (opcode.0x3bd: it sends only when
/// its queue's last index is below 254).
const most_invites_seen = 254

/// The client's 0x03BD: the ids the client's list has shown. The client's code shows no use of
/// them on the server, so they change nothing; a count the client's sender cannot send (none, as
/// it sends nothing for an empty queue, or more than 254) is logged.
fn invites_seen(message message: FriendshipInvitesSeen) -> Plan {
  let count = list.length(message.invite_ids)
  case count >= 1 && count <= most_invites_seen {
    True -> Settled(effects: [])
    False ->
      Settled(effects: [
        Log(
          level: LogWarning,
          text: "the list of invites seen names "
            <> int.to_string(count)
            <> " ids, and the client's sender puts 1 to "
            <> int.to_string(most_invites_seen)
            <> " in one message",
        ),
      ])
  }
}

/// What the rule does with the answer to the find of the name.
pub type Found {
  /// The request ends here, with these effects.
  Refused(effects: List(Effect))
  /// The store is asked to write this change.
  Write(change: Change)
  /// The request is an invite to the character `other`, whose checks that need the held list
  /// passed: the invite rule (genesis_prime/character/friendship/friend_invite) sends it.
  Invite(request: Request, other: store.CharacterId)
}

/// What the answer to a write leaves: the held list after it and the effects to carry out.
pub type Listed {
  Listed(held: List(store.HeldFriendship), effects: List(Effect))
}

/// A result the rule sends in a 0x03C4, named as the client's `FriendshipLib.FriendshipResult_*`
/// names it.
pub type Refusal {
  PlayerNotFound
  RealmNotFound
  PlayerAlreadyFriend
  FriendshipNotFound
  InvalidNote
  MaxFriends
  MaxRivals
  MaxIgnored
  PlayerAlreadyRival
  PlayerAlreadyIgnored
  PlayerOnIgnored
  PlayerNotRival
  PlayerNotIgnored
  CannotInviteSelf
}

/// Every result the rule sends, and no other.
pub fn refusals() -> List(Refusal) {
  [
    PlayerNotFound,
    RealmNotFound,
    PlayerAlreadyFriend,
    FriendshipNotFound,
    InvalidNote,
    MaxFriends,
    MaxRivals,
    MaxIgnored,
    PlayerAlreadyRival,
    PlayerAlreadyIgnored,
    PlayerOnIgnored,
    PlayerNotRival,
    PlayerNotIgnored,
    CannotInviteSelf,
  ]
}

/// The number the client's table gives the result
/// (`lua.FriendshipLib.FriendshipResult`).
pub fn result_number(refusal refusal: Refusal) -> Int {
  case refusal {
    PlayerNotFound -> 0
    RealmNotFound -> 1
    PlayerAlreadyFriend -> 3
    FriendshipNotFound -> 5
    InvalidNote -> 10
    MaxFriends -> 11
    MaxRivals -> 12
    MaxIgnored -> 13
    PlayerAlreadyRival -> 18
    PlayerAlreadyIgnored -> 20
    PlayerOnIgnored -> 21
    PlayerNotRival -> 22
    PlayerNotIgnored -> 23
    CannotInviteSelf -> 29
  }
}

/// The largest character id the store holds: the character table's `bigint` key. A message by
/// identity of a larger id names no character.
const largest_character_id = 9_223_372_036_854_775_807

/// The client's number for a friend and rival at once, which the server does not write.
const friend_and_rival_number = 4

/// The client's number for an account friend (`lua.FriendshipLib.CharacterFriendshipType`),
/// which the account friends rule keeps and no entry of the character's list holds.
const account_friend_number = 8

/// The client's number for a kind of entry (`lua.FriendshipLib.CharacterFriendshipType`).
fn mark_number(mark mark: Mark) -> Int {
  case mark {
    Friend -> 0
    Ignore -> 1
    Rival -> 3
  }
}

/// The store's type for a kind of entry.
fn stored_type(mark mark: Mark) -> store.FriendshipType {
  case mark {
    Friend -> store.Friend
    Ignore -> store.Ignore
    Rival -> store.Rival
  }
}

/// The kind of entry the client's number names, when the server holds it: the type is 4 bits, so
/// the client's number can be any of 0 to 15 (`opcode.0x3b4.type_values`).
fn mark_of(number number: Int) -> Result(Mark, Nil) {
  case number {
    0 -> Ok(Friend)
    1 -> Ok(Ignore)
    3 -> Ok(Rival)
    _ -> Error(Nil)
  }
}

/// Whether the held entry lists its character as an ignore (the client's type 1).
pub fn is_ignored(entry entry: store.HeldFriendship) -> Bool {
  mark_of(number: entry.friendship_type) == Ok(Ignore)
}

/// The characters the held list ignores, as the map the who row hides from holds them
/// (genesis_prime/platform/who_index `Hides`).
pub fn ignored(held held: List(store.HeldFriendship)) -> Dict(Int, Nil) {
  others(held:, such_as: is_ignored)
  |> list.map(fn(id) { #(id, Nil) })
  |> dict.from_list
}

/// The character id of each entry of the held list that `such_as` picks, in the list's order.
pub fn others(
  held held: List(store.HeldFriendship),
  such_as such_as: fn(store.HeldFriendship) -> Bool,
) -> List(Int) {
  list.filter_map(held, fn(entry) {
    case such_as(entry) {
      True -> Ok(entry.other_character_id)
      False -> Error(Nil)
    }
  })
}

/// Whether the held entry lists its character as a friend: the type 0, or the type 4 that is a
/// friend and rival at once.
pub fn is_friend(entry entry: store.HeldFriendship) -> Bool {
  mark_of(number: entry.friendship_type) == Ok(Friend)
  || entry.friendship_type == friend_and_rival_number
}

/// The character with the id `number` that the held entries list as a friend.
pub fn held_friend(
  held held: List(store.HeldFriendship),
  number number: Int,
) -> Result(store.CharacterId, Nil) {
  let listed =
    list.any(held, fn(entry) {
      entry.other_character_id == number && is_friend(entry:)
    })
  use <- bool.guard(when: !listed, return: Error(Nil))
  Ok(store.character_id(number:))
}

/// Whether the held entry lists its character as a rival (the client's type 3).
fn is_rival(entry entry: store.HeldFriendship) -> Bool {
  mark_of(number: entry.friendship_type) == Ok(Rival)
}

/// The 0x03C4 that answers a request of the name `name` with `refusal`. The client prints the
/// result's text and ignores the name (`opcode.0x3c4.empty_name`), so the name is the request's
/// as sent.
fn result_frame(name name: String, refusal refusal: Refusal) -> Effect {
  Send(frame: result_frame_of(name:, result: result_number(refusal:)))
}

/// The 0x03C4 of the client's result number `result` (`lua.FriendshipLib.FriendshipResult`), for
/// the results that are not a refusal of the list's own (the invite's).
pub fn result_frame_of(name name: String, result result: Int) -> Frame {
  Frame(
    message_id: friendship_result.message_id,
    body: bit_stream.must(
      FriendshipResult(name:, result:),
      friendship_result.encode,
    ),
  )
}

/// The request ends in the refusal alone.
fn refuse(request request: Request, refusal refusal: Refusal) -> List(Effect) {
  [result_frame(name: request.name, refusal:)]
}

/// Whether text rule 12 refuses the note: past 32 UTF-16 units, or holding a refused unit
/// (`0x1403e0b60.rule_12.units`, `.refused_units`). The client checks it before it sends and raises
/// result 10 itself, so a note past it is one the client's own code would not send.
fn note_refused(note note: String) -> Bool {
  !text_rule.fits(
    text: note,
    least: 0,
    most: note_units,
    line_breaks_allowed: False,
  )
}

/// What the client's request `asked` leads to, on a server of the realm `own_realm` named
/// `realm_name`, for the character `own` holding `held`. The type gate comes first. An add then
/// checks the note, the realm and the name, in that order; a removal by name, the realm and the
/// name; a removal by identity, the realm of the identity, and it needs no find: the held entry
/// names the row. An add by identity and a set of a note need no find either: the message names
/// the character.
pub fn plan(
  asked asked: Asked,
  own_realm own_realm: Int,
  realm_name realm_name: String,
  own own: store.CharacterId,
  held held: List(store.HeldFriendship),
) -> Plan {
  case asked {
    SetsNote(message:) -> set_note(message:, own_realm:, held:)
    SetsNoteByName(message:) ->
      set_note_by_name(message:, own_realm:, realm_name:)
    AnswersInvite(message:) -> Answers(message:)
    SeesInvites(message:) -> invites_seen(message:)
    AddByName(message:) if message.friendship_type == account_friend_number ->
      add_account_friend(message:, realm_name:)
    AddByName(message:) ->
      with_mark(asked:, number: message.friendship_type, then: fn(mark) {
        add_by_name(message:, mark:, own_realm:, realm_name:)
      })
    AddsByIdentity(message:) ->
      with_mark(asked:, number: message.friendship_type, then: fn(mark) {
        add_by_identity(message:, mark:, own_realm:, own:, held:)
      })
    RemoveByName(message:) ->
      with_mark(asked:, number: message.friendship_type, then: fn(mark) {
        remove_by_name(message:, mark:, own_realm:, realm_name:)
      })
    RemoveByIdentity(message:) ->
      with_mark(asked:, number: message.friendship_type, then: fn(mark) {
        remove_by_identity(message:, mark:, own_realm:, held:)
      })
  }
}

/// The plan of a request that names a type the server holds, or the log line of a type it does
/// not (the type is 4 bits, so the client can send any of 0 to 15).
fn with_mark(
  asked asked: Asked,
  number number: Int,
  then then: fn(Mark) -> Plan,
) -> Plan {
  case mark_of(number:) {
    Ok(mark) -> then(mark)
    Error(Nil) -> unhandled(asked:, number:, handles: all_types)
  }
}

/// The types of the client's number the server adds and removes, as a log line says them.
const all_types = "0 (friend), 1 (ignore) and 3 (rival)"

/// The add by name. A friend added by name is an invite: it takes the checks of an ignore or a
/// rival, and `found` then judges it against the held list.
fn add_by_name(
  message message: FriendshipAddRequest,
  mark mark: Mark,
  own_realm own_realm: Int,
  realm_name realm_name: String,
) -> Plan {
  let request =
    Request(name: message.target_name, mark:, note: message.note, own_realm:)
  use <- bool.guard(
    when: note_refused(note: message.note),
    return: Settled(effects: refuse(request:, refusal: InvalidNote)),
  )
  named(
    name: request.name,
    sent_realm: message.realm_name,
    realm_name:,
    passed: Find(then: AddAs(request:)),
  )
}

/// The add by name of an account friend, an invite: the note, the realm and the name, then the
/// account friends rule, which asks the store.
fn add_account_friend(
  message message: FriendshipAddRequest,
  realm_name realm_name: String,
) -> Plan {
  let name = message.target_name
  use <- bool.guard(
    when: note_refused(note: message.note),
    return: Settled(effects: [result_frame(name:, refusal: InvalidNote)]),
  )
  named(
    name:,
    sent_realm: message.realm_name,
    realm_name:,
    passed: InvitesAccount(name:, note: message.note),
  )
}

/// The add by identity: a friend of a character the player does not list, then the note, the
/// realm and the id, then the entries the player holds. The type 0 of a character not listed is
/// the client's `/friend` with a target (fact 0x1405e3030), which needs an invite: it is logged
/// as unhandled, as the add by name of the type 0, and nothing is written. That is the server's
/// choice. A friend of a listed character is the retype of an ignore.
fn add_by_identity(
  message message: FriendshipAddByIdentity,
  mark mark: Mark,
  own_realm own_realm: Int,
  own own: store.CharacterId,
  held held: List(store.HeldFriendship),
) -> Plan {
  let request = Request(name: "", mark:, note: message.note, own_realm:)
  let listed =
    list.any(held, fn(entry) {
      entry.other_character_id == message.character_id
    })
  use <- bool.guard(
    when: mark == Friend && !listed,
    return: unhandled(
      asked: AddsByIdentity(message:),
      number: message.friendship_type,
      handles: "1 (ignore) and 3 (rival), and 0 (friend) of a character the player lists",
    ),
  )
  use <- bool.guard(
    when: note_refused(note: message.note),
    return: Settled(effects: refuse(request:, refusal: InvalidNote)),
  )
  use <- bool.guard(
    when: message.realm_id != own_realm,
    return: Settled(effects: refuse(request:, refusal: RealmNotFound)),
  )
  use <- bool.guard(
    when: message.character_id > largest_character_id,
    return: Settled(effects: refuse(request:, refusal: PlayerNotFound)),
  )
  case
    after_the_find(
      request:,
      own:,
      other: store.character_id(number: message.character_id),
      held:,
    )
  {
    Ok(change) -> WriteAtOnce(change:)
    Error(effects) -> Settled(effects:)
  }
}

/// The removal by name: the realm and the name, then a find.
fn remove_by_name(
  message message: FriendshipRemoveByName,
  mark mark: Mark,
  own_realm own_realm: Int,
  realm_name realm_name: String,
) -> Plan {
  let request = Request(name: message.name, mark:, note: "", own_realm:)
  named(
    name: request.name,
    sent_realm: message.realm_name,
    realm_name:,
    passed: Find(then: RemoveAs(request:)),
  )
}

/// The removal by identity. The client's message names no name and no note: the 0x03C4 of a
/// refusal carries none.
fn remove_by_identity(
  message message: FriendshipRemoveByIdentity,
  mark mark: Mark,
  own_realm own_realm: Int,
  held held: List(store.HeldFriendship),
) -> Plan {
  let request = Request(name: "", mark:, note: "", own_realm:)
  use <- bool.guard(
    when: message.realm_id != own_realm,
    return: Settled(effects: not_held(request:)),
  )
  case held_removal(request:, other: message.character_id, held:) {
    Ok(change) -> WriteAtOnce(change:)
    Error(effects) -> Settled(effects:)
  }
}

/// What the client's request is called in a log line.
fn what_of(asked asked: Asked) -> String {
  case asked {
    AddByName(..) -> "add by name"
    RemoveByIdentity(..) -> "removal by identity"
    RemoveByName(..) -> "removal by name"
    AnswersInvite(..) -> "answer to an invite"
    SeesInvites(..) -> "list of invites seen"
    SetsNote(..) -> "set of a note"
    SetsNoteByName(..) -> "set of a note by name"
    AddsByIdentity(..) -> "add by identity"
  }
}

/// The request is logged as unhandled and the connection goes on: the type is not one the server
/// adds or removes.
fn unhandled(
  asked asked: Asked,
  number number: Int,
  handles handles: String,
) -> Plan {
  Settled(effects: [
    Log(
      level: LogWarning,
      text: "the "
        <> what_of(asked:)
        <> " of the type "
        <> int.to_string(number)
        <> " is unhandled: the server handles only the types "
        <> handles,
    ),
  ])
}

/// The plan of the client's set of a note: the note, then the realm, then the entry the player
/// holds about the character. The 0x03C4 of a refusal names nobody
/// (`opcode.0x3c4.empty_name`).
fn set_note(
  message message: FriendshipSetNote,
  own_realm own_realm: Int,
  held held: List(store.HeldFriendship),
) -> Plan {
  use <- bool.guard(
    when: note_refused(note: message.note),
    return: Settled(effects: [result_frame(name: "", refusal: InvalidNote)]),
  )
  // The client shows no result for a note on a character the player does not list, so this is a
  // marked guess: 5 (FriendshipNotFound), also for an identity of another realm.
  let not_listed =
    Settled(effects: [
      result_frame(name: "", refusal: FriendshipNotFound),
    ])
  use <- bool.guard(when: message.realm_id != own_realm, return: not_listed)
  case
    list.find(held, fn(entry) {
      entry.other_character_id == message.character_id
    })
  {
    Error(Nil) -> not_listed
    Ok(entry) ->
      WriteAtOnce(change: SetNote(
        note: message.note,
        friendship_id: entry.friendship_id,
      ))
  }
}

/// The plan of the client's set of a note by name: the note, then the realm and the name, then a
/// find. The mark of the request is not read: the note goes on the entry held, of any kind.
fn set_note_by_name(
  message message: FriendshipSetNoteByName,
  own_realm own_realm: Int,
  realm_name realm_name: String,
) -> Plan {
  let request =
    Request(name: message.name, mark: Friend, note: message.note, own_realm:)
  use <- bool.guard(
    when: note_refused(note: message.note),
    return: Settled(effects: refuse(request:, refusal: InvalidNote)),
  )
  named(
    name: request.name,
    sent_realm: message.realm_name,
    realm_name:,
    passed: Find(then: NoteAs(request:)),
  )
}

/// The checks of a request by name that need no store: the realm the client sent, then the length
/// of the name. A request that passes is `passed`.
fn named(
  name name: String,
  sent_realm sent_realm: String,
  realm_name realm_name: String,
  passed passed: Plan,
) -> Plan {
  use <- bool.guard(
    when: !chat.is_this_realm(named: sent_realm, own: realm_name),
    return: Settled(effects: [result_frame(name:, refusal: RealmNotFound)]),
  )
  use <- bool.guard(
    when: list.length(bit_stream.utf16_units(name)) > name_units,
    return: Settled(effects: [result_frame(name:, refusal: PlayerNotFound)]),
  )
  passed
}

/// The change that removes the entry the character holds about `other`, when it is of the kind
/// `request` names. A pair not held is the result for it; an entry of a type the server does not
/// remove (4, 8) is logged and stays listed.
fn held_removal(
  request request: Request,
  other other: Int,
  held held: List(store.HeldFriendship),
) -> Result(Change, List(Effect)) {
  case list.find(held, fn(entry) { entry.other_character_id == other }) {
    Error(Nil) -> Error(not_held(request:))
    Ok(entry) ->
      case
        entry.friendship_type == mark_number(mark: request.mark),
        mark_of(number: entry.friendship_type)
      {
        True, _ -> Ok(Remove(request:, friendship_id: entry.friendship_id))
        False, Ok(_) -> Error(not_held(request:))
        False, Error(Nil) ->
          Error([
            Log(
              level: LogWarning,
              text: "the removal of the type "
                <> int.to_string(mark_number(mark: request.mark))
                <> " is unhandled for the character's entry of the type "
                <> int.to_string(entry.friendship_type)
                <> ": the server removes only a friend, ignore or rival entry, so it stays listed",
            ),
          ])
      }
  }
}

/// The result for a removal of a pair the character does not hold: "Player not Ignored" for an
/// ignore, "Player not a Rival" for a rival, "Friends_NotFound" for a friend (a marked guess: the
/// client raises none of them).
fn not_held(request request: Request) -> List(Effect) {
  refuse(request:, refusal: case request.mark {
    Friend -> FriendshipNotFound
    Ignore -> PlayerNotIgnored
    Rival -> PlayerNotRival
  })
}

/// The request the find is for.
pub fn requested(then then: Then) -> Request {
  case then {
    AddAs(request:) | RemoveAs(request:) | NoteAs(request:) -> request
  }
}

/// The store's request to find the name of `request`: the name folded as the store folds it.
pub fn find_request(request request: Request) -> store.Request {
  store.Friendships(
    request: store.FindCharacterByName(folded_name: character_name.fold(
      name: request.name,
    )),
  )
}

/// The store's request to write `change` for the character `character_id` of the account
/// `account_id`, fenced by the login's `session_epoch`.
pub fn write_request(
  change change: Change,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
) -> store.Request {
  case change {
    Add(request:, other:) ->
      store.Friendships(request: store.AddFriendship(
        account_id:,
        character_id:,
        session_epoch:,
        other_character_id: other,
        friendship_type: stored_type(mark: request.mark),
        note: request.note,
      ))
    Retype(request:, friendship_id:) ->
      store.Friendships(request: store.RetypeFriendship(
        account_id:,
        character_id:,
        session_epoch:,
        friendship_id:,
        friendship_type: stored_type(mark: request.mark),
      ))
    Remove(friendship_id:, ..) ->
      store.Friendships(request: store.RemoveFriendship(
        account_id:,
        character_id:,
        session_epoch:,
        friendship_id:,
      ))
    SetNote(note:, friendship_id:) ->
      store.Friendships(request: store.SetFriendshipNote(
        account_id:,
        character_id:,
        session_epoch:,
        friendship_id:,
        note:,
      ))
  }
}

/// What the store's answer to the find of the name leads to, for the character `own` holding
/// `held`. Only a found or a not found name is the find's answer: any other is `Error`.
pub fn found(
  then then: Then,
  own own: store.CharacterId,
  held held: List(store.HeldFriendship),
  answer answer: store.FriendshipsAnswer,
) -> Result(Found, Nil) {
  case answer {
    store.CharacterNotFound ->
      Ok(
        Refused(effects: refuse(
          request: requested(then:),
          refusal: PlayerNotFound,
        )),
      )
    store.CharacterFound(character_id: other, ..) ->
      Ok(case then {
        AddAs(request:) ->
          case request.mark {
            Friend -> before_the_invite(request:, own:, other:, held:)
            Ignore | Rival ->
              case after_the_find(request:, own:, other:, held:) {
                Ok(change) -> Write(change:)
                Error(effects) -> Refused(effects:)
              }
          }
        RemoveAs(request:) ->
          case
            held_removal(
              request:,
              other: store.character_id_number(id: other),
              held:,
            )
          {
            Ok(change) -> Write(change:)
            Error(effects) -> Refused(effects:)
          }
        NoteAs(request:) ->
          case
            held_of(held:, other_number: store.character_id_number(id: other))
          {
            Ok(entry) ->
              Write(change: SetNote(
                note: request.note,
                friendship_id: entry.friendship_id,
              ))
            // A character the player does not list: the same marked guess as a set by identity.
            Error(Nil) ->
              Refused(effects: refuse(request:, refusal: FriendshipNotFound))
          }
      })
    store.FriendshipSaved(..)
    | store.FriendshipAlreadyStored(..)
    | store.FriendshipMissing
    | store.FriendshipNotHeld
    | store.FriendshipRefused(..)
    | store.FriendshipsAccepted(..)
    | store.FriendshipAcceptRefused(..) -> Error(Nil)
  }
}

/// The checks that need the character found, in order: the character itself, an entry of the
/// kind already held, a rival on an ignored name, a full list of the kind. A friend or rival held
/// is made an ignore, and an ignore a friend, by a retype in place, which the limit of the new kind
/// counts too (`retypes`). The held entries are counted by exact type. A rival asked of a held
/// friend, a friend of a held rival and any kind of an entry of the types 4 and 8 go to the store,
/// which holds one entry per pair (`AlreadyStored`): the client has the type 4 for a friend and
/// rival at once, which the server does not write.
fn after_the_find(
  request request: Request,
  own own: store.CharacterId,
  other other: store.CharacterId,
  held held: List(store.HeldFriendship),
) -> Result(Change, List(Effect)) {
  let other_number = store.character_id_number(id: other)
  let listed = held_of(held:, other_number:)
  // An entry of the types 4 and 8 has no kind here: it is none of the three.
  let held_mark = case listed {
    Ok(entry) -> mark_of(number: entry.friendship_type)
    Error(Nil) -> Error(Nil)
  }
  let retyped = case held_mark {
    Ok(mark) -> retypes(from: mark, to: request.mark)
    Error(Nil) -> False
  }
  let is_own = other_number == store.character_id_number(id: own)
  let full = list_is_full(held:, mark: request.mark)
  case listed, held_mark {
    _, _ if is_own -> Error(refuse(request:, refusal: CannotInviteSelf))
    _, Ok(mark) if mark == request.mark ->
      Error(refuse(request:, refusal: already(mark:)))
    _, Ok(Ignore) if request.mark == Rival ->
      Error(refuse(request:, refusal: PlayerOnIgnored))
    _, _ if full ->
      Error(refuse(request:, refusal: full_list(mark: request.mark)))
    Ok(entry), Ok(_) if retyped ->
      Ok(Retype(request:, friendship_id: entry.friendship_id))
    _, _ -> Ok(Add(request:, other:))
  }
}

/// The checks of an invite that need the character found, in order: the character itself, an
/// entry of the kind friend held (the type 0, or the type 4 that is a friend and rival at once),
/// an ignore held (21, a marked guess) or a rival held (18, a marked guess), a full list of
/// friends. An invite adds the entry only when the other player accepts, so no entry is retyped
/// here.
fn before_the_invite(
  request request: Request,
  own own: store.CharacterId,
  other other: store.CharacterId,
  held held: List(store.HeldFriendship),
) -> Found {
  let is_own =
    store.character_id_number(id: other) == store.character_id_number(id: own)
  let listed =
    held_of(held:, other_number: store.character_id_number(id: other))
  let full = list_is_full(held:, mark: Friend)
  let held_refusal = case listed {
    Ok(entry) -> refusal_of_held(entry:)
    Error(Nil) -> Error(Nil)
  }
  case held_refusal {
    _ if is_own -> Refused(effects: refuse(request:, refusal: CannotInviteSelf))
    Ok(refusal) -> Refused(effects: refuse(request:, refusal:))
    _ if full -> Refused(effects: refuse(request:, refusal: MaxFriends))
    _ -> Invite(request:, other:)
  }
}

/// The refusal of an invite to a character the held entry already lists: as a friend (the type 0,
/// or the type 4), as an ignore or as a rival. An entry of another type refuses nothing.
fn refusal_of_held(entry entry: store.HeldFriendship) -> Result(Refusal, Nil) {
  case is_friend(entry:), is_ignored(entry:), is_rival(entry:) {
    True, _, _ -> Ok(PlayerAlreadyFriend)
    False, True, _ -> Ok(PlayerOnIgnored)
    False, False, True -> Ok(PlayerAlreadyRival)
    False, False, False -> Error(Nil)
  }
}

/// The held entry of the character numbered `other_number`, if the list has one.
fn held_of(
  held held: List(store.HeldFriendship),
  other_number other_number: Int,
) -> Result(store.HeldFriendship, Nil) {
  list.find(held, fn(entry) { entry.other_character_id == other_number })
}

/// Whether the held list can take no new friend entry about the character numbered `other`: it
/// holds the most friends it may (`list_limit`) and none of its entries is about `other`. An
/// entry about `other` of any type is no new entry, so the store decides that pair.
pub fn takes_no_friend_about(
  held held: List(store.HeldFriendship),
  other other: Int,
) -> Bool {
  list_is_full(held:, mark: Friend)
  && held_of(held:, other_number: other) == Error(Nil)
}

/// Whether the list holds the most of the kind `mark` it may (`list_limit`), counted by exact type.
fn list_is_full(
  held held: List(store.HeldFriendship),
  mark mark: Mark,
) -> Bool {
  list.count(held, fn(entry) {
    mark_of(number: entry.friendship_type) == Ok(mark)
  })
  >= list_limit
}

/// Whether the held kind `from` becomes the kind `to` in place: a friend or a rival becomes an
/// ignore (`opcode.0x3cb.retype_to_ignore`) and an ignore a friend. A friend and rival at once is
/// the client's type 4, which the server does not write, so the server's choice is that a rival is
/// not made of a friend nor a friend of a rival.
fn retypes(from from: Mark, to to: Mark) -> Bool {
  case from, to {
    Friend, Ignore | Rival, Ignore | Ignore, Friend -> True
    Friend, Friend
    | Friend, Rival
    | Ignore, Ignore
    | Ignore, Rival
    | Rival, Friend
    | Rival, Rival
    -> False
  }
}

/// The result for a full list of the kind `mark`.
fn full_list(mark mark: Mark) -> Refusal {
  case mark {
    Friend -> MaxFriends
    Ignore -> MaxIgnored
    Rival -> MaxRivals
  }
}

/// What the store's answer to the write `change` leaves of the `held` list, and what is carried
/// out. Only the answers a write can have are read: any other is `Error`.
pub fn listed(
  change change: Change,
  held held: List(store.HeldFriendship),
  answer answer: store.FriendshipsAnswer,
) -> Result(Listed, Nil) {
  case change, answer {
    Remove(friendship_id:, ..), store.FriendshipSaved(..)
    | Remove(friendship_id:, ..), store.FriendshipMissing
    ->
      // The row is gone, deleted now or with the other character: the entry leaves the held list
      // and the client's window.
      Ok(
        Listed(held: without(held:, friendship_id:), effects: [
          removed_frame(friendship_id:),
        ]),
      )
    Remove(..), store.FriendshipNotHeld ->
      Ok(
        Listed(held:, effects: [
          Log(
            level: LogWarning,
            text: "the removal of an entry changed nothing: a later login holds the character",
          ),
        ]),
      )
    // A removal has no refusal for the client, so every constraint is an error line.
    Remove(..), store.FriendshipRefused(constraint:) ->
      Ok(
        Listed(held:, effects: [
          Log(
            level: LogError,
            text: "the database refused the removal of an entry by the constraint "
              <> constraint
              <> "; nothing was removed",
          ),
        ]),
      )
    Add(request:, other:), store.FriendshipSaved(friendship_id:) -> {
      let entry =
        store.HeldFriendship(
          friendship_id:,
          other_character_id: store.character_id_number(id: other),
          friendship_type: mark_number(mark: request.mark),
          note: request.note,
        )
      Ok(
        Listed(held: list.append(held, [entry]), effects: [
          Send(frame: added_frame(entry:, realm_id: request.own_realm)),
        ]),
      )
    }
    Add(request:, other:),
      store.FriendshipAlreadyStored(friendship_id:, friendship_type:, note:)
    -> {
      // The store holds a row the held list lacks, so the client lacks it too: it is listed and
      // sent as the store holds it, which the request's type and note never overwrite.
      let stored =
        store.HeldFriendship(
          friendship_id:,
          other_character_id: store.character_id_number(id: other),
          friendship_type:,
          note:,
        )
      let held = list.append(without(held:, friendship_id:), [stored])
      Ok(
        Listed(held:, effects: [
          Send(frame: added_frame(entry: stored, realm_id: request.own_realm)),
          ..case friendship_type == mark_number(mark: request.mark) {
            True -> refuse(request:, refusal: already(mark: request.mark))
            False -> [
              Log(
                level: LogWarning,
                text: "the add of an entry found the character's entry of the type "
                  <> int.to_string(friendship_type)
                  <> " already stored and not held: it is listed as stored, and a second request goes from the held list",
              ),
            ]
          }
        ]),
      )
    }
    Retype(request:, friendship_id:), store.FriendshipSaved(..) -> {
      let to = mark_number(mark: request.mark)
      Ok(updated(
        held:,
        friendship_id:,
        update: fn(entry) { store.HeldFriendship(..entry, friendship_type: to) },
        frame: Send(frame: Frame(
          message_id: friendship_type_changed.message_id,
          body: bit_stream.must(
            FriendshipTypeChanged(friendship_id:, friendship_type: to),
            friendship_type_changed.encode,
          ),
        )),
      ))
    }
    SetNote(note:, friendship_id:), store.FriendshipSaved(..) ->
      Ok(updated(
        held:,
        friendship_id:,
        update: fn(entry) { store.HeldFriendship(..entry, note:) },
        frame: Send(frame: Frame(
          message_id: friendship_note_changed.message_id,
          body: bit_stream.must(
            FriendshipNoteChanged(friendship_id:, note:),
            friendship_note_changed.encode,
          ),
        )),
      ))
    Retype(friendship_id:, ..), store.FriendshipMissing
    | SetNote(friendship_id:, ..), store.FriendshipMissing
    ->
      // The entry is gone from the store (the other character was deleted): it leaves the held
      // list and the client's window, then the request is told as a character no one has.
      Ok(
        Listed(held: without(held:, friendship_id:), effects: [
          removed_frame(friendship_id:),
          result_frame(name: name_of(change:), refusal: PlayerNotFound),
        ]),
      )
    _, store.FriendshipNotHeld ->
      Ok(
        Listed(held:, effects: [
          Log(
            level: LogWarning,
            text: "the write of an entry changed nothing: a later login holds the character",
          ),
        ]),
      )
    _, store.FriendshipRefused(constraint:) ->
      Ok(
        Listed(held:, effects: case constraint == other_character_gone {
          True -> [
            result_frame(name: name_of(change:), refusal: PlayerNotFound),
          ]
          False -> [
            Log(
              level: LogError,
              text: "the database refused the write of an entry by the constraint "
                <> constraint
                <> "; nothing was listed",
            ),
          ]
        }),
      )
    _, store.CharacterFound(..)
    | _, store.CharacterNotFound
    | Add(..), store.FriendshipMissing
    | Retype(..), store.FriendshipAlreadyStored(..)
    | Remove(..), store.FriendshipAlreadyStored(..)
    | SetNote(..), store.FriendshipAlreadyStored(..)
    | _, store.FriendshipsAccepted(..)
    | _, store.FriendshipAcceptRefused(..)
    -> Error(Nil)
  }
}

/// The held list with the entry `friendship_id` changed by `update`, and the one `frame` that
/// tells the client of the change.
fn updated(
  held held: List(store.HeldFriendship),
  friendship_id friendship_id: Int,
  update update: fn(store.HeldFriendship) -> store.HeldFriendship,
  frame frame: Effect,
) -> Listed {
  Listed(
    held: list.map(held, fn(entry) {
      case entry.friendship_id == friendship_id {
        True -> update(entry)
        False -> entry
      }
    }),
    effects: [frame],
  )
}

/// The result for an entry of the kind `mark` already held.
fn already(mark mark: Mark) -> Refusal {
  case mark {
    Friend -> PlayerAlreadyFriend
    Ignore -> PlayerAlreadyIgnored
    Rival -> PlayerAlreadyRival
  }
}

/// The name the 0x03C4 of a refusal of a change carries: the request's as sent.
fn name_of(change change: Change) -> String {
  case change {
    Add(request:, ..) | Retype(request:, ..) | Remove(request:, ..) ->
      request.name
    SetNote(..) -> ""
  }
}

/// The held list without the entry `friendship_id`.
fn without(
  held held: List(store.HeldFriendship),
  friendship_id friendship_id: Int,
) -> List(store.HeldFriendship) {
  list.filter(held, fn(entry) { entry.friendship_id != friendship_id })
}

/// The 0x03C3 that tells the client its entry `friendship_id` is removed: the client drops it
/// from its lists and prints its own line (`opcode.0x3c3`).
fn removed_frame(friendship_id friendship_id: Int) -> Effect {
  Send(frame: Frame(
    message_id: friendship_removed.message_id,
    body: bit_stream.must(
      FriendshipRemoved(friendship_id:),
      friendship_removed.encode,
    ),
  ))
}

/// The 0x03B5 that tells the client of `entry`, of the realm `realm_id`.
pub fn added_frame(
  entry entry: store.HeldFriendship,
  realm_id realm_id: Int,
) -> Frame {
  Frame(
    message_id: friendship_added.message_id,
    body: bit_stream.must(
      FriendshipAdded(entry: entry_of(held: entry, realm_id:)),
      friendship_added.encode,
    ),
  )
}

/// The entry of the client's list for the held entry, of the realm `realm_id`.
pub fn entry_of(
  held held: store.HeldFriendship,
  realm_id realm_id: Int,
) -> FriendshipEntry {
  FriendshipEntry(
    friendship_id: held.friendship_id,
    realm_id:,
    character_id: held.other_character_id,
    note: held.note,
    friendship_type: held.friendship_type,
  )
}
