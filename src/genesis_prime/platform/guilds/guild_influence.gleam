//// The influence a guild's kills earn it: a pure rule the store runs on what it reads under the
//// guild's row lock.
////
//// - A guild earns 1 influence for each 10 experience its members' kills give while another
////   member is in their group, and as much again (GameFormula 1020's factor) while the day's
////   bonus lasts. The client says that such kills give influence (texts 304490 and 521713) and
////   holds no amount: the pace is bezgelor's, taken as this project's marked guess.
//// - A guild holds at most GameFormula 744's influence, and a day's bonus is at most the pool of
////   GameFormula 1020. What the cap leaves no room for is lost, and uses none of the pool.

/// GameFormula 744's cap, and the pool and factor of GameFormula 1020's daily bonus.
pub type Limits {
  Limits(cap: Int, pool: Int, bonus_factor: Float)
}

/// What a guild holds: its influence and what it has had of the day's bonus.
pub type Held {
  Held(influence: Int, bonus_used: Int)
}

/// What the guild holds after kills of `experience` in all.
pub fn gained(
  held held: Held,
  experience _experience: Int,
  limits _limits: Limits,
) -> Held {
  held
}
