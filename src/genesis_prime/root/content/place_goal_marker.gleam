//// The place_goal_marker table as the server reads it at start.

import genesis_prime/character/quest/place_goal_marker.{type Row}
import pog

/// Every row of the place_goal_marker table.
pub fn rows(db _db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  Ok([])
}
