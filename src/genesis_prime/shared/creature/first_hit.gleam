//// Whether a creature belongs to the player who hits it first, or is open to everyone who
//// fights it.

import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/table/loader/store as table_store

/// Who a creature belongs to.
pub type FirstHit {
  /// The first player to hit it, and that player's group.
  FirstHit
  /// Everyone who fights it.
  OpenToAll
}

/// The rule of the creature.
pub fn rule_of(
  tables _tables: table_store.Tables,
  creature_id _creature_id: Creature2Id,
) -> FirstHit {
  OpenToAll
}
