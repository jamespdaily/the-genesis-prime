//// The next time a creature walking a route is within range of a place (`creature_route.next_entry`, and
//// `creature_route_phase.entry_after` in the creature's monotonic time). Expected values come from these places.
//// - The scan: `support/route_notice_support.scan` walks `creature_route.drawn_at`, the place the unit is drawn at,
////   one millisecond at a time with the distance test the creature uses (`sight.squared_distance`, inclusive). An
////   entry is a millisecond in range whose millisecond before was not; the route's first millisecond has none before it.
//// - Hand-worked rows: a straight leg of 100 at 10 units a second walks x = 0.01 * t_ms (a loop wraps one
////   millisecond after its period: the client's `p == 1.0` row of `0x1407a3400`), so a target at x = 50.255 with
////   range 10 is entered when 0.01 t >= 40.255, at 4,026 ms; targets are placed off a whole millisecond so no
////   row depends on a tie.
//// - The notice has no client rule: the range is the project's own choice (aggro range 10).

import genesis_prime/data/kind/spline_kind
import genesis_prime/shared/creature/creature_route.{type Route, type Vector}
import genesis_prime/shared/creature/creature_route_phase
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import qcheck
import support/route_notice_support as notice
import tools/owned_test

const origin = #(0.0, 0.0, 0.0)

