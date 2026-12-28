//// The influence a guild's kills earn it: a pure rule the store runs on what it reads under the
//// guild's row lock.
////
//// - A guild earns 1 influence for each 10 experience its members' kills give while another
////   member is in their group, and as much again (GameFormula 1020's factor) while the day's
////   bonus lasts. The client says that such kills give influence (texts 304490 and 521713) and
////   holds no amount: the pace is bezgelor's, taken as this project's marked guess.
//// - A guild holds at most GameFormula 744's influence, and a day's bonus is at most the pool of
////   GameFormula 1020. What the cap leaves no room for is lost, and uses none of the pool.

import gleam/float
import gleam/int
import gleam/list

/// GameFormula 744's cap, the pool and factor of GameFormula 1020's daily bonus, and the
/// percent more of each guild perk that raises influence, by its GuildPerk id.
pub type Limits {
  Limits(cap: Int, pool: Int, bonus_factor: Float, perks: List(#(Int, Int)))
}

/// What a guild holds: its influence and what it has had of the day's bonus.
pub type Held {
  Held(influence: Int, bonus_used: Int)
}

/// The experience that earns 1 influence. A guess, bezgelor's number: the client holds no
/// amount.
const experience_per_influence = 10

/// What is left of the day's pool of which a guild has had `used`.
pub fn bonus_left(limits limits: Limits, used used: Int) -> Int {
  int.max(limits.pool - used, 0)
}

/// What the guild holds after kills of `experience` in all. `perks` are the guild's active
/// GuildPerk ids: those of `limits.perks` add their percents to what is earned and to the
/// day's bonus. The part of a unit is cut off.
pub fn gained(
  held held: Held,
  experience experience: Int,
  limits limits: Limits,
  perks perks: List(Int),
) -> Held {
  let percent =
    list.fold(limits.perks, 0, fn(sum, raising) {
      let #(perk, percent) = raising
      case list.contains(perks, perk) {
        True -> sum + percent
        False -> sum
      }
    })
  let base = experience / experience_per_influence
  let pool_left = bonus_left(limits:, used: held.bonus_used)
  let bonus =
    int.min(float.round(int.to_float(base) *. limits.bonus_factor), pool_left)
  let earned = base + bonus
  let added =
    int.min(
      earned + earned * percent / 100,
      int.max(limits.cap - held.influence, 0),
    )
  // What the cap leaves no room for comes off the perk's part first and then the bonus, so
  // neither uses more of the pool than the bonus gave.
  Held(
    influence: held.influence + added,
    bonus_used: held.bonus_used + int.clamp(added - base, 0, bonus),
  )
}
