//// The routes of the whole world database against the client's own splines. Expected values come from these
//// places.
//// - `spawn_spline.tsv` and `spawn.tsv` of the world database (`GENESIS_WORLD_DATA`): 3,617 spawns with a
////   route; every spawn point lies within 0.01 of a travelled node of its spline (the decoder's measure).
//// - The client's Spline2 and Spline2Node tables (the extracted `.tbl` files).
//// - The offset's formula, from the decoder's reading of `SampleSplinePointWithOffset` (fact
////   `movement_command.kind_5.offset_axes`, fairly sure, read, not run): x along (-F.z, 0, F.x), z along -F, F the
////   route's horizontal direction; the offset is the half floats a kind 5 carries. Marked M.
//// - The bound's own definition (`creature_route.bound`): the sphere around the box of the travelled nodes,
////   grown by a third of the longest leg for a curve and by the offset's length.
//// - The client's walk modes (`SplineWalkModePosition`, `0x1407a3400`): a route of mode 2 or 5 jumps from its last point
////   back to its first, so an open one (the two more than 1 unit apart) is a jump the client draws too.
//// The sweeps over every spawn read the whole files: they are tagged `world_data`, skipped where either is missing,
//// and run only with `GENESIS_WHOLE_DATA=1` (the nightly). The tests over hand-made routes and a few fixture rows run in
//// every pull request.

import genesis_prime/data/kind/spline_kind
import genesis_prime/data/table/spline2.{type Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node}
import genesis_prime/shared/creature/creature_route.{type Route, type Vector}
import genesis_prime/shared/creature/creature_route_book.{
  type SpawnRoute, RouteKey, SpawnRoute,
}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/set
import gleam/string
import support/owned_key
import support/route_notice_support as notice
import support/route_walk_support as walk
import support/route_world_data
import support/sitting_walk_support
import support/whole_data
import tools/owned_test
import unitest

fn horizontal_length(a: Vector, b: Vector) -> Float {
  result.unwrap(
    float.square_root(
      { a.0 -. b.0 } *. { a.0 -. b.0 } +. { a.2 -. b.2 } *. { a.2 -. b.2 },
    ),
    0.0,
  )
}

fn vector_near(a: Vector, b: Vector, within: Float) -> Bool {
  float.absolute_value(a.0 -. b.0) <=. within
  && float.absolute_value(a.1 -. b.1) <=. within
  && float.absolute_value(a.2 -. b.2) <=. within
}

/// A hand-made route along a direction: 4 nodes 10 units apart, straight or curved, at speed 10, mode 2.
fn along(
  curve curve: spline_kind.Kind,
  step step: Vector,
  offset offset: Vector,
) -> Route {
  let at = fn(count: Float) {
    #(step.0 *. count, step.1 *. count, step.2 *. count)
  }
  let assert Ok(route) =
    creature_route.build(
      curve:,
      nodes: [
        creature_route.Node(at(-1.0), 0.0, 0.0),
        creature_route.Node(at(0.0), 0.0, 0.0),
        creature_route.Node(at(1.0), 1.0, 0.0),
        creature_route.Node(at(2.0), 2.0, 0.0),
        creature_route.Node(at(3.0), 2.0, 0.0),
      ],
      mode_number: 2,
      speed: 10.0,
      offset:,
    )
    as "the hand-made route is a route"
  route
}

/// A hand-made route of five stops that turns at each, pausing at the third.
fn zigzag(curve curve: spline_kind.Kind, offset offset: Vector) -> Route {
  notice.route(
    curve:,
    stops: [
      #(#(0.0, 0.0, 0.0), 0.0),
      #(#(20.0, 0.0, 0.0), 0.0),
      #(#(20.0, 3.0, 20.0), 2.0),
      #(#(0.0, 3.0, 20.0), 0.0),
      #(#(0.0, 0.0, 40.0), 0.0),
    ],
    mode: 2,
    speed: 10.0,
    offset:,
  )
}

