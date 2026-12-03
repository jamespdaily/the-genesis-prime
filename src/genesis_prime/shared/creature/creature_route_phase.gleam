//// Where in its route a creature is, as numbers of the map's clock: the route's own elapsed time of a
//// creature that walks it, the time offset a kind 5 carries, and the one-way restart. The client walks a
//// unit from one command (`movement_command.kind_5.timing`), so the server keeps no position: a
//// `Routed` path holds `base_ms` and `cycles`, and every place and every frame is computed from them.
////
//// ```
//// created at now ─▶ created(route, start_elapsed, clock_origin, now) ─▶ #(base_ms, cycles)
//// a frame at now ─▶ time_offset(route, base_ms, cycles, now) ─▶ the 32-bit ms of the kind 5
//// a one-way route's timer ─▶ restarted(route, base_ms, cycles, handled) ─▶ cycles, due_ms ─▶ the next deadline
//// ```
////
//// - **`base_ms`** is the monotonic time at which the route's own elapsed time was 0 for cycle 0. It can lie
////   before the map clock's origin: a creature whose spawn is at an interior node starts there, so its
////   route time at the origin is that node's arrival.
//// - **A loop or back-and-forth route** repeats by itself (the sampler wraps): `cycles` is 0, `started_ms` is
////   `base_ms` and the wire offset is the elapsed time reduced by the period, in floating point from the
////   exact integer elapsed time, so it does not drift with uptime (a period is not a whole millisecond
////   in 3,601 of 3,617 routes). The client keeps the offset and its own clock from there.
//// - **A one-way route** ends and the client holds its last node, so the server restarts it from its start
////   with one timer (the decision for 193 spawns): each pass is `cycle'` = the pass or 1 second, whichever
////   is longer, `cycles` counts the passes, `started_ms` is rounded once from that count (no rounding
////   accumulates), and the wire offset is the elapsed time in the pass, capped at `cycle'` (any
////   offset from the pass's length is the held end node).

import genesis_prime/shared/creature/creature_route.{type Route, type Vector}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// The shortest pass of a one-way route that restarts: a pass under a second restarts once a second.
const shortest_pass_ms = 1000.0

/// The length in milliseconds of one pass of a one-way route as the restart counts it (at least a
/// second), or none for a route that repeats by itself.
pub fn pass_ms(route route: Route) -> Option(Float) {
  case creature_route.cycle_ms(route:) {
    Some(cycle) -> Some(float.max(cycle, shortest_pass_ms))
    None -> None
  }
}

/// The monotonic time the current pass began at: `base_ms` plus the passes done, each `pass_ms` long,
/// rounded once from the count. `base_ms` for a route that repeats by itself.
pub fn started_ms(
  route route: Route,
  base_ms base_ms: Int,
  cycles cycles: Int,
) -> Int {
  case pass_ms(route:) {
    Some(pass) -> base_ms + float.round(int.to_float(cycles) *. pass)
    None -> base_ms
  }
}

/// The route's own elapsed time at `now_ms`, from `started_ms`, 0 before it begins.
pub fn elapsed_ms(
  route route: Route,
  base_ms base_ms: Int,
  cycles cycles: Int,
  now_ms now_ms: Int,
) -> Int {
  int.max(0, now_ms - started_ms(route:, base_ms:, cycles:))
}

/// The `base_ms` and `cycles` of a creature that starts at monotonic time `now_ms` standing at the
/// spawn's node, which the route's timeline reaches `start_elapsed_ms` after its start: the route's
/// time at the map clock's origin is that, so the creature is where a continuous run of the map would
/// put it (the same after an idle retirement, a kill and a crash). A one-way route's passes done by
/// `now_ms` are counted. A spawn on the terminal node of a one-way route (its start elapsed time is a whole
/// pass) would restart at once, so it starts at the route's start instead.
pub fn created(
  route route: Route,
  start_elapsed_ms start_elapsed_ms: Float,
  clock_origin_ms clock_origin_ms: Int,
  now_ms now_ms: Int,
) -> #(Int, Int) {
  let base_ms = base_ms_of(route:, start_elapsed_ms:, clock_origin_ms:)
  #(base_ms, cycles_at(route:, base_ms:, now_ms:))
}

fn base_ms_of(
  route route: Route,
  start_elapsed_ms start_elapsed_ms: Float,
  clock_origin_ms clock_origin_ms: Int,
) -> Int {
  // Half a millisecond under the pass covers the rounding of the last node's arrival time.
  let start = case creature_route.cycle_ms(route:) {
    Some(cycle) if start_elapsed_ms >=. cycle -. 0.5 -> 0.0
    Some(_) | None -> start_elapsed_ms
  }
  clock_origin_ms - float.round(start)
}

