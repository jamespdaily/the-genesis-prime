//// The hobby every character holds from level 1: Cooking. No client code or table names when a
//// character gets a hobby, so this is bezgelor's rule (`tradeskills/rules.ex:41`), marked. The
//// store's load of a character gives it to one that lacks it, new or old.

import genesis_prime/platform/store/store.{type HeldTradeskill, HeldTradeskill}
import gleam/list

/// The Tradeskill row of Cooking.
pub const cooking = 2

/// The Tradeskill row of Runecrafting.
pub const runecrafting = 22

/// The entries that a character holding `held` lacks and is given.
pub fn lacked(
  held held: List(HeldTradeskill),
  level _level: Int,
) -> List(HeldTradeskill) {
  case list.any(held, fn(entry) { entry.tradeskill_id == cooking }) {
    True -> []
    False -> [
      HeldTradeskill(tradeskill_id: cooking, experience: 0, active: True),
    ]
  }
}
