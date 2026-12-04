//// The plan of Spell4 80529, "Sprint - Tier 2", the sprint the server casts itself while a
//// player is out of combat (genesis_prime/shared/spell/sprint). The client names the spell and
//// its intent (GameFormula 1227 dataint0 = 80529, text 410773); who casts it and when is the
//// server's marked guess.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/spell/spell_plan.{type Spell}
import gleam/result

/// Spell4 80529 (`sprint.spell_effects`).
const sprint_spell4_id = 80_529

const spell_key: table_store.DerivedKey(Spell) =
  table_store.DerivedKey("SprintSpell")

/// The plan as a value the tables' load builds once, under the tables' key
/// (genesis_prime/data/table/loader/store `derived`), after the ability trees' sources; a spell
/// that cannot be planned fails the load.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: spell_key, build: fn(tables) {
    spell_plan.spell_alone(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id: sprint_spell4_id,
      chain: [],
    )
    |> result.map_error(spell_plan.describe)
  })
}

/// The plan the tables' load built.
pub fn spell(tables tables: table_store.Tables) -> Spell {
  table_store.derived(tables:, key: spell_key)
}

/// The plan of Spell4 1316, "Sprint - Tier 1", the cast the client's key makes in combat. Not yet
/// planned: it reads the free sprint's plan.
pub fn combat_spell(tables tables: table_store.Tables) -> Spell {
  spell(tables:)
}
