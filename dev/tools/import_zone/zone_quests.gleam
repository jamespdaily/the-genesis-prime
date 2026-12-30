//// What a zone's quests ask of the creatures of a world: each objective that names
//// creatures, with its circles, and the people who give, receive or are talked to.

import genesis_prime/data/table/loader/store as table_store
import gleam/set.{type Set}

/// How an objective counts its creatures.
pub type Ask {
  /// A kill: any one of its creatures, attackable by the quest's side.
  Kill
  /// A checklist of this many different units.
  Checklist(count: Int)
  /// Any other: one of its creatures.
  Use
}

/// One objective of a quest that names creatures.
pub type Asked {
  Asked(
    quest_id: Int,
    objective_id: Int,
    ask: Ask,
    creatures: List(Int),
    /// The WorldLocation2 rows of its markers.
    markers: List(Int),
  )
}

/// Every objective of every quest that names creatures. `kills` and `clicks` are the
/// rows of the kill and click tables.
pub fn asked(
  tables _tables: table_store.Tables,
  kills _kills: Set(Int),
  clicks _clicks: Set(Int),
) -> List(Asked) {
  []
}
