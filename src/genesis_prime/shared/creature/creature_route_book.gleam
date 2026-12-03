//// The routes of the spawns that walk one, built once from the client's Spline2 and Spline2Node rows
//// and the spawns' route rows (`spawn_route`), so the server and each viewer find a routed creature
//// by its route's key.
////
//// ```
//// Spline2 + Spline2Node rows ─┐
//// spawn_route rows ───────────┴▶ build ─▶ RouteBook (a Route for each spawn that has one)
//// ```
////
//// - **A spline's nodes** are its Spline2Node rows in ordinal order, the ordinal read as the unsigned
////   32 bits the client sorts by; rows with an equal ordinal keep the table's row order, and ids and
////   gaps do not matter (`Spline2Node.ordinal`, `LoadWorldSplines` `0x140633380`).
//// - **Nodes whose spline has no Spline2 row** are left out, as the client's load leaves them out.
//// - **The load fails** for a spawn whose route names a spline with no Spline2 row, a spline of another
////   world than the spawn's, or one `creature_route.build` refuses (fewer than 4 nodes, a pass of no
////   time); the refusal names the spawn and the spline.

import genesis_prime/data/kind/spline_kind
import genesis_prime/data/table/spline2.{type Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node}
import genesis_prime/shared/creature/creature_route.{type Route}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option
import gleam/order
import gleam/result

/// The route a spawn's row names: the client's spline, the way it is walked and the offset from it.
pub type SpawnRoute {
  SpawnRoute(
    spawn_id: Int,
    world_id: Int,
    spline_id: Int,
    mode: Int,
    speed: Float,
    offset: creature_route.Vector,
  )
}

/// Why a spawn's route is not a route.
pub type Refusal {
  /// The spline has no Spline2 row.
  NoSpline(spawn_id: Int, spline_id: Int)
  /// The spline belongs to another world than the spawn.
  OtherWorld(spawn_id: Int, spline_id: Int, spawn_world: Int, spline_world: Int)
  /// The spline's nodes are not a route.
  Unusable(spawn_id: Int, spline_id: Int, refusal: creature_route.Refusal)
}

/// The routes of the spawns that have one, by the spawn's id.
pub opaque type RouteBook {
  RouteBook(routes: Dict(Int, Route))
}

/// The route of a spawn, or none when it walks none.
pub fn route(
  book book: RouteBook,
  spawn_id spawn_id: Int,
) -> Result(Route, Nil) {
  dict.get(book.routes, spawn_id)
}

/// How many spawns have a route.
pub fn size(book book: RouteBook) -> Int {
  dict.size(book.routes)
}

/// The spawn ids that have a route, in no order.
pub fn spawn_ids(book book: RouteBook) -> List(Int) {
  dict.keys(book.routes)
}

/// The nodes of a spline in ordinal order (unsigned, ties in row order), as
/// `creature_route` takes them.
pub fn ordered_nodes(
  rows rows: List(Spline2Node),
) -> List(creature_route.Node) {
  list.index_map(rows, fn(row, position) { #(position, row) })
  |> list.sort(fn(first, second) {
    case int.compare(unsigned(first.1.ordinal), unsigned(second.1.ordinal)) {
      order.Eq -> int.compare(first.0, second.0)
      order.Lt -> order.Lt
      order.Gt -> order.Gt
    }
  })
  |> list.map(fn(held) {
    let row = held.1
    creature_route.Node(
      position: #(row.position0, row.position1, row.position2),
      frame_time: row.frame_time,
      delay: row.delay,
    )
  })
}

/// A signed 32-bit table integer as the unsigned number the client sorts by.
fn unsigned(number: Int) -> Int {
  case number < 0 {
    True -> number + 4_294_967_296
    False -> number
  }
}

/// The book of these spawn routes over these tables' rows, or the first route that is refused.
pub fn build(
  routes routes: List(SpawnRoute),
  splines splines: List(Spline2),
  nodes nodes: List(Spline2Node),
) -> Result(RouteBook, Refusal) {
  let by_spline = dict.from_list(list.map(splines, fn(row) { #(row.id, row) }))
  let nodes_of =
    list.fold(list.reverse(nodes), dict.new(), fn(held, row) {
      case dict.has_key(by_spline, row.spline_id) {
        False -> held
        True ->
          dict.upsert(held, row.spline_id, fn(rows) {
            [row, ..option.unwrap(rows, [])]
          })
      }
    })
  list.try_fold(routes, dict.new(), fn(book, spawn_route) {
    use route <- result.map(route_of(spawn_route:, by_spline:, nodes_of:))
    dict.insert(book, spawn_route.spawn_id, route)
  })
  |> result.map(RouteBook)
}

fn route_of(
  spawn_route spawn_route: SpawnRoute,
  by_spline by_spline: Dict(Int, Spline2),
  nodes_of nodes_of: Dict(Int, List(Spline2Node)),
) -> Result(Route, Refusal) {
  let SpawnRoute(spawn_id:, world_id:, spline_id:, mode:, speed:, offset:) =
    spawn_route
  use spline <- result.try(
    dict.get(by_spline, spline_id)
    |> result.replace_error(NoSpline(spawn_id:, spline_id:)),
  )
  case spline.world_id == world_id {
    False ->
      Error(OtherWorld(
        spawn_id:,
        spline_id:,
        spawn_world: world_id,
        spline_world: spline.world_id,
      ))
    True ->
      creature_route.build(
        curve: spline_kind.kind_of(spline.spline_type),
        nodes: ordered_nodes(
          rows: result.unwrap(dict.get(nodes_of, spline_id), []),
        ),
        mode_number: mode,
        speed:,
        offset:,
      )
      |> result.map_error(fn(refusal) {
        Unusable(spawn_id:, spline_id:, refusal:)
      })
  }
}
