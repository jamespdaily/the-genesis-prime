//// Where a creature that left its route catches it again (`creature_route_phase.rejoin`): the first millisecond at
//// which the runner's reach (its speed times the time) equals its distance to the place the route's clock has
//// brought the walker to. Expected values come from these places.
//// - Closed forms: a straight route walks x = rate * t, so a runner `d` behind catches it at `d / (run - rate)` and a
////   runner `d` to the side where `(run t)^2 = d^2 + (rate t)^2`; the first whole millisecond at which the reach
////   is at least the distance is the answer, so a row names the millisecond and its neighbour.
//// - The route's own clock is `creature_route_phase` (`cycles_at`, `elapsed_ms`) over `creature_route.drawn_at`, the
////   place the unit is drawn at, the offset applied.
//// - The run speed, the clock and the choice to catch the walker rather than walk to the spawn point are the
////   project's own [guess] (Jim, 2026-12-03: the client has no rule for returning to a route; its nearest-point
////   function 0x1407a3fa0 only resamples a height).

import genesis_prime/data/kind/spline_kind
import genesis_prime/data/world/start_place
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route.{type Route, type Vector}
import genesis_prime/shared/creature/creature_route_phase.{Rejoin}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import qcheck
import support/route_notice_support as notice
import support/route_walk_support as walk
import tools/owned_test

const origin = #(0.0, 0.0, 0.0)

const run = 10.0

fn straight(
  mode mode: Int,
  speed speed: Float,
  offset offset: Vector,
) -> Route {
  notice.route(
    curve: spline_kind.Straight,
    stops: notice.leg(),
    mode:,
    speed:,
    offset:,
  )
}

fn near(a a: Float, b b: Float, within within: Float) -> Bool {
  float.absolute_value(a -. b) <=. within
}

fn caught(
  route route: Route,
  base_ms base_ms: Int,
  now_ms now_ms: Int,
  from from: Vector,
) -> Option(creature_route_phase.Rejoin) {
  creature_route_phase.rejoin(route:, base_ms:, now_ms:, from:, speed: run)
}

pub fn a_runner_on_the_route_point_is_caught_at_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // Rows: the clock (base_ms, now_ms) and the mode; the runner stands where the walker is drawn.
  let rows = [#(0, 0, 2), #(-4000, 3000, 2), #(0, 2500, 1), #(0, 4000, 0)]
  list.each(rows, fn(row) {
    let #(base_ms, now_ms, mode) = row
    let route = straight(mode:, speed: 3.0, offset: origin)
    let here = notice.walker(route:, base_ms:, at_ms: now_ms)
    assert caught(route:, base_ms:, now_ms:, from: here)
      == Some(Rejoin(at_ms: now_ms, place: here))
      as {
        "a runner on the route point is caught at once: row "
        <> string.inspect(row)
      }
  })
}

