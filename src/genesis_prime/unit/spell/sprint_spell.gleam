//// The plans of the sprints (genesis_prime/shared/spell/sprint), one for each ride in each
//// form. A GameFormula row names each form's spells by the ride (`0x1403982a0`): dataint0 on
//// foot, dataint01 on a hoverboard, dataint03 on any other mount. dataint02 is for a vehicle of
//// type 7, which no mount spell uses.
//// - Row 1227, the sprint the server casts itself while a player is out of combat. The client
////   names the spell and its intent (text 410773); who casts it and when is the server's marked
////   guess.
//// - Row 415, the cast the client's own key makes in combat (0x017E 1): the client's cast of it
////   pays 25 of the sprint energy, and the rest of its plan is the spell's own rows.

import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/spell/spell_plan.{type Spell}
import genesis_prime/shared/spell/sprint
import gleam/int
import gleam/result

/// GameFormula 1227 (`client-facts.toml`, `0x1403982a0`).
const free_formula = 1227

/// GameFormula 415.
const combat_formula = 415

/// The plans of one form's spells, by the ride.
type Sprints {
  Sprints(on_foot: Spell, on_hoverboard: Spell, on_mount: Spell)
}

const free_key: table_store.DerivedKey(Sprints) =
  table_store.DerivedKey("SprintSpells")

const combat_key: table_store.DerivedKey(Sprints) =
  table_store.DerivedKey("CombatSprintSpells")

/// The plans of the free sprint's spells as a value the tables' load builds once, under the
/// tables' key (genesis_prime/data/table/loader/store `derived`), after the ability trees'
/// sources; a missing row or a spell that cannot be planned fails the load.
pub fn derivation() -> table_store.Derivation {
  derivation_of(key: free_key, formula: free_formula)
}

/// The plans of the combat sprint's spells, built as the free sprint's are.
pub fn combat_derivation() -> table_store.Derivation {
  derivation_of(key: combat_key, formula: combat_formula)
}

fn derivation_of(
  key key: table_store.DerivedKey(Sprints),
  formula formula: Int,
) -> table_store.Derivation {
  table_store.derivation(key:, build: fn(tables) {
    use row <- result.try(
      game_formula.get(tables:, id: GameFormulaId(formula))
      |> result.replace_error(
        "the table GameFormula has no row " <> int.to_string(formula),
      ),
    )
    let sources = spell_plan.sources_of(tables:)
    let planned = fn(spell4_id) {
      spell_plan.spell_alone(tables:, sources:, spell4_id:, chain: [])
      |> result.map_error(spell_plan.describe)
    }
    use on_foot <- result.try(planned(row.dataint0))
    use on_hoverboard <- result.try(planned(row.dataint01))
    use on_mount <- result.map(planned(row.dataint03))
    Sprints(on_foot:, on_hoverboard:, on_mount:)
  })
}

/// The plan of the free sprint on this ride.
pub fn spell(
  tables tables: table_store.Tables,
  riding riding: sprint.Riding,
) -> Spell {
  on(sprints: table_store.derived(tables:, key: free_key), riding:)
}

/// The plan of the combat sprint on this ride.
pub fn combat_spell(
  tables tables: table_store.Tables,
  riding riding: sprint.Riding,
) -> Spell {
  on(sprints: table_store.derived(tables:, key: combat_key), riding:)
}

fn on(sprints sprints: Sprints, riding riding: sprint.Riding) -> Spell {
  case riding {
    sprint.OnFoot -> sprints.on_foot
    sprint.OnHoverboard -> sprints.on_hoverboard
    sprint.OnMount -> sprints.on_mount
  }
}
