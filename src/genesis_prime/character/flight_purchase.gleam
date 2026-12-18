//// The client's flight purchase and shuttle request (0x00FF): the chain of TaxiRoute rows it
//// found is checked as the client builds it and the fare is charged.

import genesis_prime/data/gap

/// What the flight purchase leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  []
}
