//// The player's ignore and rival entries about other characters: the client's add by name
//// (0x03B4) is checked, then the store is asked to find the name and to write the entry, and the
//// answers become the held list and the frames of the friends window (0x03B5 an entry added,
//// 0x03CB its type changed, 0x03C4 a refusal). A pure rule: the character's rule asks the store
//// and carries the effects out.
////
//// ```
//// 0x03B4 ─▶ plan ─▶ Settled(effects)                      a refusal or a log, no ask
////                └▶ Find(request) ─ the store finds the name ─▶ found ─▶ Refused(effects)
////                                                                    └▶ Write(change) ─ the store writes ─▶ listed
//// ```

import genesis_prime/character/character_name
import genesis_prime/character/chat/chat
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/friendship_add_request.{
  type FriendshipAddRequest,
}
import genesis_prime/data/message/friendship_added.{FriendshipAdded}
import genesis_prime/data/message/friendship_entry.{
  type FriendshipEntry, FriendshipEntry,
}
import genesis_prime/data/message/friendship_remove_by_identity.{
  type FriendshipRemoveByIdentity,
}
import genesis_prime/data/message/friendship_remove_by_name.{
  type FriendshipRemoveByName,
}
import genesis_prime/data/message/friendship_result.{FriendshipResult}
import genesis_prime/data/message/friendship_type_changed.{FriendshipTypeChanged}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogError, LogWarning}
import genesis_prime/platform/store/store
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
const list_limit = 100

/// What the add of an ignore or rival entry leaves of the client's rules.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Ignore and rival by name",
      missing: "the result for a character already listed as a friend, a friend and rival, or the type 8: the client's code does not show it, so the server hands the pair to the store, lists the entry as the store holds it and sends no refusal",
    ),
    gap.Entry(
      area: "Ignore and rival by name",
      missing: "an add by name of the type 0 (friend) or 8 (account friend), and of the types 2, 4 to 7 and 9 to 15: the server logs it as unhandled and keeps the connection, so the client gets no entry and no refusal",
    ),
    gap.Entry(
      area: "Ignore and rival by name",
      missing: "a note that holds half of a surrogate pair: the client's text rule passes it, but the decoded note is a string that cannot hold it, so the connection ends at the decode",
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
}

/// The two kinds of entry the server adds: the client's type 1 and type 3.
pub type Mark {
  Ignore
  Rival
}

/// An add by name the rule took: the name as the client sent it, the mark, the note and the realm
/// id of this server. The store's answers carry none of it, so every step after the check holds
/// the whole request.
pub type Request {
  Request(name: String, mark: Mark, note: String, own_realm: Int)
}

/// What the answer to the find of the name leads to.
pub type Then {
  /// The character found is given the mark `request` names.
  AddAs(request: Request)
  /// The entry held for the character found is removed, when it is of the kind `request` names.
  RemoveAs(request: Request)
}

/// The write the store is asked to make for the character found.
pub type Change {
  /// A new entry about `other`.
  Add(request: Request, other: store.CharacterId)
  /// The held entry `friendship_id`, a rival, becomes an ignore.
  Retype(request: Request, friendship_id: Int)
  /// The held entry `friendship_id` is deleted.
  Remove(request: Request, friendship_id: Int)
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
  /// The store is asked to find the name.
  Find(request: Request)
}

/// What the rule does with the answer to the find of the name.
pub type Found {
  /// The request ends here, with these effects.
  Refused(effects: List(Effect))
  /// The store is asked to write this change.
  Write(change: Change)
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
  InvalidNote
  MaxRivals
  MaxIgnored
  PlayerAlreadyRival
  PlayerAlreadyIgnored
  PlayerOnIgnored
  CannotInviteSelf
}

/// Every result the rule sends, and no other.
pub fn refusals() -> List(Refusal) {
  [
    PlayerNotFound,
    RealmNotFound,
    InvalidNote,
    MaxRivals,
    MaxIgnored,
    PlayerAlreadyRival,
    PlayerAlreadyIgnored,
    PlayerOnIgnored,
    CannotInviteSelf,
  ]
}

