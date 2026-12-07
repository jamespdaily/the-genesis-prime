//// The player a request is made by, as the rules that decide a talk, a purchase, a quest
//// offer or a cast read it: its race, faction, place and level.

import genesis_prime/data/table/id.{type RaceId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/creature_combat.{type Hostile}
import genesis_prime/shared/unit/player_faction.{type PlayerFaction}

/// The player a request is made by.
pub type Player {
  Player(race_id: RaceId, faction: PlayerFaction, place: Place, level: Int)
}

/// Whether the creature is Hostile to the player's faction, as the client's own
/// disposition of the creature toward the player gives it (`0x14045a950`).
pub fn hostile_to(
  player player: Player,
  hostile_to hostile_to: Hostile,
) -> Bool {
  case player.faction {
    player_faction.Exile -> hostile_to.exile
    player_faction.Dominion -> hostile_to.dominion
  }
}