/// The routes the committed fixture's Spline2 rows make: each spline of four nodes or more, in its type's leg kind, mode 2
/// at speed 10 and with no offset, named by its id.
fn fixture_routes() -> List(#(String, Route)) {
  let #(splines, nodes): #(List(Spline2), List(Spline2Node)) =
    sitting_walk_support.fixture_rows()
  list.filter_map(splines, fn(spline) {
    creature_route.build(
      curve: spline_kind.kind_of(spline.spline_type),
      nodes: creature_route_book.ordered_nodes(
        rows: list.filter(nodes, fn(node) { node.spline_id == spline.id }),
      ),
      mode_number: 2,
      speed: 10.0,
      offset: #(0.0, 0.0, 0.0),
    )
    |> result.map(fn(route) {
      #("fixture spline " <> int.to_string(spline.id), route)
    })
  })
}

/// The bound (`creature_route.bound`: the sphere around the box of the travelled nodes, grown by a third of the longest leg
/// for a curve and by the offset's length) holds each of the 64 places sampled along each leg, the nodes and their pauses
/// included. The routes are hand-made ones of straight and curved legs, with and without an offset, and the committed
/// fixture's Spline2 rows. The evidence is the curve the decoder draws (`SampleSplinePointWithOffset`, the fact
/// `movement_command.kind_5.offset_axes`), against which the old sweep over the world database's 3,617 routes found
/// no place outside the bound.
pub fn the_bound_of_a_curved_route_contains_every_sampled_walk_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let hand_made =
    list.map(
      [
        #("a straight zigzag", spline_kind.Straight, #(0.0, 0.0, 0.0)),
        #("a curved zigzag", spline_kind.Curved, #(0.0, 0.0, 0.0)),
        #(
          "a curved zigzag with an offset",
          spline_kind.Curved,
          #(4.0, 0.0, -2.0),
        ),
      ],
      fn(row) { #(row.0, zigzag(curve: row.1, offset: row.2)) },
    )
  let fixture = fixture_routes()
  let #(splines, _): #(List(Spline2), List(Spline2Node)) =
    sitting_walk_support.fixture_rows()
  assert fixture != [] && list.length(fixture) == list.length(splines)
    as "each of the fixture's Spline2 rows makes a route: none is dropped"
  let routes = list.append(hand_made, fixture)
  list.each(routes, fn(named) {
    let #(name, route) = named
    let bound = creature_route.bound(route:)
    let places = walk.sampled_walk(route:)
    assert places != [] as { name <> " is sampled" }
    list.each(places, fn(place) {
      assert notice.spaced(place, bound.centre) <=. bound.radius +. 0.001
        as {
          name
          <> ": a place of the walk, "
          <> string.inspect(place)
          <> ", lies outside the bound"
        }
    })
  })
}