/// The number the client's table gives the result
/// (`lua.FriendshipLib.FriendshipResult`).
pub fn result_number(refusal refusal: Refusal) -> Int {
  case refusal {
    PlayerNotFound -> 0
    RealmNotFound -> 1
    InvalidNote -> 10
    MaxRivals -> 12
    MaxIgnored -> 13
    PlayerAlreadyRival -> 18
    PlayerAlreadyIgnored -> 20
    PlayerOnIgnored -> 21
    CannotInviteSelf -> 29
  }
}

/// The client's number for a kind of entry (`lua.FriendshipLib.CharacterFriendshipType`).
fn mark_number(mark mark: Mark) -> Int {
  case mark {
    Ignore -> 1
    Rival -> 3
  }
}

/// The store's type for a kind of entry.
fn stored_type(mark mark: Mark) -> store.FriendshipType {
  case mark {
    Ignore -> store.Ignore
    Rival -> store.Rival
  }
}

/// The kind of entry the client's number names, when the server adds it: the type is 4 bits, so
/// the client's number can be any of 0 to 15 (`opcode.0x3b4.type_values`).
fn mark_of(number number: Int) -> Result(Mark, Nil) {
  case number {
    1 -> Ok(Ignore)
    3 -> Ok(Rival)
    _ -> Error(Nil)
  }
}

/// The 0x03C4 that answers `request` with `refusal`. The client prints the result's text and
/// ignores the name (`opcode.0x3c4.empty_name`), so the name is the request's as sent.
fn result_frame(request request: Request, refusal refusal: Refusal) -> Effect {
  Send(frame: Frame(
    message_id: friendship_result.message_id,
    body: bit_stream.must(
      FriendshipResult(name: request.name, result: result_number(refusal:)),
      friendship_result.encode,
    ),
  ))
}

/// The request ends in the refusal alone.
fn refuse(request request: Request, refusal refusal: Refusal) -> List(Effect) {
  [result_frame(request:, refusal:)]
}

/// What the client's add `asked` leads to, on a server of the realm `own_realm` named
/// `realm_name`. The type gate comes first, then the checks that need no store, in the order
/// note, realm, name.
pub fn plan(
  asked asked: Asked,
  own_realm own_realm: Int,
  realm_name realm_name: String,
) -> Plan {
  case asked {
    AddByName(message:) ->
      case mark_of(number: message.friendship_type) {
        Error(Nil) ->
          Settled(effects: [
            Log(
              level: LogWarning,
              text: "the add by name of the type "
                <> int.to_string(message.friendship_type)
                <> " is unhandled: the server adds only the types 1 (ignore) and 3 (rival)",
            ),
          ])
        Ok(mark) -> {
          let request =
            Request(
              name: message.target_name,
              mark:,
              note: message.note,
              own_realm:,
            )
          checked(request:, message:, realm_name:)
        }
      }
    RemoveByIdentity(..) | RemoveByName(..) -> Settled(effects: [])
  }
}

