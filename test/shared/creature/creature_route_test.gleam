//// A route's walk: the sampler copied from the client's. Expected values come from these places.
//// - E: values the client's own code produced in the emulator (`support/route_client_runs`): the walk-mode
////   function `0x1407a3400` (fact `0x1407a3400`) and the sampler `0x1407a37c0` with the point function
////   `0x1407a5460` (fact `movement_command.kind_5.timing`) on a planted six-node spline.
//// - M: values a model of the decoder's reading gives (facts `0x1407a4700`, `0x1407a5230`,
////   `movement_command.kind_5.timing`): a type 1 curve's tangents and subdivision were read, not run.
//// - The rows of `the_sampler_follows_the_models_modes_pauses_and_reverse_test` are worked by hand from the
////   statement of `movement_command.kind_5.timing` (the route below: pauses 2, 0 and 3 s, legs of 10 and 20
////   units at 10 units a second, a pass of 8 s).

import genesis_prime/data/kind/spline_kind
import genesis_prime/shared/creature/creature_route.{type Route}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/route_client_runs as runs
import tools/owned_test

/// The six-node spline the client's sampler was run on: type 0 or 1, the speed and the mode.
fn planted(curve curve: Int, speed speed: Float, mode mode: Int) -> Route {
  let nodes =
    list.zip(
      list.zip(runs.planted_points, runs.planted_frame_times),
      runs.planted_delays,
    )
    |> list.map(fn(row) {
      creature_route.Node(position: row.0.0, frame_time: row.0.1, delay: row.1)
    })
  let assert Ok(route) =
    creature_route.build(
      curve: case curve {
        0 -> spline_kind.Straight
        _ -> spline_kind.Curved
      },
      nodes:,
      mode_number: mode,
      speed:,
      offset: #(0.0, 0.0, 0.0),
    )
    as "the planted spline is a route"
  route
}

fn near(a: Float, b: Float, within: Float) -> Bool {
  float.absolute_value(a -. b) <=. within
}

fn vector_near(
  a: creature_route.Vector,
  b: creature_route.Vector,
  within: Float,
) -> Bool {
  near(a.0, b.0, within) && near(a.1, b.1, within) && near(a.2, b.2, within)
}

