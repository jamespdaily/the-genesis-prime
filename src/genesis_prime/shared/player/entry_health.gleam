//// What a saved health says of a player entering the world: the health it enters at and
//// whether it left dead. The character's entry and the unit's life read the one value
//// the save keeps (`character_health`: 0 and above, none for a character never saved).

import gleam/int
import gleam/option.{type Option, Some}

/// The health a player enters at: `saved` capped at `max_health`, or `max_health`
/// when nothing was saved. `entering` makes the life with it, and the join's
/// visibility check reads it before the life exists.
pub fn entering_health(
  saved saved: Option(Int),
  max_health max_health: Int,
) -> Int {
  int.min(option.unwrap(saved, or: max_health), max_health)
}

/// Whether a saved health is a player that left dead: 0. `entering` starts such a player
/// dead, and the map's `Join` names it `alive` False (`death.enter_dead`). No save is a
/// player that enters alive.
pub fn saved_dead(saved saved: Option(Int)) -> Bool {
  saved == Some(0)
}
