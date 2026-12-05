//// The via points of a creature's chord over random smooth ground
//// (`genesis_prime/shared/creature/creature_ground_path`): whatever the ground and the chord,
//// the path through them stays within the tolerance of the ground at the places it is read, a
//// unit along each leg; the ground between two of those places is not read here. The tolerance
//// is under the 2 at which the client lifts a unit to the ground (`unit.ground_lift` of the
//// client facts).

import genesis_prime/data/world/start_place
import genesis_prime/data/world/terrain
import genesis_prime/shared/creature/creature_ground_path
import genesis_prime/shared/creature/creature_path
import gleam/float
import gleam/list
import gleam_community/maths
import qcheck
import shared/creature/creature_ground_path_support as support
import shared/creature/creature_path_support
import tools/owned_test

/// One wave of the ground: its height (up to 8), its wave number (up to 0.15 a unit, a
/// wavelength of 42 or more) and its phase.
type Wave =
  #(Float, Float, Float)

fn wave() -> qcheck.Generator(Wave) {
  qcheck.tuple3(
    qcheck.bounded_float(from: 0.0, to: 8.0),
    qcheck.bounded_float(from: 0.01, to: 0.15),
    qcheck.bounded_float(from: 0.0, to: 6.28),
  )
}

fn corner() -> qcheck.Generator(#(Float, Float, Float)) {
  qcheck.tuple3(
    qcheck.bounded_float(from: 0.0, to: 400.0),
    qcheck.bounded_float(from: 0.0, to: 400.0),
    qcheck.bounded_float(from: -0.9, to: 0.9),
  )
}

/// A random smooth ground and chord: the path is within 1 of the ground at the places a unit
/// apart along its legs, and its points are on the ground.
pub fn random_ground_and_chords_stay_within_one_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  use #(along_x, along_z, start, end) <- qcheck.given(qcheck.tuple4(
    wave(),
    wave(),
    corner(),
    corner(),
  ))
  let ground = fn(x, z) {
    along_x.0
    *. maths.sin(along_x.1 *. x +. along_x.2)
    +. along_z.0
    *. maths.sin(along_z.1 *. z +. along_z.2)
  }
  let height = fn(x, z) { Ok(ground(x, z)) }
  let from =
    creature_path_support.at(#(
      start.0,
      ground(start.0, start.1) +. start.2,
      start.1,
    ))
  let to =
    creature_path_support.at(#(end.0, ground(end.0, end.1) +. end.2, end.1))
  let via = creature_ground_path.via(height:, from:, to:)
  let places = [from, ..list.append(via, [to])]
  // 1 for the tolerance and 0.05 for the bend of the ground between two samples, which
  // is at most (8 * 0.15^2 * 2) / 8 for samples 1 apart.
  assert support.worst_off(height:, places:) <=. 1.05
    as "the path stays within 1 unit of the ground at the places a unit apart"
  assert list.all(via, fn(point) {
    height(start_place.x(point), start_place.z(point))
    == Ok(start_place.y(point))
  })
    as "each via point is on the ground"
  assert list.length(via) + 2 <= creature_path.most_points
    as "and a kind 4 path holds them"
}

/// A random smooth ground, with no ground at all beyond x = 300, and a random place over it, up to 6 above or
/// below the ground: a place within 2 of the ground ends on it, at its own x and z, and any other place is the
/// place as it was.
pub fn random_ground_and_places_end_on_the_ground_or_unchanged_test() -> Nil {
  use <- owned_test.run(60_000)
  use #(along_x, along_z, spot, offset) <- qcheck.given(qcheck.tuple4(
    wave(),
    wave(),
    corner(),
    qcheck.bounded_float(from: -6.0, to: 6.0),
  ))
  let ground = fn(x, z) {
    along_x.0
    *. maths.sin(along_x.1 *. x +. along_x.2)
    +. along_z.0
    *. maths.sin(along_z.1 *. z +. along_z.2)
  }
  let height = fn(x, z) {
    case x >. 300.0 {
      True -> Error(terrain.NoFile)
      False -> Ok(ground(x, z))
    }
  }
  let under = ground(spot.0, spot.1)
  let place = creature_path_support.at(#(spot.0, under +. offset, spot.1))
  let found = creature_ground_path.stand_on_the_ground(height:, place:)
  assert start_place.x(found) == spot.0 && start_place.z(found) == spot.1
    as "the place keeps its x and z"
  let within =
    spot.0 <=. 300.0
    && float.absolute_value(start_place.y(place) -. under) <=. 2.0
  case within {
    True -> {
      assert start_place.y(found) == under
        as "a place within 2 of the ground ends on it"
    }
    False -> {
      assert found == place
        as "a place farther off the ground, or with none under it, is as it was"
    }
  }
}