/// A straight leg of 100 along x from the origin, no pause.
fn line() -> List(#(Vector, Float)) {
  [#(origin, 0.0), #(#(100.0, 0.0, 0.0), 0.0)]
}

fn straight(
  stops stops: List(#(Vector, Float)),
  mode mode: Int,
  speed speed: Float,
) -> Route {
  notice.route(
    curve: spline_kind.Straight,
    stops:,
    mode:,
    speed:,
    offset: origin,
  )
}

/// The entry the search finds, which must also be the scan's, so a row names the value once.
fn entry(
  route route: Route,
  from_ms from_ms: Int,
  until_ms until_ms: Int,
  target target: Vector,
  range range: Float,
) -> Option(Int) {
  let found =
    creature_route.next_entry(route:, from_ms:, until_ms:, target:, range:)
  let scanned = notice.scan(route:, from_ms:, until_ms:, target:, range:)
  assert scanned == found
    as {
      "the search and the one-millisecond scan agree for target "
      <> string.inspect(target)
      <> " from "
      <> int.to_string(from_ms)
      <> " until "
      <> int.to_string(until_ms)
      <> ": scan "
      <> string.inspect(scanned)
      <> ", search "
      <> string.inspect(found)
    }
  found
}

pub fn the_next_entry_of_a_still_player_on_a_loop_is_the_first_millisecond_in_range_test() -> Nil {
  use <- owned_test.run(60_000)
  // A loop of 10 s: x = 0.01 t. The player at x = 50.255 is reached when x >= 40.255: 4,026 ms (4,025 is 40.25).
  let route = straight(stops: line(), mode: 2, speed: 10.0)
  assert entry(
      route:,
      from_ms: 1,
      until_ms: 10_000,
      target: #(50.255, 0.0, 0.0),
      range: 10.0,
    )
    == Some(4026)
    as "a player on the line is entered at the first millisecond within 10"
  // Beside the line by 6 the range along it is 8: x >= 42.255, 4,226 ms.
  assert entry(
      route:,
      from_ms: 1,
      until_ms: 10_000,
      target: #(50.255, 0.0, 6.0),
      range: 10.0,
    )
    == Some(4226)
    as "a player beside the line is entered later, where the distance is 10"
  // Height counts (the range is in three dimensions): 8 above the line the range along it is 6, 4,426 ms.
  assert entry(
      route:,
      from_ms: 1,
      until_ms: 10_000,
      target: #(50.255, 8.0, 0.0),
      range: 10.0,
    )
    == Some(4426)
    as "the distance is in three dimensions"
  // A player 10.5 beside the line is never within 10.
  assert entry(
      route:,
      from_ms: 1,
      until_ms: 10_000,
      target: #(50.255, 0.0, 10.5),
      range: 10.0,
    )
    == None
    as "a player farther than the range from the whole route is never entered"
  // The loop repeats: the same entry a period (10,000 ms) later.
  assert entry(
      route:,
      from_ms: 4027,
      until_ms: 24_000,
      target: #(50.255, 0.0, 0.0),
      range: 10.0,
    )
    == Some(14_026)
    as "the next entry after the first is a period later"
}

/// One generated case: the route's shape, and a target made from a walked place, so entries are common.
type Drawn {
  Drawn(
    stops: List(#(Vector, Float)),
    curved: Bool,
    mode: Int,
    speed: Float,
    offset: Vector,
    sample_ms: Int,
    away: Vector,
    range: Float,
    from_ms: Int,
  )
}

fn drawn_cases() -> qcheck.Generator(Drawn) {
  let step =
    qcheck.tuple4(
      qcheck.bounded_int(from: 5, to: 30),
      qcheck.bounded_int(from: -10, to: 10),
      qcheck.bounded_int(from: -20, to: 20),
      qcheck.bounded_int(from: 0, to: 20),
    )
  let shape =
    qcheck.tuple3(
      qcheck.bounded_int(from: 0, to: 20),
      qcheck.generic_list(step, qcheck.bounded_int(from: 1, to: 3)),
      qcheck.bounded_int(from: 0, to: 1),
    )
  let motion =
    qcheck.tuple4(
      qcheck.bounded_int(from: 0, to: 8),
      qcheck.bounded_int(from: 20, to: 40),
      qcheck.bounded_int(from: -24, to: 24),
      qcheck.bounded_int(from: -24, to: 24),
    )
  let aim =
    qcheck.tuple6(
      qcheck.bounded_int(from: 0, to: 20_000),
      qcheck.bounded_int(from: -8, to: 8),
      qcheck.bounded_int(from: -3, to: 3),
      qcheck.bounded_int(from: -8, to: 8),
      qcheck.bounded_int(from: 2, to: 15),
      qcheck.bounded_int(from: 0, to: 3000),
    )
  qcheck.map(qcheck.tuple3(shape, motion, aim), fn(parts) {
    let #(
      #(first_pause, steps, curved),
      #(mode, speed, offset_x, offset_z),
      aim,
    ) = parts
    let #(sample_ms, away_x, away_y, away_z, range, from_ms) = aim
    let #(_, stops) =
      list.fold(
        steps,
        #(origin, [#(origin, int.to_float(first_pause) /. 10.0)]),
        fn(held, step) {
          let #(at, stops) = held
          let next = #(
            at.0 +. int.to_float(step.0),
            at.1 +. int.to_float(step.1),
            at.2 +. int.to_float(step.2),
          )
          #(next, list.append(stops, [#(next, int.to_float(step.3) /. 10.0)]))
        },
      )
    Drawn(
      stops:,
      curved: curved == 1,
      mode:,
      speed: int.to_float(speed),
      offset: #(
        int.to_float(offset_x) *. 0.5,
        0.0,
        int.to_float(offset_z) *. 0.5,
      ),
      sample_ms:,
      away: #(int.to_float(away_x), int.to_float(away_y), int.to_float(away_z)),
      range: int.to_float(range),
      from_ms:,
    )
  })
}

/// The route's own repeat or pass in milliseconds, at most 20,000 so a scan of it stays short.
fn window_of(route route: Route) -> Int {
  let horizon = case
    creature_route.period_ms(route:),
    creature_route.cycle_ms(route:)
  {
    Some(period), _ -> period
    None, Some(cycle) -> cycle
    None, None -> 1000.0
  }
  int.max(1, int.min(20_000, float.truncate(float.ceiling(horizon))))
}