/// The passes of a one-way route done by monotonic time `now_ms` when its walk started at `base_ms` (0 for a route
/// that repeats by itself).
pub fn cycles_at(
  route route: Route,
  base_ms base_ms: Int,
  now_ms now_ms: Int,
) -> Int {
  case pass_ms(route:) {
    None -> 0
    Some(pass) ->
      float.truncate(float.floor(
        int.to_float(int.max(0, now_ms - base_ms)) /. pass,
      ))
  }
}

/// The 32-bit time offset a kind 5 sent at `now_ms` carries, so the client's own clock, which counts
/// the time since the command from 0, puts the unit where the server's `place_at` does: the elapsed time
/// of a pass, capped at the pass of a one-way route (its held end), the elapsed time reduced by the period
/// for a route that repeats by itself, rounded once.
pub fn time_offset(
  route route: Route,
  base_ms base_ms: Int,
  cycles cycles: Int,
  now_ms now_ms: Int,
) -> Int {
  let elapsed = elapsed_ms(route:, base_ms:, cycles:, now_ms:)
  case pass_ms(route:), creature_route.period_ms(route:) {
    Some(pass), _ -> int.min(elapsed, float.truncate(float.ceiling(pass)))
    None, Some(period) -> {
      let whole = int.to_float(elapsed)
      float.round(whole -. float.floor(whole /. period) *. period)
    }
    None, None -> elapsed
  }
}

/// The monotonic time a one-way route's current pass ends at, when its restart is due, or none for a route
/// that repeats by itself.
pub fn restart_due_ms(
  route route: Route,
  base_ms base_ms: Int,
  cycles cycles: Int,
) -> Option(Int) {
  case pass_ms(route:) {
    Some(pass) ->
      Some(
        started_ms(route:, base_ms:, cycles:)
        + float.truncate(float.ceiling(pass)),
      )
    None -> None
  }
}

/// The passes done after the restart handled at `handled_ms`, which may fire late and by several passes:
/// the passes counted so far plus the whole passes since the current one began, at least one, so the
/// next deadline is after `handled_ms`.
pub fn restarted(
  route route: Route,
  base_ms base_ms: Int,
  cycles cycles: Int,
  handled_ms handled_ms: Int,
) -> Int {
  case pass_ms(route:) {
    None -> cycles
    Some(pass) -> {
      let since =
        int.to_float(handled_ms - started_ms(route:, base_ms:, cycles:))
      cycles + int.max(1, float.truncate(float.floor(since /. pass)))
    }
  }
}

/// The first monotonic time after `after_ms` at which a creature walking the route (started at `base_ms`, `cycles`
/// passes done) is within `range` of `target` having been farther the millisecond before, looking one period
/// ahead of a route that repeats by itself and to the end of the pass (`restart_due_ms`, exclusive) of a one-way
/// route; none when there is none.
pub fn entry_after(
  route route: Route,
  base_ms base_ms: Int,
  cycles cycles: Int,
  after_ms after_ms: Int,
  target target: Vector,
  range range: Float,
) -> Option(Int) {
  let started = started_ms(route:, base_ms:, cycles:)
  let from = elapsed_ms(route:, base_ms:, cycles:, now_ms: after_ms) + 1
  let until = case restart_due_ms(route:, base_ms:, cycles:) {
    Some(due) -> Some(due - started)
    None ->
      option.map(creature_route.period_ms(route:), fn(period) {
        from + float.truncate(float.ceiling(period)) + 1
      })
  }
  case until {
    Some(until) ->
      creature_route.next_entry(
        route:,
        from_ms: from,
        until_ms: until,
        target:,
        range:,
      )
      |> option.map(fn(entry) { started + entry })
    None -> None
  }
}

/// Where and when a runner that left the route catches it again: the monotonic time and the route's drawn place
/// at it.
pub type Rejoin {
  Rejoin(at_ms: Int, place: Vector)
}

/// How far ahead of the strike a catch is looked for, in milliseconds: a route not caught in a minute is given up.
const rejoin_horizon_ms = 60_000

/// The step of the catch search in milliseconds. A catch is a crossing of the runner's reach over its distance to
/// the walker; one millisecond is found by bisecting inside the step that holds the crossing. The walker and the
/// runner each move under 60 units a second, so a window of reach above distance shorter than a step (3 units of
/// either one's move) only arises at a grazing pass, which the next step finds or the fallback covers.
const rejoin_step_ms = 50