/// The type 0 rows are E (the client ran the search over its own table); the type 1 rows are the client's search
/// over the table planted from the reading of `0x1407a4700`, so they are labelled M.
pub fn the_sampler_agrees_with_the_clients_own_run_on_the_planted_spline_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(runs.located_runs, fn(run) {
    let #(curve, speed, mode, p, node, t) = run
    let label = case curve {
      0 -> "E"
      _ -> "M"
    }
    let located = creature_route.locate(route: planted(curve, speed, mode), p:)
    assert located.node == node
      as {
        label
        <> " type "
        <> string.inspect(curve)
        <> " speed "
        <> string.inspect(speed)
        <> " mode "
        <> string.inspect(mode)
        <> " p "
        <> string.inspect(p)
        <> ": the node the client reached"
      }
    assert near(located.t, t, 0.00001)
      as {
        label
        <> " type "
        <> string.inspect(curve)
        <> " speed "
        <> string.inspect(speed)
        <> " mode "
        <> string.inspect(mode)
        <> " p "
        <> string.inspect(p)
        <> ": the curve parameter the client reached, "
        <> string.inspect(located.t)
        <> " against "
        <> string.inspect(t)
      }
  })
  // The client's point function on 64 node and parameter pairs.
  list.each(runs.point_runs, fn(run) {
    let #(curve, node, t, x, y, z) = run
    let at = creature_route.point(route: planted(curve, -1.0, 0), node:, t:)
    assert vector_near(at, #(x, y, z), 0.00001)
      as {
        "type "
        <> string.inspect(curve)
        <> " node "
        <> string.inspect(node)
        <> " t "
        <> string.inspect(t)
        <> ": the point the client drew, "
        <> string.inspect(at)
        <> " against "
        <> string.inspect(#(x, y, z))
      }
  })
}

/// A hand-worked route: nodes at x = -10 (control), 0 (pause 2 s), 10 (no pause), 30 (pause 3 s) and 40 (control),
/// frame times 0, 0, 3, 5, 5 (arrival counted from the first travelled node, earlier pauses included), at
/// 10 units a second: the walk is 0 to 2 s standing at x 0, 2 to 3 s to x 10, 3 to 5 s to x 30, 5 to 8 s standing
/// at x 30; a pass is 8 s.
fn spine(speed speed: Float, mode mode: Int) -> Route {
  let assert Ok(route) =
    creature_route.build(
      curve: spline_kind.Straight,
      nodes: [
        creature_route.Node(#(-10.0, 0.0, 0.0), 0.0, 0.0),
        creature_route.Node(#(0.0, 0.0, 0.0), 0.0, 2.0),
        creature_route.Node(#(10.0, 0.0, 0.0), 3.0, 0.0),
        creature_route.Node(#(30.0, 0.0, 0.0), 5.0, 3.0),
        creature_route.Node(#(40.0, 0.0, 0.0), 5.0, 0.0),
      ],
      mode_number: mode,
      speed:,
      offset: #(0.0, 0.0, 0.0),
    )
    as "the spine is a route"
  route
}

/// A route of `delay` seconds of pause at its first node, then a leg of 10 and one of 20 units at 10 units a second.
fn paused(delay delay: Float) -> Route {
  let assert Ok(route) =
    creature_route.build(
      curve: spline_kind.Straight,
      nodes: [
        creature_route.Node(#(-10.0, 0.0, 0.0), 0.0, 0.0),
        creature_route.Node(#(0.0, 0.0, 0.0), 0.0, delay),
        creature_route.Node(#(10.0, 0.0, 0.0), delay +. 1.0, 0.0),
        creature_route.Node(#(30.0, 0.0, 0.0), delay +. 3.0, 0.0),
        creature_route.Node(#(40.0, 0.0, 0.0), delay +. 3.0, 0.0),
      ],
      mode_number: 0,
      speed: 10.0,
      offset: #(0.0, 0.0, 0.0),
    )
    as "the paused route is a route"
  route
}

fn x_at(route route: Route, seconds seconds: Float) -> Float {
  creature_route.drawn_at(route:, elapsed_ms: float.round(seconds *. 1000.0)).0
}

/// Each row: the mode, the seconds into the route and the x the unit stands at. Worked from the statement of
/// `movement_command.kind_5.timing` and `0x1407a3400` for the spine above.
pub fn the_sampler_follows_the_models_modes_pauses_and_reverse_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      // Mode 0: stands at the first node through its pause, walks, holds the last node.
      #(0, 1.0, 0.0, "mode 0 stands at x 0 in the pause"),
      #(0, 2.5, 5.0, "mode 0 is half way along the first leg"),
      #(0, 3.0, 10.0, "mode 0 is at the middle node (no pause there)"),
      #(0, 4.0, 20.0, "mode 0 covers the second leg at the same speed"),
      #(0, 7.9, 30.0, "mode 0 stands in the last node's pause"),
      #(0, 100.0, 30.0, "mode 0 holds the last node after its end"),
      // Mode 1: each end node's pause is spent twice a turn (arriving and leaving).
      #(1, 8.0, 30.0, "mode 1 is still at the last node as the turn begins"),
      #(1, 10.9, 30.0, "mode 1 spends the last pause again leaving"),
      #(1, 12.0, 20.0, "mode 1 walks back"),
      #(1, 13.0, 10.0, "mode 1 is at the middle node going back"),
      #(
        1,
        15.0,
        0.0,
        "mode 1 is standing in the first node's pause on the way back",
      ),
      #(1, 17.0, 0.0, "mode 1 spends the first pause again on the next pass"),
      #(1, 18.5, 5.0, "mode 1 walks the first leg again"),
      // Mode 8: each end pause once a visit: leaves the first node at once.
      #(8, 0.0, 0.0, "mode 8 begins leaving the first node"),
      #(8, 1.0, 10.0, "mode 8 reaches the middle node a second later"),
      #(8, 3.0, 30.0, "mode 8 reaches the last node"),
      #(8, 5.9, 30.0, "mode 8 stands at the last node for its 3 s"),
      #(8, 8.0, 10.0, "mode 8 is back at the middle node"),
      // Reverse traversal: 3 and 5 start at the last node.
      #(3, 0.0, 30.0, "mode 3 starts in the last node's pause"),
      #(3, 5.0, 10.0, "mode 3 walks back"),
      #(3, 8.0, 0.0, "mode 3 reaches the first node"),
      #(3, 50.0, 0.0, "mode 3 holds the first node"),
      #(5, 0.0, 30.0, "mode 5 starts at the last node"),
      #(5, 5.0, 10.0, "mode 5 walks back"),
      #(
        5,
        8.0,
        0.0,
        "mode 5 ends its pass at the first node (q = 0 at p = 1, the client)",
      ),
      #(5, 8.01, 30.0, "mode 5 then loops back to the last node"),
      // Modes 4: back and forth from the end.
      #(4, 5.0, 10.0, "mode 4 begins by walking back from the end"),
    ],
    fn(row) {
      let #(mode, seconds, expected, reason) = row
      let at = x_at(route: spine(speed: 10.0, mode:), seconds:)
      assert near(at, expected, 0.001)
        as {
          reason
          <> ": "
          <> string.inspect(at)
          <> " against "
          <> string.inspect(expected)
        }
    },
  )
  // The route's second a pause of 30,000 s keeps the unit at its node for 30,000 s.
  let long = paused(delay: 30_000.0)
  assert near(x_at(route: long, seconds: 29_999.9), 0.0, 0.001)
    as "a pause of 30,000 s holds the unit"
  assert near(x_at(route: long, seconds: 30_000.5), 5.0, 0.001)
    as "then it walks"
  assert near(x_at(route: long, seconds: 30_003.0), 30.0, 0.001)
    as "and holds the end"
  // Zero-length legs: the first leg has no length but takes its share of the route's time.
  let assert Ok(flat) =
    creature_route.build(
      curve: spline_kind.Straight,
      nodes: [
        creature_route.Node(#(-10.0, 0.0, 0.0), 0.0, 0.0),
        creature_route.Node(#(0.0, 0.0, 0.0), 0.0, 0.0),
        creature_route.Node(#(0.0, 0.0, 0.0), 1.0, 0.0),
        creature_route.Node(#(10.0, 0.0, 0.0), 3.0, 0.0),
        creature_route.Node(#(20.0, 0.0, 0.0), 3.0, 0.0),
      ],
      mode_number: 0,
      speed: -1.0,
      offset: #(0.0, 0.0, 0.0),
    )
    as "a spline with a zero-length leg is a route"
  assert near(x_at(route: flat, seconds: 0.5), 0.0, 0.001)
    as "the zero-length leg holds the unit at its start"
  assert near(x_at(route: flat, seconds: 2.0), 5.0, 0.001)
    as "then the next leg walks at its share"
  // At a positive speed a leg keeps its frame-time share of the time, not its length share: with
  // speed 5 on the planted spline the second node is reached at 0.1261 of a pass (the client's run), where the
  // length share is 0.21.
  let planted = planted(0, 5.0, 0)
  let before = creature_route.locate(route: planted, p: 0.126)
  let after = creature_route.locate(route: planted, p: 0.1262)
  assert before.node == 1 && before.t >. 0.99
    as "at 0.126 of a pass the unit is just short of the second travelled node"
  assert after.node == 2 && after.t == 0.0
    as "at 0.1262 it stands in the second node's pause: the frame-time share 0.1261, not the length share 0.21"
  // The facing sign of each mode (`movement_command.kind_5.pace_and_facing`).
  assert list.map([6, 10, 7, 9, 0, 3], fn(number) {
      let assert Ok(mode) = creature_route.mode(number:)
      mode.facing
    })
    == [
      creature_route.AlwaysForward,
      creature_route.AlwaysForward,
      creature_route.AlwaysBackward,
      creature_route.AlwaysBackward,
      creature_route.ByTravel,
      creature_route.ByTravel,
    ]
    as "modes 6 and 10 always face forward, 7 and 9 always backward"
  // The walk-mode function against the client's 160 runs, modes 0 to 15 and the loops at whole positions (E).
  list.each(runs.mode_runs, fn(run) {
    let #(number, p, q, sign, ended) = run
    let assert Ok(mode) = creature_route.mode(number:)
    let walked =
      creature_route.walk_mode(mode:, p:, first_pause: 0.1, last_pause: 0.2)
    let label =
      "mode " <> int.to_string(number) <> " at p " <> float.to_string(p)
    assert near(walked.q, q, 0.000001)
      as {
        label
        <> ": q "
        <> string.inspect(walked.q)
        <> " against "
        <> string.inspect(q)
      }
    assert number >= 11 || walked.sign == sign
      as { label <> ": the travel sign " <> float.to_string(walked.sign) }
    assert walked.ended == ended
      as { label <> ": the end flag " <> string.inspect(walked.ended) }
  })
}

/// The model's type 1 points on the planted spline (the decoder's `emu_sampler.py`): speed, mode, raw
/// position p and the point. The client ran no type 1 tangent build or subdivision.
pub fn the_curve_subdivision_is_the_models_until_the_client_run_exists_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        -1.0,
        0,
        0.2,
        #(10.870398207712467, 0.06410067909700767, 0.5972499981241559),
      ),
      #(
        -1.0,
        0,
        0.45,
        #(9.241788238009828, 1.5418184496535017, 13.312684074867722),
      ),
      #(
        -1.0,
        2,
        0.6,
        #(10.656075897727476, 1.989688589732257, 20.578486645280726),
      ),
      #(
        -1.0,
        1,
        1.3,
        #(17.30734224192089, 1.3405607857526791, 22.03374245236781),
      ),
      #(
        5.0,
        0,
        0.3,
        #(10.906984571077054, 0.06808002907312632, 0.6325752281674327),
      ),
      #(
        5.0,
        0,
        0.7,
        #(21.272704725242935, 0.8202062029963434, 21.397369147930508),
      ),
      #(5.0, 2, 0.85, #(30.0, 0.0, 20.0)),
      #(
        5.0,
        8,
        0.5,
        #(12.075236435519765, 1.9138304995786566, 21.41880195052331),
      ),
      #(
        5.0,
        1,
        1.7,
        #(10.906984571077054, 0.06808002907312657, 0.632575228167435),
      ),
      #(-1.0, 0, 0.95, #(30.0, 0.0, 20.0)),
      #(
        5.0,
        3,
        0.4,
        #(11.689957376723706, 1.9401947125855568, 21.235885185445994),
      ),
      #(
        -1.0,
        8,
        1.2,
        #(12.093125313891795, 1.9125191013394356, 21.426597050366013),
      ),
    ],
    fn(row) {
      let #(speed, mode, p, expected) = row
      let route = planted(1, speed, mode)
      let located = creature_route.locate(route:, p:)
      let at = creature_route.point(route:, node: located.node, t: located.t)
      assert vector_near(at, expected, 0.001)
        as {
          "M: type 1 speed "
          <> string.inspect(speed)
          <> " mode "
          <> string.inspect(mode)
          <> " p "
          <> string.inspect(p)
          <> " is at "
          <> string.inspect(at)
          <> ", the model's "
          <> string.inspect(expected)
        }
    },
  )
}

