//// The kind of a World row, decoded once from its `type`: the one place the server names
//// the world types it treats apart.
////
//// ```text
//// World row (type) -> kind_of -> Kind -> genesis_prime/data/world/dungeon `is_dungeon`
//// ```
////
//// - Reading type 11 as a dungeon is this project's marked guess.
//// - This module imports nothing, so any module can name a kind.

/// What a rule reads a world type as.
pub type Kind {
  /// World type 11: a dungeon.
  Dungeon
  /// Any other world type.
  Other(number: Int)
}

/// The kind of the world type `number` (World `type`).
pub fn kind_of(number: Int) -> Kind {
  case number {
    11 -> Dungeon
    n -> Other(number: n)
  }
}
