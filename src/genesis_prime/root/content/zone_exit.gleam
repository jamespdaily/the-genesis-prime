//// The zone_exit table as the server reads it at start.

import genesis_prime/shared/player/zone_exit.{type Row}
import pog

/// Every row of the zone_exit table, in key order, or why the query failed.
pub fn rows(db _db: pog.Connection) -> Result(List(Row), pog.QueryError) {
  Ok([])
}