pub fn the_next_entry_equals_a_one_millisecond_scan_of_place_at_on_generated_routes_test() -> Nil {
  use <- owned_test.run(120_000)
  use drawn <- qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(100),
    drawn_cases(),
  )
  let route =
    notice.route(
      curve: case drawn.curved {
        True -> spline_kind.Curved
        False -> spline_kind.Straight
      },
      stops: drawn.stops,
      mode: drawn.mode,
      speed: drawn.speed,
      offset: drawn.offset,
    )
  let walked = creature_route.drawn_at(route:, elapsed_ms: drawn.sample_ms)
  let target = #(
    walked.0 +. drawn.away.0,
    walked.1 +. drawn.away.1,
    walked.2 +. drawn.away.2,
  )
  let until_ms = drawn.from_ms + window_of(route:)
  let scanned =
    notice.scan(
      route:,
      from_ms: drawn.from_ms,
      until_ms:,
      target:,
      range: drawn.range,
    )
  let found =
    creature_route.next_entry(
      route:,
      from_ms: drawn.from_ms,
      until_ms:,
      target:,
      range: drawn.range,
    )
  assert found == scanned
    as {
      "the search equals the scan: scan "
      <> string.inspect(scanned)
      <> ", search "
      <> string.inspect(found)
      <> " for "
      <> string.inspect(drawn)
    }
  // The entry after the first is the scan's too.
  case scanned {
    Some(first) -> {
      let scanned_next =
        notice.scan(
          route:,
          from_ms: first + 1,
          until_ms:,
          target:,
          range: drawn.range,
        )
      assert creature_route.next_entry(
          route:,
          from_ms: first + 1,
          until_ms:,
          target:,
          range: drawn.range,
        )
        == scanned_next
        as {
          "the second entry equals the scan's for " <> string.inspect(drawn)
        }
    }
    None -> Nil
  }
  // A route with a pause of 30,000 s (the longest real pause) is checked by its interval: a scan of it would take
  // 30 million evaluations. The walk stands at x = 50 from 5,000 ms to 30,005,000 ms.
  let long =
    straight(
      stops: [
        #(origin, 0.0),
        #(#(50.0, 0.0, 0.0), 30_000.0),
        #(#(100.0, 0.0, 0.0), 0.0),
      ],
      mode: 2,
      speed: 10.0,
    )
  assert creature_route.next_entry(
      route: long,
      from_ms: 1,
      until_ms: 30_010_000,
      target: #(50.0, 0.0, 10.0),
      range: 10.0,
    )
    == Some(5000)
    as "a pause that touches the range is entered where it starts, found without a scan"
  assert creature_route.next_entry(
      route: long,
      from_ms: 5001,
      until_ms: 30_010_000,
      target: #(50.0, 0.0, 10.0),
      range: 10.0,
    )
    == None
    as "and left at its end: the rest of the period is out of range"
  assert creature_route.next_entry(
      route: long,
      from_ms: 1,
      until_ms: 30_010_000,
      target: #(62.005, 0.0, 0.0),
      range: 10.0,
    )
    == Some(30_005_201)
    as "a player the walk reaches only after the pause is entered 201 ms after it"
}

pub fn a_pause_inside_the_range_enters_at_its_start_and_one_outside_never_test() -> Nil {
  use <- owned_test.run(60_000)
  // Stops at x = 0, 50 and 100, a pause of 3 s at the middle: it arrives there at 5,000 ms and stands to 8,000 ms
  // (a period of 13 s). A player 10 beside the stop is within 10 of nothing but the stop itself.
  let route =
    straight(
      stops: [
        #(origin, 0.0),
        #(#(50.0, 0.0, 0.0), 3.0),
        #(#(100.0, 0.0, 0.0), 0.0),
      ],
      mode: 2,
      speed: 10.0,
    )
  assert creature_route.period_ms(route:) == Some(13_000.0)
    as "the pause is in the period"
  assert entry(
      route:,
      from_ms: 1,
      until_ms: 13_000,
      target: #(50.0, 0.0, 10.0),
      range: 10.0,
    )
    == Some(5000)
    as "the pause is entered at its first millisecond"
  assert entry(
      route:,
      from_ms: 5001,
      until_ms: 13_000,
      target: #(50.0, 0.0, 10.0),
      range: 10.0,
    )
    == None
    as "standing in range is no second entry, and the walk leaves it"
  assert entry(
      route:,
      from_ms: 1,
      until_ms: 13_000,
      target: #(50.0, 0.0, 10.5),
      range: 10.0,
    )
    == None
    as "a pause just outside the range never enters it"
}