/// The first monotonic time from `now_ms` at which a runner starting at `from` and running `speed` units a second
/// has run as far as the route's drawn place (with the offset, at the route's clock: `base_ms` and the passes
/// `cycles_at` counts) is from `from`, with that place, or none when the route is not caught within the horizon.
/// The search looks at every restart of a one-way route and wrap of a loop (where the place jumps back) and steps
/// between them.
pub fn rejoin(
  route route: Route,
  base_ms base_ms: Int,
  now_ms now_ms: Int,
  from from: Vector,
  speed speed: Float,
) -> Option(Rejoin) {
  let place_at = fn(at_ms) {
    let cycles = cycles_at(route:, base_ms:, now_ms: at_ms)
    creature_route.drawn_at(
      route:,
      elapsed_ms: elapsed_ms(route:, base_ms:, cycles:, now_ms: at_ms),
    )
  }
  let caught = fn(at_ms) {
    creature_route.distance(from, place_at(at_ms))
    <=. speed *. int.to_float(at_ms - now_ms) /. 1000.0
  }
  let end_ms = now_ms + rejoin_horizon_ms
  let starts = [now_ms, ..restarts_between(route:, base_ms:, now_ms:, end_ms:)]
  let lasts =
    list.append(list.map(list.drop(starts, 1), int.subtract(_, 1)), [end_ms])
  list.zip(starts, lasts)
  |> list.find_map(fn(segment) {
    case first_caught(caught:, from_ms: segment.0, last_ms: segment.1) {
      Some(at_ms) -> Ok(Rejoin(at_ms:, place: place_at(at_ms)))
      None -> Error(Nil)
    }
  })
  |> option.from_result
}

/// The first monotonic times after `now_ms` and up to `end_ms` at which the route's walk begins another pass (a
/// one-way route restarts, a loop wraps: the place jumps there), in order: every `pass_ms` (the first
/// millisecond `cycles_at` counts a new pass) or `period_ms` from `base_ms`; none for a route with neither.
fn restarts_between(
  route route: Route,
  base_ms base_ms: Int,
  now_ms now_ms: Int,
  end_ms end_ms: Int,
) -> List(Int) {
  let length = case pass_ms(route:) {
    Some(pass) -> Some(pass)
    None -> creature_route.period_ms(route:)
  }
  case length {
    Some(pass) if pass >. 0.0 ->
      restarts_from(
        base_ms:,
        pass:,
        cycles: float.truncate(float.floor(
          int.to_float(int.max(0, now_ms - base_ms)) /. pass,
        ))
          + 1,
        end_ms:,
      )
    Some(_) | None -> []
  }
}

fn restarts_from(
  base_ms base_ms: Int,
  pass pass: Float,
  cycles cycles: Int,
  end_ms end_ms: Int,
) -> List(Int) {
  let at_ms =
    base_ms + float.truncate(float.ceiling(int.to_float(cycles) *. pass))
  case at_ms <= end_ms {
    True -> [
      at_ms,
      ..restarts_from(base_ms:, pass:, cycles: cycles + 1, end_ms:)
    ]
    False -> []
  }
}

/// The first millisecond from `from_ms` to `last_ms` that `caught` holds at, by steps and a bisection of the step.
fn first_caught(
  caught caught: fn(Int) -> Bool,
  from_ms from_ms: Int,
  last_ms last_ms: Int,
) -> Option(Int) {
  case caught(from_ms) {
    True -> Some(from_ms)
    False -> step_to_catch(caught:, missed_ms: from_ms, last_ms:)
  }
}

fn step_to_catch(
  caught caught: fn(Int) -> Bool,
  missed_ms missed_ms: Int,
  last_ms last_ms: Int,
) -> Option(Int) {
  case missed_ms >= last_ms {
    True -> None
    False -> {
      let next = int.min(missed_ms + rejoin_step_ms, last_ms)
      case caught(next) {
        True -> Some(bisect(caught:, missed_ms:, caught_ms: next))
        False -> step_to_catch(caught:, missed_ms: next, last_ms:)
      }
    }
  }
}

/// The millisecond after `missed_ms` and up to `caught_ms` at which `caught` first holds, assuming one crossing.
fn bisect(
  caught caught: fn(Int) -> Bool,
  missed_ms missed_ms: Int,
  caught_ms caught_ms: Int,
) -> Int {
  case caught_ms - missed_ms <= 1 {
    True -> caught_ms
    False -> {
      let middle = missed_ms + { caught_ms - missed_ms } / 2
      case caught(middle) {
        True -> bisect(caught:, missed_ms:, caught_ms: middle)
        False -> bisect(caught:, missed_ms: middle, caught_ms:)
      }
    }
  }
}
