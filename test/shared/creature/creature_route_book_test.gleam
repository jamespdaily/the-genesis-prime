//// The route book: which spawn rows make a route and in what order a spline's nodes run. Expected values
//// come from these places.
//// - The client's load of splines (`LoadWorldSplines`, `0x140633380`, fact `Spline2Node.ordinal`): nodes are
////   sorted by ordinal as an unsigned number, ties keep the table's order, gaps and ids do not matter, and
////   nodes of a spline that has no Spline2 row are left out.
//// - The sampler's own refusals (`0x1407a4700`: fewer than 4 nodes; `0x1407a4ce0`: a rate of 0 never moves
////   the unit) and the world of a spline (Spline2.worldId).
//// - The client's walk modes (`SplineWalkModePosition`, `0x1407a3400`): modes 0 and 3 walk once and hold the end
////   node; modes 1 and 4 turn at both ends, 2 and 5 wrap. Which mode the server walks and sends for a row's mode is
////   the server's own choice [guess] (Jim, 2026-12-05: an open one-way route walks back instead of jumping).
//// Each row names the spawn and the spline it refuses.
////
//// - Which platforms move: the client's Spline2Node facings, within 1 degree of the first node's, and a row's
////   own mode that comes back (not 0 or 3, the client's modes that walk once). The mode of each row here is the
////   one the world database stores for the platform of that path.

import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spline2.{Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node, Spline2Node}
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book.{
  type PlatformTravel, type SpawnRoute, ModeNotWalked, NoSpline, OffRoute,
  OtherWorld, Rides, RouteKey, RunsOneWay, SpawnRoute, TurnsAlongItsPath,
  Unusable,
}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/string
import gleam_community/maths
import support/character_tables
import support/owned_key
import support/planted_table.{Integer}
import tools/owned_test

