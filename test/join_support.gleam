//// What a map test gives a `Join` beside the character: the unit's start of a Dominion
//// Spellslinger of level 1 on the committed rows, which the map starts a unit from.

import database_support
import genesis_prime/unit/start.{type UnitStart}
import world_entry_support

/// The start a join carries, built once for the run.
pub fn start() -> UnitStart {
  database_support.once("join_support_start", fn() {
    world_entry_support.start_inputs(class_id: 4, level: 1).0
  })
}
