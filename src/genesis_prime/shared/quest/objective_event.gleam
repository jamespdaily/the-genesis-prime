//// What the player did to a unit, as the open objectives of a quest log count it: the
//// types the unit's casting and its connection tell the character and the character's
//// objective rules read.
////
//// - A use or a cast counts a unit once by its spawn (`quest_log.used`), so the event
////   carries the spawn's id beside the unit id the client knows it by.

import genesis_prime/data/table/id.{type Creature2DifficultyId, type Spell4Id}
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/target_group
import gleam/option.{type Option}

/// A creature or object the player's client shows, as a use or a cast counts it: the unit
/// id the client knows it by, which the release of a used object names, and the id of the
/// object's spawn, which an objective remembers as used (`quest_log.used`).
pub type SpawnedUnit {
  SpawnedUnit(unit_id: Int, spawn_id: SpawnId)
}

/// What the player did to a creature: talked to it, used it or killed it (the unit as
/// the client's group test reads it), with the unit's checklist index (the bit the unit
/// stands for in a checklist objective's mask; -1 for a killed unit the picture does not
/// show), or cast a spell, at a unit or, for a spell aimed at the caster, at none. A use
/// is by an item (`by_item`) when the player's item spell hit the creature and not the
/// creature's own activate spell: the objectives that count the creature's own activate
/// cast (types 5 and 32) take only the latter. A kill also carries the unit's Creature2
/// difficulty id and whether the player's faction is Hostile to the unit (`hostile`),
/// which a type 46 objective reads.
pub type Event {
  TalkedTo(target: target_group.Unit, checklist_index: Int)
  Used(
    target: target_group.Unit,
    checklist_index: Int,
    unit: SpawnedUnit,
    by_item: Bool,
  )
  Killed(
    target: target_group.Unit,
    checklist_index: Int,
    difficulty: Creature2DifficultyId,
    hostile: Bool,
  )
  Cast(spell4_id: Spell4Id, target: Option(CastTarget))
  /// The player moved through a creature of a touch goal
  /// (genesis_prime/data/world/touch_goal), which only such a goal counts.
  Touched(target: target_group.Unit, unit: SpawnedUnit)
}

/// The unit a cast was at: as the client's group test reads it, and as the object that a
/// cast objective counts once, with the unit's checklist index: the bit it stands for in a
/// checklist objective's mask.
pub type CastTarget {
  CastTarget(
    unit: target_group.Unit,
    ref: SpawnedUnit,
    checklist_index: Int,
  )
}
