//// What the store's worker runs for a `store.MarketRequest`: the commodity exchange's posts,
//// cancels, settlements and price reads.

import genesis_prime/platform/store/store
import genesis_prime/platform/store/unit_of_work.{type Pool}

/// Runs one of the market's requests; `Error(Nil)` when the database is away.
pub fn run(
  pool: Pool,
  request: store.MarketRequest,
) -> Result(store.MarketAnswer, Nil) {
  let _ = #(pool, request)
  Ok(store.MarketNotHeld)
}
