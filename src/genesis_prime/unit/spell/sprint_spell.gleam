//// The plans of the two sprints (genesis_prime/shared/spell/sprint).
//// - Spell4 80529, "Sprint - Tier 2", the sprint the server casts itself while a player is out
////   of combat. The client names the spell and its intent (GameFormula 1227 dataint0 = 80529,
////   text 410773); who casts it and when is the server's marked guess.
//// - Spell4 1316, "Sprint - Tier 1", the cast the client's own key makes in combat (0x017E 1):
////   the client's cast of it pays 25 of the sprint energy, and the rest of its plan is the
////   spell's own rows.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/spell/spell_plan.{type Spell}
import genesis_prime/shared/spell/sprint
import gleam/result

/// Spell4 80529 (`sprint.spell_effects`).
const sprint_spell4_id = 80_529

/// Spell4 1316 (`client-facts.toml`, `spell4_1316`).
const combat_spell4_id = 1316

const spell_key: table_store.DerivedKey(Spell) =
  table_store.DerivedKey("SprintSpell")

const combat_spell_key: table_store.DerivedKey(Spell) =
  table_store.DerivedKey("CombatSprintSpell")

/// The plan of Spell4 80529 as a value the tables' load builds once, under the tables' key
/// (genesis_prime/data/table/loader/store `derived`), after the ability trees' sources; a spell
/// that cannot be planned fails the load.
pub fn derivation() -> table_store.Derivation {
  derivation_of(key: spell_key, spell4_id: sprint_spell4_id)
}

/// The plan of Spell4 1316, built as the free sprint's is.
pub fn combat_derivation() -> table_store.Derivation {
  derivation_of(key: combat_spell_key, spell4_id: combat_spell4_id)
}

fn derivation_of(
  key key: table_store.DerivedKey(Spell),
  spell4_id spell4_id: Int,
) -> table_store.Derivation {
  table_store.derivation(key:, build: fn(tables) {
    spell_plan.spell_alone(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id:,
      chain: [],
    )
    |> result.map_error(spell_plan.describe)
  })
}

/// The plan of Spell4 80529 the tables' load built.
pub fn spell(
  tables tables: table_store.Tables,
  riding _riding: sprint.Riding,
) -> Spell {
  table_store.derived(tables:, key: spell_key)
}

/// The plan of Spell4 1316 the tables' load built.
pub fn combat_spell(
  tables tables: table_store.Tables,
  riding _riding: sprint.Riding,
) -> Spell {
  table_store.derived(tables:, key: combat_spell_key)
}
