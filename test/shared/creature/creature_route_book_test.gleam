//// The route book: which spawn rows make a route and in what order a spline's nodes run. Expected values
//// come from these places.
//// - The client's load of splines (`LoadWorldSplines`, `0x140633380`, fact `Spline2Node.ordinal`): nodes are
////   sorted by ordinal as an unsigned number, ties keep the table's order, gaps and ids do not matter, and
////   nodes of a spline that has no Spline2 row are left out.
//// - The sampler's own refusals (`0x1407a4700`: fewer than 4 nodes; `0x1407a4ce0`: a rate of 0 never moves
////   the unit) and the world of a spline (Spline2.worldId).
//// Each row names the spawn and the spline it refuses.

import genesis_prime/data/table/spline2.{Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node, Spline2Node}
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book.{
  type SpawnRoute, NoSpline, OffRoute, OtherWorld, RouteKey, SpawnRoute,
  Unusable,
}
import gleam/dict
import gleam/list
import gleam/option.{Some}
import gleam/result
import support/owned_key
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
  [
    node(1, 1, 0, #(-10.0, 0.0, 0.0), 0.0, 0.0),
    node(2, 1, 1, #(0.0, 0.0, 0.0), 0.0, 0.0),
    node(3, 1, 2, #(10.0, 0.0, 0.0), 2.0, 0.0),
    node(4, 1, 3, #(20.0, 0.0, 0.0), 2.0, 0.0),
  ]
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
