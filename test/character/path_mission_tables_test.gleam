//// What the path mission rules read from the client's tables (`path_mission`, `path_mission_target`).
//// Expected values come from these places.
//// - `GameFormula` 378 (`0x14067c010`): its `dataint0`, 25, is the path experience of one
////   completed mission.
//// - `PathMission`: the Soldier's assassinate, activate and SWAT types (4 to 7) and the
////   Explorer's activate type (17) are 203 of its 1,064 rows; each names its creature or target
////   group in its type's object table. Mission 3256 names neither.

import genesis_prime/character/path_mission
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_mission as path_mission_table
import genesis_prime/data/world/path_mission_target
import gleam/list
import gleam/result
import support/client_tables
import support/fixture_tables
import tools/owned_test
import unitest

const driven_types = [4, 5, 6, 7, 17]

pub fn mission_experience_is_the_clients_game_formula_378_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  assert path_mission.experience(tables:) == 25 as "GameFormula 378's dataint0"
  assert list.flat_map(path_mission.requirements(), fn(requirement) {
      requirement.missing(tables)
    })
    == []
    as "the requirements hold on the client's rows"
  // A table set without the row fails the load, so no completion pays a guess.
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "GameFormula",
      id: 378,
    )
    as "the client's table holds the row"
  assert fixture_tables.edited(
      rows:,
      entries: [game_formula.entry()],
      requirements: path_mission.requirements(),
      derivations: [],
    )
    == Error(table_store.RowMissing(
      from_table: "the path mission's experience",
      column: "GameFormula id",
      to_table: "GameFormula",
      id: 378,
    ))
    as "a load without the row fails"
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let driven =
    list.filter(path_mission_table.all(tables), fn(mission) {
      list.contains(driven_types, mission.path_mission_type_enum)
    })
  assert list.length(driven) == 203
    as "PathMission's rows of types 4 to 7 and 17"
  let #(targeted, untargeted) =
    list.partition(driven, fn(mission) {
      result.is_ok(path_mission_target.of_mission(tables:, mission:))
    })
  assert list.length(targeted) == 202 as "each names a creature or a group"
  assert list.map(untargeted, fn(mission) { mission.id }) == [3256]
    as "but mission 3256"
}
