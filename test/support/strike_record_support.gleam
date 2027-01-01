//// The two records of a strike, `Offence` and `Rolls`, as tests build them.

import genesis_prime/shared/combat/hit.{Offence, Rolls}

/// The strike a test changes with a record update. Stub.
pub const offence =
  Offence(blows: [], crit_chance: 1.0, crit_severity: 1.5, strikethrough: 0.0)

/// The rolls a test changes with a record update. Stub.
pub const rolls = Rolls(crit: 0.0, deflect: 0.0, glance: 0.0)
