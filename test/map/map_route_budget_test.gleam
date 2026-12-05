//// What routed spawns cost the map (`genesis_prime/shared/creature/spawn_cell`, `genesis_prime/map/map`). The gates are
//// counts, not times: a count does not move with the machine. Expected values come from these places.
//// - World 51's own spawns and routes (`GENESIS_WORLD_DATA`: 1,227 routed spawns) over the client's real splines, with
////   the sphere of each route (`creature_route.bound`): the Design measured about 17,100 cell entries for them
////   and +10% candidates per move against point spawns.
//// - The Design's gates: at most 1.25 times the point-spawn candidates for the same moves, at most 5.5 cell
////   entries for each routed spawn, every spawn once in a `near`.
//// The real-data test reads the whole files, so it is tagged `world_data` and skipped where they are missing.

import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/creature/spawn_cell
import genesis_prime/shared/unit/sight
import gleam/dict
import gleam/int
import gleam/list
import support/route_world_data
import tools/owned_test
import unitest

const world = 51

pub fn the_map_stays_within_its_candidate_budget_with_every_routed_spawn_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(route_world_data.world_data_present())
  let all = route_world_data.spawns()
  let routes =
    list.filter(route_world_data.spawn_routes(spawns: all), fn(route) {
      route.world_id == world
    })
  let book =
    route_world_data.route_book_of(
      tables: route_world_data.tables(),
      spawns: all,
      routes:,
    )
  let routed_ids = creature_route_book.spawn_ids(book:)
  // Every spawn of world 51, as a point; the routed ones also by the circle of their route's sphere.
  let points =
    dict.to_list(all)
    |> list.filter(fn(entry) { entry.1.0 == world })
    |> list.map(fn(entry) { #(SpawnId(entry.0), entry.1.1) })
  let spread =
    list.map(points, fn(entry) {
      let #(SpawnId(id), at) = entry
      case creature_route_book.route(book:, spawn_id: id) {
        Ok(route) -> {
          let bound = creature_route.bound(route:)
          #(entry.0, bound.centre.0, bound.centre.2, bound.radius)
        }
        Error(Nil) -> #(entry.0, at.0, at.2, 0.0)
      }
    })
  let point_cells =
    spawn_cell.index(
      list.map(points, fn(entry) { #(entry.0, entry.1.0, entry.1.2) }),
    )
  let routed_cells = spawn_cell.index_spread(spread)
  // Cell entries: at most 5.5 for each routed spawn (the Design measured about 4.7).
  let routed_count = list.length(routed_ids)
  let extra =
    spawn_cell.entries(cells: routed_cells)
    - spawn_cell.entries(cells: point_cells)
    + routed_count
  assert routed_count > 1000 as "world 51 has its 1,227 routed spawns"
  assert int.to_float(extra) <=. 5.5 *. int.to_float(routed_count)
    as {
      "cell entries of the routed spawns: "
      <> int.to_string(extra)
      <> " for "
      <> int.to_string(routed_count)
    }
  // Candidates read for the same moves: players at 150 of the routed spawn points.
  let moves =
    list.index_map(
      list.filter_map(routed_ids, fn(id) {
        list.find_map(points, fn(entry) {
          case entry.0 == SpawnId(id) {
            True -> Ok(entry.1)
            False -> Error(Nil)
          }
        })
      }),
      fn(at, index) { #(index, at) },
    )
    |> list.filter(fn(entry) { entry.0 % { routed_count / 150 + 1 } == 0 })
  let candidates = fn(cells) {
    list.fold(moves, 0, fn(total, entry) {
      let at = entry.1
      let found = spawn_cell.near(cells:, x: at.0, z: at.2, range: sight.range)
      assert list.length(list.unique(found)) == list.length(found)
        as "`near` returns each spawn once"
      total + list.length(found)
    })
  }
  let baseline = candidates(point_cells)
  let routed = candidates(routed_cells)
  assert int.to_float(routed) <=. 1.25 *. int.to_float(baseline)
    as {
      "candidates read: "
      <> int.to_string(routed)
      <> " against "
      <> int.to_string(baseline)
      <> " for point spawns"
    }
}