/// A sphere around the box of the travelled nodes that reaches only the farthest node, not the curve's reach, would not hold
/// the walk of the curved zigzag: some sampled place is beyond it. The expected radius is computed from the route's own nodes.
pub fn a_node_only_sphere_would_not_hold_the_walk_of_one_curved_route_test() -> Nil {
  use <- owned_test.run(60_000)
  let route = zigzag(curve: spline_kind.Curved, offset: #(0.0, 0.0, 0.0))
  let centre = creature_route.bound(route:).centre
  let nodes_only =
    list.fold(creature_route.travelled(route:), 0.0, fn(most, node) {
      float.max(most, notice.spaced(node, centre))
    })
  assert list.any(walk.sampled_walk(route:), fn(place) {
    notice.spaced(place, centre) >. nodes_only +. 0.001
  })
    as "the curve of the zigzag leaves a sphere through its nodes"
}

/// A route of data mode 0 or 3 (walked once) is built open, in mode 1 or 4, when the join of its first and last travelled
/// node is `creature_route_book.open_join` (1 unit) or more, and closed, in mode 2 or 5, when it is less: the client's
/// walk modes (`SplineWalkModePosition`, `0x1407a3400`) walk a route of mode 2 or 5 from its last point back to its
/// first, so an open one would jump. The place of a creature created on its spawn's node moves at most as far in a
/// step as the route's own continuous motion does, plus 0.001.
pub fn a_one_way_route_of_mode_0_or_3_is_open_when_its_end_is_beyond_the_join_distance_and_closed_when_not_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(0, 100.0, 1),
      #(0, 1.0, 1),
      #(0, 0.99, 2),
      #(3, 100.0, 4),
      #(3, 1.0, 4),
      #(3, 0.99, 5),
    ],
    fn(row) {
      let #(data_mode, length, expected_mode) = row
      let name =
        "mode "
        <> int.to_string(data_mode)
        <> " with an end "
        <> float.to_string(length)
        <> " from its start"
      let content =
        walk.installed(planted: [
          walk.Planted(
            ..walk.plain(spawn: 1, mode: data_mode, speed: 10.0),
            length:,
          ),
        ])
      assert creature_route.mode_of(route: walk.route_of(content:, spawn: 1)).number
        == expected_mode
        as { name <> " is built in mode " <> int.to_string(expected_mode) }
      let #(continuous, walked) =
        walk.biggest_steps(key: walk.key_of(content:, spawn: 1))
      assert continuous >. 0.0 as { name <> " moves" }
      assert walked <=. continuous +. 0.001
        as {
          name
          <> " jumps: its place moved "
          <> float.to_string(walked)
          <> " in a step, the route's own motion moves "
          <> float.to_string(continuous)
        }
    },
  )
}

/// The offset is the decoder's formula on hand-made routes (M): the unit stands the offset's shift from where the route
/// without it does.
pub fn the_offset_is_the_decoders_formula_on_hand_made_routes_test() -> Nil {
  use <- owned_test.run(60_000)
  // M: along +x, F = (1, 0, 0): r = (0, 0, 1), b = (-1, 0, 0), so offset (4, 0, -2) shifts by 4 r - 2 b.
  list.each(
    [
      #(
        "type 0 along +x",
        spline_kind.Straight,
        #(10.0, 0.0, 0.0),
        #(4.0, 0.0, -2.0),
        #(2.0, 0.0, 4.0),
      ),
      #(
        "type 1 along +x",
        spline_kind.Curved,
        #(10.0, 0.0, 0.0),
        #(4.0, 0.0, -2.0),
        #(2.0, 0.0, 4.0),
      ),
      #(
        "type 0 along +z: F = (0, 0, 1), r = (-1, 0, 0), b = (0, 0, -1)",
        spline_kind.Straight,
        #(0.0, 0.0, 10.0),
        #(4.0, 0.0, -2.0),
        #(-4.0, 0.0, 2.0),
      ),
      #(
        "a zero offset shifts nothing",
        spline_kind.Straight,
        #(10.0, 0.0, 0.0),
        #(0.0, 0.0, 0.0),
        #(0.0, 0.0, 0.0),
      ),
      #(
        "a height offset has no lasting effect",
        spline_kind.Straight,
        #(10.0, 0.0, 0.0),
        #(0.0, 3.0, 0.0),
        #(0.0, 0.0, 0.0),
      ),
      #(
        "a route straight up has no horizontal direction: no shift",
        spline_kind.Straight,
        #(0.0, 10.0, 0.0),
        #(4.0, 0.0, -2.0),
        #(0.0, 0.0, 0.0),
      ),
    ],
    fn(row) {
      let #(reason, curve, step, offset, shift) = row
      let plain = along(curve:, step:, offset: #(0.0, 0.0, 0.0))
      let moved = along(curve:, step:, offset:)
      let at = creature_route.drawn_at(route: plain, elapsed_ms: 500)
      let drawn = creature_route.drawn_at(route: moved, elapsed_ms: 500)
      let expected = #(at.0 +. shift.0, at.1 +. shift.1, at.2 +. shift.2)
      assert vector_near(drawn, expected, 0.001)
        as {
          "M: "
          <> reason
          <> ": "
          <> string.inspect(drawn)
          <> " against "
          <> string.inspect(expected)
        }
    },
  )
}

