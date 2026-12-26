//// The creature kinds the content load selects from a play database, for the tools that must
//// know what the load does with its rows: the coverage measure and the quest giver import.

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/loader/store
import genesis_prime/map/objective_spawn
import genesis_prime/root/content/boss_ability as content_boss_ability
import genesis_prime/root/content/creature_auto_attack as content_creature_auto_attack
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/content/creature_special as content_creature_special
import genesis_prime/shared/creature/boss_ability
import genesis_prime/shared/creature/creature_attack_guess
import genesis_prime/shared/creature/creature_auto_attack
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_special
import genesis_prime/shared/creature/spawn
import gleam/dict.{type Dict}
import gleam/list
import gleam/result
import gleam/set.{type Set}
import pog

/// The rows of the tables the kinds are selected from, as the play database holds them.
pub type Rows {
  Rows(
    kind: List(creature_kind.Row),
    special: List(creature_special.Row),
    auto_attack: List(creature_auto_attack.Row),
    boss: List(boss_ability.Row),
    retail: List(creature_auto_attack.Row),
  )
}

/// The rows, the refusals of a `creature_kind` row the load cannot read, or why a query failed.
pub fn rows(
  db db: pog.Connection,
) -> Result(Result(Rows, List(Refusal)), pog.QueryError) {
  case content_creature_kind.rows(db) {
    Error(content_creature_kind.QueryFailed(reason:)) -> Error(reason)
    Error(content_creature_kind.RowsRefused(refusals:)) -> Ok(Error(refusals))
    Ok(kind) -> {
      use special <- result.try(content_creature_special.rows(db))
      use auto_attack <- result.try(content_creature_auto_attack.rows(db))
      use boss <- result.try(content_boss_ability.rows(db))
      use retail <- result.map(content_creature_auto_attack.retail_rows(db))
      Ok(Rows(kind:, special:, auto_attack:, boss:, retail:))
    }
  }
}

/// The creature kinds the load selects from these stored rows, with the guesses it adds, in the
/// one row set the load reads (`creature_attack_guess.attack_rows`); or why the kinds refuse.
/// A creature whose boss kit holds an auto-attack strikes with the kit's
/// (`creature_kind.select`), so its guess is left out of the ones returned.
pub fn kinds_of_rows(
  tables tables: store.Tables,
  kind_rows kind_rows: List(creature_kind.Row),
  special_rows special_rows: List(creature_special.Row),
  auto_attack_rows auto_attack_rows: List(creature_auto_attack.Row),
  retail_rows retail_rows: List(creature_auto_attack.Row),
  boss_rows boss_rows: List(boss_ability.Row),
  spawn_rows spawn_rows: List(spawn.Row),
  kills kills: Set(Int),
  clicks clicks: Set(Int),
  factions factions: creature_faction.Factions,
  names names: Dict(Int, String),
) -> #(
  Result(creature_kind.Kinds, List(refusal.Refusal)),
  creature_attack_guess.Derived,
) {
  let guessed =
    creature_attack_guess.plan_of_rows(
      names:,
      tables:,
      kills:,
      kind_rows:,
      special_rows: boss_ability.with_armed(special_rows:, boss_rows:),
      auto_attack_rows:,
      retail_rows:,
      spawn_rows:,
      named: objective_spawn.named_creatures(
        tables:,
        kills:,
        clicks:,
        stored: spawn_rows,
      ),
      factions:,
    )
  #(
    creature_kind.select(
      boss_rows:,
      rows: kind_rows,
      special_rows:,
      auto_attack_rows: creature_attack_guess.attack_rows(
        stored: auto_attack_rows,
        derived: guessed,
        tables:,
      ),
      no_strike: creature_attack_guess.no_strike_ids(derived: guessed),
      tables:,
    ),
    without_kit_struck(derived: guessed, boss_rows:),
  )
}

/// `derived` without the guesses and the punches of the creatures a boss kit gives an
/// auto-attack.
fn without_kit_struck(
  derived derived: creature_attack_guess.Derived,
  boss_rows boss_rows: List(boss_ability.Row),
) -> creature_attack_guess.Derived {
  let struck =
    set.from_list(
      list.map(boss_ability.auto_attack_rows(rows: boss_rows), fn(row) {
        row.creature_id
      }),
    )
  creature_attack_guess.Derived(
    ..derived,
    guesses: list.filter(derived.guesses, fn(guess) {
      !set.contains(struck, guess.creature_id)
    }),
    punching: list.filter(derived.punching, fn(punch) {
      !set.contains(struck, punch.creature_id)
    }),
  )
}