pub fn back_and_forth_and_an_open_loop_enter_on_the_return_leg_and_at_the_wrap_jump_test() -> Nil {
  use <- owned_test.run(60_000)
  // Back and forth over 100 at 10 a second: x = 0.01 t out to 10,000 ms, then x = 0.01 (20,000 - t).
  let there_and_back = straight(stops: line(), mode: 1, speed: 10.0)
  let target = #(80.255, 0.0, 0.0)
  assert entry(
      route: there_and_back,
      from_ms: 1,
      until_ms: 20_000,
      target:,
      range: 10.0,
    )
    == Some(7026)
    as "going out it is entered at x = 70.26"
  assert entry(
      route: there_and_back,
      from_ms: 7027,
      until_ms: 20_000,
      target:,
      range: 10.0,
    )
    == Some(10_975)
    as "coming back it is entered again at x = 90.25, when the walk drops under 90.255"
  // An open loop (mode 2) jumps from its last node to its first: a player at the start is entered at the jump, which the
  // client's loop makes at 10,001 ms (at 10,000 its `p == 1.0` is still the last node).
  let open_loop = straight(stops: line(), mode: 2, speed: 10.0)
  assert entry(
      route: open_loop,
      from_ms: 1,
      until_ms: 20_000,
      target: #(3.255, 0.0, 0.0),
      range: 10.0,
    )
    == Some(10_001)
    as "a player at the first node is entered at the wrap jump, not on the first pass (no millisecond before 0)"
}

pub fn a_one_way_end_hold_in_range_is_no_entry_and_a_pass_under_one_second_uses_the_grid_test() -> Nil {
  use <- owned_test.run(60_000)
  // A one-way pass of 10 s over 100: the walk holds the last node from 10,000 ms, and the pass ends there
  // (`restart_due_ms`, exclusive). A player 10 beyond the end is within range only from the last node.
  let pass = straight(stops: line(), mode: 0, speed: 10.0)
  let beyond = #(110.0, 0.0, 0.0)
  assert entry(
      route: pass,
      from_ms: 1,
      until_ms: 10_000,
      target: beyond,
      range: 10.0,
    )
    == None
    as "the walk reaches the last node at the pass's end: the held node is no entry inside the horizon"
  assert entry(
      route: pass,
      from_ms: 1,
      until_ms: 10_001,
      target: beyond,
      range: 10.0,
    )
    == Some(10_000)
    as "a horizon one millisecond later holds the arrival"
  assert creature_route_phase.entry_after(
      route: pass,
      base_ms: 1000,
      cycles: 0,
      after_ms: 1000,
      target: beyond,
      range: 10.0,
    )
    == None
    as "the creature's horizon is the pass's end, restart_due_ms, exclusive"
  // A last pause of 3 s makes the pass 13 s: the arrival at 10,000 ms is inside it.
  let held =
    straight(
      stops: [#(origin, 0.0), #(#(100.0, 0.0, 0.0), 3.0)],
      mode: 0,
      speed: 10.0,
    )
  assert creature_route_phase.entry_after(
      route: held,
      base_ms: 1000,
      cycles: 0,
      after_ms: 1000,
      target: beyond,
      range: 10.0,
    )
    == Some(11_000)
    as "with a pause at the end the arrival is inside the pass, at the route's 10,000 ms from base 1,000"
  // Passes count from `cycles`: the second pass of a 10 s route that began at 11,000 enters at 11,000 + 4,026.
  let mid = #(50.255, 0.0, 0.0)
  assert creature_route_phase.entry_after(
      route: pass,
      base_ms: 1000,
      cycles: 1,
      after_ms: 11_000,
      target: mid,
      range: 10.0,
    )
    == Some(15_026)
    as "the second pass is entered from its own start"
  assert creature_route_phase.entry_after(
      route: pass,
      base_ms: 1000,
      cycles: 0,
      after_ms: 6000,
      target: mid,
      range: 10.0,
    )
    == None
    as "after the entry the rest of the pass has none, and a one-way route looks no further than its pass"
  // A pass under a second restarts once a second (`creature_route_phase.pass_ms`): the 0.5 s walk's grid is 1,000 ms.
  let quick = straight(stops: line(), mode: 0, speed: 200.0)
  assert creature_route_phase.entry_after(
      route: quick,
      base_ms: 0,
      cycles: 0,
      after_ms: 0,
      target: mid,
      range: 10.0,
    )
    == Some(202)
    as "a walk of 0.5 s is entered at x = 0.2 t >= 40.255"
  assert creature_route_phase.entry_after(
      route: quick,
      base_ms: 0,
      cycles: 0,
      after_ms: 0,
      target: beyond,
      range: 10.0,
    )
    == Some(500)
    as "the grid reaches the arrival at 500 ms, which the walk's own length (500 ms, exclusive) would not"
  // A loop looks one period ahead from the time asked: after its first entry the next is a period on.
  let loop = straight(stops: line(), mode: 2, speed: 10.0)
  assert creature_route_phase.entry_after(
      route: loop,
      base_ms: 1000,
      cycles: 0,
      after_ms: 6000,
      target: mid,
      range: 10.0,
    )
    == Some(15_026)
    as "a loop's next entry is one period ahead of its first"
}

pub fn a_player_already_in_range_at_the_search_start_is_not_returned_but_the_next_entry_is_test() -> Nil {
  use <- owned_test.run(60_000)
  let route = straight(stops: line(), mode: 2, speed: 10.0)
  let target = #(50.255, 0.0, 0.0)
  assert entry(route:, from_ms: 4026, until_ms: 24_000, target:, range: 10.0)
    == Some(4026)
    as "the entry millisecond itself is returned when the search starts at it"
  assert entry(route:, from_ms: 4027, until_ms: 24_000, target:, range: 10.0)
    == Some(14_026)
    as "one millisecond later the player is in range at the start: the next entry, a period on, is returned"
  assert entry(route:, from_ms: 5500, until_ms: 24_000, target:, range: 10.0)
    == Some(14_026)
    as "from inside the stretch the answer is the same"
  assert entry(route:, from_ms: 5500, until_ms: 14_026, target:, range: 10.0)
    == None
    as "and the horizon is exclusive"
}

fn distance_to_segment(
  place place: Vector,
  from from: Vector,
  to to: Vector,
) -> Float {
  let leg = #(to.0 -. from.0, to.1 -. from.1, to.2 -. from.2)
  let rel = #(place.0 -. from.0, place.1 -. from.1, place.2 -. from.2)
  let length_squared = leg.0 *. leg.0 +. leg.1 *. leg.1 +. leg.2 *. leg.2
  let along =
    float.min(
      1.0,
      float.max(
        0.0,
        { rel.0 *. leg.0 +. rel.1 *. leg.1 +. rel.2 *. leg.2 } /. length_squared,
      ),
    )
  let gap = #(
    rel.0 -. along *. leg.0,
    rel.1 -. along *. leg.1,
    rel.2 -. along *. leg.2,
  )
  let assert Ok(far) =
    float.square_root(gap.0 *. gap.0 +. gap.1 *. gap.1 +. gap.2 *. gap.2)
  far
}

