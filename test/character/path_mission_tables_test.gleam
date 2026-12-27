//// What the path mission rules read from the client's tables (`path_mission`, `path_mission_target`).
//// Expected values come from these places.
//// - `GameFormula` 378 (`0x14067c010`): its `dataint0`, 25, is the path experience of one
////   completed mission.
//// - `PathMission`: the Soldier's assassinate, activate and SWAT types (4 to 7) and the
////   Explorer's activate type (17) are 203 of its 1,064 rows; each names its creature or target
////   group in its type's object table. Mission 3256 names neither.

import genesis_prime/character/path_mission
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  PathSettlerSheriffId, Quest2Id, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_explorer_node
import genesis_prime/data/table/path_mission as path_mission_table
import genesis_prime/data/table/path_settler_sheriff
import genesis_prime/data/table/quest2
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/path_mission_target
import genesis_prime/data/world/start_place
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/result
import gleam/set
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

/// The path episodes' missions of these PathMission types.
fn of_types(
  tables tables: table_store.Tables,
  types types: List(Int),
) -> List(path_mission_table.PathMission) {
  list.filter(path_mission_table.all(tables), fn(mission) {
    list.contains(types, mission.path_mission_type_enum)
  })
}

/// A book that holds the mission's episode and no row.
fn holding(
  mission mission: path_mission_table.PathMission,
) -> path_mission.Book {
  path_mission.Book(
    rows: [],
    held: set.from_list([mission.path_episode_id]),
    current: None,
    owed: [],
  )
}

/// The faction that the mission's faction column lets claim it: 2 is the Dominion's.
fn faction_of(mission mission: path_mission_table.PathMission) -> Int {
  case mission.path_mission_faction_enum {
    2 -> 166
    _ -> 167
  }
}

/// Where the client places the player to claim the area's places: each node's WorldLocation2,
/// in row order, those with no radius left out (`0x140720cc0`).
fn places_of(
  tables tables: table_store.Tables,
  area area: Int,
) -> List(start_place.Place) {
  path_explorer_node.all(tables)
  |> list.filter(fn(node) { node.path_explorer_area_id == area })
  |> list.filter_map(fn(node) {
    use row <- result.try(world_location2.get(
      tables:,
      id: WorldLocation2Id(node.world_location2_id),
    ))
    case row.radius >. 0.00001 {
      False -> Error(Nil)
      True ->
        start_place.place(
          world_id: row.world_id,
          world_zone_id: row.world_zone_id,
          x: row.position0,
          y: row.position1,
          z: row.position2,
          facing: start_place.unturned,
        )
    }
  })
}

pub fn every_place_mission_completes_at_its_nodes_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let claim = fn(mission: path_mission_table.PathMission, book, node, stand) {
    path_mission.placed(
      tables:,
      path: mission.path_type_enum,
      faction: faction_of(mission:),
      book:,
      claim: path_mission.Claim(mission_id: mission.id, node:),
      stand:,
      dead: False,
      prerequisite_holds: fn(_) { True },
    )
  }
  let #(placed, placeless) =
    of_types(tables:, types: [3, 15, 27])
    |> list.partition(fn(mission) {
      places_of(tables:, area: mission.object_id) != []
    })
  assert list.length(placed) == 149 as "the missions with a place"
  assert list.map(placeless, fn(mission) { mission.id }) == [1183]
    as "but mission 1183, whose area 156 has no node"
  let nodes =
    list.fold(placed, 0, fn(total, mission) {
      let places = places_of(tables:, area: mission.object_id)
      let book =
        list.index_fold(places, holding(mission:), fn(book, stand, node) {
          assert list.all(book.owed, fn(row) { !row.completed })
            as {
              "not done before its last place: " <> int.to_string(mission.id)
            }
          let assert Ok(book) = claim(mission, book, node, stand)
            as { "a place counts: " <> int.to_string(mission.id) }
          book
        })
      let assert [row] = book.owed as "one row"
      assert row.completed as { "done: " <> int.to_string(mission.id) }
      total + list.length(places)
    })
  assert nodes == 562 as "the places of the 149 missions"
}

pub fn every_bounty_mission_names_quests_with_no_hole_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let bounties = of_types(tables:, types: [26])
  assert list.length(bounties) == 44 as "PathMission's rows of type 26"
  list.each(bounties, fn(mission) {
    let assert Ok(row) =
      path_settler_sheriff.get(
        tables:,
        id: PathSettlerSheriffId(mission.object_id),
      )
      as "a bounty names a sheriff row"
    let columns = [
      row.quest2_id_sheriff00,
      row.quest2_id_sheriff01,
      row.quest2_id_sheriff02,
      row.quest2_id_sheriff03,
      row.quest2_id_sheriff04,
      row.quest2_id_sheriff05,
      row.quest2_id_sheriff06,
      row.quest2_id_sheriff07,
    ]
    let named = list.take_while(columns, fn(quest) { quest != 0 })
    assert named != []
      && list.drop(columns, list.length(named))
      |> list.all(fn(quest) { quest == 0 })
      as { "no hole: " <> int.to_string(mission.id) }
    assert list.all(named, fn(quest) {
      result.is_ok(quest2.get(tables:, id: Quest2Id(quest)))
    })
      as { "each column is a quest: " <> int.to_string(mission.id) }
    let book =
      path_mission.bounties(
        tables:,
        path: mission.path_type_enum,
        faction: faction_of(mission:),
        book: holding(mission:),
        quest_done: fn(quest) { list.contains(named, quest) },
      )
    assert list.any(book.owed, fn(owed) {
      owed.path_mission_id == mission.id && owed.completed
    })
      as { "its quests complete it: " <> int.to_string(mission.id) }
  })
}
