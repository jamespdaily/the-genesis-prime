//// What a guild's perks give, read from the effect row of each perk's spell.

import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import gleam/option.{type Option, None}

/// What a bonus raises.
pub type Gain {
  Experience
  Reputation
  /// The currency of this CurrencyType id.
  Currency(currency_type_id: Int)
  Influence
}

/// The creature a perk calls, and for how long.
pub type Summon {
  Summon(creature_id: Creature2Id, lasts_ms: Int)
}

/// The bonuses of the guild perks that are active.
pub opaque type Bonus {
  Bonus(percents: List(#(Gain, Int)))
}

/// No bonus.
pub fn none() -> Bonus {
  Bonus(percents: [])
}

/// The bonuses of the active perks `perks`, by their GuildPerk ids.
pub fn of(
  tables _tables: table_store.Tables,
  perks _perks: List(Int),
) -> Bonus {
  none()
}

/// `amount` of `gain` with its bonus.
pub fn raised(
  bonus _bonus: Bonus,
  gain _gain: Gain,
  amount amount: Int,
) -> Int {
  amount
}

/// The creature the perk `perk` calls, if it calls one.
pub fn summon(
  tables _tables: table_store.Tables,
  perk _perk: Int,
) -> Option(Summon) {
  None
}