pub fn a_curve_that_bulges_into_range_while_its_chord_stays_out_is_found_test() -> Nil {
  use <- owned_test.run(60_000)
  // Three legs of 200 turning twice at right angles: the curved middle leg bulges 35.4 units outside its chord
  // (the nodes (200,0,0) and (200,0,200)), at the place the probe `drawn_at` gives, (235.355, 0, 100.21).
  let corners = [
    #(0.0, 0.0, 0.0),
    #(200.0, 0.0, 0.0),
    #(200.0, 0.0, 200.0),
    #(0.0, 0.0, 200.0),
  ]
  let route =
    notice.route(
      curve: spline_kind.Curved,
      stops: list.map(corners, fn(corner) { #(corner, 0.0) }),
      mode: 0,
      speed: 10.0,
      offset: origin,
    )
  let target = #(235.355, 0.0, 100.21)
  let range = 10.0
  // The target is far from every chord of the nodes, so a search by the chords alone would find nothing.
  let chord_gap =
    list.window_by_2(corners)
    |> list.map(fn(leg) {
      distance_to_segment(place: target, from: leg.0, to: leg.1)
    })
    |> list.fold(1.0e9, float.min)
  assert chord_gap >. 30.0 && chord_gap >. range
    as "the target is more than the range from every straight leg between the nodes"
  let found = entry(route:, from_ms: 1, until_ms: 100_000, target:, range:)
  let assert Some(at) = found as "the walk comes within 10 of the bulge"
  let reached = creature_route.drawn_at(route:, elapsed_ms: at)
  assert notice.within(place: reached, target:, range:)
    as "the place it is drawn at on that millisecond is within range"
  assert !notice.within(
    place: creature_route.drawn_at(route:, elapsed_ms: at - 1),
    target:,
    range:,
  )
    as "and was not on the one before"
}

pub fn a_rotating_offset_that_enters_a_piece_twice_returns_the_first_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  // A curved route with an offset of 12 to the side, which turns with the heading: along the leg from node 2 to node 3
  // the drawn place swings past the target, away and back, so the leg holds two entries.
  let route =
    notice.route(
      curve: spline_kind.Curved,
      stops: [
        #(origin, 0.0),
        #(#(27.618, 0.0, 10.936), 0.0),
        #(#(-13.936, 0.0, 56.596), 0.0),
        #(#(-16.266, 0.0, 17.56), 0.0),
      ],
      mode: 0,
      speed: 10.0,
      offset: #(12.0, 0.0, 0.0),
    )
  let target = #(-3.399, 0.0, 46.869)
  let leg_start = float.truncate(creature_route.arrival_ms(route:, node: 2))
  let leg_end = float.truncate(creature_route.arrival_ms(route:, node: 3))
  let scanned_first =
    notice.scan(
      route:,
      from_ms: leg_start,
      until_ms: leg_end,
      target:,
      range: 3.0,
    )
  let assert Some(first) = scanned_first
    as "the leg holds a first entry (the oracle)"
  let scanned_second =
    notice.scan(
      route:,
      from_ms: first + 1,
      until_ms: leg_end,
      target:,
      range: 3.0,
    )
  let assert Some(second) = scanned_second
    as "and a second entry inside the same leg (the oracle)"
  assert second > first + 1 && second < leg_end
    as "the second entry is a later re-entry in the same leg"
  assert creature_route.next_entry(
      route:,
      from_ms: leg_start,
      until_ms: leg_end,
      target:,
      range: 3.0,
    )
    == Some(first)
    as "the search returns the first entry of the leg, not the second or the leg's last"
  assert creature_route.next_entry(
      route:,
      from_ms: first + 1,
      until_ms: leg_end,
      target:,
      range: 3.0,
    )
    == Some(second)
    as "and the next search the re-entry"
}

pub fn mode_8_with_its_end_pauses_has_the_entries_of_drawn_at_test() -> Nil {
  use <- owned_test.run(60_000)
  // Mode 8 spends each end pause once a visit: pauses of 2 s and 3 s over a leg of 100 at 10 a second give a period of
  // (2 - 2/15 - 3/15) * 15 s = 25 s: out 0 to 10,000 ms, stands 3 s, back to 23,000 ms, stands 2 s, and repeats.
  let route =
    straight(
      stops: [#(origin, 2.0), #(#(100.0, 0.0, 0.0), 3.0)],
      mode: 8,
      speed: 10.0,
    )
  assert creature_route.period_ms(route:) == Some(25_000.0)
    as "the period is the walk twice and each end pause once"
  // Near the first node (5 to its side: x <= 8.66): in range from the start and on the way back at x = 8.66.
  assert entry(
      route:,
      from_ms: 1,
      until_ms: 25_000,
      target: #(0.0, 0.0, 5.0),
      range: 10.0,
    )
    == Some(22_134)
    as "the first node's player is entered on the return, 100 - 0.01 (t - 13,000) <= 8.66"
  assert entry(
      route:,
      from_ms: 22_135,
      until_ms: 60_000,
      target: #(0.0, 0.0, 5.0),
      range: 10.0,
    )
    == Some(47_134)
    as "its stay through the end pause and the wrap is no entry; the next is a period after the first"
  // Near the last node: entered going out at x = 91.34, and a period later.
  assert entry(
      route:,
      from_ms: 1,
      until_ms: 25_000,
      target: #(100.0, 0.0, 5.0),
      range: 10.0,
    )
    == Some(9134)
    as "the last node's player is entered on the way out"
  assert entry(
      route:,
      from_ms: 9135,
      until_ms: 60_000,
      target: #(100.0, 0.0, 5.0),
      range: 10.0,
    )
    == Some(34_134)
    as "and again a period later: the end pause and the walk back leave and the stay is one stretch"
}
