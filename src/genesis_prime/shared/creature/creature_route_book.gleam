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

import genesis_prime/data/table/spline2.{type Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node}
import genesis_prime/shared/creature/creature_route.{type Route}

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
  RouteBook
}

pub fn route(
  book _book: RouteBook,
  spawn_id _spawn_id: Int,
) -> Result(Route, Nil) {
  Error(Nil)
}

pub fn size(book _book: RouteBook) -> Int {
  0
}

pub fn spawn_ids(book _book: RouteBook) -> List(Int) {
  []
}

pub fn ordered_nodes(
  rows _rows: List(Spline2Node),
) -> List(creature_route.Node) {
  []
}

pub fn build(
  routes _routes: List(SpawnRoute),
  splines _splines: List(Spline2),
  nodes _nodes: List(Spline2Node),
) -> Result(RouteBook, Refusal) {
  Ok(RouteBook)
}
