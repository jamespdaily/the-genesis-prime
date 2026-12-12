//// The credit for a kill, which the map relays from the creature to the connection of the
//// player whose blow killed it (genesis_prime/character/experience turns it into experience).

import genesis_prime/data/table/id.{type Creature2Id, type Faction2Id}
import genesis_prime/data/world/start_place.{type Place}

/// The credit for a kill a creature tells the connection of the player whose blow
/// killed it: the creature's unit, its Creature2 row, its Faction2 (the one its 0x262
/// sends), its level, the level its 0x262 sends as stat 10, the place its corpse lies at and
/// how many milliseconds the corpse lasts, which the killer's drops last too (a server guess).
pub type Credit {
  Credit(
    unit_id: Int,
    creature_id: Creature2Id,
    faction_id: Faction2Id,
    level: Int,
    place: Place,
    corpse_for_ms: Int,
  )
}
