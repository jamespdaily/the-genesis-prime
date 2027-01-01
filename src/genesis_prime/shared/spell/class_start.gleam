//// The passive each class starts with, its "On Start" spell, which holds the procs that
//// light the abilities waiting for them: a Spellslinger's critical hit gives Flame Burst's
//// effect (Spell4Effects 175756), a Warrior's gives Breaching Strikes' (112765).
////
//// ```
//// class id ─▶ spell4_id ─▶ the level-1 plans (genesis_prime/shared/spell/spell_plan)
////                       └─▶ passive(tables) ─▶ the player's standing casts, beside the
////                                              innate passive (genesis_prime/unit/spell/casting)
//// ```
////
//// The client's code casts none of them, and no SpellLevel row names one, so the ids are
//// listed here. Each is named for its class in Spell4.description; bezgelor
//// (`zone/spec_hooks.ex`, `@class_start`) is the lead that they stand from world entry.

import genesis_prime/data/gap
import genesis_prime/data/table/id.{Spell4BaseId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/shared/spell/innate
import gleam/list
import gleam/result

/// Class id and Spell4 id.
const spells = [
  // "Warrior - On Start - Base - Tier 1"
  #(1, 46_707),
  // "Engineer - On Start - Base - Tier 1"
  #(2, 58_450),
  // "Esper - On Start - Base - Tier 1"
  #(3, 75_261),
  // "Medic - On Start - Tier 1"
  #(4, 52_081),
  // "Stalker - On Start - Base - Tier 1"
  #(5, 70_634),
  // "Spellslinger - On Start - Base - Tier 1"
  #(7, 69_704),
]

/// The Spell4 id of every class's start passive, which the load plans: a missing row fails it.
pub fn spell4_ids() -> List(Int) {
  list.map(spells, fn(spell) { spell.1 })
}

/// The start passive of the class, `Error(Nil)` for a class that is not one of the six. The
/// plans' load fails for a passive with no Spell4 row, so each of the six has one here.
pub fn passive(
  tables tables: table_store.Tables,
  class_id class_id: Int,
) -> Result(innate.Passive, Nil) {
  use spell4_id <- result.try(list.key_find(spells, class_id))
  use row <- result.map(spell4.get(tables:, id: Spell4Id(spell4_id)))
  innate.Passive(
    spell4_id: Spell4Id(spell4_id),
    spell4_base_id: Spell4BaseId(row.spell4_base_id_base_spell),
  )
}

pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Class start passives",
      missing: "the server rolls no multi-hit, so the Medic's passive never gives the effect Atomize waits for (Spell4Effects 130893) or the one Dual Shock waits for (141665), and the Engineer's multi-hit row (139875) never fires",
    ),
    gap.Entry(
      area: "Class start passives",
      missing: "rows of the start passives whose event the server does not raise are left out: a glance or a blow taken (Warrior 119202, Engineer 178862 and 204049), a crowd control (Engineer 187651), and Proc kinds with no reading (Warrior 230417 of kind 6, Esper 194025 of kind 206, Medic 203650 of kind 95 and 210374 of kind 4, Spellslinger 228820 and 228831 of kind 214); the shield spell each passive starts (Spell4 29461) plays only its visual for a depleted shield, not those for damage, a shield raised or an overload",
    ),
    gap.Entry(
      area: "Class start passives",
      missing: "five rows of the start passives are held and never fire, because a gate of each asks a Prerequisite condition of type 233, which is not read: Engineer 174680, 179192 and 200684, Esper 205153, Medic 210174. The spells the first four would cast hold a row of effect type 55, which is not read either (174678, 179193, 200475, 205149)",
    ),
    gap.Entry(
      area: "Class start passives",
      missing: "effect type 55 is not read, so Spell4 70574, which the Medic's passive casts, loses that row (Spell4Effects 179433)",
    ),
  ]
}
