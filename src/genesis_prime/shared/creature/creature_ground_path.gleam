//// The via points that keep a creature's straight chord on the ground: a creature's walk
//// home and its chase run along the ground the client draws them on, not through the air.
////
//// ```
//// from ──── chord ────▶ to          (two points: the client draws a straight line)
////   ╲  ╱╲   ╱╲  ╱
////    ╲╱  ╲_╱  ╲╱                    (the ground under it, one lookup a unit along)
//// from ─▶ via ─▶ via ─▶ to          (the ground's samples that a tolerance of 1 keeps)
//// ```
////
//// - **The client lifts a unit to the ground only within 2 of it.** A drawn unit is placed
////   on the ground when it is within 2 of it, and the path's own y is never replaced by the
////   ground (`unit.ground_lift` of the client facts: UpdateUnitWorldMatrix 0x1405b5070), so
////   a path through the air is drawn in the air. The server puts its via points on the ground.
//// - **A creature whose ends are not on the ground keeps the straight path.** A start or an
////   end more than 2 off the ground, or with no ground under it, gives none: a flyer or a swimmer.
//// - **The tolerance is 1 unit** [guess: the client names none; it keeps the path within 1 of
////   the ground, under the 2 at which the client lifts].
//// - **A bridge or an object is not here.** The terrain alone is read
////   (genesis_prime/data/world/terrain): a spawn on a bridge or an object is put on the
////   ground below it, and `creature_fight.gaps()` states it.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/terrain.{type NoGround}
import genesis_prime/shared/creature/creature_path
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/result

/// The ground's height at x and z, as `terrain.height_at` answers it.
pub type Height =
  fn(Float, Float) -> Result(Float, NoGround)

/// How far off the ground an end may be: the client lifts a unit to the ground within 2 of it
/// (`unit.ground_lift`).
const lift_reach = 2.0

/// How far the path may leave the ground between two via points [guess: the client names none].
const tolerance = 1.0

/// A point of the chord: its fraction of the way along it and its height.
type Sample {
  Sample(fraction: Float, y: Float)
}

/// The via points of the path from `from` to `to` that follow the ground, in order; none
/// for a straight path: an end that is not within 2 of the ground, a chord with no length, or
/// more points than a kind 4 path holds. The ground is read once a unit of the chord's
/// horizontal length (at least once), the places it has no ground at are left out, and the
/// samples are simplified to the ones that keep the path within the tolerance.
pub fn via(
  height height: Height,
  from from: Place,
  to to: Place,
) -> List(Place) {
  let horizontal =
    float.square_root(
      squared(start_place.x(to) -. start_place.x(from))
      +. squared(start_place.z(to) -. start_place.z(from)),
    )
    |> result.unwrap(0.0)
  use <- bool.guard(when: horizontal <=. 0.0, return: [])
  use <- bool.guard(when: !on_the_ground(height:, place: from), return: [])
  use <- bool.guard(when: !on_the_ground(height:, place: to), return: [])
  let steps = float.truncate(float.ceiling(horizontal))
  let inside =
    int.range(from: 1, to: steps, with: [], run: list.prepend)
    |> list.reverse
    |> list.filter_map(fn(step) {
      let fraction = int.to_float(step) /. int.to_float(steps)
      let at = creature_path.along(from:, to:, fraction:)
      result.map(height(start_place.x(at), start_place.z(at)), fn(y) {
        Sample(fraction:, y:)
      })
    })
  let kept =
    between(
      first: Sample(fraction: 0.0, y: start_place.y(from)),
      inside:,
      last: Sample(fraction: 1.0, y: start_place.y(to)),
    )
  use <- bool.guard(
    when: 2 + list.length(kept) > creature_path.most_points,
    return: [],
  )
  list.map(kept, fn(sample) {
    let at = creature_path.along(from:, to:, fraction: sample.fraction)
    start_place.moved(
      place: at,
      x: start_place.x(at),
      y: sample.y,
      z: start_place.z(at),
    )
  })
}

/// Whether the place is within 2 of the ground under it; no ground under it is not.
fn on_the_ground(height height: Height, place place: Place) -> Bool {
  height(start_place.x(place), start_place.z(place))
  |> result.map(fn(ground) {
    float.absolute_value(start_place.y(place) -. ground) <=. lift_reach
  })
  |> result.unwrap(False)
}

/// The samples between `first` and `last` that Douglas-Peucker keeps: the one farthest from
/// the line between them when it is farther than the tolerance, and then those between it and
/// each end.
fn between(
  first first: Sample,
  inside inside: List(Sample),
  last last: Sample,
) -> List(Sample) {
  let #(worst, index, error) =
    list.index_fold(inside, #(first, 0, 0.0), fn(worst, sample, index) {
      let error = off_the_line(sample:, first:, last:)
      case error >. worst.2 {
        True -> #(sample, index, error)
        False -> worst
      }
    })
  case error >. tolerance {
    False -> []
    True -> {
      let #(before, after) = list.split(inside, index)
      let after = list.drop(after, 1)
      list.flatten([
        between(first:, inside: before, last: worst),
        [worst],
        between(first: worst, inside: after, last:),
      ])
    }
  }
}

/// How far above or below the line from `first` to `last` the sample is.
fn off_the_line(
  sample sample: Sample,
  first first: Sample,
  last last: Sample,
) -> Float {
  let along =
    { sample.fraction -. first.fraction } /. { last.fraction -. first.fraction }
  float.absolute_value(
    sample.y -. { first.y +. { last.y -. first.y } *. along },
  )
}

fn squared(value: Float) -> Float {
  value *. value
}
