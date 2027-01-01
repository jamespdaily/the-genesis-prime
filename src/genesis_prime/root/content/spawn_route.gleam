//// The routes of the spawns as the server reads them at start: one query for every `spawn_route` row, the rows
//// built against the client's splines into the route book (genesis_prime/shared/creature/creature_route_book), and
//// the book put into one persistent term under the load's key, so a creature and each viewer's connection find a
//// routed creature's route by its key and the map finds it by its route's bound.
////
//// ```
//// content.load ─▶ rows(db) ─▶ select(rows, places, tables) ─▶ RouteBook or refusals ─▶ put(key, book)
//// the same load ─▶ bound_of(book) ─▶ spawn.select_routed: the map's sight by the route's sphere
//// ```
////
//// - **The query** is `sql/load_spawn_routes.sql`, run by the load's own pool before the tree starts; nothing
////   queries the table during play.
//// - **A refused route** is a row whose spline is not a route (`creature_route_book.Refusal`: no Spline2 row, another
////   world, too few nodes, a pass of no time, an offset with no half float, a spawn off its route); it is named by its
////   spawn and its spline, every refused route is listed, and the load fails.
//// - **The tables read** are the client's Spline2 (13,304 rows) and Spline2Node (380,576 rows): the book is built from
////   the nodes of the splines the spawns' routes use, so the rows no route names stay in the tables and not in the term.
////   Both are content-only tables (`server_table.content_entries`): read on the load's own heap and dropped with it.

import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId}
import genesis_prime/data/table/loader/store.{type Key, type Tables}
import genesis_prime/data/table/spline2
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/digest
import genesis_prime/root/content/sql
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book.{
  type RouteBook, type SpawnRoute, SpawnRoute,
}
import genesis_prime/shared/creature/spawn.{type RouteBound, RouteBound}
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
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
  digest.of_lines(
    list.map(rows, fn(row) {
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
    }),
  )
}

/// The book of these rows over the client's splines, or the refusal of every route that is not one; `places` is the
/// place of each spawn. A table the client's tables lack is a missing requirement and stops the start before this
/// (the server's table list).
pub fn select(
  rows rows: List(SpawnRoute),
  places places: Dict(Int, creature_route.Vector),
  tables tables: Tables,
) -> Result(RouteBook, List(Refusal)) {
  let named = set.from_list(list.map(rows, fn(row) { row.spline_id }))
  creature_route_book.build(
    routes: rows,
    places:,
    splines: spline2.all(tables),
    nodes: creature_route_book.node_rows(tables:, of: set.contains(named, _)),
  )
  |> result.map_error(list.map(_, refusal_of))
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
    creature_route_book.OffRoute(spawn_id:, spline_id:, nearest:) ->
      Refusal(
        table:,
        row: RowId(spawn_id),
        rule: "its spawn does not stand on its spline "
          <> int.to_string(spline_id)
          <> ": "
          <> case nearest {
          Some(far) ->
            "the nearest travelled node is "
            <> float.to_string(far)
            <> " units away, the most allowed is "
            <> float.to_string(creature_route_book.node_tolerance)
          None -> "the spawn has no place or the spline no travelled node"
        },
      )
    creature_route_book.ModeNotWalked(spawn_id:, spline_id:, mode:) ->
      Refusal(
        table:,
        row: RowId(spawn_id),
        rule: "its spline "
          <> int.to_string(spline_id)
          <> " is walked in mode "
          <> int.to_string(mode)
          <> ", which the server does not walk (9 to 15)",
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
    creature_route.OffsetNotAHalfFloat(offset: #(x, y, z)) ->
      "its offset ("
      <> string.join(list.map([x, y, z], float.to_string), ", ")
      <> ") has a component the client's 16-bit float cannot carry"
  }
}

/// The sphere that holds a started spawn's route (`creature_route.bound`, centred in the spawn's world): what the
/// map sees the spawn's creature by, or none for a spawn that walks no route.
pub fn bound_of(
  book book: RouteBook,
) -> fn(SpawnId, Place) -> Option(RouteBound) {
  fn(id, place) {
    let SpawnId(number) = id
    creature_route_book.route(book:, spawn_id: number)
    |> option.from_result
    |> option.map(fn(route) {
      let bound = creature_route.bound(route:)
      RouteBound(
        centre: start_place.moved(
          place:,
          x: bound.centre.0,
          y: bound.centre.1,
          z: bound.centre.2,
        ),
        radius: bound.radius,
      )
    })
  }
}

/// Writes the book under the key, once.
pub fn put(key key: Key, book book: RouteBook) -> Nil {
  creature_route_book.put(key:, book:)
}