pub fn a_runner_behind_a_walker_on_a_straight_route_is_caught_at_distance_over_the_speed_difference_test() -> Nil {
  use <- owned_test.run(60_000)
  // Rows: the route's speed, the distance behind, and the first millisecond at which run * t >= distance + rate * t
  // (the closed form d / (run - rate), rounded up). Route 3 at 30 behind: 30 / 7 = 4.2857 s; the millisecond before,
  // 4.285 s, is 42.85 against 42.855, short by 0.005. Rows 2 and 3: 20 / 6 and 10 / 3 are 3.3333 s, so 3,334 ms
  // (a whole-second answer would be a tie that rounding of the route's rate could break).
  let rows = [#(3.0, 30.0, 4286), #(4.0, 20.0, 3334), #(7.0, 10.0, 3334)]
  list.each(rows, fn(row) {
    let #(speed, behind, expected_ms) = row
    let route = straight(mode: 2, speed:, offset: origin)
    // The loop is 100 / speed seconds (14 s at the fastest), so no catch is past the end of the line.
    let from = #(0.0 -. behind, 0.0, 0.0)
    let found = caught(route:, base_ms: 0, now_ms: 0, from:)
    let assert Some(Rejoin(at_ms:, place:)) = found
      as { "row " <> string.inspect(row) <> " is caught" }
    assert at_ms == expected_ms
      as {
        "row "
        <> string.inspect(row)
        <> " is caught at "
        <> int.to_string(expected_ms)
        <> " ms, not "
        <> int.to_string(at_ms)
      }
    assert near(
      a: place.0,
      b: speed *. int.to_float(at_ms) /. 1000.0,
      within: 0.001,
    )
      as "the aimed place is where the walker has got to"
  })
}

pub fn a_runner_off_the_line_is_caught_where_the_walker_has_got_to_test() -> Nil {
  use <- owned_test.run(60_000)
  // 30 units to the side of the walker's start; the walker goes 3 units a second along x: (10 t)^2 = 30^2 + (3 t)^2,
  // so t = 30 / sqrt(91) = 3.1449 s and x = 9.43.
  let route = straight(mode: 2, speed: 3.0, offset: origin)
  let found = caught(route:, base_ms: 0, now_ms: 0, from: #(0.0, 0.0, 30.0))
  let assert Some(Rejoin(at_ms:, place:)) = found
    as "a runner 30 units to the side is caught"
  assert at_ms == 3145 || at_ms == 3146
    as { "caught at 3,145 or 3,146 ms, not " <> int.to_string(at_ms) }
  assert place == notice.walker(route:, base_ms: 0, at_ms:)
    as "the aimed place is the walker's place at the catch time"
  assert near(a: place.0, b: 9.435, within: 0.02)
    as "the walker has got to x = 9.43"
  assert near(
    a: notice.spaced(#(0.0, 0.0, 30.0), place),
    b: run *. int.to_float(at_ms) /. 1000.0,
    within: 0.02,
  )
    as "the runner's reach at the catch time is its distance to the place"
}

pub fn a_route_that_moves_away_faster_than_the_runner_runs_is_not_caught_before_it_turns_back_test() -> Nil {
  use <- owned_test.run(60_000)
  // A back-and-forth route (mode 1) of 100 at 12 units a second: out for 8.33 s, back for 8.33 s. The runner 5 units
  // behind the start never gains on the outward leg (12 against 10). On the way back the walker is at 200 - 12 t, the
  // runner at -5 + 10 t, so they meet at t = 205 / 22 = 9.318 s.
  let route = straight(mode: 1, speed: 12.0, offset: origin)
  let found = caught(route:, base_ms: 0, now_ms: 0, from: #(-5.0, 0.0, 0.0))
  let assert Some(Rejoin(at_ms:, place:)) = found
    as "the runner catches the walker on its way back"
  assert at_ms > 8334
    as {
      "not caught before the turn at 8,333 ms, but at " <> int.to_string(at_ms)
    }
  assert at_ms >= 9318 && at_ms <= 9320
    as {
      "caught at the meeting, 9,318 to 9,320 ms, not " <> int.to_string(at_ms)
    }
  assert near(
    a: place.0,
    b: 200.0 -. 12.0 *. int.to_float(at_ms) /. 1000.0,
    within: 0.05,
  )
    as "the aimed place is on the way back"
}

pub fn a_one_way_route_that_restarts_before_the_catch_is_caught_at_its_start_test() -> Nil {
  use <- owned_test.run(60_000)
  // A one-way route (mode 0) of 100 at 12: the pass is 8,333.3 ms, then the walker is back at the start. The runner
  // 30 units behind the start gains nothing on the pass (it ends 130 away after 83 units of running), so the catch is
  // the restart, the first millisecond of the second pass (8,334: the pass's start is rounded to 8,333, one
  // millisecond in).
  let route = straight(mode: 0, speed: 12.0, offset: origin)
  let found = caught(route:, base_ms: 0, now_ms: 0, from: #(-30.0, 0.0, 0.0))
  let assert Some(Rejoin(at_ms:, place:)) = found
    as "the runner catches the walker when it restarts"
  assert at_ms == 8334
    as { "caught at the restart, 8,334 ms, not " <> int.to_string(at_ms) }
  assert near(a: place.0, b: 0.012, within: 0.05)
    as "the aimed place is the start of the second pass"
}

pub fn no_catch_inside_the_horizon_gives_none_test() -> Nil {
  use <- owned_test.run(60_000)
  // A back-and-forth route of 100000 at 3 units a second turns after 9 hours; a runner of 0.5 never gains.
  let far = [#(origin, 0.0), #(#(100_000.0, 0.0, 0.0), 0.0)]
  let route =
    notice.route(
      curve: spline_kind.Straight,
      stops: far,
      mode: 1,
      speed: 3.0,
      offset: origin,
    )
  // The same route and start with a runner of 12 catch the walker at 30 / 9 = 3.333 s: the route is walkable.
  let assert Some(Rejoin(at_ms: control_ms, ..)) =
    creature_route_phase.rejoin(
      route:,
      base_ms: 0,
      now_ms: 0,
      from: #(-30.0, 0.0, 0.0),
      speed: 12.0,
    )
    as "a runner of 12 catches the same walker"
  assert control_ms == 3334 as "at 3,334 ms"
  assert creature_route_phase.rejoin(
      route:,
      base_ms: 0,
      now_ms: 0,
      from: #(-30.0, 0.0, 0.0),
      speed: 0.5,
    )
    == None
    as "a runner slower than the walker finds no catch"
  assert creature_route_phase.rejoin(
      route:,
      base_ms: 0,
      now_ms: 0,
      from: #(-30.0, 0.0, 0.0),
      speed: 0.0,
    )
    == None
    as "a runner that does not run finds no catch"
}

/// One generated case: a route, the clock, the start and the run speed.
type Case {
  Case(
    stops: List(#(Vector, Float)),
    curved: Bool,
    mode: Int,
    speed: Float,
    offset: Vector,
    base_ms: Int,
    now_ms: Int,
    away: Vector,
    run: Float,
  )
}

/// The numbers of a case, for the message of a failed property.
fn described(drawn: Case) -> String {
  "mode "
  <> int.to_string(drawn.mode)
  <> ", speed "
  <> float.to_string(drawn.speed)
  <> ", run "
  <> float.to_string(drawn.run)
  <> ", base "
  <> int.to_string(drawn.base_ms)
  <> " ms, now "
  <> int.to_string(drawn.now_ms)
  <> " ms, away "
  <> float.to_string(drawn.away.0)
  <> " "
  <> float.to_string(drawn.away.1)
  <> " "
  <> float.to_string(drawn.away.2)
  <> ", offset "
  <> float.to_string(drawn.offset.0)
  <> " "
  <> float.to_string(drawn.offset.1)
  <> " "
  <> float.to_string(drawn.offset.2)
  <> ", "
  <> int.to_string(list.length(drawn.stops))
  <> " stops"
}

fn cases() -> qcheck.Generator(Case) {
  let shape = notice.shapes()
  let motion =
    qcheck.tuple4(
      qcheck.bounded_int(from: 0, to: 8),
      qcheck.bounded_int(from: 2, to: 12),
      qcheck.bounded_int(from: -8, to: 8),
      qcheck.bounded_int(from: -8, to: 8),
    )
  let clock =
    qcheck.tuple3(
      qcheck.bounded_int(from: -30_000, to: 5000),
      qcheck.bounded_int(from: 0, to: 60_000),
      qcheck.bounded_int(from: 2, to: 6),
    )
  let away =
    qcheck.tuple3(
      qcheck.bounded_int(from: -40, to: 40),
      qcheck.bounded_int(from: -3, to: 3),
      qcheck.bounded_int(from: -40, to: 40),
    )
  qcheck.map(qcheck.tuple4(shape, motion, clock, away), fn(parts) {
    let #(
      #(first_pause, steps, curved),
      #(mode, speed, offset_x, offset_z),
      #(base_ms, now_ms, run),
      #(away_x, away_y, away_z),
    ) = parts
    let stops = notice.stops_of(first_pause:, steps:)
    Case(
      stops:,
      curved: curved == 1,
      mode:,
      speed: int.to_float(speed),
      offset: #(
        int.to_float(offset_x) *. 0.5,
        0.0,
        int.to_float(offset_z) *. 0.5,
      ),
      base_ms:,
      now_ms:,
      away: #(int.to_float(away_x), int.to_float(away_y), int.to_float(away_z)),
      run: int.to_float(speed + run),
    )
  })
}

pub fn the_landing_place_is_the_route_place_at_the_arrival_time_test() -> Nil {
  use <- owned_test.run(120_000)
  use drawn <- qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(100),
    cases(),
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
  let here = notice.walker(route:, base_ms: drawn.base_ms, at_ms: drawn.now_ms)
  let from = #(
    here.0 +. drawn.away.0,
    here.1 +. drawn.away.1,
    here.2 +. drawn.away.2,
  )
  let found =
    creature_route_phase.rejoin(
      route:,
      base_ms: drawn.base_ms,
      now_ms: drawn.now_ms,
      from:,
      speed: drawn.run,
    )
  case found {
    None ->
      panic as {
        "a runner 2 to 6 units a second faster than the walker, within 56 units, is caught inside 60 s: "
        <> described(drawn)
      }
    Some(Rejoin(at_ms:, place:)) -> {
      assert at_ms >= drawn.now_ms as "the catch is not before the start"
      assert place == notice.walker(route:, base_ms: drawn.base_ms, at_ms:)
        as {
          "the aimed place is the walker's at the catch: " <> described(drawn)
        }
      // The runner arrives where its reach meets the distance: within a millisecond before the catch time. The route's
      // place at that arrival is the aimed place, to the 12 units a second of a millisecond; a restart of a one-way
      // route in that millisecond is the one jump, and has no neighbour to compare to.
      let arrival =
        int.to_float(drawn.now_ms)
        +. notice.spaced(from, place)
        /. drawn.run
        *. 1000.0
      assert arrival <=. int.to_float(at_ms) +. 0.001
        as { "the runner is there by the catch time: " <> described(drawn) }
      // The first millisecond: the millisecond before, the runner's reach is short of its distance to the walker's
      // place then (not to the aimed place, which is the walker's a millisecond later).
      assert at_ms == drawn.now_ms
        || notice.spaced(
          from,
          notice.walker(route:, base_ms: drawn.base_ms, at_ms: at_ms - 1),
        )
        >. drawn.run *. int.to_float(at_ms - 1 - drawn.now_ms) /. 1000.0
        as {
          "the catch is the first millisecond the runner has got there: "
          <> described(drawn)
        }
      // The route's place at the arrival is the aimed place to the metres of a millisecond's walk. A restart of a
      // one-way route and the wrap of a loop jump the walker back in that millisecond: the catch is then the jump
      // and has no neighbour to compare to (the places a millisecond apart are far apart, over 0.05).
      let before = int.max(drawn.now_ms, at_ms - 1)
      let then = notice.walker(route:, base_ms: drawn.base_ms, at_ms: before)
      let length = case creature_route_phase.pass_ms(route:) {
        Some(pass) -> pass
        None -> option.unwrap(creature_route.period_ms(route:), 1.0e12)
      }
      let passes = fn(at_ms) {
        float.floor(int.to_float(int.max(0, at_ms - drawn.base_ms)) /. length)
      }
      // The offset is drawn in the frame of the route's heading, so a turn (a corner of the spline, the turn of a
      // back-and-forth route) moves a spawn with an offset by at most twice the offset's length in one millisecond.
      let turn = 2.0 *. notice.spaced(#(0.0, 0.0, 0.0), drawn.offset)
      assert notice.spaced(then, place) <=. 0.05 +. turn
        || passes(before) != passes(at_ms)
        as {
          "a place that jumps in the millisecond is the start of a new pass or loop, or a turn of the offset's frame: "
          <> described(drawn)
        }
      Nil
    }
  }
}

pub fn the_offset_of_the_spawn_is_kept_in_the_aimed_place_test() -> Nil {
  use <- owned_test.run(60_000)
  // The spawn's offset (4, 0, 0) is drawn beside the route: the aimed place is that of the offset walker, and a
  // runner standing on the offset place is caught at once there.
  let offset = #(4.0, 0.0, 0.0)
  let route = straight(mode: 2, speed: 3.0, offset:)
  let found = caught(route:, base_ms: 0, now_ms: 2000, from: #(-14.0, 0.0, 0.0))
  let assert Some(Rejoin(at_ms:, place:)) = found
    as "a runner behind the offset walker catches it"
  assert place == creature_route.drawn_at(route:, elapsed_ms: at_ms)
    as "the aimed place is the drawn place"
  // The offset is drawn in the route's own frame (turned with its heading, `creature_route.drawn`): along a route of x
  // it lies in z, so the walker is at (3 t, 0, 4) or (3 t, 0, -4) and the catch is the root of
  // (10 tau)^2 = (14 + 6 + 3 tau)^2 + 4^2 for the runner at x = -14 after the 2 s: 91 tau^2 - 120 tau - 416 = 0,
  // tau = 2.897 s, so 4,897 ms.
  assert near(
    a: place.0,
    b: 3.0 *. int.to_float(at_ms) /. 1000.0,
    within: 0.001,
  )
    as "the walker is on the line of the route"
  assert near(a: float.absolute_value(place.2), b: 4.0, within: 0.001)
    as "the offset of 4 is in the place, beside the line"
  assert at_ms == 4897
    as { "caught 2.9 s after the start, not at " <> int.to_string(at_ms) }
  let here = notice.walker(route:, base_ms: 0, at_ms: 2000)
  assert near(a: here.0, b: 6.0, within: 0.001)
    as "the walker is at x = 6 at 2 s"
  assert caught(route:, base_ms: 0, now_ms: 2000, from: here)
    == Some(Rejoin(at_ms: 2000, place: here))
    as "a runner on the offset place is caught at once"
}

pub fn the_cycle_count_of_a_one_way_route_is_taken_at_the_arrival_time_test() -> Nil {
  use <- owned_test.run(60_000)
  // A one-way route of 100 at 12 (pass 8,333 ms), base 0: at 8 s the walker is at x = 96, 4 units from its end, and
  // the runner stands at x = 30. It does not reach the walker on this pass. After the restart at 8,334 ms the walker
  // comes back from x = 0 toward it: they meet at 1.21 s into the second pass (x = 14.5). So the catch is in pass 1
  // and its place is early in that pass, not the end of the pass at the strike.
  let route = straight(mode: 0, speed: 12.0, offset: origin)
  let from = #(30.0, 0.0, 0.0)
  let found = caught(route:, base_ms: 0, now_ms: 8000, from:)
  let assert Some(Rejoin(at_ms:, place:)) = found
    as "the runner catches the walker"
  let at_strike =
    creature_route_phase.cycles_at(route:, base_ms: 0, now_ms: 8000)
  let at_catch =
    creature_route_phase.cycles_at(route:, base_ms: 0, now_ms: at_ms)
  assert at_strike == 0 as "the strike is in the first pass"
  assert at_catch == 1
    as { "the catch is in the second pass: " <> int.to_string(at_ms) <> " ms" }
  assert place.0 <. 20.0 && place.0 >. 10.0
    as "the aimed place is early in the second pass, not by the end of the first"
}

pub fn a_run_that_would_arrive_just_before_the_aimed_time_is_slowed_to_arrive_on_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // The runner is 30 units to the side of the start of a plain route of 100 at 10 a second (a pass of 10,000 ms),
  // 3,000 ms from it at run speed 10. Rows: the route's mode (2 loops forward and jumps from its end to its start,
  // 0 restarts one way), the slack in ms between the clock's jump at 10,000 and a run that sets out at
  // 10,000 - 3,000 - slack, and the first ms the walker is back at the start. A run that arrives before the jump
  // would place the walker at the end of the old pass, 100 units from the aimed place (review of the route-return
  // pull request, finding 1).
  let rows = [
    #(2, 2, 10_001),
    #(2, 3, 10_001),
    #(2, 4, 10_001),
    #(0, 2, 10_000),
    #(0, 3, 10_000),
    #(0, 5, 10_000),
  ]
  let content = walk.installed([walk.plain(spawn: 1, mode: 2, speed: 10.0)])
  let zero = walk.installed([walk.plain(spawn: 1, mode: 0, speed: 10.0)])
  list.each(rows, fn(row) {
    let #(mode, slack, aimed_ms) = row
    let key =
      walk.key_of(
        content: case mode {
          2 -> content
          _ -> zero
        },
        spawn: 1,
      )
    let from = start_place.moved(walk.at(0.0), 0.0, 0.0, 30.0)
    let now_ms = 10_000 - 3000 - slack
    let assert Some(creature_path.Rejoining(place:, at_ms:, speed:)) =
      creature_path.rejoining(
        key:,
        home: walk.at(0.0),
        base_ms: 0,
        from:,
        speed: run,
        now_ms:,
      )
      as { "row " <> string.inspect(row) <> " is caught" }
    assert at_ms == aimed_ms
      as {
        "row "
        <> string.inspect(row)
        <> " is aimed at "
        <> int.to_string(aimed_ms)
      }
    let run_ms =
      float.ceiling(
        notice.spaced(#(0.0, 0.0, 30.0), #(
          start_place.x(place),
          start_place.y(place),
          start_place.z(place),
        ))
        /. speed
        *. 1000.0,
      )
    assert now_ms + float.round(run_ms) >= at_ms
      as {
        "row "
        <> string.inspect(row)
        <> " arrives at "
        <> int.to_string(now_ms + float.round(run_ms))
        <> " ms, before the aimed time "
        <> int.to_string(at_ms)
      }
  })
}
