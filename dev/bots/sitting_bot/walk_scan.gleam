//// The pure reading of walks that the sitting bot's checks 3, 4, 10 and 12b share. A walk is a function from the
//// milliseconds since a start to a place. A scan reads one walk's steps (checks 3, 4, 10 and 12b) and its retrace
//// about the middle of the scan (check 4); a pair gap reads the distance between two walks at equal times (checks 10
//// and 12b). No function here holds a process or a table: the walk's places come from the caller.

import bots/sitting_bot/cast_checks.{type Verdict, Fail, Pass}
import genesis_prime/shared/creature/creature_route.{type Vector}
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// The milliseconds between two places of a scan. This tool's own guess.
pub const scan_step_ms = 100

/// The units a step may be over what the unit travels in it before a check says it jumps. This tool's own guess:
/// the client's own drawing of a route has no step of a size near it.
pub const jump_margin = 0.5

/// The biggest gap between where the outward pass of a back-and-forth walk stood and where the return pass stands
/// at the same distance on the other side of the far turn that check 4 passes, in units. This tool's own guess.
pub const allowed_retrace = 0.5

/// The units the gap of a pair may be from the expected gap, at every step of its scan, before check 10 or check
/// 12b says the two walkers part. This tool's own guess, the same band as check 1's.
pub const allowed_pair_band = 0.5

/// What a scan reads besides the biggest step.
pub type Reading {
  /// The biggest step only: a loop's lap, or the steps of a pair's walkers.
  Steps
  /// The biggest step and the retrace gap: a back-and-forth walk's period, whose middle is its far turn.
  StepsAndRetrace
}

/// The biggest step between two places of a scan, and the walk's time of the place it began at.
pub type Step {
  Step(size: Float, from_ms: Int)
}

/// What a scan of a walk found: the biggest step between two places `step_ms` apart and, for a scan read with
/// `StepsAndRetrace`, the retrace gap, the biggest distance between a place and its mirror about the middle of the
/// scan.
pub type Scan {
  Scan(step_ms: Int, step: Step, retrace_gap: Option(Float))
}

/// The smallest and the biggest distance between two walks read at equal times, with the time of each (the first
/// found when two are equal).
pub type Gap {
  Gap(smallest: Float, smallest_ms: Int, biggest: Float, biggest_ms: Int)
}

/// The times from `from_ms` to `until_ms` (to the first whole step at or after it), every `step_ms` (at least 1).
fn times(
  from_ms from_ms: Int,
  until_ms until_ms: Int,
  step_ms step_ms: Int,
) -> List(Int) {
  let step_ms = int.max(step_ms, 1)
  let steps = { int.max(until_ms - from_ms, 0) + step_ms - 1 } / step_ms
  // From the last step down to the first, so that each time is put in front of the later ones.
  int.range(from: steps, to: -1, with: [], run: fn(held, index) {
    [from_ms + index * step_ms, ..held]
  })
}