/// The checks of an add that need no store: the note, the realm, the length of the name.
fn checked(
  request request: Request,
  message message: FriendshipAddRequest,
  realm_name realm_name: String,
) -> Plan {
  let note = bit_stream.utf16_units(message.note)
  case
    list.length(note) > note_units || list.any(note, chat.refused_by_text_rule)
  {
    True -> Settled(effects: refuse(request:, refusal: InvalidNote))
    False ->
      case chat.is_this_realm(named: message.realm_name, own: realm_name) {
        False -> Settled(effects: refuse(request:, refusal: RealmNotFound))
        True ->
          case
            list.length(bit_stream.utf16_units(message.target_name))
            > name_units
          {
            True -> Settled(effects: refuse(request:, refusal: PlayerNotFound))
            False -> Find(request:)
          }
      }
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
  case then {
    AddAs(request:) ->
      case answer {
        store.CharacterNotFound ->
          Ok(Refused(effects: refuse(request:, refusal: PlayerNotFound)))
        store.CharacterFound(character_id: other, ..) ->
          Ok(after_the_find(request:, own:, other:, held:))
        store.FriendshipSaved(..)
        | store.FriendshipAlreadyStored(..)
        | store.FriendshipMissing
        | store.FriendshipNotHeld
        | store.FriendshipRefused(..) -> Error(Nil)
      }
    RemoveAs(..) -> Error(Nil)
  }
}

/// The checks that need the character found, in order: the character itself, an entry of the
/// kind already held, a rival on an ignored name, a full list. An Ignore on a held Rival is a
/// retype, which the Ignore limit counts too. The held entries are counted by exact type: an
/// entry of the types 0, 4 and 8 is none of these, so such a pair goes to the store, which holds
/// one entry per pair (`AlreadyStored`).
fn after_the_find(
  request request: Request,
  own own: store.CharacterId,
  other other: store.CharacterId,
  held held: List(store.HeldFriendship),
) -> Found {
  let other_number = store.character_id_number(id: other)
  let is_own = other_number == store.character_id_number(id: own)
  let listed =
    list.find(held, fn(entry) { entry.other_character_id == other_number })
  let held_type = case listed {
    Ok(entry) -> entry.friendship_type
    Error(Nil) -> -1
  }
  let full =
    list.count(held, fn(entry) {
      entry.friendship_type == mark_number(mark: request.mark)
    })
    >= list_limit
  case request.mark, listed {
    _, _ if is_own ->
      Refused(effects: refuse(request:, refusal: CannotInviteSelf))
    Ignore, _ if held_type == 1 ->
      Refused(effects: refuse(request:, refusal: PlayerAlreadyIgnored))
    Rival, _ if held_type == 3 ->
      Refused(effects: refuse(request:, refusal: PlayerAlreadyRival))
    Rival, _ if held_type == 1 ->
      Refused(effects: refuse(request:, refusal: PlayerOnIgnored))
    Ignore, _ if full -> Refused(effects: refuse(request:, refusal: MaxIgnored))
    Rival, _ if full -> Refused(effects: refuse(request:, refusal: MaxRivals))
    Ignore, Ok(entry) if held_type == 3 ->
      Write(change: Retype(request:, friendship_id: entry.friendship_id))
    Ignore, _ | Rival, _ -> Write(change: Add(request:, other:))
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
    Remove(..), _ -> Error(Nil)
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
          added_frame(entry:, realm_id: request.own_realm),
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
      let held =
        list.append(
          list.filter(held, fn(entry) { entry.friendship_id != friendship_id }),
          [stored],
        )
      Ok(
        Listed(held:, effects: [
          added_frame(entry: stored, realm_id: request.own_realm),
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
      Ok(
        Listed(
          held: list.map(held, fn(entry) {
            case entry.friendship_id == friendship_id {
              True -> store.HeldFriendship(..entry, friendship_type: to)
              False -> entry
            }
          }),
          effects: [
            Send(frame: Frame(
              message_id: friendship_type_changed.message_id,
              body: bit_stream.must(
                FriendshipTypeChanged(friendship_id:, friendship_type: to),
                friendship_type_changed.encode,
              ),
            )),
          ],
        ),
      )
    }
    Retype(request:, friendship_id:), store.FriendshipMissing ->
      // The entry is gone from the store (the other character was deleted): it leaves the held
      // list; the client keeps its own until the next login.
      Ok(Listed(
        held: list.filter(held, fn(entry) {
          entry.friendship_id != friendship_id
        }),
        effects: refuse(request:, refusal: PlayerNotFound),
      ))
    _, store.FriendshipNotHeld ->
      Ok(
        Listed(held:, effects: [
          Log(
            level: LogWarning,
            text: "the add of an entry changed nothing: a later login holds the character",
          ),
        ]),
      )
    _, store.FriendshipRefused(constraint:) ->
      Ok(
        Listed(held:, effects: case constraint == other_character_gone {
          True -> refuse(request: request_of(change:), refusal: PlayerNotFound)
          False -> [
            Log(
              level: LogError,
              text: "the database refused the add of an entry by the constraint "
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
    -> Error(Nil)
  }
}

/// The result for an entry of the kind `mark` already held.
fn already(mark mark: Mark) -> Refusal {
  case mark {
    Ignore -> PlayerAlreadyIgnored
    Rival -> PlayerAlreadyRival
  }
}

/// The request a change was made for.
fn request_of(change change: Change) -> Request {
  case change {
    Add(request:, ..) | Retype(request:, ..) | Remove(request:, ..) -> request
  }
}

/// The 0x03B5 that tells the client of `entry`, of the realm `realm_id`.
fn added_frame(
  entry entry: store.HeldFriendship,
  realm_id realm_id: Int,
) -> Effect {
  Send(frame: Frame(
    message_id: friendship_added.message_id,
    body: bit_stream.must(
      FriendshipAdded(entry: entry_of(held: entry, realm_id:)),
      friendship_added.encode,
    ),
  ))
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
