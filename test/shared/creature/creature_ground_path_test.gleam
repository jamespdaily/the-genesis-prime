//// The via points that keep a creature's chord on the ground
//// (`genesis_prime/shared/creature/creature_ground_path`). The grounds here are plain shapes
//// (shared/creature/creature_ground_path_support), so each row's expected points are the
//// shape's own; the client's ground and its own spawns are in root/creature_ground_path_real_test.
//// The rule's evidence is `unit.ground_lift` of the client facts: a unit is drawn on the ground
//// only when it is within 2 of it, and the path's own y is never replaced by the ground.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/terrain
import genesis_prime/shared/creature/creature_ground_path.{type Height}
import genesis_prime/shared/creature/creature_path
import gleam/erlang/process
import gleam/float
import gleam/list
import shared/creature/creature_ground_path_support as support
import shared/creature/creature_path_support
import support/already_there
import tools/owned_test

fn at(x x: Float, y y: Float, z z: Float) -> Place {
  creature_path_support.at(#(x, y, z))
}

/// Flat at 0 to x = 30, a crest of 10 at 40, flat to 70, a floor of -10 at 80 and flat again
/// from 90.
fn hill_and_valley() -> Height {
  support.by_x(points: [
    #(0.0, 0.0),
    #(30.0, 0.0),
    #(40.0, 10.0),
    #(50.0, 0.0),
    #(70.0, 0.0),
    #(80.0, -10.0),
    #(90.0, 0.0),
    #(100.0, 0.0),
  ])
}

/// The via points of the chord from (0, 0, 0) to (100, 0, 0) over that ground.
fn over_the_hills() -> List(Place) {
  creature_ground_path.via(
    height: hill_and_valley(),
    from: at(x: 0.0, y: 0.0, z: 0.0),
    to: at(x: 100.0, y: 0.0, z: 0.0),
  )
}

pub fn flat_ground_gives_the_straight_path_test() -> Nil {
  use <- owned_test.run(5000)
  assert creature_ground_path.via(
      height: support.level(y: 12.5),
      from: at(x: 0.0, y: 12.5, z: 0.0),
      to: at(x: 80.0, y: 12.5, z: 60.0),
    )
    == []
    as "level ground at the creature's own height needs no point between"
  // The same chord over the hills is not straight: the test is not a no-op.
  assert over_the_hills() != [] as "ground that rises and falls gives points"
}

pub fn a_hill_and_a_valley_give_via_points_at_the_crest_and_the_floor_test() -> Nil {
  use <- owned_test.run(5000)
  let via = over_the_hills()
  let points = list.map(via, creature_path_support.coordinates)
  assert list.contains(points, #(40.0, 10.0, 0.0))
    as "the crest is a point, on the ground at 10"
  assert list.contains(points, #(80.0, -10.0, 0.0))
    as "the floor is a point, on the ground at -10"
  assert list.length(via) <= 6
    as "the flat stretches between the slopes add no points"
  let path = [
    at(x: 0.0, y: 0.0, z: 0.0),
    ..list.append(via, [
      at(x: 100.0, y: 0.0, z: 0.0),
    ])
  ]
  assert support.worst_off(height: hill_and_valley(), places: path) <=. 1.0
    as "the path is within 1 of the ground along its whole length, as the tolerance says"
}

pub fn the_end_points_keep_their_own_x_y_and_z_test() -> Nil {
  use <- owned_test.run(5000)
  // From 1.5 above the ground at the start to 1 below it at the end, over a diagonal chord
  // 100 long (60 along x, 80 along z) of a ground that is a ridge of 12 across x = 30.
  let height = support.by_x(points: [#(0.0, 0.0), #(30.0, 12.0), #(60.0, 0.0)])
  let from = at(x: 0.0, y: 1.5, z: 0.0)
  let to = at(x: 60.0, y: -1.0, z: 80.0)
  let via = creature_ground_path.via(height:, from:, to:)
  assert via != [] as "the ridge gives points"
  let assert Ok(path) =
    creature_path.through(from:, via:, to:, speed: 10.0, now_ms: 0)
    as "a few points are under the most a kind 4 holds"
  let assert creature_path.Running(from: first, to: last, ..) = path
    as "the creature runs"
  assert creature_path_support.coordinates(first) == #(0.0, 1.5, 0.0)
    as "the path starts at the start's own x, y and z"
  assert creature_path_support.coordinates(last) == #(60.0, -1.0, 80.0)
    as "and ends at the end's own x, y and z"
  // Each via point is on the chord (its x and z are the chord's at its fraction) and on the
  // ground (its y is the ground's there).
  list.each(via, fn(point) {
    let along_x = start_place.x(point)
    let along_z = start_place.z(point)
    assert float.loosely_equals(
      along_z,
      along_x /. 60.0 *. 80.0,
      tolerating: 0.000_001,
    )
      as "a via point is on the chord"
    assert along_x >. 0.0 && along_x <. 60.0 as "between its ends"
    assert Ok(start_place.y(point)) == height(along_x, along_z)
      as "at the ground's height"
  })
}

pub fn a_start_or_home_more_than_two_off_the_ground_gives_the_straight_path_test() -> Nil {
  use <- owned_test.run(5000)
  let height = hill_and_valley()
  let home = at(x: 100.0, y: 0.0, z: 0.0)
  // The ground under the start is 0: 1.9 above or below it is on the ground, 2.1 is not.
  assert creature_ground_path.via(
      height:,
      from: at(x: 0.0, y: 1.9, z: 0.0),
      to: home,
    )
    != []
    as "1.9 above the ground is on it for the client"
  assert creature_ground_path.via(
      height:,
      from: at(x: 0.0, y: -1.9, z: 0.0),
      to: home,
    )
    != []
    as "1.9 below the ground is on it for the client"
  assert creature_ground_path.via(
      height:,
      from: at(x: 0.0, y: 2.1, z: 0.0),
      to: home,
    )
    == []
    as "more than 2 above the ground at the start is a flyer's: straight"
  assert creature_ground_path.via(
      height:,
      from: at(x: 0.0, y: -2.1, z: 0.0),
      to: home,
    )
    == []
    as "more than 2 below it is a swimmer's: straight"
  let start = at(x: 0.0, y: 0.0, z: 0.0)
  assert creature_ground_path.via(
      height:,
      from: start,
      to: at(x: 100.0, y: 2.1, z: 0.0),
    )
    == []
    as "more than 2 above the ground at home: straight"
  assert creature_ground_path.via(
      height:,
      from: start,
      to: at(x: 100.0, y: -2.1, z: 0.0),
    )
    == []
    as "more than 2 below it at home: straight"
}

pub fn no_ground_at_an_end_gives_the_straight_path_test() -> Nil {
  use <- owned_test.run(5000)
  let from = at(x: 0.0, y: 0.0, z: 0.0)
  let to = at(x: 100.0, y: 0.0, z: 0.0)
  assert creature_ground_path.via(height: hill_and_valley(), from:, to:) != []
    as "with ground at both ends the hills give points"
  let without = fn(x_gone: Float) -> Height {
    fn(x, z) {
      case float.absolute_value(x -. x_gone) <. 0.5 {
        True -> Error(terrain.NoFile)
        False -> hill_and_valley()(x, z)
      }
    }
  }
  assert creature_ground_path.via(height: without(0.0), from:, to:) == []
    as "no ground under the start: straight"
  assert creature_ground_path.via(height: without(100.0), from:, to:) == []
    as "no ground under the end: straight"
}

pub fn a_hole_in_the_ground_mid_chord_is_skipped_without_a_crash_test() -> Nil {
  use <- owned_test.run(5000)
  let hole = fn(x, z) {
    case x >=. 20.0 && x <=. 26.0 {
      True -> Error(terrain.Hole)
      False -> hill_and_valley()(x, z)
    }
  }
  let via =
    creature_ground_path.via(
      height: hole,
      from: at(x: 0.0, y: 0.0, z: 0.0),
      to: at(x: 100.0, y: 0.0, z: 0.0),
    )
  let points = list.map(via, creature_path_support.coordinates)
  assert list.contains(points, #(40.0, 10.0, 0.0))
    && list.contains(points, #(80.0, -10.0, 0.0))
    as "the crest and the floor are kept, the hole skipped"
  assert list.all(via, fn(point) {
    start_place.x(point) <. 20.0 || start_place.x(point) >. 26.0
  })
    as "no point is put where there is no ground"
}

pub fn more_than_1023_points_gives_the_straight_path_test() -> Nil {
  use <- owned_test.run(10_000)
  // A ground of teeth on the cells' corners, 0 at a multiple of 4 and 4 two further on, straight
  // between, keeps every tooth and hollow: 499 points in a chord of 1000, and 1999 in one of
  // 4000, which a kind 4 path cannot hold.
  let saw = fn(x, _z) {
    let assert Ok(across) = float.modulo(x, 4.0) as "4 is not zero"
    Ok(4.0 -. 2.0 *. float.absolute_value(across -. 2.0))
  }
  let from = at(x: 0.0, y: 0.0, z: 0.0)
  assert list.length(creature_ground_path.via(
      height: saw,
      from:,
      to: at(x: 1000.0, y: 0.0, z: 0.0),
    ))
    == 499
    as "1000 units of teeth keep 499 points, under the most"
  assert creature_ground_path.via(
      height: saw,
      from:,
      to: at(x: 4000.0, y: 0.0, z: 0.0),
    )
    == []
    as "4000 units of teeth would need 2001 points: straight"
}

/// A ridge of 8 whose top is on a cell's side, 4 above the ground half a unit to each side of it:
/// the path goes over the top, so it is never more than the tolerance below the ground there.
pub fn a_ridge_between_two_samples_a_unit_apart_is_followed_to_its_top_test() -> Nil {
  use <- owned_test.run(5000)
  let ridge =
    support.by_x(points: [
      #(0.0, 0.0),
      #(8.0, 0.0),
      #(10.0, 8.0),
      #(12.0, 0.0),
      #(20.0, 0.0),
    ])
  let via =
    creature_ground_path.via(
      height: ridge,
      from: at(x: 0.5, y: 0.0, z: 0.0),
      to: at(x: 20.5, y: 0.0, z: 0.0),
    )
  assert list.any(via, fn(point) {
    float.absolute_value(start_place.x(point) -. 10.0) <. 0.01
    && float.absolute_value(start_place.y(point) -. 8.0) <. 0.01
  })
    as "a point is at the top of the ridge, on a cell's side"
}

/// A spike of 2.3 at x = 10, narrower than a unit, between two places a unit apart that are
/// level (9.5 and 10.5), with level ground on both sides: the path goes over its top, so it is
/// never more than the 2 at which the client lifts a unit under it.
pub fn a_spike_narrower_than_a_unit_between_level_samples_is_followed_to_its_top_test() -> Nil {
  use <- owned_test.run(5000)
  let spike =
    support.by_x(points: [
      #(0.0, 0.0),
      #(9.6, 0.0),
      #(10.0, 2.3),
      #(10.4, 0.0),
      #(20.0, 0.0),
    ])
  let via =
    creature_ground_path.via(
      height: spike,
      from: at(x: 0.5, y: 0.0, z: 0.0),
      to: at(x: 20.5, y: 0.0, z: 0.0),
    )
  assert list.any(via, fn(point) {
    float.absolute_value(start_place.x(point) -. 10.0) <. 0.01
    && float.absolute_value(start_place.y(point) -. 2.3) <. 0.01
  })
    as "a point is at the top of the spike, which the samples at 9.5 and 10.5 do not show"
}

pub fn a_55_unit_chord_reads_the_ground_at_most_about_190_times_test() -> Nil {
  use <- owned_test.run(5000)
  // A slanted chord of 55 over the hills, at places that fall on no whole unit, with every
  // lookup counted.
  let counted = process.new_subject()
  let height = fn(x, z) {
    process.send(counted, Nil)
    hill_and_valley()(x, z)
  }
  let via =
    creature_ground_path.via(
      height:,
      from: at(x: 20.3, y: 0.0, z: 0.7),
      to: at(x: 67.9, y: 0.0, z: 28.2),
    )
  assert via != []
    as "the chord crosses the crest, so the lookups were not wasted"
  let lookups =
    list.length(already_there.drained(
      counted,
      because: "each lookup sends its own message before via returns",
    ))
  // The budget is this project's own, set from a measure over the 210,415 chords of 55 units
  // from the retail spawns: 127 reads at the 99th percentile, one at each end and one at each
  // bend of the ground (two at a cell's side). A read a unit besides them is about 55 more.
  assert lookups >= 2 && lookups <= 135
    as "the ends' reads and the bends': never more than about 135 for 55 units"
}

// ---- a stored creature stands on the ground it is within 2 of (`spawn_ground.started_place`)

/// A place of World 3460 at x = 40, z = 7 whose facing is none of the defaults, so a test sees the
/// rule keep it.
fn standing_at(y y: Float) -> Place {
  let assert Ok(place) =
    start_place.place(
      world_id: 3460,
      world_zone_id: 5967,
      x: 40.0,
      y:,
      z: 7.0,
      facing: start_place.Facing(yaw: 1.5, pitch: 0.25, roll: -0.5),
    )
    as "World 3460 is a world"
  place
}

/// Ground that rises 0.2 for each unit along x: 8 at x = 40.
fn sloped() -> Height {
  support.by_x(points: [#(0.0, 0.0), #(100.0, 20.0)])
}

pub fn a_place_within_two_of_the_ground_is_put_on_it_test() -> Nil {
  use <- owned_test.run(5000)
  let height = sloped()
  list.each([0.3, 1.0, 2.0, -0.3, -2.0, 0.0], fn(offset) {
    let row = standing_at(y: 8.0 +. offset)
    let found = support.started(height:, place: row)
    let reason =
      "a place "
      <> float.to_string(offset)
      <> " off the ground of 8 stands on it, as the row is in every other field"
    assert found == start_place.moved(place: row, x: 40.0, y: 8.0, z: 7.0)
      as reason
  })
}

pub fn a_place_more_than_two_off_the_ground_keeps_its_height_test() -> Nil {
  use <- owned_test.run(5000)
  let height = sloped()
  // The same ground and rule put a place 1 off on the ground, so the rows below are kept by the 2 and
  // by nothing else.
  let near = standing_at(y: 9.0)
  assert support.started(height:, place: near) != near
    as "a place 1 above the ground is put on it"
  list.each([2.01, 8.0, 100.0, -2.01, -100.0], fn(offset) {
    let row = standing_at(y: 8.0 +. offset)
    let reason =
      "a place "
      <> float.to_string(offset)
      <> " off the ground keeps its height"
    assert support.started(height:, place: row) == row as reason
  })
}

pub fn a_place_with_no_ground_keeps_its_height_test() -> Nil {
  use <- owned_test.run(5000)
  let near = standing_at(y: 9.0)
  assert support.started(height: sloped(), place: near) != near
    as "a place 1 above ground is put on it"
  list.each(
    [
      terrain.OutsideTheWorld,
      terrain.NoFile,
      terrain.NoChunk,
      terrain.NoLayer,
      terrain.Hole,
    ],
    fn(missing) {
      let row = standing_at(y: 9.0)
      let none = fn(_x, _z) { Error(missing) }
      assert support.started(height: none, place: row) == row
        as "a place with no ground under it keeps its height, whatever is missing"
    },
  )
}
