//// The credit of a kill as the tests build it, so a field of a credit changes here alone.

import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/shared/combat/kill_credit.{
  type Credit, type Share, Credit, Full,
}
import support/place_support

/// A kill paid in full to a player alone.
pub fn paid_in_full() -> Share {
  Full(sharers: 1)
}

/// The credit of a kill of the Beast (Creature2 73464, level 1, no faction) as unit 7, paid in
/// full to a player alone, its corpse where the tests' character stands for a minute, with no
/// checklist bit. A test writes it with `..` and names the fields its result rests on.
pub fn credit() -> Credit {
  Credit(
    unit_id: 7,
    creature_id: Creature2Id(73_464),
    faction_id: Faction2Id(0),
    level: 1,
    place: place_support.live_character_place(),
    corpse_for_ms: 60_000,
    share: paid_in_full(),
    checklist_index: 0,
  )
}
