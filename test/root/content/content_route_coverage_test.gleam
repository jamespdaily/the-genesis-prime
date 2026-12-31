//// The coverage measure's row for routes, on a database of the test's own. Expected values come
//// from these places.
//// - The measure's population (`creature_unit_type`): a spawn of entity type 0 or 13 is a creature the
////   server starts, so its route is walked; a route of a platform (type 11) is counted as a platform's, and one on
////   any other type is counted apart, by type.
//// - The importer's table: `spawn_route` holds at most one route for a spawn.

import genesis_prime/shared/creature/creature_route
import gleam/int
import gleam/list
import gleam/string
import support/content_support
import support/database_support
import support/retail_drops_support as support
import tools/coverage/route
import tools/owned_test
import unitest

pub fn creature_route_coverage_counts_routes_and_walkers_test() -> Nil {
  use <- owned_test.run(60_000)
  let measured = database_support.new_database(on: database_support.shared())
  // creature, entity type, world: a routed creature and a still one of type 0, a routed turret, a
  // routed type 5 and two routed type 11.
  support.plant_spawns(database: measured, spawns: [
    #(10_125, 0, 100),
    #(11_705, 0, 100),
    #(12_737, 13, 100),
    #(13_802, 5, 100),
    #(13_800, 11, 100),
    #(16_645, 11, 100),
  ])
  // The rows the migrations seeded are not part of the case. The planted rows are in world 1,
  // which holds none of them.
  content_support.change(
    database: measured,
    sql: "delete from spawn where world_id <> 1",
  )
  let routed = fn(creatures: List(Int)) {
    content_support.change(
      database: measured,
      sql: "insert into spawn_route (spawn_id, spline_id, mode, speed, offset_x, offset_y, offset_z) select id, 1, 1, 5, 0, 0, 0 from spawn where creature_id in ("
        <> string.join(list.map(creatures, int.to_string), ", ")
        <> ")",
    )
  }
  routed([10_125, 12_737, 13_802, 13_800, 16_645])
  let assert Ok(text) =
    route.row(db: content_support.connect(database: measured))
    as "the row is measured"
  assert string.contains(
    text,
    "Routes: 5 of 6 spawns have a route, 2 of them walk, 2 are platforms, 1 are left out (entity type 5: 1)",
  )
    as "5 routes over 6 spawns; the walkers are the routes of types 0 and 13; those of type 11 are platforms; the rest are counted by their entity type"
  assert string.contains(text, "walks to its spawn point")
    as "the row states the gaps the walking leaves"
  assert !string.contains(text, "sends no movement")
    as "a still player is noticed, so the row no longer lists it as a gap"
  let none = database_support.new_database(on: database_support.shared())
  content_support.change(database: none, sql: "delete from spawn_route")
  content_support.change(database: none, sql: "delete from spawn")
  let assert Ok(empty) = route.row(db: content_support.connect(database: none))
    as "the row is measured over no spawn"
  assert string.contains(
    empty,
    "Routes: 0 of 0 spawns have a route, 0 of them walk, 0 are platforms, 0 are left out\n",
  )
    as "no spawn and no route are counted as none and no type is named"
}

pub fn the_coverage_measure_lists_the_route_gaps_once_each_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("gaps")
  let gaps = creature_route.gaps()
  assert list.all(gaps, fn(entry) { entry.area == "Creature routes" })
    as "every route gap is in the area of the creature routes"
  let missing = list.map(gaps, fn(entry) { entry.missing })
  list.each(
    [
      "walks to its spawn point",
      "entity type 11",
      "sphere that holds the whole route",
      "thrown further",
      "nearest route point",
      "subdivision",
      "facing and speed",
      "5,000 seconds",
      "does not stand at the node where the client's one-way walk ends",
      "open loop",
      "modes 9 to 15",
      "90 of them",
    ],
    fn(words) {
      assert list.count(missing, fn(text) { string.contains(text, words) }) == 1
        as { "the gap is listed once: " <> words }
    },
  )
}