/// The sampler walks a mode of 0, 3, 9, 10 and 11 to 15 one way, as the client does, and has a cycle for its pass; the
/// rest never end and repeat by their period. The route book refuses modes 9 to 15 and walks data modes 0 and 3 in
/// another mode (`creature_route_book_test`).
pub fn modes_9_to_15_are_walked_one_way_by_the_sampler_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(0, True),
      #(3, True),
      #(9, True),
      #(10, True),
      #(11, True),
      #(12, True),
      #(13, True),
      #(14, True),
      #(15, True),
      #(1, False),
      #(2, False),
      #(4, False),
      #(5, False),
      #(6, False),
      #(7, False),
      #(8, False),
    ],
    fn(row) {
      let #(number, one_way) = row
      let route = spine(speed: 10.0, mode: number)
      assert creature_route.is_one_way(creature_route.mode_of(route)) == one_way
        as { "mode " <> string.inspect(number) }
      assert { creature_route.cycle_ms(route) != None } == one_way
        as {
          "mode "
          <> string.inspect(number)
          <> ": a one-way route has a cycle, its pass"
        }
      assert { creature_route.period_ms(route) != None } == !one_way
        as {
          "mode "
          <> string.inspect(number)
          <> ": the others repeat by their period"
        }
    },
  )
  // A mode above 15 is no mode.
  assert creature_route.build(
      curve: spline_kind.Straight,
      nodes: [],
      mode_number: 16,
      speed: 1.0,
      offset: #(0.0, 0.0, 0.0),
    )
    == Error(creature_route.NoSuchMode(16))
  // The periods: a pass for a loop, two for a back and forth, and mode 8 spends each end pause once
  // (2 passes less the first and last pauses, 2 s and 3 s of the 8 s pass).
  assert creature_route.period_ms(spine(speed: 10.0, mode: 2)) == Some(8000.0)
  assert creature_route.period_ms(spine(speed: 10.0, mode: 1)) == Some(16_000.0)
  let assert Some(period) =
    creature_route.period_ms(spine(speed: 10.0, mode: 8))
  assert near(period, 11_000.0, 0.001)
    as "mode 8: 2 x 8 s less 2 s and 3 s is 11 s"
}

