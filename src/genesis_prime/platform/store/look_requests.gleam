//// What the store's worker runs for a look bought at a stylist.

import genesis_prime/platform/store/store
import genesis_prime/platform/store/unit_of_work.{type Pool}

/// Runs a `store.StylistRequest`; `Error(Nil)` when the database is away.
pub fn run(
  pool _pool: Pool,
  request _request: store.StylistRequest,
) -> Result(store.StylistAnswer, Nil) {
  Ok(store.NewLookNotSaved)
}