/// The offset is the decoder's formula (the hand-made routes are in `the_offset_is_the_decoders_formula_on_hand_made_routes_test`)
/// on every spawn of the world database: the spawn starts at its node, and with its offset it stands the offset's length
/// beside it, at the node's height.
pub fn every_spawn_starts_at_its_node_and_the_offset_is_the_decoders_formula_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.route_data()])
  let spawns = route_world_data.spawns()
  let routes = route_world_data.spawn_routes(spawns:)
  let tables = route_world_data.tables()
  let book = route_world_data.route_book_of(tables:, spawns:, routes:)
  let unmoved_book =
    route_world_data.route_book_of(
      tables:,
      spawns:,
      routes: list.map(routes, fn(route) {
        SpawnRoute(..route, offset: #(0.0, 0.0, 0.0))
      }),
    )
  assert creature_route_book.size(book:) == list.length(routes)
    as "every route of the file is in the book"
  list.each(routes, fn(spawn_route) {
    let assert Ok(#(_, place)) = dict.get(spawns, spawn_route.spawn_id)
      as "the spawn is in the file"
    let assert Ok(route) =
      creature_route_book.route(book:, spawn_id: spawn_route.spawn_id)
      as "the route is in the book"
    let assert Ok(unmoved) =
      creature_route_book.route(
        book: unmoved_book,
        spawn_id: spawn_route.spawn_id,
      )
      as "the route without its offset is in the book"
    let key = "spawn " <> int.to_string(spawn_route.spawn_id)
    let assert Some(node) =
      creature_route.node_at(route: unmoved, place:, within: 0.01)
      as { key <> " stands on a travelled node of its spline" }
    let start = float.round(creature_route.arrival_ms(route: unmoved, node:))
    // The start is rounded to a millisecond, which moves a unit that is walking at that moment by its
    // speed over half a millisecond.
    let at = creature_route.drawn_at(route: unmoved, elapsed_ms: start)
    let drawn = creature_route.drawn_at(route:, elapsed_ms: start)
    // The spawn lies within the data's own rounding of its node (the node was found within 0.01 above), and
    // the start, rounded to a millisecond, moves a walking unit by its speed over half a millisecond.
    // Splines 14060 and 14061 repeat an ordinal whose frame times then fall (22.0 s, then 8.6 s), so the
    // client's own arrival parameters are not in order there and the walk does not pass the spawn's node
    // at the time its arrival gives: they are the only splines allowed to miss.
    assert notice.spaced(at, creature_route.node_place(route: unmoved, node:))
      <=. 0.1
      || list.contains([14_060, 14_061], spawn_route.spline_id)
      as {
        key
        <> " starts at its node, "
        <> string.inspect(at)
        <> " against "
        <> string.inspect(place)
      }
    // The offset moves the unit sideways by its own length at the sampled height.
    assert float.absolute_value(drawn.1 -. at.1) <. 0.001
      as { key <> ": the offset keeps the sampled height" }
    let #(offset_x, _, offset_z) = creature_route.offset_of(route:)
    let length =
      result.unwrap(
        float.square_root(offset_x *. offset_x +. offset_z *. offset_z),
        0.0,
      )
    let moved = horizontal_length(drawn, at)
    assert moved <=. length +. 0.001
      && { moved >=. length -. 0.001 || moved == 0.0 }
      as {
        key
        <> ": the offset's length beside the route, "
        <> string.inspect(moved)
      }
  })
}

/// For every route of the world database, each sampled place of the walk lies within the bound's sphere (a regression
/// of the sampler against the analytic bound), and a sphere through the nodes alone would not hold the walk of at
/// least one of them.
pub fn the_bound_contains_the_sampled_walk_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.route_data()])
  let spawns = route_world_data.spawns()
  let routes = route_world_data.spawn_routes(spawns:)
  let book =
    route_world_data.route_book_of(
      tables: route_world_data.tables(),
      spawns:,
      routes:,
    )
  let outside_the_node_sphere =
    list.filter(creature_route_book.spawn_ids(book:), fn(spawn_id) {
      let assert Ok(route) = creature_route_book.route(book:, spawn_id:)
        as "the route is in the book"
      let bound = creature_route.bound(route:)
      let places = walk.sampled_walk(route:)
      list.each(places, fn(place) {
        assert notice.spaced(place, bound.centre) <=. bound.radius +. 0.001
          as {
            "spawn "
            <> int.to_string(spawn_id)
            <> ": a place of the walk, "
            <> string.inspect(place)
            <> ", lies outside the bound"
          }
      })
      let node_sphere =
        list.fold(creature_route.travelled(route:), 0.0, fn(most, node) {
          float.max(most, notice.spaced(node, bound_centre_of_nodes(route:)))
        })
      list.any(places, fn(place) {
        notice.spaced(place, bound_centre_of_nodes(route:))
        >. node_sphere +. 0.001
      })
    })
  assert outside_the_node_sphere != []
    as "a sphere through the nodes alone would not hold some route's curve"
}

