//// The things a player moves by stepping on, as the content load makes them
//// (genesis_prime/unit/movement/pad): the pads of the hidden caves, the teleporter pads and
//// the creatures that throw, such as a Jumpshroom. A type of data, so a connection can hold
//// it.

import genesis_prime/data/table/id.{
  type Creature2Id, type Faction2Id, type PrerequisiteId, type Spell4EffectsId,
  type Spell4Id, type UnitProperty2Id,
}
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import gleam/dict.{type Dict}
import gleam/option.{type Option}

/// Where each pad puts a player who steps on it, a hidden cave's pad by its spawn and a
/// teleporter pad of the client's map by its place, and what each creature that throws a
/// player who steps on it throws with.
pub type Pads {
  Pads(
    by_spawn: Dict(SpawnId, Place),
    by_place: List(PlacePad),
    by_creature: Dict(Creature2Id, StepOn),
  )
}

/// The throw of a creature a player steps on: its spell, the sphere the player steps into
/// (its radius, and the height of its centre above the unit, in metres), the spell's
/// Spell4Effects rows the go lists, what some of them change on the player, and what the
/// spell's QuestAdvanceObjective rows count for the player.
pub type StepOn {
  StepOn(
    spell4_id: Spell4Id,
    height: Float,
    radius: Float,
    effects: List(Spell4EffectsId),
    changes: List(ThrowChange),
    advances: List(ThrowAdvance),
  )
}

/// One QuestAdvanceObjective row of a throw's spell (`Spell4Effects.effectType.42`):
/// `amount` more for the objective at `objective_index` of the quest `quest_id`, counted for
/// a thrown player who passes `gate`, the row's target apply prerequisite.
pub type ThrowAdvance {
  ThrowAdvance(
    quest_id: Int,
    objective_index: Int,
    amount: Int,
    gate: Option(PrerequisiteId),
  )
}

/// What one UnitPropertyModifier row of a throw's spell changes on the player, as the load
/// read it (`Spell4Effects.effectType.11.change`): x becomes x * multiplier + flat +
/// per_level * level, for `lasts_ms`.
pub type ThrowChange {
  ThrowChange(
    effect_id: Spell4EffectsId,
    property: UnitProperty2Id,
    mode: Int,
    multiplier: Float,
    flat: Float,
    per_level: Float,
    lasts_ms: Int,
  )
}

/// A teleporter pad of the client's map, the place it leads to, and the one player faction
/// it carries (its Faction2 id), or none for both.
pub type PlacePad {
  PlacePad(pad: Place, landing: Place, side: Option(Faction2Id))
}
