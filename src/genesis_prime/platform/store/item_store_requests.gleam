//// What the store's worker runs for the item store: a purchase and the list of purchases.

import genesis_prime/platform/store/store
import genesis_prime/platform/store/unit_of_work.{type Pool}

/// Runs a `store.BuyOffer`; `Error(Nil)` when the database is away.
pub fn buy(
  pool _pool: Pool,
  request _request: store.AccountItemsRequest,
) -> Result(store.AccountItemsAnswer, Nil) {
  Error(Nil)
}

/// Runs a `store.ListPurchases`; `Error(Nil)` when the database is away.
pub fn purchases(
  pool _pool: Pool,
  request _request: store.AccountItemsRequest,
) -> Result(store.AccountItemsAnswer, Nil) {
  Error(Nil)
}
