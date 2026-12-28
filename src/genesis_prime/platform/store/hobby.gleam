//// The hobbies a character gets by its level, with no trainer: Cooking from level 1 and
//// Runecrafting from level 15. The store's load of a character gives those it lacks, new or old,
//// and a level-up in play gives the one it unlocks (`tradeskill_step`).
////
//// - No client code or table names when a character gets Cooking, so level 1 is bezgelor's rule
////   (`tradeskills/rules.ex:41`), marked.
//// - The client says Runecrafting is learned by itself at level 15: LevelUpUnlock row 131 gates
////   its tabs and text 451472 says so (`LevelUpUnlock.runecrafting`). No client code grants it.

import genesis_prime/platform/store/store.{type HeldTradeskill, HeldTradeskill}
import gleam/list

/// The Tradeskill row of Cooking.
pub const cooking = 2

/// The Tradeskill row of Runecrafting.
pub const runecrafting = 22

/// Each hobby with the level it is given from.
const hobbies = [#(cooking, 1), #(runecrafting, 15)]

/// The entries that a character of `level` holding `held` lacks and is given.
pub fn lacked(
  held held: List(HeldTradeskill),
  level level: Int,
) -> List(HeldTradeskill) {
  list.filter_map(hobbies, fn(hobby) {
    let #(tradeskill_id, from) = hobby
    case
      level >= from
      && !list.any(held, fn(entry) { entry.tradeskill_id == tradeskill_id })
    {
      True -> Ok(HeldTradeskill(tradeskill_id:, experience: 0, active: True))
      False -> Error(Nil)
    }
  })
}
