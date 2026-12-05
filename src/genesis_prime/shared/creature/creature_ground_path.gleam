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
////   the ground at the places the ground is read, under the 2 at which the client lifts]. The
////   ground is read once a unit along the chord and, where two neighbours differ by more than
////   the tolerance (and beside such a pair), at each side and diagonal of a cell the chord
////   crosses, where the terrain bends: there the path is within the tolerance all along it.
////   Between two other samples the ground is not read, and the path can be farther from it
////   (`creature_fight.gaps()`).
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
pub const lift_reach = 2.0

/// How far the path may leave the ground between two via points [guess: the client names none].
const tolerance = 1.0

/// Two fractions of the chord closer than this are the same point.
const same_point = 1.0e-9

/// How far each side of a crossing of a cell's side to read the ground, as a fraction of the
/// chord.
const beside = 1.0e-6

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
  let across = start_place.x(to) -. start_place.x(from)
  let down = start_place.z(to) -. start_place.z(from)
  let horizontal =
    float.square_root(across *. across +. down *. down) |> result.unwrap(0.0)
  use <- bool.guard(when: horizontal <=. 0.0, return: [])
  use <- bool.guard(when: !on_the_ground(height:, place: from), return: [])
  use <- bool.guard(when: !on_the_ground(height:, place: to), return: [])
  let steps = float.truncate(float.ceiling(horizontal))
  let first = Sample(fraction: 0.0, y: start_place.y(from))
  let last = Sample(fraction: 1.0, y: start_place.y(to))
  let units =
    int.range(from: 1, to: steps, with: [], run: list.prepend)
    |> list.reverse
    |> list.filter_map(fn(step) {
      sample_at(
        height:,
        from:,
        to:,
        fraction: int.to_float(step) /. int.to_float(steps),
      )
    })
  let inside =
    list.append(
      units,
      bends(height:, from:, to:, samples: [first, ..list.append(units, [last])]),
    )
    |> list.sort(fn(one, other) { float.compare(one.fraction, other.fraction) })
  let kept = between(first:, inside:, last:)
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

/// The chord's point `fraction` of the way along, on the ground; none where there is no ground.
fn sample_at(
  height height: Height,
  from from: Place,
  to to: Place,
  fraction fraction: Float,
) -> Result(Sample, Nil) {
  let at = creature_path.along(from:, to:, fraction:)
  height(start_place.x(at), start_place.z(at))
  |> result.map(fn(y) { Sample(fraction:, y:) })
  |> result.replace_error(Nil)
}

/// The samples at the ground's own bends and steps between each two neighbouring samples that
/// are more than the tolerance apart in height. The ground is flat inside each triangle of a
/// cell (`terrain.cell_width`), so along the chord it bends only where the chord crosses a
/// side of a cell or one of its diagonals; with a sample at each, the ground between two
/// samples is the straight line between them, and the simplified path keeps to the tolerance
/// all along it. A side is read on both of its sides: a chunk's edge can step (a 3.4 drop at
/// x 4640 of the Eastern ground), and the places a hole or a missing file leaves are left out.
/// Where two neighbours are within the tolerance of each other the ground is not read between
/// them.
fn bends(
  height height: Height,
  from from: Place,
  to to: Place,
  samples samples: List(Sample),
) -> List(Sample) {
  let start_across = start_place.x(from)
  let start_down = start_place.z(from)
  let across = start_place.x(to) -. start_across
  let down = start_place.z(to) -. start_down
  let sides = [#(start_across, across), #(start_down, down)]
  let diagonals = [
    #(start_across +. start_down, across +. down),
    #(start_across -. start_down, across -. down),
  ]
  let pairs = list.window_by_2(samples)
  let steep =
    list.map(pairs, fn(pair) {
      float.absolute_value({ pair.1 }.y -. { pair.0 }.y) >. tolerance
    })
  list.zip(pairs, list.window([False, ..list.append(steep, [False])], 3))
  |> list.filter(fn(pair_and_around) { list.contains(pair_and_around.1, True) })
  |> list.map(fn(pair_and_around) { pair_and_around.0 })
  |> list.flat_map(fn(pair) {
    let after = { pair.0 }.fraction
    let before = { pair.1 }.fraction
    list.append(
      crossings(lines: sides, after:, before:)
        |> list.flat_map(fn(fraction) {
          [fraction -. beside, fraction +. beside]
        }),
      crossings(lines: diagonals, after:, before:),
    )
  })
  |> list.filter(fn(fraction) { fraction >. 0.0 && fraction <. 1.0 })
  |> list.filter_map(fn(fraction) { sample_at(height:, from:, to:, fraction:) })
}

/// The fractions of the chord, between `after` and `before`, where it crosses one of the
/// lines, each given as its value at the chord's start and its change along the chord: the
/// lines are at a multiple of the cell's width. Two crossings that are the same point (at a
/// cell's corner) are given once.
fn crossings(
  lines lines: List(#(Float, Float)),
  after after: Float,
  before before: Float,
) -> List(Float) {
  list.flat_map(lines, fn(line) {
    multiples(start: line.0, slope: line.1, after:, before:)
  })
  |> list.sort(float.compare)
  |> list.fold([], fn(found, fraction) {
    case found {
      [latest, ..] if fraction -. latest <. same_point -> found
      _ -> [fraction, ..found]
    }
  })
  |> list.reverse
}

/// The fractions strictly between `after` and `before` at which `start + slope * fraction` is
/// a multiple of the cell's width.
fn multiples(
  start start: Float,
  slope slope: Float,
  after after: Float,
  before before: Float,
) -> List(Float) {
  use <- bool.guard(when: slope == 0.0, return: [])
  let one = start +. slope *. after
  let other = start +. slope *. before
  let first = float.ceiling(float.min(one, other) /. terrain.cell_width)
  let last = float.floor(float.max(one, other) /. terrain.cell_width)
  int.range(
    from: float.truncate(first),
    to: float.truncate(last) + 1,
    with: [],
    run: list.prepend,
  )
  |> list.map(fn(multiple) {
    { int.to_float(multiple) *. terrain.cell_width -. start } /. slope
  })
  |> list.filter(fn(fraction) {
    fraction >. after +. same_point && fraction <. before -. same_point
  })
}

/// The place with its height put on the ground under it; the place as it is where there is no
/// ground under it.
pub fn put_on_the_ground(height height: Height, place place: Place) -> Place {
  let across = start_place.x(place)
  let down = start_place.z(place)
  height(across, down)
  |> result.map(fn(ground) {
    start_place.moved(place:, x: across, y: ground, z: down)
  })
  |> result.unwrap(place)
}

/// How far the place is above the ground under it (below it, a negative number); no ground under it is
/// an error.
pub fn above_the_ground(
  height height: Height,
  place place: Place,
) -> Result(Float, NoGround) {
  height(start_place.x(place), start_place.z(place))
  |> result.map(fn(ground) { start_place.y(place) -. ground })
}

/// Whether the place is within 2 of the ground under it; no ground under it is not.
pub fn on_the_ground(height height: Height, place place: Place) -> Bool {
  above_the_ground(height:, place:)
  |> result.map(fn(above) { float.absolute_value(above) <=. lift_reach })
  |> result.unwrap(False)
}

/// The place put on the ground under it when it is within 2 of it (`on_the_ground`); the place as it
/// is when it is farther off or has no ground under it.
pub fn stand_on_the_ground(height height: Height, place place: Place) -> Place {
  use <- bool.guard(when: !on_the_ground(height:, place:), return: place)
  put_on_the_ground(height:, place:)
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
