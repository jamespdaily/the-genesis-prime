//// The Creature2 row of a unit a spawn made (`genesis_prime/shared/creature/spawn` `row_of_spawned`).

import exception
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/shared/creature/spawn
import gleam/result
import support/character_tables
import tools/owned_test

/// A spawn whose Creature2 row is missing fails the load (genesis_prime/shared/creature/spawn),
/// so a spawned unit has its row and a missing one is a broken invariant: `row_of_spawned` crashes
/// instead of answering. Creature2 4148 is a row of the tables and no row has the id 99999999.
pub fn the_row_of_a_spawned_unit_is_read_or_the_rule_crashes_test() -> Nil {
  use <- owned_test.run(20_000)
  let tables = character_tables.shared()
  assert spawn.row_of_spawned(tables:, creature_id: Creature2Id(4148)).id
    == 4148
    as "a row of the tables is returned"
  assert result.is_error(
    exception.rescue(fn() {
      spawn.row_of_spawned(tables:, creature_id: Creature2Id(99_999_999))
    }),
  )
    as "a row the tables lack crashes the caller"
  Nil
}
