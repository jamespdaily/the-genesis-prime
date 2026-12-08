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

import genesis_prime/data/message/friendship_add_request.{
  type FriendshipAddRequest,
}
import genesis_prime/data/message/friendship_entry.{type FriendshipEntry}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel}
import genesis_prime/platform/store/store

/// What the client asked of its list of entries about other characters.
pub type Asked {
  /// The client's 0x03B4: add the character named in the message.
  AddByName(message: FriendshipAddRequest)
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
}

/// The write the store is asked to make for the character found.
pub type Change {
  /// A new entry about `other`.
  Add(request: Request, other: store.CharacterId)
  /// The held entry `friendship_id`, a rival, becomes an ignore.
  Retype(request: Request, friendship_id: Int)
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
  panic as "stub: the results of the rule"
}

/// The number the client's table gives the result.
pub fn result_number(refusal _refusal: Refusal) -> Int {
  panic as "stub: the number of a result"
}

/// What the client's add `asked` leads to, on a server of the realm `own_realm` named
/// `realm_name`.
pub fn plan(
  asked _asked: Asked,
  own_realm _own_realm: Int,
  realm_name _realm_name: String,
) -> Plan {
  panic as "stub: the plan of an add by name"
}

/// What the store's answer to the find of the name leads to, for the character `own` holding
/// `held`. Only a found or a not found name is the find's answer: any other is `Error`.
pub fn found(
  then _then: Then,
  own _own: store.CharacterId,
  held _held: List(store.HeldFriendship),
  answer _answer: store.FriendshipsAnswer,
) -> Result(Found, Nil) {
  panic as "stub: the answer to the find of a name"
}

/// What the store's answer to the write `change` leaves of the `held` list, and what is carried
/// out. Only the answers a write can have are read: any other is `Error`.
pub fn listed(
  change _change: Change,
  held _held: List(store.HeldFriendship),
  answer _answer: store.FriendshipsAnswer,
) -> Result(Listed, Nil) {
  panic as "stub: the answer to the write of an entry"
}

/// The entry of the client's list for the held entry, of the realm `realm_id`.
pub fn entry_of(
  held _held: store.HeldFriendship,
  realm_id _realm_id: Int,
) -> FriendshipEntry {
  panic as "stub: the client's entry of a held one"
}
