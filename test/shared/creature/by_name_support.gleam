//// The attack plan and the coverage line of creatures that hold a row taken from their retail
//// page by name, for the tests that read them.

import genesis_prime/shared/creature/creature_attack_guess
import genesis_prime/shared/creature/creature_auto_attack
import genesis_prime/shared/creature/creature_faction
import gleam/dict
import gleam/list
import gleam/set
import support/fixture_tables

/// The plan over the fixture tables for creatures the objectives name, with no stored spawn,
/// each at the faction: `retail` are the retail-record rows the look share reads, and
/// `by_name` the rows taken from a retail page by name, which the load hands in as table rows
/// only.
pub fn planned(
  named named: List(Int),
  faction faction: Int,
  retail retail: List(creature_auto_attack.Row),
  by_name by_name: List(creature_auto_attack.Row),
  names names: dict.Dict(Int, String),
) -> creature_attack_guess.Derived {
  creature_attack_guess.plan(
    names:,
    tables: fixture_tables.shared(),
    kill_named: set.from_list(named),
    named: set.from_list(named),
    summoned: set.new(),
    kind_rows: [],
    special_rows: [],
    auto_attack_rows: list.append(retail, by_name),
    retail_rows: retail,
    spawns: [],
    factions: creature_faction.Factions(
      by_creature: dict.from_list(
        list.map(named, fn(creature_id) { #(creature_id, faction) }),
      ),
    ),
  )
}

/// The coverage line of the creatures that hold a row of their retail page by name.
pub fn line(creatures creatures: Int, spawns spawns: Int) -> String {
  "attack guess, holds an attack row taken from its retail page by name (a marked row of the retail pages): "
  <> creature_attack_guess.counts(creatures:, spawns:)
}
