//// The index of the creatures that face each unit (`genesis_prime/unit/sight/facers`), run as the
//// pure module it is. Expected values come from these places.
//// - The module's doc comment: a creature holds a key only when its face is `Unit`
////   (`creature_turn.Face`: the other three name no unit), a key whose last creature left is dropped,
////   and `facing` gives a unit's creatures in no order.
//// - A creature's face is the one its news set (`shown.with_face`); a face the picture holds is
////   `Some`, a creature no news has turned is `None`.

import genesis_prime/data/world/start_place
import genesis_prime/shared/creature/creature_turn.{type Face}
import genesis_prime/unit/sight/facers.{type Facers}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/place_support
import tools/owned_test

/// A face of each kind that names no unit.
fn a_point() -> Face {
  creature_turn.Point(place: place_support.at(
    world_id: 3460,
    world_zone_id: 5967,
    x: 1.0,
    y: 0.0,
    z: 2.0,
  ))
}

fn a_fixed_way() -> Face {
  creature_turn.Fixed(facing: start_place.Facing(
    yaw: 2.5,
    pitch: 0.0,
    roll: 0.0,
  ))
}

fn a_home_way() -> Face {
  creature_turn.Home(facing: start_place.Facing(yaw: 1.0, pitch: 0.0, roll: 0.0))
}

/// The index after each creature of `held` took its face, from an empty one.
fn holding(held held: List(#(Int, Face))) -> Facers {
  list.fold(held, facers.new(), fn(facers, creature_face) {
    facers.changed(
      facers:,
      creature_id: creature_face.0,
      was: None,
      now: Some(creature_face.1),
    )
  })
}

/// Who faces each of the units 1 to 9, as a list of the units that have a creature, each with its
/// creatures in id order.
fn facing_each(facers facers: Facers) -> List(#(Int, List(Int))) {
  [1, 2, 3, 4, 5, 6, 7, 8, 9]
  |> list.filter_map(fn(unit_id) {
    case list.sort(facers.facing(facers:, unit_id:), by: int.compare) {
      [] -> Error(Nil)
      creatures -> Ok(#(unit_id, creatures))
    }
  })
}

pub fn facers_hold_a_creature_under_the_unit_it_faces_test() -> Nil {
  use <- owned_test.run(5000)
  let facing_a_unit = holding(held: [#(1, creature_turn.Unit(unit_id: 7))])
  assert facers.facing(facers: facing_a_unit, unit_id: 7) == [1]
    as "a creature that faces unit 7 is held under 7"
  assert facing_each(facers: facing_a_unit) == [#(7, [1])]
    as "and under no other unit"
  // A face that names no unit holds no key: the index is as an empty one.
  let rows = [
    #("a point", Some(a_point())),
    #("a fixed way", Some(a_fixed_way())),
    #("the spawn's facing", Some(a_home_way())),
    #("no face", None),
  ]
  list.each(rows, fn(row) {
    let #(name, face) = row
    let held =
      facers.changed(facers: facers.new(), creature_id: 1, was: None, now: face)
    assert held == facers.new() as { name <> " holds no key" }
    assert facing_each(facers: held) == [] as { name <> " faces no unit" }
  })
}

pub fn facers_move_a_creature_that_changes_face_test() -> Nil {
  use <- owned_test.run(5000)
  let facing_7 = creature_turn.Unit(unit_id: 7)
  let rows = [
    // #(name, who is held before, the face the creature 1 had, the face it takes, who faces
    // each unit after)
    #(
      "a unit to another unit",
      [#(1, facing_7)],
      Some(facing_7),
      Some(creature_turn.Unit(unit_id: 8)),
      [#(8, [1])],
    ),
    #(
      "a unit to a point",
      [#(1, facing_7)],
      Some(facing_7),
      Some(a_point()),
      [],
    ),
    #(
      "a unit to a fixed way",
      [#(1, facing_7)],
      Some(facing_7),
      Some(a_fixed_way()),
      [],
    ),
    #(
      "a unit to the spawn's facing",
      [#(1, facing_7)],
      Some(facing_7),
      Some(a_home_way()),
      [],
    ),
    #("a unit to no face", [#(1, facing_7)], Some(facing_7), None, []),
    #(
      "a unit to the same unit",
      [#(1, facing_7)],
      Some(facing_7),
      Some(facing_7),
      [#(7, [1])],
    ),
    #(
      "no face to a unit, beside a creature that already faces unit 7",
      [#(2, facing_7)],
      None,
      Some(creature_turn.Unit(unit_id: 9)),
      [#(7, [2]), #(9, [1])],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, held, was, now, expected) = row
    let after =
      facers.changed(facers: holding(held:), creature_id: 1, was:, now:)
    assert facing_each(facers: after) == expected as name
    assert expected != [] || after == facers.new()
      as { name <> ": the emptied key is dropped" }
  })
}

pub fn facers_keep_two_creatures_on_one_unit_apart_test() -> Nil {
  use <- owned_test.run(5000)
  let facing_7 = creature_turn.Unit(unit_id: 7)
  let both = holding(held: [#(1, facing_7), #(2, facing_7)])
  assert facing_each(facers: both) == [#(7, [1, 2])]
    as "two creatures that face unit 7 are both held under it"
  let without_one =
    facers.changed(
      facers: both,
      creature_id: 1,
      was: Some(facing_7),
      now: Some(a_point()),
    )
  assert facing_each(facers: without_one) == [#(7, [2])]
    as "one turning away leaves the other under the unit"
  let without_both =
    facers.changed(
      facers: without_one,
      creature_id: 2,
      was: Some(facing_7),
      now: None,
    )
  assert without_both == facers.new() as "the last one leaving drops the key"
  let twice = holding(held: [#(1, facing_7), #(1, facing_7)])
  assert facing_each(facers: twice) == [#(7, [1])]
    as "a creature told twice that it faces the unit is held once"
  let none_held =
    facers.changed(
      facers: holding(held: [#(2, facing_7)]),
      creature_id: 1,
      was: Some(facing_7),
      now: None,
    )
  assert facing_each(facers: none_held) == [#(7, [2])]
    as "a creature the index never held, said to leave, takes no other creature with it"
}