/// A creature that starts on a node starts when the walk reaches it, before the node's pause (the client's own arrival
/// at the last node is 1 less the pause's share of a pass, `movement_command.kind_5.timing`), and in a backward mode
/// the walk reaches the node when it ends its occupancy in the forward timeline. Worked on the spine: nodes at
/// 0 s (x 0, pause 2 s), 3 s (x 10) and 5 s (x 30, pause 3 s) of an 8 s pass, so a creature starting on the last node
/// during its pause starts at 5 s, not at the pass's end.
pub fn a_node_is_reached_before_its_pause_in_every_direction_test() -> Nil {
  use <- owned_test.run(30_000)
  list.each(
    [
      #(0, 1, 0.0),
      #(0, 2, 3000.0),
      #(0, 3, 5000.0),
      #(1, 3, 5000.0),
      #(2, 3, 5000.0),
      #(3, 1, 6000.0),
      #(3, 2, 5000.0),
      #(3, 3, 0.0),
      #(5, 3, 0.0),
    ],
    fn(row) {
      let #(mode, node, expected_ms) = row
      let found =
        creature_route.arrival_ms(route: spine(speed: 10.0, mode:), node:)
      assert near(found, expected_ms, 0.001)
        as {
          "mode "
          <> int.to_string(mode)
          <> " node "
          <> int.to_string(node)
          <> ": reached at "
          <> float.to_string(found)
          <> " ms, expected "
          <> float.to_string(expected_ms)
        }
    },
  )
}

