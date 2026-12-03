//// The routes of the spawns as the server reads them at start: one query for every `spawn_route` row, the rows
//// built against the client's splines into the route book (genesis_prime/shared/creature/creature_route_book), and
//// the book put into one persistent term under the load's key, so a creature and each viewer's connection find a
//// routed creature's route by its key and the map finds it by its route's bound.
////
//// ```
//// content.load ─▶ rows(db) ─▶ select(rows, tables) ─▶ RouteBook or refusals ─▶ put(key, book)
//// the same load ─▶ bounds(book, spawn ids) ─▶ spawn.with_routes(world, bounds): the map's sight by the route's sphere
//// ```
////
//// - **The query** is `sql/load_spawn_routes.sql`, run by the load's own pool before the tree starts; nothing
////   queries the table during play.
//// - **A refused route** is a row whose spline is not a route (`creature_route_book.Refusal`: no Spline2 row, another
////   world, too few nodes, a pass of no time); it is named by its spawn and its spline and fails the load.
//// - **The tables read** are the client's Spline2 (13,304 rows) and Spline2Node (380,576 rows): the book is built from
////   the nodes of the splines the spawns' routes use, so the rows no route names stay in the tables and not in the term.

import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId}
import genesis_prime/data/table/loader/store.{type Key, type Tables}
import genesis_prime/data/table/spline2
import genesis_prime/data/table/spline2_node
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/platform/digest
import genesis_prime/root/content/sql
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book.{
  type RouteBook, type SpawnRoute, SpawnRoute,
}
import genesis_prime/shared/creature/spawn.{type WorldSpawns, RouteBound}
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import pog

/// The table's name in the log and in a refusal.
pub const table = "spawn_route"

/// Every route row in spawn order, or why the query failed.
pub fn rows(db db: pog.Connection) -> Result(List(SpawnRoute), pog.QueryError) {
  sql.load_spawn_routes(db)
  |> result.map(fn(returned) {
    list.map(returned.rows, fn(row) {
      SpawnRoute(
        spawn_id: row.spawn_id,
        world_id: row.world_id,
        spline_id: row.spline_id,
        mode: row.mode,
        speed: row.speed,
        offset: #(row.offset_x, row.offset_y, row.offset_z),
      )
    })
  })
}

/// The SHA-256 of the rows as the query returned them, in order: each row's fields as text, one row to a line, so a
/// route changed, added or dropped changes it (the content manifest holds it beside the spawn rows' digest).
pub fn rows_digest(rows rows: List(SpawnRoute)) -> String {
  rows
  |> list.map(fn(row) {
    let #(x, y, z) = row.offset
    string.join(
      [
        int.to_string(row.spawn_id),
        int.to_string(row.world_id),
        int.to_string(row.spline_id),
        int.to_string(row.mode),
        float.to_string(row.speed),
        float.to_string(x),
        float.to_string(y),
        float.to_string(z),
      ],
      "\t",
    )
  })
  |> string.join("\n")
  |> bit_array.from_string
  |> digest.sha256
}

/// The book of these rows over the client's splines, or the refusal of the first route that is not one. A table
/// the client's tables lack is a missing requirement and stops the start before this (the server's table list).
pub fn select(
  rows rows: List(SpawnRoute),
  tables tables: Tables,
) -> Result(RouteBook, List(Refusal)) {
  creature_route_book.build(
    routes: rows,
    splines: spline2.all(tables),
    nodes: spline2_node.all(tables),
  )
  |> result.map_error(fn(refused) { [refusal_of(refused)] })
}

fn refusal_of(refused: creature_route_book.Refusal) -> Refusal {
  case refused {
    creature_route_book.NoSpline(spawn_id:, spline_id:) ->
      Refusal(
        table:,
        row: RowId(spawn_id),
        rule: "its spline " <> int.to_string(spline_id) <> " has no Spline2 row",
      )
    creature_route_book.OtherWorld(
      spawn_id:,
      spline_id:,
      spawn_world:,
      spline_world:,
    ) ->
      Refusal(
        table:,
        row: RowId(spawn_id),
        rule: "its spline "
          <> int.to_string(spline_id)
          <> " belongs to world "
          <> int.to_string(spline_world)
          <> ", the spawn's is "
          <> int.to_string(spawn_world),
      )
    creature_route_book.Unusable(spawn_id:, spline_id:, refusal:) ->
      Refusal(
        table:,
        row: RowId(spawn_id),
        rule: "its spline "
          <> int.to_string(spline_id)
          <> " is not a route: "
          <> describe_route(refusal),
      )
  }
}

fn describe_route(refusal: creature_route.Refusal) -> String {
  case refusal {
    creature_route.TooFewNodes(count:) ->
      "it has " <> int.to_string(count) <> " nodes, the client's walk needs 4"
    creature_route.NoSuchMode(number:) ->
      "the walk mode " <> int.to_string(number) <> " is above 15"
    creature_route.NoCycle -> "a pass of it takes no time"
  }
}

/// The worlds with each started spawn that has a route found by the sphere that holds its route
/// (`creature_route.bound`, centred in the spawn's world): what the map sees the spawn's creature by. A world
/// with no routed spawn is as it was.
pub fn applied(
  worlds worlds: Dict(Int, WorldSpawns),
  book book: RouteBook,
) -> Dict(Int, WorldSpawns) {
  dict.map_values(worlds, fn(_, world) {
    let bounds =
      dict.fold(world.by_id, dict.new(), fn(found, id, started) {
        let SpawnId(number) = id
        case creature_route_book.route(book:, spawn_id: number) {
          Ok(route) -> {
            let bound = creature_route.bound(route:)
            dict.insert(
              found,
              id,
              RouteBound(
                centre: start_place.moved(
                  place: started.place,
                  x: bound.centre.0,
                  y: bound.centre.1,
                  z: bound.centre.2,
                ),
                radius: bound.radius,
              ),
            )
          }
          Error(Nil) -> found
        }
      })
    case dict.is_empty(bounds) {
      True -> world
      False -> spawn.with_routes(world:, bounds:)
    }
  })
}

/// Writes the book under the key, once.
pub fn put(key key: Key, book book: RouteBook) -> Nil {
  creature_route_book.put(key:, book:)
}
