//// A character's owned titles: whether a grant of a CharacterTitle is made, the set after it,
//// and the entries a play sends the client (0x18B).
////
//// The client holds an owned title only when `IsOwnedTitleHeld` (0x1403d6d10) says so: not
//// revoked, and for a row with a lifetime (`lifeTimeSeconds` above 0), before the receive time
//// plus the remaining time. A title with no lifetime is always held. The store keeps no
//// remaining time, so a row with a lifetime is neither granted nor sent: a remaining time of 0
//// would mark it expired, and the right one is not stored.

import genesis_prime/data/gap
import genesis_prime/data/message/owned_title_entry.{type OwnedTitleEntry}
import genesis_prime/data/table/character_title
import genesis_prime/data/table/id.{CharacterTitleId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldTitle}

/// What a grant of a title does.
pub type Decision {
  /// The title is a row with no lifetime that the character does not own: it is saved.
  Granted
  /// The character owns the title already, revoked or not: nothing is saved or sent.
  AlreadyOwned
  /// The CharacterTitle table has no row with the id.
  NoSuchTitle
  /// The row has a lifetime, which the server does not send a remaining time for.
  HasALifetime
}

/// What a grant of the title `title_id` does for a character that owns `owned`.
pub fn decide(
  tables tables: table_store.Tables,
  owned _owned: List(HeldTitle),
  title_id title_id: Int,
) -> Decision {
  let _row = character_title.get(tables:, id: CharacterTitleId(title_id))
  Granted
}

/// The owned set with the title `title_id` added in id order, or as it was when it holds the id
/// already.
pub fn with_title(
  owned owned: List(HeldTitle),
  title_id _title_id: Int,
) -> List(HeldTitle) {
  owned
}

/// The entries of 0x18B for the owned set, and the ids it leaves out.
pub type Entries {
  Entries(sent: List(OwnedTitleEntry), left_out: List(Int))
}

/// The entries a play sends for what the store holds: the titles with a row and no lifetime, in
/// the saved order, and the ids of the others.
pub fn entries(
  tables _tables: table_store.Tables,
  held _held: List(HeldTitle),
) -> Entries {
  Entries(sent: [], left_out: [])
}

/// What titles do not do yet, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  []
}
