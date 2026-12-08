//// The experience a development command adds to a character's active path. Not
//// built yet: every function here answers as if nothing could be added.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store

/// What a gain makes of the character's path totals.
pub type Gain {
  /// The totals after the gain, and the active path's new total.
  Added(path_experience: store.PathExperience, total: Int)
  /// The gain changed nothing.
  AddedNothing(reason: Nothing)
}

/// Why a gain changed nothing.
pub type Nothing {
  /// The amount is 0 or less.
  AmountIsNotPositive
  /// The path is at its highest level.
  PathIsAtItsHighestLevel
  /// The path is none of the client's four.
  PathIsNotOneOfTheFour
}

/// The level the path's total reaches.
pub fn level_of(
  tables _tables: table_store.Tables,
  path _path: Int,
  total _total: Int,
) -> Int {
  1
}

/// The totals with `amount` added to the active path's.
pub fn add(
  tables _tables: table_store.Tables,
  path _path: Int,
  held _held: store.PathExperience,
  amount _amount: Int,
) -> Gain {
  AddedNothing(reason: AmountIsNotPositive)
}

/// The rows the gain reads, checked at load.
pub fn requirements() -> List(table_store.Requirement) {
  []
}
