//// One creature's place and values as the load works them out, as its 0x262 carries them,
//// so the 0x262 needs no table at run time: the spawn the map starts a creature from, the
//// formulas its combat values are worked out with again, and the values a change of a
//// property gives (genesis_prime/shared/creature/spawn `values_of`).

import genesis_prime/data/table/id.{type Creature2Id, type UnitProperty2Id}
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/rating.{type Formulas}
import genesis_prime/shared/combat/shield.{type Regeneration}
import genesis_prime/shared/creature/creature_combat.{type Combat}
import genesis_prime/shared/creature/creature_unit_type.{type CreatureUnitType}
import genesis_prime/shared/quest/visibility.{type SightKey}
import gleam/dict.{type Dict}
import gleam/option.{type Option}

/// Whether a spawn's row records its health. `Recorded` is the world database's stat
/// 0; `ClientDefault` is a row with none, whose health is the formula's. A harvest node
/// starts only with a recorded one.
pub type HealthSource {
  Recorded
  ClientDefault
}

/// One creature's place and values, as its 0x262 carries them, so the 0x262
/// needs no table at run time.
pub type Spawn {
  Spawn(
    /// The spawn table's id, the spawn's number for the run.
    id: SpawnId,
    /// The creature's Creature2 row.
    creature_id: Creature2Id,
    /// Where the creature stands and faces, in the row's world and area.
    place: Place,
    /// Stat 10: the row's recorded level, or the creature's `minLevel`.
    level: Int,
    /// The health the creature stands at, and comes back at: stat 0. Below
    /// `max_health` only for a creature captured wounded (genesis_prime/shared/creature/spawn).
    health: Int,
    /// The creature's maximum health, which its 0x262 sends as property 7.
    max_health: Int,
    /// Whether the row records a health, which a harvest node needs to start.
    health_source: HealthSource,
    /// The faction the 0x262 sends (the row's `faction_id`).
    faction_id: Int,
    /// The base faction the 0x262 sends.
    base_faction_id: Int,
    /// The Creature2DisplayInfo the 0x262 sends.
    display_info_id: Int,
    /// The Creature2OutfitInfo the 0x262 sends, 0 for none.
    outfit_info_id: Int,
    /// What the creature brings to a fight.
    combat: Combat,
    /// The base of each UnitProperty2 id for the creature at `level`, which its
    /// properties start from at each life (genesis_prime/shared/unit/unit_properties
    /// `of_creature`).
    bases: List(#(UnitProperty2Id, Float)),
    /// What working `combat` out again from changed properties needs besides them
    /// (`values_of`).
    context: CombatContext,
    /// Whether the creature sells (`vendor` content table): its 0x262 carries the vendor
    /// create flag, which shows the client its bag icon.
    vendor: Bool,
    /// The unit type the creature's 0x262 carries: a Turret row (type 13,
    /// `world_data.entity_type`) with a creature_kind row of its own starts as a
    /// creature that never moves.
    unit_type: CreatureUnitType,
    /// The row's `active_prop_id`: the 64-bit id of the map object the creature is
    /// placed as part of, 0 for none. A creature placed with one never moves
    /// (`creature_unit_type.can_move`).
    world_object_id: Int,
    /// The sight key of the creature's `prerequisiteIdVisibility`, `None` for 0: the
    /// player sees the creature only while this key does not fail for them
    /// (genesis_prime/shared/quest/visibility).
    visibility: Option(SightKey),
    /// The unit's bit in the mask of each checklist objective that counts it, 0 to 31
    /// (genesis_prime/data/world/checklist_index): the 0x262 sends it.
    checklist_index: Int,
    /// The creature-set value the 0x262 sends as `field_20`, 0 for a creature with no
    /// row in the creature_set table (genesis_prime/shared/creature/creature_set): the
    /// client tests a TargetGroup of type 9 against it.
    set_id: Int,
  )
}

/// The loaded formulas and scaling inputs a creature's combat values are worked out
/// with from its properties, so a change of a property needs no table at run time:
/// the rating formulas, the creature damage scaling (GameFormula 712, `0x140565600`),
/// each damage effect of its attack with its formula, and its display's
/// Creature2DisplayInfo.runLand, and its Creature2 row's creature2DifficultyId, which a
/// strike's gate of prerequisite type 179 compares. `children` holds the damage effects of each
/// child its specials start, by the child's Spell4 id.
pub type CombatContext {
  CombatContext(
    formulas: Formulas,
    scaling: damage.CreatureScaling,
    attack: List(AttackEffect),
    alternates: List(List(AttackEffect)),
    specials: List(List(AttackEffect)),
    children: Dict(Int, List(AttackEffect)),
    run_land: Float,
    difficulty_id: Int,
  )
}

/// One damage effect of a creature's attack: its blow as the load worked it out, and
/// the formula its damage comes from.
pub type AttackEffect {
  AttackEffect(blow: hit.Blow, formula: damage.Formula)
}

/// A creature's values that its properties set: what it brings to a fight, its maximum
/// health, its maximum shield (property 41 cut to a whole number, 0 for a creature with none)
/// and the numbers the shield refills by (176 to 178).
pub type CreatureValues {
  CreatureValues(
    combat: Combat,
    max_health: Int,
    max_shield: Int,
    regeneration: Regeneration,
  )
}
