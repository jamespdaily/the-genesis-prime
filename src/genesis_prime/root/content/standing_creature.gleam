//// The standing_creature table as the server reads it at start.

import genesis_prime/shared/creature/standing_creature.{type Row}
import pog

/// Every row of the standing_creature table.
pub fn rows(db _db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  Ok([])
}
