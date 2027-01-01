//// The flight book (`genesis_prime/shared/flight/flight_book`): which client spline is the path of a route, found
//// from the places of the route's two pads. Expected values come from these places.
//// - `TaxiRoute.spline`: no client table joins TaxiRoute and Spline2. A route's path is the spline of its world
////   whose first and last travelled points, its second node and its second-last, lie nearest its two pads, the
////   WorldLocation2 rows of its two nodes.
//// - `0x1407a5ba0`: a spline of a chain needs 4 nodes.
//// - The reach of 110 from a pad to its point is the server's own number.

import genesis_prime/data/table/id.{TaxiNodeId, TaxiRouteId, WorldLocation2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spline2.{type Spline2, Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node, Spline2Node}
import genesis_prime/data/table/taxi_node
import genesis_prime/data/table/taxi_route
import genesis_prime/data/table/world_location2
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/flight/flight_book.{type FlightBook}
import gleam/list
import support/character_tables
import support/fixture_tables
import tools/owned_test

/// The client's rows the fixture holds, and the book over them.
fn client_book() -> FlightBook {
  let tables = character_tables.content_over(tables: fixture_tables.shared())
  flight_book.build(
    tables:,
    splines: spline2.all(tables),
    nodes: creature_route_book.node_rows(tables:, of: _),
  )
}

pub fn a_route_takes_the_spline_nearest_its_two_pads_test() -> Nil {
  use <- owned_test.run(30_000)
  let book = client_book()
  // Each route's path, the spline and the number of Spline2Node rows of it.
  let rows = [#(114, 10_458), #(7, 1435), #(60, 8822)]
  list.each(rows, fn(row) {
    let #(route_id, spline_id) = row
    let assert Ok(path) = flight_book.path(book:, route_id:)
      as "the route has a path"
    assert path.spline_id == spline_id as "the spline nearest its pads"
    let tables = character_tables.content_over(tables: fixture_tables.shared())
    assert list.length(path.nodes)
      == list.length(
        list.filter(spline2_node.all(tables), fn(node) {
          node.spline_id == spline_id
        }),
      )
      as "the path holds every node of its spline"
  })
}

pub fn a_route_across_worlds_needs_no_path_test() -> Nil {
  use <- owned_test.run(30_000)
  let book = client_book()
  // Route 53 goes from node 37 in World 1221 to node 38 in World 51. Route 7, inside World 51, shows the book
  // is built.
  let assert Ok(_) = flight_book.path(book:, route_id: 7)
    as "a route inside a world has its path"
  assert flight_book.path(book:, route_id: 53) == Error(Nil)
    as "a route across worlds is matched to no spline"
  assert !list.contains(book.left_out, 53)
    as "and is not a route left out for want of a path"
}

/// A place of the client's world.
type Point =
  #(Float, Float, Float)

/// The place of the pad of a TaxiNode row: its WorldLocation2 row.
fn pad(tables tables: store.Tables, node_id node_id: Int) -> Point {
  let assert Ok(node) = taxi_node.get(tables:, id: TaxiNodeId(node_id))
    as "the node has a row"
  let assert Ok(place) =
    world_location2.get(tables:, id: WorldLocation2Id(node.world_location2_id))
    as "the node has a place"
  #(place.position0, place.position1, place.position2)
}

fn moved(point: Point, by: Point) -> Point {
  #(point.0 +. by.0, point.1 +. by.1, point.2 +. by.2)
}

/// Node rows of spline 1, one at each place, in order.
fn nodes_at(places: List(Point)) -> List(Spline2Node) {
  list.index_map(places, fn(place, ordinal) {
    Spline2Node(
      id: ordinal + 1,
      spline_id: 1,
      ordinal:,
      position0: place.0,
      position1: place.1,
      position2: place.2,
      facing0: 0.0,
      facing1: 0.0,
      facing2: 0.0,
      facing3: 1.0,
      event_id: 0,
      frame_time: 0.0,
      delay: 0.0,
      fovy: 0.0,
    )
  })
}

/// Whether route 7 takes the spline planted of these places.
fn matched(
  tables tables: store.Tables,
  splines splines: List(Spline2),
  places places: List(Point),
) -> Bool {
  let book =
    flight_book.build(tables:, splines:, nodes: fn(_) { nodes_at(places) })
  case flight_book.path(book:, route_id: 7) {
    Ok(_) -> True
    Error(Nil) -> {
      assert list.contains(book.left_out, 7)
        as "a route with no spline in reach is left out by name"
      False
    }
  }
}

pub fn a_pad_109_away_counts_and_one_111_away_does_not_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let assert Ok(route) = taxi_route.get(tables:, id: TaxiRouteId(7))
    as "route 7 has a row"
  let from = pad(tables:, node_id: route.taxi_node_id_source)
  let to = pad(tables:, node_id: route.taxi_node_id_destination)
  let here = [Spline2(id: 1, world_id: 51, spline_type: 1)]
  let elsewhere = [Spline2(id: 1, world_id: 22, spline_type: 1)]
  // A spline's first and last nodes only shape the curve, so they are planted far from both pads.
  let control = moved(from, #(5000.0, 0.0, 0.0))
  let flown = fn(first_off, last_off) {
    [control, moved(from, first_off), moved(to, last_off), control]
  }
  let none = #(0.0, 0.0, 0.0)
  let rows = [
    #(
      here,
      flown(none, none),
      True,
      "a spline that starts and ends on the pads",
    ),
    #(here, flown(#(0.0, 109.0, 0.0), none), True, "the source pad 109 away"),
    #(
      here,
      flown(none, #(0.0, 109.0, 0.0)),
      True,
      "the destination pad 109 away",
    ),
    #(here, flown(#(0.0, 111.0, 0.0), none), False, "the source pad 111 away"),
    #(
      here,
      flown(none, #(0.0, 111.0, 0.0)),
      False,
      "the destination pad 111 away",
    ),
    #(here, [control, from, to], False, "a spline of 3 nodes"),
    #(elsewhere, flown(none, none), False, "a spline of another world"),
  ]
  list.each(rows, fn(row) {
    let #(splines, places, expected, why) = row
    assert matched(tables:, splines:, places:) == expected as why
  })
}
