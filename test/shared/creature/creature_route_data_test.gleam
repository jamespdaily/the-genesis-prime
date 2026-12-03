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
//// These tests read the whole files, so they are tagged `world_data` and skipped where either is missing.

import genesis_prime/data/kind/spline_kind
import genesis_prime/shared/creature/creature_route.{type Route, type Vector}
import genesis_prime/shared/creature/creature_route_book.{SpawnRoute}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/string
import support/route_world_data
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

fn spaced(a: Vector, b: Vector) -> Float {
  result.unwrap(
    float.square_root(
      { a.0 -. b.0 }
      *. { a.0 -. b.0 }
      +. { a.1 -. b.1 }
      *. { a.1 -. b.1 }
      +. { a.2 -. b.2 }
      *. { a.2 -. b.2 },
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

/// The offset is the decoder's formula on hand-made routes (M), then on every spawn of the world database: the
/// spawn starts at its node, and with its offset it stands the offset's length beside it, at the node's height.
pub fn every_spawn_starts_at_its_node_and_the_offset_is_the_decoders_formula_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(route_world_data.world_data_present())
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
    assert spaced(at, creature_route.node_place(route: unmoved, node:)) <=. 0.1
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

/// The sampled walk of a route: 64 places along each leg, the nodes and their pauses included, offset applied.
fn sampled_walk(route route: Route) -> List(Vector) {
  let legs = list.length(creature_route.travelled(route:)) - 1
  list.flat_map(steps(1, legs), fn(node) {
    list.map(steps(0, 64), fn(step) {
      creature_route.drawn(
        route:,
        located: creature_route.Located(
          node:,
          t: int.to_float(step) /. 64.0,
          walked: creature_route.Walked(q: 0.0, sign: 1.0, ended: False),
        ),
      )
    })
  })
}

/// For every route of the world database, each sampled place of the walk lies within the bound's sphere (a regression
/// of the sampler against the analytic bound), and a sphere through the nodes alone would not hold the walk of at
/// least one of them.
pub fn the_bound_contains_the_sampled_walk_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(route_world_data.world_data_present())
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
      let walk = sampled_walk(route:)
      list.each(walk, fn(place) {
        assert spaced(place, bound.centre) <=. bound.radius +. 0.001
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
          float.max(most, spaced(node, bound_centre_of_nodes(route:)))
        })
      list.any(walk, fn(place) {
        spaced(place, bound_centre_of_nodes(route:)) >. node_sphere +. 0.001
      })
    })
  assert outside_the_node_sphere != []
    as "a sphere through the nodes alone would not hold some route's curve"
}

/// The centre of the box of the travelled nodes.
fn bound_centre_of_nodes(route route: Route) -> Vector {
  creature_route.bound(route:).centre
}

/// The whole numbers from `first` to `last`, both included.
fn steps(first: Int, last: Int) -> List(Int) {
  int.range(from: first, to: last + 1, with: [], run: fn(all, number) {
    [number, ..all]
  })
  |> list.reverse
}