/// The centre of the box of the travelled nodes.
fn bound_centre_of_nodes(route route: Route) -> Vector {
  creature_route.bound(route:).centre
}

/// How many of these spawn routes are open loops: data mode 2 or 5 with a join of 1 unit or more.
fn open_loops(
  rows rows: List(SpawnRoute),
  book book: creature_route_book.RouteBook,
) -> Int {
  list.count(rows, fn(row: SpawnRoute) {
    let assert Ok(route) =
      creature_route_book.route(book:, spawn_id: row.spawn_id)
      as "the route is in the book"
    { row.mode == 2 || row.mode == 5 } && is_open(route:)
  })
}

/// Whether the route's first and last travelled node are `creature_route_book.open_join` or more apart.
fn is_open(route route: Route) -> Bool {
  creature_route.join_of(creature_route.travelled(route:))
  >=. creature_route_book.open_join
}

/// No spawn route of data mode 0 or 3 (the routes the client walks once) jumps. Each is built in the mode the join of
/// its travelled nodes gives, written out here (open: 1 or 4, closed: 2 or 5), and the world database has 177 open
/// and 16 closed. The server's place of each, a creature created on its spawn's node and sampled over two periods,
/// moves at most as far in a step as the route's own continuous motion does over the same samples, plus 0.001. The
/// step is 10 ms, longer for a route of a long period so that none is sampled more than 2,000 times a period. The
/// samples of the route's own motion start where the creature's do, so a curved leg is measured at the same points;
/// a closed route walked as a loop has its seam (under 1 unit) in both. The open loops (data modes 2 and 5 with a
/// join of 1 unit or more) are counted, and the count is the one the route's gap states
/// (`creature_route.jumping_open_loops`).
pub fn no_one_way_spawn_route_jumps_and_the_open_loops_are_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.route_data()])
  let spawns = route_world_data.spawns()
  let routes = route_world_data.spawn_routes(spawns:)
  let book =
    route_world_data.route_book_of(
      tables: route_world_data.tables(),
      spawns:,
      routes:,
    )
  let content = owned_key.new_fixture_key()
  creature_route_book.put(key: content, book:)
  let one_way = list.filter(routes, fn(row) { row.mode == 0 || row.mode == 3 })
  assert list.length(one_way) == 193
    as "the world database has 193 spawn routes of data mode 0 or 3"
  let open_one_way =
    list.count(one_way, fn(row: SpawnRoute) {
      let assert Ok(route) =
        creature_route_book.route(book:, spawn_id: row.spawn_id)
        as "the route is in the book"
      is_open(route:)
    })
  assert open_one_way == 177
    as {
      "the world database has "
      <> int.to_string(open_one_way)
      <> " open and "
      <> int.to_string(193 - open_one_way)
      <> " closed routes of data mode 0 or 3, not 177 and 16"
    }
  list.each(one_way, fn(row) {
    let name = "spawn " <> int.to_string(row.spawn_id)
    let assert Ok(route) =
      creature_route_book.route(book:, spawn_id: row.spawn_id)
      as "the route is in the book"
    let expected_mode = case row.mode, is_open(route:) {
      0, True -> 1
      0, False -> 2
      _, True -> 4
      _, False -> 5
    }
    assert creature_route.mode_of(route:).number == expected_mode
      as {
        name
        <> " of data mode "
        <> int.to_string(row.mode)
        <> " is built in mode "
        <> int.to_string(creature_route.mode_of(route:).number)
        <> ", not "
        <> int.to_string(expected_mode)
      }
    let #(continuous, biggest) =
      walk.biggest_steps(key: RouteKey(content:, spawn_id: row.spawn_id))
    assert biggest <=. continuous +. 0.001
      as {
        name
        <> " jumps: its place moved "
        <> float.to_string(biggest)
        <> " in a step, the route's own motion moves "
        <> float.to_string(continuous)
      }
  })
  let count = open_loops(rows: routes, book:)
  assert count == creature_route.jumping_open_loops
    as {
      "the world database has "
      <> int.to_string(count)
      <> " open loops (data modes 2 and 5 with a join of 1 unit or more), the gap states "
      <> int.to_string(creature_route.jumping_open_loops)
    }
}