/// An offset the client's 16-bit float cannot carry is no route (the server places the unit by the offset and the
/// frame sends it, so one value serves both), and an offset it can carry is kept as the bits the frame sends.
pub fn an_offset_without_a_half_float_is_refused_and_one_with_is_kept_as_bits_test() -> Nil {
  use <- owned_test.run(30_000)
  let built = fn(offset) {
    creature_route.build(
      curve: spline_kind.Straight,
      nodes: [
        creature_route.Node(#(-10.0, 0.0, 0.0), 0.0, 0.0),
        creature_route.Node(#(0.0, 0.0, 0.0), 0.0, 0.0),
        creature_route.Node(#(10.0, 0.0, 0.0), 1.0, 0.0),
        creature_route.Node(#(20.0, 0.0, 0.0), 2.0, 0.0),
      ],
      mode_number: 0,
      speed: 10.0,
      offset:,
    )
  }
  assert built(#(70_000.0, 0.0, 0.0))
    == Error(creature_route.OffsetNotAHalfFloat(#(70_000.0, 0.0, 0.0)))
    as "a component beyond the half float's range is refused"
  let assert Ok(route) = built(#(1.0, -2.0, 0.5)) as "a plain offset builds"
  assert creature_route.offset_bits(route:) == #(0x3c00, 0xc000, 0x3800)
    as "the bits are the half floats of 1, -2 and 0.5"
  assert creature_route.offset_of(route:) == #(1.0, -2.0, 0.5)
}
