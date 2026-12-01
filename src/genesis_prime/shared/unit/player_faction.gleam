//// The two player factions, as the faction of a caster picks whom it may attack.

import genesis_prime/shared/unit/faction_level

/// The player faction of a caster, which picks the faction a creature may be
/// attacked by.
pub type PlayerFaction {
  Exile
  Dominion
}

/// The faction of a character, by its Faction2 id (Dominion 166, Exile 167), or
/// `Error(Nil)` for any other.
pub fn faction_of(faction_id faction_id: Int) -> Result(PlayerFaction, Nil) {
  case
    faction_id == faction_level.exile_faction,
    faction_id == faction_level.dominion_faction
  {
    True, _ -> Ok(Exile)
    _, True -> Ok(Dominion)
    False, False -> Error(Nil)
  }
}
