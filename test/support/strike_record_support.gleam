//// The two records of a strike, `Offence` (what the attacker brings) and `Rolls` (the random
//// draws), as tests build them. A test states what it is about with a record update, and a
//// field it does not name takes the value here. No other test module builds either record
//// from nothing, so a new field gets its value for the tests here.

import genesis_prime/shared/combat/hit.{
  type Blow, type Offence, type Rolls, Offence, Rolls,
}

/// A strike with no blow, no chance of a critical hit and no strikethrough, at a player's base
/// critical severity of 1.5 (UnitProperty2 127).
pub const offence =
  Offence(
    blows: [],
    crit_chance: 0.0,
    crit_severity: 1.5,
    strikethrough: 0.0,
    multi_chance: 0.0,
    multi_size: 0.0,
  )

/// Every roll one half: a chance of one half or less does not come up.
pub const rolls = Rolls(crit: 0.5, deflect: 0.5, glance: 0.5, multi: 0.5)

/// `offence` with these blows: for a record update that names every other field, since the
/// compiler refuses an update that names them all.
pub fn striking(blows blows: List(Blow)) -> Offence {
  Offence(..offence, blows:)
}

/// Every roll at `roll`: the base for rolls that `rolls` is not.
pub fn every_roll(roll roll: Float) -> Rolls {
  Rolls(crit: roll, deflect: roll, glance: roll, multi: roll)
}
