//// Joins each target message the client sent in recorded sittings (0x0185: the
//// body is the unit id the player targets, 0 clears the target) to the Creature2
//// row of the unit it names, and counts the sends by what the row's
//// `uiFlags` says:
////
//// ```
//// gleam run -m tools/target_join -- <folder>...
//// ```
////
//// The client's SetPlayerTarget (0x14055b0e0) returns without storing a target
//// or sending 0x0185 for a unit whose word 0x28, the row's `uiFlags`, has bit
//// 0x4000, so no recording may hold a send at such a unit. A send that does
//// disproves that reading.

import tools/recorded_message.{type Opened}

/// What one target message names.
pub type Class {
  /// The body is 0: the client clears its target.
  Clear
  /// A unit created with a Creature2 id whose row has no 0x4000 in its `uiFlags`.
  NotFlagged
  /// A unit created with a Creature2 id whose row has 0x4000 in its `uiFlags`.
  Flagged
  /// A unit whose create holds no Creature2 id: a player or a ghost.
  NoCreatureId
  /// A unit the connection never created, or created and destroyed.
  NoCreate
  /// A unit created with a Creature2 id the table has no row for.
  NoRow
  /// A body that is not the 4 bytes of a unit id.
  Malformed
}

/// What the run printed and how it ends.
pub type Outcome {
  Outcome(status: Int, lines: List(String), problems: List(String))
}

/// The class of each target message across the connections, in order, from
/// each connection's messages and the `uiFlags` of a Creature2 id
/// (`Error(Nil)` for an id with no row). Each connection is joined to its own
/// creates.
pub fn join(
  connections: List(List(Opened)),
  flags flags: fn(Int) -> Result(Int, Nil),
) -> List(Class) {
  let _stub = #(connections, flags)
  []
}

/// What the run over the folders the arguments name prints and its status.
pub fn run(
  arguments arguments: List(String),
  flags flags: fn(Int) -> Result(Int, Nil),
) -> Outcome {
  let _stub = #(arguments, flags)
  Outcome(status: 0, lines: [], problems: [])
}

/// The words a class prints as.
pub fn class_text(class: Class) -> String {
  let _stub = class
  ""
}
