//// The world database's routes and the client's splines, read whole, for the tests that run over every route
//// (`GENESIS_WORLD_DATA` holds `spawn.tsv` and `spawn_spline.tsv`; the client's tables are the extracted `.tbl`
//// files). A test that uses it is tagged `world_data` and skipped where either is missing.

import envoy
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spline2
import genesis_prime/data/table/spline2_node
import genesis_prime/shared/creature/creature_route.{type Vector}
import genesis_prime/shared/creature/creature_route_book.{
  type SpawnRoute, SpawnRoute,
}
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/client_tables

/// The spawn's world and place, by its row id in `spawn.tsv`.
pub type Spawns =
  Dict(Int, #(Int, Vector))

pub fn world_data_present() -> Bool {
  envoy.get("GENESIS_WORLD_DATA") != Error(Nil) && client_tables.present()
}

pub fn lines_of(file file: String) -> List(List(String)) {
  let assert Ok(folder) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw the variable"
  let assert Ok(text) = simplifile.read(folder <> "/" <> file)
    as "the world database file reads"
  let assert [_header, ..lines] = string.split(text, "\n")
  list.filter(lines, fn(line) { line != "" })
  |> list.map(fn(line) { string.split(line, "\t") })
}

pub fn number(text: String) -> Float {
  let assert Ok(value) = case int.parse(text) {
    Ok(whole) -> Ok(int.to_float(whole))
    Error(Nil) -> float.parse(text)
  }
    as "the world database holds a number"
  value
}

pub fn whole(text: String) -> Int {
  let assert Ok(value) = int.parse(text)
    as "the world database holds a whole number"
  value
}

pub fn spawns() -> Spawns {
  lines_of(file: "spawn.tsv")
  |> list.map(fn(fields) {
    let assert [id, _, _, world, _, x, y, z, ..] = fields
      as "a spawn row has its columns"
    #(whole(id), #(whole(world), #(number(x), number(y), number(z))))
  })
  |> dict.from_list
}

pub fn spawn_routes(spawns spawns: Spawns) -> List(SpawnRoute) {
  lines_of(file: "spawn_spline.tsv")
  |> list.map(fn(fields) {
    let assert [id, spline, mode, speed, fx, fy, fz] = fields
      as "a route row has its columns"
    let assert Ok(#(world, _)) = dict.get(spawns, whole(id))
      as "every route names a spawn"
    SpawnRoute(
      spawn_id: whole(id),
      world_id: world,
      spline_id: whole(spline),
      mode: whole(mode),
      speed: number(speed),
      offset: #(number(fx), number(fy), number(fz)),
    )
  })
}

/// The client's tables, as the server's start reads them: the server's own and the content load's (the splines).
pub fn tables() -> store.Tables {
  client_tables.with_content_tables()
}

/// The route book of these routes over the client's real splines, each spawn standing where the world database puts it.
pub fn route_book_of(
  tables tables: store.Tables,
  spawns spawns: Spawns,
  routes routes: List(SpawnRoute),
) -> creature_route_book.RouteBook {
  let assert Ok(book) =
    creature_route_book.build(
      routes:,
      places: dict.map_values(spawns, fn(_, spawn) { spawn.1 }),
      splines: spline2.all(tables),
      nodes: spline2_node.all(tables),
    )
    as "every route of the world database is a route"
  book
}
