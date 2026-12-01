//// What a map test gives a `Join` beside the character: the unit's start of a Dominion
//// Spellslinger of level 1 on the committed rows, which the map starts a unit from.

import character/world_entry_support
import genesis_prime/platform/step/step.{type Now, Now}
import genesis_prime/unit/start.{type UnitStart}
import support/database_support

/// The start a join carries, built once for the run.
pub fn start() -> UnitStart {
  database_support.once("join_support_start", fn() {
    world_entry_support.start_inputs(class_id: 4, level: 1).0
  })
}

/// The stamp a test join carries, and `game_connection_support.without_start` gives a join taken
/// from a connection's step: the check that a join carries its input's time is its own row.
pub fn stamp() -> Now {
  Now(monotonic_ms: 0, filetime: 0)
}