/// Every spawn of these rows stands on the first travelled node of `four_nodes`, the origin.
fn on_the_first_node(
  routes: List(SpawnRoute),
) -> dict.Dict(Int, creature_route.Vector) {
  dict.from_list(
    list.map(routes, fn(route) { #(route.spawn_id, #(0.0, 0.0, 0.0)) }),
  )
}

/// A node row of a spline: id, spline, ordinal, the position, frame time and pause.
fn node(
  id id: Int,
  spline spline: Int,
  ordinal ordinal: Int,
  at at: #(Float, Float, Float),
  frame_time frame_time: Float,
  delay delay: Float,
) -> Spline2Node {
  Spline2Node(
    id:,
    spline_id: spline,
    ordinal:,
    position0: at.0,
    position1: at.1,
    position2: at.2,
    facing0: 0.0,
    facing1: 0.0,
    facing2: 0.0,
    facing3: 1.0,
    event_id: 0,
    frame_time:,
    delay:,
    fovy: 0.0,
  )
}

/// Four nodes along x of spline 1: a usable route at speed 5.
fn four_nodes() -> List(Spline2Node) {
  joined_by(join: 10.0)
}

fn route(
  spawn spawn: Int,
  spline spline: Int,
  world world: Int,
  speed speed: Float,
) -> creature_route_book.SpawnRoute {
  SpawnRoute(
    spawn_id: spawn,
    world_id: world,
    spline_id: spline,
    mode: 2,
    speed:,
    offset: #(0.0, 0.0, 0.0),
  )
}

/// Each refused route fails the whole load and names its spawn and spline; each accepted oddity does not.
pub fn the_route_book_refuses_an_unusable_route_and_names_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let straight = Spline2(id: 1, world_id: 51, spline_type: 0)
  let same_point = fn(ordinal_ids: Int) {
    node(ordinal_ids, 1, ordinal_ids - 1, #(5.0, 5.0, 5.0), 0.0, 0.0)
  }
  list.each(
    [
      #(
        "a spline with no Spline2 row",
        [route(spawn: 7, spline: 9, world: 51, speed: 5.0)],
        [straight],
        four_nodes(),
        Error(NoSpline(spawn_id: 7, spline_id: 9)),
      ),
      #(
        "a spline of another world",
        [route(spawn: 7, spline: 1, world: 22, speed: 5.0)],
        [straight],
        four_nodes(),
        Error(OtherWorld(
          spawn_id: 7,
          spline_id: 1,
          spawn_world: 22,
          spline_world: 51,
        )),
      ),
      #(
        "fewer than 4 nodes",
        [route(spawn: 7, spline: 1, world: 51, speed: 5.0)],
        [straight],
        list.take(four_nodes(), 3),
        Error(Unusable(
          spawn_id: 7,
          spline_id: 1,
          refusal: creature_route.TooFewNodes(count: 3),
        )),
      ),
      #(
        "fewer than 4 nodes after the nodes of a spline with no Spline2 row are dropped",
        [route(spawn: 7, spline: 1, world: 51, speed: 5.0)],
        [straight],
        list.append(list.take(four_nodes(), 3), [
          node(5, 2, 3, #(30.0, 0.0, 0.0), 2.0, 0.0),
        ]),
        Error(Unusable(
          spawn_id: 7,
          spline_id: 1,
          refusal: creature_route.TooFewNodes(count: 3),
        )),
      ),
      #(
        "a cycle of 0: every node one point at a positive speed",
        [route(spawn: 7, spline: 1, world: 51, speed: 5.0)],
        [straight],
        [same_point(1), same_point(2), same_point(3), same_point(4)],
        Error(Unusable(
          spawn_id: 7,
          spline_id: 1,
          refusal: creature_route.NoCycle,
        )),
      ),
      #(
        "a cycle of 0: speed -1 with frame times and pauses 0",
        [route(spawn: 7, spline: 1, world: 51, speed: -1.0)],
        [straight],
        [
          node(1, 1, 0, #(-10.0, 0.0, 0.0), 0.0, 0.0),
          node(2, 1, 1, #(0.0, 0.0, 0.0), 0.0, 0.0),
          node(3, 1, 2, #(10.0, 0.0, 0.0), 0.0, 0.0),
          node(4, 1, 3, #(20.0, 0.0, 0.0), 0.0, 0.0),
        ],
        Error(Unusable(
          spawn_id: 7,
          spline_id: 1,
          refusal: creature_route.NoCycle,
        )),
      ),
    ],
    fn(row) {
      let #(reason, routes, splines, nodes, expected) = row
      let built =
        creature_route_book.build(
          routes:,
          places: on_the_first_node(routes),
          splines:,
          nodes:,
        )
        |> result.map(fn(_) { Nil })
      assert built
        == result.map(expected, fn(_) { Nil })
        |> result.map_error(fn(refusal) { [refusal] })
        as { "the load refuses " <> reason }
    },
  )
  // Not failures: a node of a spline with no Spline2 row beside a usable route (it is dropped, as the
  // client's load drops it); a repeated ordinal; a zero-length leg.
  let accepted = fn(reason, nodes) {
    let assert Ok(book) =
      creature_route_book.build(
        routes: [route(spawn: 7, spline: 1, world: 51, speed: 5.0)],
        places: on_the_first_node([
          route(spawn: 7, spline: 1, world: 51, speed: 5.0),
        ]),
        splines: [straight],
        nodes:,
      )
      as { "accepted: " <> reason }
    assert creature_route_book.size(book:) == 1
  }
  accepted(
    "a node of a spline with no Spline2 row is dropped",
    list.append(four_nodes(), [node(5, 2, 0, #(99.0, 0.0, 0.0), 0.0, 0.0)]),
  )
  accepted("a repeated ordinal", [
    node(1, 1, 0, #(-10.0, 0.0, 0.0), 0.0, 0.0),
    node(2, 1, 1, #(0.0, 0.0, 0.0), 0.0, 0.0),
    node(3, 1, 1, #(0.0, 0.0, 0.0), 0.0, 0.0),
    node(4, 1, 2, #(10.0, 0.0, 0.0), 2.0, 0.0),
    node(5, 1, 3, #(20.0, 0.0, 0.0), 2.0, 0.0),
  ])
  accepted("a zero-length leg", [
    node(1, 1, 0, #(-10.0, 0.0, 0.0), 0.0, 0.0),
    node(2, 1, 1, #(0.0, 0.0, 0.0), 0.0, 0.0),
    node(3, 1, 2, #(0.0, 0.0, 0.0), 1.0, 0.0),
    node(4, 1, 3, #(10.0, 0.0, 0.0), 2.0, 0.0),
    node(5, 1, 4, #(20.0, 0.0, 0.0), 2.0, 0.0),
  ])
}

/// The x of each node in the order the route runs them.
fn xs(nodes: List(creature_route.Node)) -> List(Float) {
  list.map(nodes, fn(node) { { node.position }.0 })
}

/// Nodes run by ordinal (unsigned), rows of an equal ordinal keep the table's order, and ids and gaps do not matter.
pub fn nodes_are_ordered_by_ordinal_with_repeats_kept_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spline 6152 repeats an ordinal with equal positions; 14060 and 14061 repeat one with different positions
  // (the first row of the table stays first); a gap spline skips ordinals; the ids run in another order
  // than the ordinals, as in 135 splines of the client.
  list.each(
    [
      #(
        "ids out of ordinal order",
        [
          node(30, 1, 2, #(2.0, 0.0, 0.0), 0.0, 0.0),
          node(10, 1, 0, #(0.0, 0.0, 0.0), 0.0, 0.0),
          node(20, 1, 1, #(1.0, 0.0, 0.0), 0.0, 0.0),
        ],
        [0.0, 1.0, 2.0],
      ),
      #(
        "a repeat with equal positions keeps both",
        [
          node(1, 1, 0, #(0.0, 0.0, 0.0), 0.0, 0.0),
          node(2, 1, 1, #(1.0, 0.0, 0.0), 0.0, 0.0),
          node(3, 1, 1, #(1.0, 0.0, 0.0), 0.0, 0.0),
          node(4, 1, 2, #(2.0, 0.0, 0.0), 0.0, 0.0),
        ],
        [0.0, 1.0, 1.0, 2.0],
      ),
      #(
        "a repeat with different positions keeps the table's row order",
        [
          node(1, 1, 0, #(0.0, 0.0, 0.0), 0.0, 0.0),
          node(5, 1, 1, #(7.0, 0.0, 0.0), 0.0, 0.0),
          node(3, 1, 1, #(3.0, 0.0, 0.0), 0.0, 0.0),
          node(4, 1, 2, #(9.0, 0.0, 0.0), 0.0, 0.0),
        ],
        [0.0, 7.0, 3.0, 9.0],
      ),
      #(
        "a gap does not matter",
        [
          node(1, 1, 0, #(0.0, 0.0, 0.0), 0.0, 0.0),
          node(2, 1, 5, #(5.0, 0.0, 0.0), 0.0, 0.0),
          node(3, 1, 40, #(40.0, 0.0, 0.0), 0.0, 0.0),
        ],
        [0.0, 5.0, 40.0],
      ),
      #(
        "an ordinal with the top bit set sorts last (unsigned)",
        [
          node(1, 1, -1, #(9.0, 0.0, 0.0), 0.0, 0.0),
          node(2, 1, 0, #(0.0, 0.0, 0.0), 0.0, 0.0),
          node(3, 1, 3, #(3.0, 0.0, 0.0), 0.0, 0.0),
        ],
        [0.0, 3.0, 9.0],
      ),
    ],
    fn(row) {
      let #(reason, nodes, expected) = row
      assert xs(creature_route_book.ordered_nodes(rows: nodes)) == expected
        as reason
    },
  )
}

/// A spawn that does not stand on its route would start its creature at the route's start with its home off the
/// route, so the load refuses it, naming the spawn, the spline and the distance of the nearest travelled node.
/// The nodes of `four_nodes` travelled are (0, 0, 0) and (10, 0, 0).
pub fn a_routed_spawn_off_its_route_is_refused_naming_the_spawn_and_route_test() -> Nil {
  use <- owned_test.run(30_000)
  let straight = Spline2(id: 1, world_id: 51, spline_type: 0)
  let build = fn(place) {
    let routes = [route(spawn: 7, spline: 1, world: 51, speed: 5.0)]
    creature_route_book.build(
      routes:,
      places: dict.from_list([#(7, place)]),
      splines: [straight],
      nodes: four_nodes(),
    )
    |> result.map(creature_route_book.size)
  }
  assert build(#(0.0, 20.0, 0.0))
    == Error([OffRoute(spawn_id: 7, spline_id: 1, nearest: Some(20.0))])
    as "20 units from the nearest travelled node"
  assert build(#(0.0, 0.0, 0.5)) == Ok(1)
    as "within the data's own rounding it stands on the node"
  assert build(#(10.0, 0.0, 0.0)) == Ok(1) as "the last travelled node counts"
  assert build(#(-10.0, 0.0, 0.0))
    == Error([OffRoute(spawn_id: 7, spline_id: 1, nearest: Some(10.0))])
    as "the spline's first node is a control point, not travelled"
}

/// The load lists every route that is refused, not the first one only.
pub fn the_load_names_every_refused_route_test() -> Nil {
  use <- owned_test.run(30_000)
  let straight = Spline2(id: 1, world_id: 51, spline_type: 0)
  let routes = [
    route(spawn: 5, spline: 9, world: 51, speed: 5.0),
    route(spawn: 6, spline: 1, world: 51, speed: 5.0),
    route(spawn: 7, spline: 1, world: 22, speed: 5.0),
  ]
  assert creature_route_book.build(
      routes:,
      places: on_the_first_node(routes),
      splines: [straight],
      nodes: four_nodes(),
    )
    |> result.map(creature_route_book.size)
    == Error([
      NoSpline(spawn_id: 5, spline_id: 9),
      OtherWorld(spawn_id: 7, spline_id: 1, spawn_world: 22, spline_world: 51),
    ])
    as "the spawn without a spline and the one of another world, in spawn order; the usable one is no refusal"
}

/// The creature's start is worked out once, when the book is built: the route time of the node the spawn stands on.
/// `four_nodes` at 5 units a second: a pass of 2 s, the first travelled node at 0 and the last at 2 s.
pub fn the_book_holds_the_start_of_each_spawn_by_its_node_test() -> Nil {
  use <- owned_test.run(30_000)
  let straight = Spline2(id: 1, world_id: 51, spline_type: 0)
  let routes = [
    route(spawn: 7, spline: 1, world: 51, speed: 5.0),
    route(spawn: 8, spline: 1, world: 51, speed: 5.0),
  ]
  let assert Ok(book) =
    creature_route_book.build(
      routes:,
      places: dict.from_list([#(7, #(0.0, 0.0, 0.0)), #(8, #(10.0, 0.0, 0.0))]),
      splines: [straight],
      nodes: four_nodes(),
    )
    as "both spawns stand on a node"
  let key = owned_key.new_fixture_key()
  creature_route_book.put(key:, book:)
  assert creature_route_book.start_elapsed_ms(key: RouteKey(
      content: key,
      spawn_id: 7,
    ))
    == 0.0
  assert creature_route_book.start_elapsed_ms(key: RouteKey(
      content: key,
      spawn_id: 8,
    ))
    == 2000.0
}

/// The nodes of spline 1 along x whose first travelled node is the origin and whose last is `join` away from it:
/// the nodes at -10, 0, `join` and `join` + 10, at speed 5.
fn joined_by(join join: Float) -> List(Spline2Node) {
  [
    node(1, 1, 0, #(-10.0, 0.0, 0.0), 0.0, 0.0),
    node(2, 1, 1, #(0.0, 0.0, 0.0), 0.0, 0.0),
    node(3, 1, 2, #(join, 0.0, 0.0), join /. 5.0, 0.0),
    node(4, 1, 3, #(join +. 10.0, 0.0, 0.0), join /. 5.0, 0.0),
  ]
}

/// The row of spawn 7 on spline 1 in this data mode.
fn walking(mode mode: Int) -> SpawnRoute {
  SpawnRoute(..route(spawn: 7, spline: 1, world: 51, speed: 5.0), mode:)
}

/// The book of spawn 7's row in this mode over nodes whose join is this long, or its refusals.
fn built_in_mode(
  mode mode: Int,
  join join: Float,
) -> Result(creature_route_book.RouteBook, List(creature_route_book.Refusal)) {
  let routes = [walking(mode:)]
  creature_route_book.build(
    routes:,
    places: on_the_first_node(routes),
    splines: [Spline2(id: 1, world_id: 51, spline_type: 0)],
    nodes: joined_by(join:),
  )
}

/// The mode a route is walked and sent in, by the mode of its row and the join of its route (the distance from its
/// first travelled node to its last). The client holds a mode 0 or 3 route at its end, so an open one is walked
/// back and forth (modes 1 and 4) and a closed one round (modes 2 and 5); every other mode is walked as it is.
pub fn the_walked_mode_of_each_data_mode_test() -> Nil {
  use <- owned_test.run(30_000)
  let walked = fn(mode, join) {
    let assert Ok(book) = built_in_mode(mode:, join:) as "the row builds a book"
    let assert Ok(route) = creature_route_book.route(book:, spawn_id: 7)
      as "the book holds the route of spawn 7"
    creature_route.mode_of(route:).number
  }
  list.each(
    [
      #("data mode 0 with a join of 2.12 is open: back and forth", 0, 2.12, 1),
      #(
        "data mode 3 with a join of 2.12 is open: back and forth from the end",
        3,
        2.12,
        4,
      ),
      #("data mode 0 with a join of 0.84 is closed: a loop", 0, 0.84, 2),
      #(
        "data mode 3 with a join of 0.84 is closed: a backward loop",
        3,
        0.84,
        5,
      ),
      #("a join of exactly 1.0 is open for mode 0", 0, 1.0, 1),
      #("a join of exactly 1.0 is open for mode 3", 3, 1.0, 4),
      #("a join just under 1.0 is closed for mode 0", 0, 0.999, 2),
      #("a join just under 1.0 is closed for mode 3", 3, 0.999, 5),
    ],
    fn(row) {
      let #(reason, mode, join, expected) = row
      assert walked(mode, join) == expected as reason
    },
  )
  list.each([1, 2, 4, 5, 6, 7, 8], fn(mode) {
    list.each([2.12, 0.84], fn(join) {
      assert walked(mode, join) == mode
        as {
          "mode "
          <> int.to_string(mode)
          <> " with a join of "
          <> float.to_string(join)
          <> " walks its own mode"
        }
    })
  })
}

/// A row in a mode the book does not walk (9 to 15, which no spawn route of the world database uses) is refused
/// when the book is built, naming the spawn, the spline and the mode; a mode above 15 is still the sampler's refusal.
pub fn a_route_in_modes_9_to_15_is_refused_at_load_naming_the_mode_test() -> Nil {
  use <- owned_test.run(30_000)
  let refused = fn(mode) {
    built_in_mode(mode:, join: 10.0) |> result.map(creature_route_book.size)
  }
  list.each([9, 10, 11, 12, 13, 14, 15], fn(mode) {
    assert refused(mode)
      == Error([ModeNotWalked(spawn_id: 7, spline_id: 1, mode:)])
      as { "mode " <> int.to_string(mode) <> " is refused naming the mode" }
  })
  assert refused(16)
    == Error([
      Unusable(
        spawn_id: 7,
        spline_id: 1,
        refusal: creature_route.NoSuchMode(number: 16),
      ),
    ])
    as "a mode above 15 is the sampler's refusal, as before"
  list.each([0, 1, 2, 3, 4, 5, 6, 7, 8], fn(mode) {
    assert refused(mode) == Ok(1)
      as { "mode " <> int.to_string(mode) <> " is walked" }
  })
}

/// The node rows of spline 14061, each as #(id, ordinal, position), in the order of their records in the client's
/// Spline2Node.tbl, which is not the order of their ids: nodes 503572 and 434562 share the ordinal 8, and the file
/// holds 503572 first.
const spline_14061 = [
  #(434_554, 0, #(-523.360595703125, -993.5708618164062, -2744.413818359375)),
  #(434_555, 1, #(-523.465576171875, -993.4388427734375, -2745.92578125)),
  #(434_556, 2, #(-502.8088684082031, -992.192626953125, -2741.981689453125)),
  #(503_568, 2, #(-514.4539184570312, -993.0218505859375, -2746.864501953125)),
  #(434_557, 3, #(-527.0345458984375, -992.4012451171875, -2725.260498046875)),
  #(434_558, 4, #(-509.72259521484375, -991.3436279296875, -2720.01318359375)),
  #(434_559, 5, #(-528.6244506835938, -989.24853515625, -2701.780029296875)),
  #(434_560, 6, #(-510.12371826171875, -988.7295532226562, -2696.15283203125)),
  #(434_561, 7, #(-529.2439575195312, -988.0586547851562, -2688.17529296875)),
  #(503_572, 8, #(-514.7562255859375, -987.409912109375, -2689.916748046875)),
  #(434_562, 8, #(-509.5311584472656, -991.2470092773438, -2708.65087890625)),
  #(434_563, 9, #(-528.3330078125, -991.7554931640625, -2718.802490234375)),
  #(434_564, 10, #(-504.416015625, -991.8344116210938, -2727.8662109375)),
  #(503_573, 10, #(-526.4622192382812, -988.4406127929688, -2692.49169921875)),
  #(434_565, 11, #(-523.5797119140625, -993.76416015625, -2741.066650390625)),
  #(503_571, 11, #(-521.9883422851562, -989.3014526367188, -2695.8955078125)),
  #(434_566, 12, #(-523.3753051757812, -993.678955078125, -2742.74462890625)),
  #(503_570, 13, #(-521.1442260742188, -990.9560546875, -2713.9052734375)),
  #(503_569, 16, #(-518.70849609375, -992.9259033203125, -2737.486572265625)),
]

/// The position of the node `id` of `spline_14061`.
fn place_in_14061(id id: Int) -> #(Float, Float, Float) {
  let assert Ok(row) = list.find(spline_14061, fn(row) { row.0 == id })
    as "the node is of spline 14061"
  row.2
}

/// The client reads the records of the file one after another and sorts each spline's by ordinal with a stable sort,
/// so nodes of one ordinal keep the file's order (`Spline2Node.ordinal`, `0x140633380`).
pub fn nodes_of_one_ordinal_keep_the_files_order_test() -> Nil {
  use <- owned_test.run(30_000)
  let planted =
    list.map(spline_14061, fn(node) {
      let #(id, ordinal, #(x, y, z)) = node
      planted_table.row(spline2_node.schema, [
        #("ID", Integer(id)),
        #("splineId", Integer(14_061)),
        #("ordinal", Integer(ordinal)),
        #("position0", planted_table.Float(x)),
        #("position1", planted_table.Float(y)),
        #("position2", planted_table.Float(z)),
      ])
    })
  use folder <- planted_table.in_folder([
    planted_table.file(schema: spline2_node.schema, rows: planted),
  ])
  let assert Ok(tables) =
    store.read_without_digest(folder:, entries: [spline2_node.entry()])
    as "the planted rows load through the content load's own entry"
  let first = place_in_14061(id: 503_572)
  let second = place_in_14061(id: 434_562)
  let walked =
    creature_route_book.node_rows(tables:, of: fn(id) { id == 14_061 })
    |> creature_route_book.ordered_nodes
    |> list.map(fn(node) { node.position })
  assert list.filter(walked, fn(place) { place == first || place == second })
    == [first, second]
    as "the node the file holds first is walked first"
}

/// What a platform does, with the yaw of one that rides in whole degrees.
fn travel_of(travel: Result(PlatformTravel, Nil)) -> String {
  case travel {
    Ok(Rides(facing:)) -> {
      let assert True =
        float.absolute_value(facing.pitch) <. 0.01
        && float.absolute_value(facing.roll) <. 0.01
        as "a path that turns about the upright alone tips no platform"
      "rides at "
      <> int.to_string(float.round(facing.yaw *. 180.0 /. maths.pi()))
    }
    Ok(TurnsAlongItsPath) -> "turns"
    Ok(RunsOneWay) -> "runs one way"
    Error(Nil) -> "no route"
  }
}

/// A platform rides a path that comes back and keeps one facing, turned the way the path faces.
pub fn a_path_rides_when_it_comes_back_and_keeps_one_facing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let splines = spline2.all(tables)
  let nodes = spline2_node.all(tables)
  list.each(
    [
      #("the Eldan Elevator of Whitevale", 7368, 51, 6, "rides at -31"),
      #("a path whose facing turns 0.72 degrees", 16_866, 51, 6, "rides at 69"),
      #("the Protostar Tram", 7451, 51, 6, "turns"),
      #("an Exanite Door", 17_189, 1061, 0, "runs one way"),
      #("the Deadrock Ferry, which turns too", 6571, 51, 3, "turns"),
    ],
    fn(row) {
      let #(what, spline_id, world_id, mode, expected) = row
      let assert [_, first, ..] =
        creature_route_book.ordered_nodes(
          rows: list.filter(nodes, fn(node) { node.spline_id == spline_id }),
        )
        as { what <> ": the path's nodes are in the fixture" }
      let assert Ok(book) =
        creature_route_book.build(
          routes: [
            SpawnRoute(
              spawn_id: 1,
              world_id:,
              spline_id:,
              mode:,
              speed: -1.0,
              offset: #(0.0, 0.0, 0.0),
            ),
          ],
          places: dict.from_list([#(1, first.position)]),
          splines:,
          nodes:,
        )
        as { what <> ": the path is a route" }
      let found =
        travel_of(creature_route_book.platform_travel(book:, spawn_id: 1))
      assert found == expected as { what <> ": " <> string.inspect(found) }
    },
  )
}
