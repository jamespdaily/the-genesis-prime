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
////   32 bits the client sorts by; rows with an equal ordinal keep the order of their records in the
////   table's file (`node_rows`), and ids and gaps do not matter (`Spline2Node.ordinal`,
////   `LoadWorldSplines` `0x140633380`).
//// - **Nodes whose spline has no Spline2 row** are left out, as the client's load leaves them out.
//// - **The mode walked** is the row's data mode by the route's join (`walked_mode`): an open one-way route walks back
////   and forth, a closed one walks round, modes 9 to 15 are refused, every other mode is its own.
//// - **The load fails** for a spawn whose route names a spline with no Spline2 row, a spline of another
////   world than the spawn's, a mode the book does not walk, one `creature_route.build` refuses (fewer than 4
////   nodes, a pass of no time, an offset with no half float), or a spawn that stands farther than
////   `node_tolerance` from every travelled node of its spline; the refusal names the spawn and the spline, and the
////   load lists every refused route, not only the first.
//// - **The start** of a spawn's creature is the route time at which the walk reaches the node the spawn stands
////   on (`creature_route.arrival_ms`), worked out once here (`start_elapsed_ms`).
//// - **A platform rides** its route when every node faces within 1 degree of the first (Spline2Node.facing0 to
////   facing3) and the row's own mode comes back (not one that walks once); it then faces the way the first node
////   does (`platform_travel`, `platform`). Both are worked out here, since the nodes are gone once the load ends.

import genesis_prime/data/kind/spline_kind
import genesis_prime/data/table/loader/store.{type Key} as table_store
import genesis_prime/data/table/spline2.{type Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node}
import genesis_prime/data/world/start_place.{type Facing}
import genesis_prime/shared/creature/creature_route.{type Route}
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set

/// How far a spawn may stand from the travelled node of its route that it starts at: the data's own rounding is
/// below 0.01 and every routed spawn of the world database is within 1 unit, so a spawn farther is not on its route.
pub const node_tolerance = 1.0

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
  /// The spawn stands farther than `node_tolerance` from every travelled node of its spline (`nearest` is the
  /// distance to the nearest), or it has no place to stand on one.
  OffRoute(spawn_id: Int, spline_id: Int, nearest: Option(Float))
  /// The row's walk mode is one the book does not walk (9 to 15).
  ModeNotWalked(spawn_id: Int, spline_id: Int, mode: Int)
}

/// One spawn's route in the book.
type Held {
  Held(
    route: Route,
    row: SpawnRoute,
    start_elapsed_ms: Float,
    travel: PlatformTravel,
  )
}

/// The routes of the spawns that have one, by the spawn's id, each with the row that names it (the
/// spline id and the speed a kind 5 carries).
pub opaque type RouteBook {
  RouteBook(routes: Dict(Int, Held))
}

/// A book of no route, for a world whose spawns walk none.
pub fn empty() -> RouteBook {
  RouteBook(routes: dict.new())
}

/// The route of a spawn, or none when it walks none.
pub fn route(
  book book: RouteBook,
  spawn_id spawn_id: Int,
) -> Result(Route, Nil) {
  dict.get(book.routes, spawn_id) |> result.map(fn(held) { held.route })
}

/// The row of a spawn's route (its spline id, mode, speed and offset), or none when it walks none.
pub fn row(
  book book: RouteBook,
  spawn_id spawn_id: Int,
) -> Result(SpawnRoute, Nil) {
  dict.get(book.routes, spawn_id) |> result.map(fn(held) { held.row })
}

/// Where a creature finds its route: the content key the book is stored under (`put`) and the spawn.
/// The path of a creature that walks a route holds this and not the route, so a news, a message to
/// the map or a viewer's copy carries a few words and not the route's tables.
pub type RouteKey {
  RouteKey(content: Key, spawn_id: Int)
}

/// The table name of the book in a content term.
const book_table = "spawn_route_book"

/// Stores the book under the content key, once (`store.put_content`: a second write under the key
/// stops the caller).
pub fn put(key key: Key, book book: RouteBook) -> Nil {
  table_store.put_content(key:, table: book_table, id: 0, value: book)
}

