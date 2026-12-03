//// The coverage measure's row for routes: how many spawns have a route and how many of those
//// walk, with the gaps the walking leaves (`creature_route.gaps`).
////
//// - **A route** is a `spawn_route` row: the world database's `spawn_spline.tsv` as the
////   importer wrote it.
//// - **A walker** is a spawn with a route of an entity type the server runs as a creature (0
////   and 13, `creature_unit_type`): the load builds its route into the book and the creature
////   walks it. A route of another type is left out and counted by type, since no creature of
////   that type is started to walk it.
//// - **The row says nothing per spawn:** a route the load refuses stops the start and is named
////   there.
////
//// The play database's spawns and routes are read (`PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD`
//// and `PGDATABASE`); when they cannot be read the row says so.

import genesis_prime/platform/store/worker
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_unit_type
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import pog
import tools/coverage/gaps
import tools/coverage/sql
import tools/dev_database

/// The row of the measure for the play database, or why it cannot be measured.
pub fn report() -> String {
  case dev_database.connect() {
    Error(failure) ->
      "The route coverage needs the play database: "
      <> dev_database.describe(failure, "read the spawns and the routes")
    Ok(db) ->
      case row(db:) {
        Ok(text) -> text
        Error(error) ->
          "The route coverage needs the spawn and route tables (run the migrations and the imports on the play database): "
          <> worker.describe_query_error(error)
      }
  }
}

/// The row of the measure from the database's spawns and routes.
pub fn row(db db: pog.Connection) -> Result(String, pog.QueryError) {
  use returned <- result.map(sql.route_spawns(db))
  let #(walking, left_out) =
    list.partition(returned.rows, fn(row) {
      result.is_ok(creature_unit_type.of_entity_type(
        entity_type: row.entity_type,
      ))
    })
  let routes = fn(rows: List(sql.RouteSpawnsRow)) {
    list.fold(rows, 0, fn(sum, row) { sum + row.routes })
  }
  let spawns = list.fold(returned.rows, 0, fn(sum, row) { sum + row.spawns })
  let left_out = list.filter(left_out, fn(row) { row.routes > 0 })
  "Routes: "
  <> int.to_string(routes(returned.rows))
  <> " of "
  <> int.to_string(spawns)
  <> " spawns have a route, "
  <> int.to_string(routes(walking))
  <> " of them walk, "
  <> int.to_string(routes(left_out))
  <> " are left out"
  <> case left_out {
    [] -> ""
    _ ->
      " (entity type "
      <> string.join(
        list.map(left_out, fn(row) {
          int.to_string(row.entity_type) <> ": " <> int.to_string(row.routes)
        }),
        ", entity type ",
      )
      <> ")"
  }
  <> "\n"
  <> gaps.render(entries: creature_route.gaps())
}
