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
////   world than the spawn's, one `creature_route.build` refuses (fewer than 4 nodes, a pass of no
////   time, an offset with no half float), or a spawn that stands farther than `node_tolerance` from every
////   travelled node of its spline; the refusal names the spawn and the spline, and the load lists every
////   refused route, not only the first.
//// - **The start** of a spawn's creature is the route time at which the walk reaches the node the spawn stands
////   on (`creature_route.arrival_ms`), worked out once here (`start_elapsed_ms`).

import genesis_prime/data/kind/spline_kind
import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/data/table/spline2.{type Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node}
import genesis_prime/shared/creature/creature_route.{type Route}
import gleam/dict.{type Dict}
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
  Held(route: Route, row: SpawnRoute, start_elapsed_ms: Float)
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

/// Stores the book under the content key, once (`store.put_content`: a key holds one value for the
/// life of the VM).
pub fn put(key key: Key, book book: RouteBook) -> Nil {
  store.put_content(key:, table: book_table, id: 0, value: book)
}

/// The book stored under the content key. The load puts it before the tree starts, so a reader that
/// finds none is a bug and crashes.
pub fn stored(key key: Key) -> RouteBook {
  store.content(key:, table: book_table, id: 0)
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
    list.fold(list.reverse(nodes), dict.new(), fn(held, row) {
      case
        dict.has_key(by_spline, row.spline_id)
        && set.contains(named, row.spline_id)
      {
        False -> held
        True ->
          dict.upsert(held, row.spline_id, fn(rows) {
            [row, ..option.unwrap(rows, [])]
          })
      }
    })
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
      use route <- result.try(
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
          ))
        Ok(#(_, far)) ->
          Error(OffRoute(spawn_id:, spline_id:, nearest: Some(far)))
        Error(Nil) -> Error(OffRoute(spawn_id:, spline_id:, nearest: None))
      }
    }
  }
}
