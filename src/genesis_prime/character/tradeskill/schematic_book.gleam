//// The crafting recipes a character has learned: the rule that decides a learn, and the
//// 0x085F that tells the client of a new one. A stub: no learn is decided.

import genesis_prime/data/gap
import genesis_prime/data/message/schematic_learned.{type SchematicLearned}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/set.{type Set}

/// What a learn of one recipe comes to.
pub type Learn {
  /// The store is asked to save the recipe, and the client is told `message` once it answers.
  Learned(message: SchematicLearned)
  /// The set holds the recipe: nothing changes and the client is told nothing.
  AlreadyKnown
  /// The table has no row for the recipe, which the client ignores.
  NoRow
}

/// The stored ids judged against the table at entry: the set the character keeps and the ids
/// whose row is gone.
pub type Judged {
  Judged(known: Set(Int), dropped: List(Int))
}

/// Not built: every learn comes to `NoRow`.
pub fn learn(
  known _known: Set(Int),
  tables _tables: table_store.Tables,
  schematic _schematic: Int,
) -> Learn {
  NoRow
}

/// Not built: every stored id is kept.
pub fn judged(
  tables _tables: table_store.Tables,
  stored stored: List(Int),
) -> Judged {
  Judged(known: set.from_list(stored), dropped: [])
}

/// Not built: an empty frame.
pub fn frame(message _message: SchematicLearned) -> Frame {
  Frame(message_id: schematic_learned.message_id, body: <<>>)
}

/// What the server leaves undone about learned recipes.
pub fn gaps() -> List(gap.Entry) {
  []
}