/// The book stored under the content key. The load puts it before the tree starts, so a reader that
/// finds none is a bug and crashes.
pub fn stored(key key: Key) -> RouteBook {
  table_store.content(key:, table: book_table, id: 0)
}

/// The key of the stored spawn `spawn_id`'s route under the content key, or none when the spawn walks none.
pub fn key_of(
  content content: Key,
  spawn_id spawn_id: Int,
) -> Option(RouteKey) {
  case dict.has_key(stored(key: content).routes, spawn_id) {
    True -> Some(RouteKey(content:, spawn_id:))
    False -> None
  }
}

/// The route and its row of the spawn a key names. A key of a spawn with no route is a bug and
/// crashes: the creature holds a key only for a spawn the book has.
pub fn found(key key: RouteKey) -> #(Route, SpawnRoute) {
  let held = held_by(key:)
  #(held.route, held.row)
}

/// The route time at which the walk reaches the node the spawn of a key stands on, before its pause: the start of
/// its creature, worked out when the book was built.
pub fn start_elapsed_ms(key key: RouteKey) -> Float {
  held_by(key:).start_elapsed_ms
}

fn held_by(key key: RouteKey) -> Held {
  case dict.get(stored(key: key.content).routes, key.spawn_id) {
    Ok(held) -> held
    Error(Nil) -> panic as "a route key names a spawn the book holds"
  }
}

/// Whether a platform on a route moves, or why it stands still.
pub type PlatformTravel {
  /// It moves, facing the way its path does.
  Rides(facing: Facing)
  /// Its path turns it.
  TurnsAlongItsPath
  /// The row walks its path one way.
  RunsOneWay
}

/// Whether the platform of a spawn moves, or `Error` for a spawn with no route.
pub fn platform_travel(
  book book: RouteBook,
  spawn_id spawn_id: Int,
) -> Result(PlatformTravel, Nil) {
  dict.get(book.routes, spawn_id) |> result.map(fn(held) { held.travel })
}

/// A platform that moves: its route, the row a kind 5 names it by, where in the route its spawn stands and the way
/// it faces.
pub type Platform {
  Platform(
    route: Route,
    row: SpawnRoute,
    start_elapsed_ms: Float,
    facing: Facing,
  )
}

/// The platform of a spawn that rides, read from the book under the content key `tables` names (`put`), or none
/// for a spawn that stands still. Tables with no content key, or none with a book under it, stop the caller.
pub fn platform(
  tables tables: table_store.Tables,
  spawn_id spawn_id: Int,
) -> Option(Platform) {
  let book: RouteBook =
    table_store.content_of(tables:, table: book_table, id: 0)
  case dict.get(book.routes, spawn_id) {
    Ok(Held(route:, row:, start_elapsed_ms:, travel: Rides(facing:))) ->
      Some(Platform(route:, row:, start_elapsed_ms:, facing:))
    _ -> None
  }
}

/// How many spawns have a route.
pub fn size(book book: RouteBook) -> Int {
  dict.size(book.routes)
}

/// The spawn ids that have a route, in no order.
pub fn spawn_ids(book book: RouteBook) -> List(Int) {
  dict.keys(book.routes)
}

