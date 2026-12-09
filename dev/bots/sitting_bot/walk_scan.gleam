//// Stub of the pure reading of walks that the sitting bot's checks 3, 4, 10 and 12b share: a walk is a
//// function from the milliseconds since a start to a place, and a scan reads its steps, its retrace and the gap
//// between two walks. Every function stops the process until the code of the step is written.

import bots/sitting_bot/cast_checks.{type Verdict}
import genesis_prime/shared/creature/creature_route.{type Vector}
import gleam/option.{type Option}

/// What a scan reads besides the biggest step.
pub type Reading {
  Steps
  StepsAndRetrace
}

/// The biggest step between two places of a scan, and the walk's time of the place it began at.
pub type Step {
  Step(size: Float, from_ms: Int)
}

/// What a scan of a walk found.
pub type Scan {
  Scan(step_ms: Int, step: Step, retrace_gap: Option(Float))
}

/// The smallest and the biggest distance between two walks read at equal times, with the time of each.
pub type Gap {
  Gap(smallest: Float, smallest_ms: Int, biggest: Float, biggest_ms: Int)
}

pub fn scan(
  place_at place_at: fn(Int) -> Vector,
  from_ms from_ms: Int,
  until_ms until_ms: Int,
  step_ms step_ms: Int,
  reading reading: Reading,
) -> Scan {
  let _ = #(place_at, from_ms, until_ms, step_ms, reading)
  panic as "walk_scan.scan is a stub"
}

pub fn margin(scan scan: Scan, speed speed: Float) -> Float {
  let _ = #(scan, speed)
  panic as "walk_scan.margin is a stub"
}

pub fn verdict(margin margin: Float) -> Verdict {
  let _ = margin
  panic as "walk_scan.verdict is a stub"
}

pub fn pair_gap(
  place_a place_a: fn(Int) -> Vector,
  place_b place_b: fn(Int) -> Vector,
  from_ms from_ms: Int,
  until_ms until_ms: Int,
  step_ms step_ms: Int,
) -> Gap {
  let _ = #(place_a, place_b, from_ms, until_ms, step_ms)
  panic as "walk_scan.pair_gap is a stub"
}

pub fn expected_gap(
  offset_a offset_a: Vector,
  offset_b offset_b: Vector,
) -> Float {
  let _ = #(offset_a, offset_b)
  panic as "walk_scan.expected_gap is a stub"
}

pub fn pair_margin(
  gap gap: Gap,
  expected expected: Float,
  walkers walkers: List(#(Scan, Float)),
) -> Float {
  let _ = #(gap, expected, walkers)
  panic as "walk_scan.pair_margin is a stub"
}