/// Of the platforms (entity type 11) the world database stores with a path, 76 keep one facing on a path that comes
/// back, 17 are turned by their path and 3 more run one way: counted over the client's Spline2Node rows. The 20 that
/// stand still are the count the route's gap states (`creature_route.standing_platforms`).
pub fn the_stored_platforms_that_ride_are_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.route_data()])
  let spawns = route_world_data.spawns()
  let platforms =
    route_world_data.lines_of(file: "spawn.tsv")
    |> list.filter_map(fn(fields) {
      case fields {
        [id, "11", ..] -> Ok(route_world_data.whole(id))
        _ -> Error(Nil)
      }
    })
    |> set.from_list
  let routes =
    route_world_data.spawn_routes(spawns:)
    |> list.filter(fn(route) { set.contains(platforms, route.spawn_id) })
  let book =
    route_world_data.route_book_of(
      tables: route_world_data.tables(),
      spawns:,
      routes:,
    )
  let travels =
    list.map(routes, fn(route) {
      creature_route_book.platform_travel(book:, spawn_id: route.spawn_id)
    })
  let rides = fn(travel) {
    case travel {
      Ok(creature_route_book.Rides(..)) -> True
      _ -> False
    }
  }
  assert list.length(routes) == 96 as "96 stored platforms have a path"
  assert list.count(travels, rides) == 76 as "76 of them ride"
  assert list.count(travels, fn(travel) {
      travel == Ok(creature_route_book.TurnsAlongItsPath)
    })
    == 17
    as "17 are turned by their path"
  assert list.count(travels, fn(travel) {
      travel == Ok(creature_route_book.RunsOneWay)
    })
    == 3
    as "3 more run one way"
  let standing = list.length(routes) - list.count(travels, rides)
  assert standing == creature_route.standing_platforms
    as {
      "the world database has "
      <> int.to_string(standing)
      <> " platforms with a path that stand still, the gap states "
      <> int.to_string(creature_route.standing_platforms)
    }
}
