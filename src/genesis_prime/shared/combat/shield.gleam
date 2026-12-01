//// A unit's shield: the arithmetic the player's rule (genesis_prime/unit/life/player_life) and the
//// creature's rule (genesis_prime/unit/creature/creature_life) share, so neither copies it. The
//// clocks stay in each rule.
////
//// - **The maximum** is the unit's property 41 cut to a whole number, as the client's own
////   getter cuts it (`creature.shield_max`).
//// - **A tick** adds the larger of 1 and the share ShieldRegenPct gives of the maximum, and
////   stops at the maximum. The 1 is the server's choice: the client holds no minimum
////   (`regen.client`).

import gleam/float
import gleam/int

/// The numbers a shield regenerates by: ShieldRegenPct (176), ShieldRebootTime (178) and
/// ShieldTickTime (177).
pub type Regeneration {
  Regeneration(
    /// ShieldRegenPct: the share of the maximum shield a shield tick adds.
    percent: Float,
    /// ShieldRebootTime: the wait after a blow before the shield regenerates, in
    /// milliseconds.
    reboot_ms: Int,
    /// ShieldTickTime: the time between shield ticks, in milliseconds.
    tick_ms: Int,
  )
}

/// The maximum shield of a unit whose property 41 is `property`: cut to a whole number.
pub fn maximum_of(property property: Float) -> Int {
  float.truncate(property)
}

/// The shield after one tick: `shield` plus the larger of 1 and the share `percent` gives of
/// `max_shield`, up to `max_shield`.
pub fn ticked(
  shield shield: Int,
  max_shield max_shield: Int,
  percent percent: Float,
) -> Int {
  let share =
    int.to_float(max_shield) *. percent
    |> float.truncate
    |> int.max(1)
  int.min(shield + share, max_shield)
}
