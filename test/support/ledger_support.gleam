//// A ledger of the casts a creature holds, built for tests.

import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/combat/strike_tell.{type StackTell}
import genesis_prime/shared/unit/stack_ledger.{type Ledger}
import gleam/list

/// A ledger holding these casts, lodged in order at the time `now_ms`.
pub fn lodge_all(
  casts casts: List(#(UnitAddress, StackTell)),
  now_ms now_ms: Int,
) -> Ledger {
  list.fold(casts, stack_ledger.new(), fn(ledger, cast) {
    stack_ledger.lodge(ledger:, caster: cast.0, stack: cast.1, now_ms:).ledger
  })
}
