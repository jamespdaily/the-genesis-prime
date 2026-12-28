//// The credit of a kill as the tests build it, so a field of a paid credit changes here alone.

import genesis_prime/shared/combat/kill_credit.{type Share, Full}

/// A kill paid in full to a player alone.
pub fn paid_in_full() -> Share {
  Full(sharers: 1)
}
