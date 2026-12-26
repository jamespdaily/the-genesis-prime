//// The item auction's requests of a store worker: not written yet.

import genesis_prime/platform/store/store
import genesis_prime/platform/store/unit_of_work.{type Pool}

pub fn run(
  pool _pool: Pool,
  request _request: store.AuctionRequest,
) -> Result(store.AuctionAnswer, Nil) {
  Ok(store.AuctionNotHeld)
}