/// The Spline2Node rows of the splines `of` picks, in the order of their records in the table's file,
/// which is not their id order. The client reads the records in that order and sorts each spline's by
/// ordinal with a stable sort (`0x140633380`), so this is the order nodes of one ordinal are walked in.
pub fn node_rows(
  tables tables: table_store.Tables,
  of spline: fn(Int) -> Bool,
) -> List(Spline2Node) {
  let entry = spline2_node.entry()
  spline2_node.all(tables)
  |> list.filter_map(fn(row) {
    case spline(row.spline_id) {
      True -> {
        let assert Ok(place) = table_store.place(entry:, tables:, id: row.id)
          as "a row of the table has a place in its file"
        Ok(#(place, row))
      }
      False -> Error(Nil)
    }
  })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
  |> list.map(fn(held) { held.1 })
}

/// The node rows of each spline, by its id, each spline's in the order the rows come in.
pub fn nodes_by_spline(
  rows rows: List(Spline2Node),
) -> Dict(Int, List(Spline2Node)) {
  list.fold(list.reverse(rows), dict.new(), fn(held, row) {
    dict.upsert(held, row.spline_id, fn(of_spline) {
      [row, ..option.unwrap(of_spline, [])]
    })
  })
}

/// The nodes of a spline in ordinal order (unsigned, ties in the order the rows come in, which is
/// the file's when they come from `node_rows`), as `creature_route` takes them.
pub fn ordered_nodes(
  rows rows: List(Spline2Node),
) -> List(creature_route.Node) {
  list.map(in_ordinal_order(rows:), node_of)
}

/// The node of a route a row is.
fn node_of(row: Spline2Node) -> creature_route.Node {
  creature_route.Node(
    position: #(row.position0, row.position1, row.position2),
    frame_time: row.frame_time,
    delay: row.delay,
  )
}

/// The node rows of a spline by their ordinal (unsigned, ties in row order).
fn in_ordinal_order(rows rows: List(Spline2Node)) -> List(Spline2Node) {
  list.index_map(rows, fn(row, position) { #(position, row) })
  |> list.sort(fn(first, second) {
    case int.compare(unsigned(first.1.ordinal), unsigned(second.1.ordinal)) {
      order.Eq -> int.compare(first.0, second.0)
      order.Lt -> order.Lt
      order.Gt -> order.Gt
    }
  })
  |> list.map(fn(held) { held.1 })
}

/// The cosine of half a degree: two unit quaternions whose product is at least this large in size turn a unit
/// within 1 degree of one another.
const one_facing = 0.999961923

/// Whether a platform on the spline of `rows` (in ordinal order), walked in the row's mode (a number), rides. A
/// path turns when a node faces more than 1 degree from the first. A platform stands still on a path of no node and
/// in a number that is no mode, neither of which makes a route (`creature_route.build`).
fn travel_of(rows rows: List(Spline2Node), mode mode: Int) -> PlatformTravel {
  let comes_back =
    creature_route.mode(number: mode)
    |> result.map(fn(mode) { creature_route.is_one_way(mode:) })
    == Ok(False)
  case rows {
    [first, ..] ->
      case list.any(rows, turned_from(first, _)), comes_back {
        True, _ -> TurnsAlongItsPath
        False, False -> RunsOneWay
        False, True ->
          Rides(facing: start_place.facing_of_quaternion(
            x: first.facing0,
            y: first.facing1,
            z: first.facing2,
            w: first.facing3,
          ))
      }
    [] -> RunsOneWay
  }
}

/// Whether a node faces more than 1 degree from the first one.
fn turned_from(first: Spline2Node, row: Spline2Node) -> Bool {
  let product =
    first.facing0
    *. row.facing0
    +. first.facing1
    *. row.facing1
    +. first.facing2
    *. row.facing2
    +. first.facing3
    *. row.facing3
  float.absolute_value(product) <. one_facing
}

/// A signed 32-bit table integer as the unsigned number the client sorts by.
fn unsigned(number: Int) -> Int {
  case number < 0 {
    True -> number + 4_294_967_296
    False -> number
  }
}

/// The book of these spawn routes over these tables' rows, or every route that is refused. `places` holds the place
/// each spawn stands at; only the nodes of the splines the routes name are read.
pub fn build(
  routes routes: List(SpawnRoute),
  places places: Dict(Int, creature_route.Vector),
  splines splines: List(Spline2),
  nodes nodes: List(Spline2Node),
) -> Result(RouteBook, List(Refusal)) {
  let by_spline = dict.from_list(list.map(splines, fn(row) { #(row.id, row) }))
  let named =
    set.from_list(list.map(routes, fn(spawn_route) { spawn_route.spline_id }))
  let nodes_of =
    list.filter(nodes, fn(row) {
      dict.has_key(by_spline, row.spline_id)
      && set.contains(named, row.spline_id)
    })
    |> nodes_by_spline
  let #(book, refused) =
    list.fold(routes, #(dict.new(), []), fn(so_far, spawn_route) {
      let #(book, refused) = so_far
      case route_of(spawn_route:, places:, by_spline:, nodes_of:) {
        Ok(held) -> #(dict.insert(book, spawn_route.spawn_id, held), refused)
        Error(refusal) -> #(book, [refusal, ..refused])
      }
    })
  case refused {
    [] -> Ok(RouteBook(book))
    _ -> Error(list.reverse(refused))
  }
}

/// The distance from a spline's first travelled node to its last (its first and last nodes only shape the curve); 0
/// for a spline of fewer than 4 nodes.
fn join_of(nodes nodes: List(creature_route.Node)) -> Float {
  list.map(nodes, fn(node) { node.position })
  |> creature_route.travelled_places
  |> creature_route.join_of
}

/// How far apart the first and the last travelled node of a one-way route are for the route to be open: the
/// closed one-way routes of the world database are within 0.85 and the open ones start at 2.12.
pub const open_join = 1.0

/// The mode the server walks and sends for a row's data mode, by the join of its route, or `Error` for a mode it
/// does not walk (9 to 15). The client's mode 0 holds the route's last node and mode 3 holds its first, and a unit
/// that holds is a creature the server must keep walking; which way it keeps walking is the server's own choice
/// [guess] (Jim, 2026-12-05): an open one-way route walks back and forth (mode 0 as client mode 1, mode 3 as mode
/// 4, the client's modes that turn at both ends, `SplineWalkModePosition` `0x1407a3400`), and a closed one walks
/// round (mode 0 as mode 2, mode 3 as mode 5, the loops). Every other mode is walked as it is. A mode above 15 is
/// passed on and the route refuses it.
pub fn walked_mode(mode mode: Int, join join: Float) -> Result(Int, Nil) {
  case mode, join >=. open_join {
    0, True -> Ok(1)
    0, False -> Ok(2)
    3, True -> Ok(4)
    3, False -> Ok(5)
    other, _ if other >= 9 && other <= 15 -> Error(Nil)
    other, _ -> Ok(other)
  }
}

fn route_of(
  spawn_route spawn_route: SpawnRoute,
  places places: Dict(Int, creature_route.Vector),
  by_spline by_spline: Dict(Int, Spline2),
  nodes_of nodes_of: Dict(Int, List(Spline2Node)),
) -> Result(Held, Refusal) {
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
    True -> {
      let rows =
        in_ordinal_order(rows: result.unwrap(dict.get(nodes_of, spline_id), []))
      let nodes = list.map(rows, node_of)
      use walked <- result.try(
        walked_mode(mode:, join: join_of(nodes:))
        |> result.replace_error(ModeNotWalked(spawn_id:, spline_id:, mode:)),
      )
      use route <- result.try(
        creature_route.build(
          curve: spline_kind.kind_of(spline.spline_type),
          nodes:,
          mode_number: walked,
          speed:,
          offset:,
        )
        |> result.map_error(fn(refusal) {
          Unusable(spawn_id:, spline_id:, refusal:)
        }),
      )
      let nearest =
        result.try(dict.get(places, spawn_id), fn(place) {
          option.to_result(creature_route.nearest_node(route:, place:), Nil)
        })
      case nearest {
        Ok(#(node, far)) if far <=. node_tolerance ->
          Ok(Held(
            route:,
            row: spawn_route,
            start_elapsed_ms: creature_route.arrival_ms(route:, node:),
            // The row's own mode, not the one walked: an open one-way row is walked back and forth, and a
            // platform of such a row stays still.
            travel: travel_of(rows:, mode:),
          ))
        Ok(#(_, far)) ->
          Error(OffRoute(spawn_id:, spline_id:, nearest: Some(far)))
        Error(Nil) -> Error(OffRoute(spawn_id:, spline_id:, nearest: None))
      }
    }
  }
}
