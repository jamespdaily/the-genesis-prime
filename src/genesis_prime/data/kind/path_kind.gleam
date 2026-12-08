//// The path a number names, decoded once: the one place the server names the client's four
//// paths. A rule that matches a PathEpisode row to a player's path matches on `Kind`, so a
//// path that gains a variant names every place that must handle it.
////
//// ```text
//// path number / PathEpisode or PathLevel row (pathTypeEnum) -> kind_of / of_episode / of_level -> Kind -> a rule's ==
//// ```
////
//// - The numbers are the client's enum: 0 Soldier, 1 Settler, 2 Scientist, 3 Explorer
////   (`PlayerPathLib.PlayerPathType`); a player's path (message 0x6BC) and the pathTypeEnum of a
////   PathEpisode or PathLevel row use it.
//// - The client refuses an episode for a path of 4 or more (`opcode.0x6b5`), so any other
////   number is `Unread`.
//// - This module imports only the generated tables, so any game module can name a kind.

import genesis_prime/data/table/path_episode.{type PathEpisode}
import genesis_prime/data/table/path_level.{type PathLevel}

/// What a rule reads a path number as.
pub type Kind {
  /// Number 0 (`PlayerPathLib.PlayerPathType`).
  Soldier
  /// Number 1.
  Settler
  /// Number 2.
  Scientist
  /// Number 3.
  Explorer
  /// Any other number: the client refuses an episode for it (`opcode.0x6b5`).
  Unread(number: Int)
}

/// The kind of a path number (`PlayerPathLib.PlayerPathType`).
pub fn kind_of(number number: Int) -> Kind {
  case number {
    0 -> Soldier
    1 -> Settler
    2 -> Scientist
    3 -> Explorer
    other -> Unread(number: other)
  }
}

/// The kind of the path a PathEpisode row is for (its pathTypeEnum).
pub fn of_episode(row: PathEpisode) -> Kind {
  kind_of(number: row.path_type_enum)
}

/// The kind of the path a PathLevel row is for (its pathTypeEnum).
pub fn of_level(row: PathLevel) -> Kind {
  kind_of(number: row.path_type_enum)
}

/// Whether the client accepts an episode for the path: any of the four, no other number.
pub fn is_read(kind: Kind) -> Bool {
  case kind {
    Soldier | Settler | Scientist | Explorer -> True
    Unread(_) -> False
  }
}