/// What a walk's places show from `from_ms` to `until_ms` (to the first whole step at or after it), taken every
/// `step_ms` (at least 1): the biggest step between two places in a row and, for `StepsAndRetrace`, the biggest
/// distance between a place at or before the middle of the scan and the place the same time after the middle (its
/// mirror). The places are `place_at`'s, so a route, or any other walk, is scanned the same way.
pub fn scan(
  place_at place_at: fn(Int) -> Vector,
  from_ms from_ms: Int,
  until_ms until_ms: Int,
  step_ms step_ms: Int,
  reading reading: Reading,
) -> Scan {
  let step_ms = int.max(step_ms, 1)
  let places =
    times(from_ms:, until_ms:, step_ms:)
    |> list.map(fn(ms) { #(ms, place_at(ms)) })
  let step =
    list.window_by_2(places)
    |> list.fold(Step(size: 0.0, from_ms:), fn(biggest, pair) {
      let #(#(ms, here), #(_, there)) = pair
      let size = creature_route.distance(here, there)
      case size >. biggest.size {
        True -> Step(size:, from_ms: ms)
        False -> biggest
      }
    })
  let retrace_gap = case reading {
    Steps -> None
    StepsAndRetrace ->
      Some(
        list.fold(places, 0.0, fn(biggest, sample) {
          let #(ms, here) = sample
          case 2 * ms <= from_ms + until_ms {
            True ->
              float.max(
                biggest,
                creature_route.distance(here, place_at(from_ms + until_ms - ms)),
              )
            False -> biggest
          }
        }),
      )
  }
  Scan(step_ms:, step:, retrace_gap:)
}

/// The most a step of `step_ms` of a walk at `speed` may be before a check says it jumps: what the unit travels
/// in it, plus the margin.
pub fn step_limit(speed speed: Float, step_ms step_ms: Int) -> Float {
  speed *. int.to_float(step_ms) /. 1000.0 +. jump_margin
}

/// How far under the step limit the biggest step of a scan of a walk at `speed` is; a negative number is over it.
pub fn step_margin(scan scan: Scan, speed speed: Float) -> Float {
  step_limit(speed:, step_ms: scan.step_ms) -. scan.step.size
}

/// How far under its limits a scan of a walk at `speed` is: the step's margin, and for a scan with a retrace gap
/// the least of it and the retrace gap's.
pub fn margin(scan scan: Scan, speed speed: Float) -> Float {
  case scan.retrace_gap {
    None -> step_margin(scan:, speed:)
    Some(retrace_gap) ->
      float.min(step_margin(scan:, speed:), allowed_retrace -. retrace_gap)
  }
}

/// PASS for a margin of 0 or more, FAIL for one under 0.
pub fn verdict(margin margin: Float) -> Verdict {
  use <- bool.guard(when: margin <. 0.0, return: Fail)
  Pass
}

/// The smallest and the biggest distance between two walks' places at the same times from `from_ms` to `until_ms`
/// (to the first whole step at or after it), every `step_ms` (at least 1).
pub fn pair_gap(
  place_a place_a: fn(Int) -> Vector,
  place_b place_b: fn(Int) -> Vector,
  from_ms from_ms: Int,
  until_ms until_ms: Int,
  step_ms step_ms: Int,
) -> Gap {
  let size_at = fn(ms) { creature_route.distance(place_a(ms), place_b(ms)) }
  // `times` always starts with `from_ms`; the first place starts the gap and the rest are read once each.
  let #(first, rest) = case times(from_ms:, until_ms:, step_ms:) {
    [first, ..rest] -> #(first, rest)
    [] -> #(from_ms, [])
  }
  let start = size_at(first)
  list.fold(
    rest,
    Gap(smallest: start, smallest_ms: first, biggest: start, biggest_ms: first),
    fn(held, ms) {
      let size = size_at(ms)
      let held = case size <. held.smallest {
        True -> Gap(..held, smallest: size, smallest_ms: ms)
        False -> held
      }
      case size >. held.biggest {
        True -> Gap(..held, biggest: size, biggest_ms: ms)
        False -> held
      }
    },
  )
}

/// The gap two walkers drawn with these offsets keep: the distance of the offsets on the ground, since two walkers
/// at one place of one route stand that far apart. The route's drawing applies an offset's x and z in the frame of
/// its direction and keeps the route's height (`creature_route.drawn`), so an offset's y changes no gap.
pub fn expected_gap(
  offset_a offset_a: Vector,
  offset_b offset_b: Vector,
) -> Float {
  creature_route.distance(#(offset_a.0, 0.0, offset_a.2), #(
    offset_b.0,
    0.0,
    offset_b.2,
  ))
}

/// The most the smallest or the biggest gap of a pair is from the gap the check expects.
pub fn gap_off(gap gap: Gap, expected expected: Float) -> Float {
  float.max(
    float.absolute_value(gap.smallest -. expected),
    float.absolute_value(gap.biggest -. expected),
  )
}

/// How far under its limits a pair is: the least of the band's margin (the band less `gap_off`) and each walker's
/// step margin at its speed.
pub fn pair_margin(
  gap gap: Gap,
  expected expected: Float,
  walkers walkers: List(#(Scan, Float)),
) -> Float {
  list.fold(
    walkers,
    allowed_pair_band -. gap_off(gap:, expected:),
    fn(least, walker) {
      float.min(least, step_margin(scan: walker.0, speed: walker.1))
    },
  )
}
