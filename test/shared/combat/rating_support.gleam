//// The rating formulas of the hit rule (`genesis_prime/shared/combat/rating`), as the
//// committed fixture's tables build them.

import genesis_prime/shared/combat/rating.{type Formulas}
import support/fixture_tables

/// The formulas the hit rule reads.
pub fn formulas() -> Formulas {
  rating.formulas(tables: fixture_tables.shared())
}
