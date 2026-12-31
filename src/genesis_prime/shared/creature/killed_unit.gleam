//// The unit a creature is to a TargetGroup, with its creature set: what an objective reads
//// of a unit a player killed or talked to, of one a world stores to be killed, and what the
//// checklist index is worked out over.

import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id.{type Creature2Id, type Faction2Id}
import genesis_prime/data/world/target_group
import genesis_prime/shared/creature/creature_set.{type Sets}

/// A creature's Creature2 `row`, the Faction2 its spawn gives it, the race of its row and the
/// creature set its row of the creature_set table gives (0 for a creature with none), which a
/// TargetGroup of type 9 reads.
pub fn of(
  sets sets: Sets,
  creature_id creature_id: Creature2Id,
  faction_id faction_id: Faction2Id,
  row row: Creature2,
) -> target_group.Unit {
  target_group.Unit(
    creature_id:,
    faction_id:,
    unit_race_id: creature2.unit_race_id(row),
    set_id: creature_set.value_of(sets:, creature2_id: creature_id.value),
  )
}
