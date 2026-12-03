//// The spawn fixture of the bot measure (`test/fixture/world_data_bot_measure`): the rows of
//// the two landing worlds are the world database's own, copied as they are.

import envoy
import gleam/list
import gleam/string
import simplifile
import tools/owned_test
import unitest

/// The rows of a spawn file whose world_id (column 4) is one of these.
fn rows_of_worlds(
  text text: String,
  worlds worlds: List(String),
) -> List(String) {
  string.split(text, "\n")
  |> list.filter(fn(line) {
    case string.split(line, "\t") {
      [_, _, _, world, ..] -> list.contains(worlds, world)
      _ -> False
    }
  })
}

pub fn the_spawn_fixtures_of_the_landing_worlds_are_the_world_databases_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  // The world database: `spawn.tsv` of the world-data folder, the rows of world 426 (the
  // Exile's Northern Wilds landing) and 1387 (the Dominion's Levian Bay landing).
  use <- unitest.guard(envoy.get("GENESIS_WORLD_DATA") != Error(Nil))
  let assert Ok(folder) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw GENESIS_WORLD_DATA"
  let assert Ok(database) = simplifile.read(folder <> "/spawn.tsv")
    as "the world database's spawn.tsv reads"
  let assert Ok(fixture) =
    simplifile.read("test/fixture/world_data_bot_measure/spawn.tsv")
    as "the fixture reads"
  list.each([#("426", 738), #("1387", 1586)], fn(world) {
    let #(id, count) = world
    let wanted = rows_of_worlds(text: database, worlds: [id])
    let held = rows_of_worlds(text: fixture, worlds: [id])
    assert list.length(wanted) == count
      as { "the world database holds " <> id <> "'s rows" }
    assert held == wanted
      as {
        "the fixture holds every row of world "
        <> id
        <> ", as the database does"
      }
  })
}
