//// What the tests of a patroller's notice share: a route built from stops, and the one-millisecond scan of
//// `drawn_at` that the search for the next entry is checked against, and the place the route's clock has brought a
//// walker to.

import genesis_prime/data/kind/spline_kind.{type Kind}
import genesis_prime/shared/creature/creature_route.{type Route, type Vector}
import genesis_prime/shared/creature/creature_route_phase
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// A route through these stops, each a place and the seconds the walk pauses there, at `speed` units a second
/// (nodes 0 and n+1 only shape the spline: the first and last stops mirrored; a frame time is the arrival at an
/// even 10 units a second with the pauses before the node counted in, which a positive speed rescales).
pub fn route(
  curve curve: Kind,
  stops stops: List(#(Vector, Float)),
  mode mode: Int,
  speed speed: Float,
  offset offset: Vector,
) -> Route {
  let places = list.map(stops, fn(stop) { stop.0 })
  let assert [first, second, ..] = places
  let assert [last, before, ..] = list.reverse(places)
  let first_control = #(
    first.0 *. 2.0 -. second.0,
    first.1 *. 2.0 -. second.1,
    first.2 *. 2.0 -. second.2,
  )
  let last_control = #(
    last.0 *. 2.0 -. before.0,
    last.1 *. 2.0 -. before.1,
    last.2 *. 2.0 -. before.2,
  )
  let #(travelled, _, _, _) =
    list.fold(stops, #([], first, 0.0, 0.0), fn(held, stop) {
      let #(made, previous, travelled, paused) = held
      let travelled = travelled +. spaced(previous, stop.0) /. 10.0
      let node =
        creature_route.Node(
          position: stop.0,
          frame_time: travelled +. paused,
          delay: stop.1,
        )
      #([node, ..made], stop.0, travelled, paused +. stop.1)
    })
  let travelled = list.reverse(travelled)
  let assert [_, ..] = travelled
  let end_time = case list.last(travelled) {
    Ok(node) -> node.frame_time +. 1.0
    Error(Nil) -> 1.0
  }
  let nodes = [
    creature_route.Node(position: first_control, frame_time: 0.0, delay: 0.0),
    ..list.append(travelled, [
      creature_route.Node(
        position: last_control,
        frame_time: end_time,
        delay: 0.0,
      ),
    ])
  ]
  let assert Ok(route) =
    creature_route.build(curve:, nodes:, mode_number: mode, speed:, offset:)
    as "the stops are a route"
  route
}

/// The distance between two places, in three dimensions.
pub fn spaced(a: Vector, b: Vector) -> Float {
  let assert Ok(length) =
    float.square_root(
      { a.0 -. b.0 }
      *. { a.0 -. b.0 }
      +. { a.1 -. b.1 }
      *. { a.1 -. b.1 }
      +. { a.2 -. b.2 }
      *. { a.2 -. b.2 },
    )
  length
}

/// Whether a place is within `range` of the target: the squared distance, inclusive, as the creature's own
/// check reads it.
pub fn within(
  place place: Vector,
  target target: Vector,
  range range: Float,
) -> Bool {
  let dx = place.0 -. target.0
  let dy = place.1 -. target.1
  let dz = place.2 -. target.2
  dx *. dx +. dy *. dy +. dz *. dz <=. range *. range
}

/// Whether the route's drawn place at this elapsed millisecond is within range of the target.
pub fn in_range_at(
  route route: Route,
  at_ms at_ms: Int,
  target target: Vector,
  range range: Float,
) -> Bool {
  within(
    place: creature_route.drawn_at(route:, elapsed_ms: at_ms),
    target:,
    range:,
  )
}

/// The expected entry by the scan: the first whole millisecond from `from_ms` and before `until_ms` at which the
/// route is in range and was not the millisecond before (the first millisecond of the route has none before it).
pub fn scan(
  route route: Route,
  from_ms from_ms: Int,
  until_ms until_ms: Int,
  target target: Vector,
  range range: Float,
) -> Option(Int) {
  scan_from(route:, at_ms: int.max(0, from_ms), until_ms:, target:, range:)
}

fn scan_from(
  route route: Route,
  at_ms at_ms: Int,
  until_ms until_ms: Int,
  target target: Vector,
  range range: Float,
) -> Option(Int) {
  use <- bool.guard(at_ms >= until_ms, None)
  case
    at_ms > 0
    && in_range_at(route:, at_ms:, target:, range:)
    && !in_range_at(route:, at_ms: at_ms - 1, target:, range:)
  {
    True -> Some(at_ms)
    False -> scan_from(route:, at_ms: at_ms + 1, until_ms:, target:, range:)
  }
}

/// The place the route's clock has brought the walker to at monotonic time `at_ms`: the drawn place at the elapsed
/// time of the pass `cycles_at` counts there (the offset applied).
pub fn walker(
  route route: Route,
  base_ms base_ms: Int,
  at_ms at_ms: Int,
) -> Vector {
  let cycles = creature_route_phase.cycles_at(route:, base_ms:, now_ms: at_ms)
  creature_route.drawn_at(
    route:,
    elapsed_ms: creature_route_phase.elapsed_ms(
      route:,
      base_ms:,
      cycles:,
      now_ms: at_ms,
    ),
  )
}
