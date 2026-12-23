//// The 27 Virtual Defense Daguns of migration 0008 (`priv/migrations/0008_spawn.sql`).
//// Expected values come from these places.
//// - The client's own circles (fact `Quest2.10518`, `Quest2.10524`): the Exile
////   objective circle is WorldLocation2 51739 and the Dominion one 52898, each of
////   radius 55; the circle's centre is read from the client's row (planted, and
////   guarded against the real row by `character_tables_test`).
//// - the world database (`spawn.tsv` rows 29113 to 29139, the planted fixture; rows 29113 to 29115 were moved onto
////   their route's nodes in the fixture (its NOTICE), so the migration's points come from their retail places, `retail_first_three`):
////   the 27 points of the Virtual Battle Beast, in the Exile circle. The Dagun has
////   no record anywhere, so each of its points is the offset of one of those rows
////   from the Exile circle's centre, applied to the Dominion circle's centre, a
////   server's choice. Migration 0060 then sets each one's height to the ground read at its
////   place (`terrain_real_test`), at most 6 from the offset's.

import genesis_prime/data/table/id.{WorldLocation2Id}
import genesis_prime/data/table/world_location2
import gleam/float
import gleam/list
import gleam/string
import support/character_tables
import support/content_support
import support/database_support
import tools/import_world_data
import tools/owned_test

/// The x, y and z of each spawn of the source in world 3460, in the order of the world
/// database's row ids for the beasts and of the ids for the Daguns.
fn points(
  database database: String,
  source source: String,
) -> List(#(Float, Float, Float)) {
  content_support.psql(
    database:,
    sql: "select x || ' ' || y || ' ' || z from spawn where world_id = 3460 and source = '"
      <> source
      <> "' order by id",
  )
  |> string.split("\n")
  |> list.map(fn(line) {
    let assert [x, y, z] = string.split(line, " ") as "three numbers"
    #(number(x), number(y), number(z))
  })
}

fn number(text: String) -> Float {
  let assert Ok(value) = import_world_data.number(text)
    as { "a number as Postgres writes it: " <> text }
  value
}

/// The retail places of rows 29113, 29114 and 29115 of spawn.tsv, which the fixture moved onto their route; the
/// migration holds the Daguns made from these.
const retail_first_three = [
  #(-146.72833, -874.0647, 358.8417),
  #(-113.94262, -872.1828, 365.55844),
  #(-100.09886, -872.86224, 352.56354),
]

pub fn each_dagun_stands_at_the_offset_of_a_beast_point_from_the_exile_circles_centre_inside_the_dominion_circle_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder: content_support.fixture_folder,
    )
    as "the planted file imports"
  let tables = character_tables.shared()
  let assert Ok(exile) = world_location2.get(tables, WorldLocation2Id(51_739))
    as "the Exile circle"
  let assert Ok(dominion) =
    world_location2.get(tables, WorldLocation2Id(52_898))
    as "the Dominion circle"
  let beasts =
    list.append(
      retail_first_three,
      list.drop(points(database:, source: "world_database"), 3),
    )
  let daguns = points(database:, source: "server_choice")
  assert list.length(beasts) == 27 && list.length(daguns) == 27
    as "27 beasts of the planted file and 27 Daguns of the migration"
  list.zip(beasts, daguns)
  |> list.each(fn(pair) {
    let #(beast, dagun) = pair
    let expected = #(
      dominion.position0 +. { beast.0 -. exile.position0 },
      dominion.position1 +. { beast.1 -. exile.position1 },
      dominion.position2 +. { beast.2 -. exile.position2 },
    )
    assert float.absolute_value(dagun.0 -. expected.0) <. 0.001
      && float.absolute_value(dagun.2 -. expected.2) <. 0.001
      as "the Dagun is the beast's offset from the Exile circle's centre applied to the Dominion circle's, across the ground"
    // Migration 0060 sets the height to the ground read at the place, which is no more than
    // 5.6 from the offset's (the least of the 13 rows 2 or more below the ground, -5.57).
    assert float.absolute_value(dagun.1 -. expected.1) <. 6.0
      as "and its height is the offset's within the 6 the ground read moved it by"
    let dx = dagun.0 -. dominion.position0
    let dy = dagun.1 -. dominion.position1
    let dz = dagun.2 -. dominion.position2
    assert dx *. dx +. dy *. dy +. dz *. dz
      <=. dominion.radius *. dominion.radius
      as "and lies inside the Dominion circle (radius 55)"
  })
}
