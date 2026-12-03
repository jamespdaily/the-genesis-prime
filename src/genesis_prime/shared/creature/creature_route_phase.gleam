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

/// The first monotonic time from `now_ms` at which a runner starting at `from` and running `speed` units a second
/// has run as far as the route's drawn place (with the offset, at the route's clock: `base_ms` and the passes
/// `cycles_at` counts) is from `from`, with that place, or none when the route is not caught within the horizon.
pub fn rejoin(
  route _route: Route,
  base_ms _base_ms: Int,
  now_ms _now_ms: Int,
  from _from: Vector,
  speed _speed: Float,
) -> Option(Rejoin) {
  None
}
