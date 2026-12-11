//// What the tests of the sitting bot's trainer check (`bots/sitting_bot/trainer_checks`) share:
//// the eight trainers' rows read from the fixture's tables, Molli, and the tradeskills a trainer
//// of column -1 lists. Adjutant Trixion and the unit of a trainer in a picture are
//// `support/trainer_support`'s.

import bots/sitting_bot/trainer_checks
import genesis_prime/character/tradeskill/tradeskill_trainer
import gleam/list
import support/fixture_tables

/// Molli, Creature2 71172: faction 171, trainer column -1 (the fixture's row).
pub const molli = 71_172

/// The rows of the eight trainers, read from the fixture's tables.
pub fn rows() -> trainer_checks.Rows {
  let assert Ok(rows) = trainer_checks.rows_of(fixture_tables.shared())
    as "the fixture holds the eight trainers' rows"
  rows
}

/// What a trainer of column -1 lists, in the table's order (`tradeskill_trainer.listed`).
pub fn listed_by_every_trainer() -> List(Int) {
  tradeskill_trainer.listed(tables: fixture_tables.shared(), trainer_column: -1)
  |> list.map(fn(tradeskill_id) { tradeskill_id.value })
}
