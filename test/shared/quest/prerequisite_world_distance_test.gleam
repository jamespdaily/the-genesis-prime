//// Prerequisite type 16 (`Prerequisite.prerequisiteTypeId.16`, `0x14049e490`), decided for
//// a check whose first unit is the player's own caster. Expected values come from these
//// places.
//// - `0x14049e490`: the objectId names a WorldLocation2 row (no row gives false); the row's
////   worldId must equal the client's current world; the measured number is the straight
////   distance from the first unit's position (x, height, z) to the row's position0 to 2,
////   the row's radius and the second unit are not read; the value is a signed 32-bit number
////   turned to a float.
//// - `0x1404a2010`: comparison 1 is equal, 2 different, 3 above, 4 at least, 5 below, 6 at
////   most, any other code fails.

import genesis_prime/data/table/world_location2
import genesis_prime/shared/quest/prerequisite.{
  type Subject, type Verdict, Fails, NotRead, Passes, Subject,
}
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support
import tools/owned_test

/// The player's world in `prerequisite_support.player` and the world of the location rows
/// below that the player stands in.
const worlds_player = 870

/// The location row 7001: the point (100, 20, 200) of the player's world, radius 5.
fn here() -> world_location2.WorldLocation2 {
  prerequisite_support.location_row(
    id: 7001,
    world: worlds_player,
    radius: 5.0,
    at: #(100.0, 20.0, 200.0),
  )
}

/// A subject whose first unit is the player at this point (x, height, z).
fn standing(at at: #(Float, Float, Float)) -> Subject {
  let pose = prerequisite_support.pose(x: at.0, z: at.2, yaw: 0.0)
  Subject(
    ..prerequisite_support.holding(held: [], second_unit: None),
    player: Some(prerequisite_support.player()),
    positions: prerequisite.Placed(first: pose, second: pose),
    height: Some(at.1),
  )
}

/// What a gate of the one condition (comparison, objectId, value) gives for the subject,
/// with these WorldLocation2 rows.
fn decided(
  condition condition: #(Int, Int, Int),
  locations locations: List(world_location2.WorldLocation2),
  subject subject: Subject,
) -> Verdict {
  let row =
    prerequisite_support.row(id: 1, flags: 0, conditions: [
      #(16, condition.0, condition.1, condition.2),
    ])
  let assert Ok(gate) =
    prerequisite_support.load_with_locations(id: 1, rows: [row], locations:)
    as "a type 16 condition loads whether or not its location row exists"
  prerequisite.check(prerequisite: gate, subject:)
}

/// The verdicts of comparison codes 0 to 7 against the location 7001 and this value, for a
/// player standing at the point (103, 20, 204), five units from it.
fn five_away(value value: Int) -> List(#(Int, Verdict)) {
  list.map([0, 1, 2, 3, 4, 5, 6, 7], fn(code) {
    #(
      code,
      decided(
        condition: #(code, 7001, value),
        locations: [here()],
        subject: standing(at: #(103.0, 20.0, 204.0)),
      ),
    )
  })
}

pub fn type_16_compare_codes_decide_by_the_clients_rules_test() -> Nil {
  use <- owned_test.run(5000)
  assert five_away(value: 4)
    == [
      #(0, Fails),
      #(1, Fails),
      #(2, Passes),
      #(3, Passes),
      #(4, Passes),
      #(5, Fails),
      #(6, Fails),
      #(7, Fails),
    ]
    as "a distance of 5 against 4: different, above and at least hold; codes 0 and 7 fail"
  assert five_away(value: 6)
    == [
      #(0, Fails),
      #(1, Fails),
      #(2, Passes),
      #(3, Fails),
      #(4, Fails),
      #(5, Passes),
      #(6, Passes),
      #(7, Fails),
    ]
    as "a distance of 5 against 6: different, below and at most hold; codes 0 and 7 fail"
}

pub fn type_16_distance_equal_to_the_value_test() -> Nil {
  use <- owned_test.run(5000)
  assert five_away(value: 5)
    == [
      #(0, Fails),
      #(1, Passes),
      #(2, Fails),
      #(3, Fails),
      #(4, Passes),
      #(5, Fails),
      #(6, Passes),
      #(7, Fails),
    ]
    as "a distance of 5 against 5: equal, at least and at most hold; different, above and below fail"
}

pub fn type_16_distance_is_three_dimensional_test() -> Nil {
  use <- owned_test.run(5000)
  assert decided(
      condition: #(1, 7001, 3),
      locations: [here()],
      subject: standing(at: #(100.0, 23.0, 200.0)),
    )
    == Passes
    as "the same x and z with a height 3 above the row's is a distance of 3, not 0"
  assert decided(
      condition: #(1, 7001, 13),
      locations: [here()],
      subject: standing(at: #(103.0, 24.0, 212.0)),
    )
    == Passes
    as "offsets 3, 4 and 12 are a distance of 13: the height is one of the three terms"
}

pub fn type_16_other_world_than_the_players_is_false_test() -> Nil {
  use <- owned_test.run(5000)
  let elsewhere =
    prerequisite_support.location_row(
      id: 7001,
      world: worlds_player + 1,
      radius: 5.0,
      at: #(100.0, 20.0, 200.0),
    )
  list.each([1, 2, 3, 4, 5, 6], fn(code) {
    let on_the_spot = #(code, 7001, 0)
    assert decided(
        condition: on_the_spot,
        locations: [elsewhere],
        subject: standing(at: #(100.0, 20.0, 200.0)),
      )
      == Fails
      as "a row of another world than the player's fails for every code, whatever the distance"
  })
  assert decided(
      condition: #(1, 7001, 0),
      locations: [elsewhere],
      subject: Subject(..standing(at: #(100.0, 20.0, 200.0)), height: None),
    )
    == Fails
    as "the world is compared before the height: a row of another world is false for a player whose height is unknown"
  assert decided(
      condition: #(1, 7001, 0),
      locations: [here()],
      subject: standing(at: #(100.0, 20.0, 200.0)),
    )
    == Passes
    as "the same gate with the row in the player's world holds at distance 0"
}

pub fn type_16_missing_world_location_row_is_false_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([1, 2, 3, 4, 5, 6], fn(code) {
    list.each([7001 + 1, 0], fn(object_id) {
      assert decided(
          condition: #(code, object_id, 0),
          locations: [here()],
          subject: standing(at: #(100.0, 20.0, 200.0)),
        )
        == Fails
        as "an objectId with no WorldLocation2 row, the objectId 0 among them, is false for every code"
    })
  })
  assert decided(
      condition: #(2, 7002, 0),
      locations: [here()],
      subject: prerequisite.bare_subject(),
    )
    == Fails
    as "the row lookup comes before any unit is read: a check with no unit gives false too"
}

pub fn type_16_negative_value_is_a_negative_float_test() -> Nil {
  use <- owned_test.run(5000)
  let verdicts = fn(value) {
    list.map([1, 2, 3, 4, 5, 6], fn(code) {
      decided(
        condition: #(code, 7001, value),
        locations: [here()],
        subject: standing(at: #(100.0, 20.0, 200.0)),
      )
    })
  }
  let expected = [Fails, Passes, Passes, Passes, Fails, Fails]
  assert verdicts(-1) == expected
    as "a distance of 0 is above and at least -1, never at most or below it"
  assert verdicts(4_294_967_295) == expected
    as "the table's 32 bits 0xFFFFFFFF are -1, not 4294967295"
}

pub fn type_16_does_not_read_the_rows_radius_test() -> Nil {
  use <- owned_test.run(5000)
  let with_radius = fn(radius) {
    prerequisite_support.location_row(
      id: 7001,
      world: worlds_player,
      radius:,
      at: #(100.0, 20.0, 200.0),
    )
  }
  list.each([0, 4, 5, 6, 100], fn(value) {
    list.each([1, 2, 3, 4, 5, 6], fn(code) {
      let at = fn(radius) {
        decided(
          condition: #(code, 7001, value),
          locations: [with_radius(radius)],
          subject: standing(at: #(103.0, 20.0, 204.0)),
        )
      }
      assert at(0.0) == at(5.0) && at(5.0) == at(1000.0)
        as "rows that differ only in radius give the same verdict"
    })
  })
  // The player is 5 away (3, 0, 4): a radius of 0 or 1000 does not move the verdict.
  let decided_with = fn(radius, code) {
    decided(
      condition: #(code, 7001, 5),
      locations: [with_radius(radius)],
      subject: standing(at: #(103.0, 20.0, 204.0)),
    )
  }
  assert decided_with(0.0, 1) == Passes
    as "at distance 5, equal to 5 passes with a radius of 0"
  assert decided_with(1000.0, 5) == Fails
    as "at distance 5, below 5 fails with a radius of 1000"
}

pub fn type_16_without_a_height_is_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  let condition = #(6, 7001, 100)
  assert decided(
      condition:,
      locations: [here()],
      subject: standing(at: #(103.0, 20.0, 204.0)),
    )
    == Passes
    as "with the height held the gate is decided"
  assert decided(
      condition:,
      locations: [here()],
      subject: Subject(..standing(at: #(103.0, 20.0, 204.0)), height: None),
    )
    == NotRead(prerequisite_type: 16)
    as "a first unit whose height the server does not hold leaves the gate not read, not false"
  assert decided(
      condition:,
      locations: [here()],
      subject: Subject(
        ..standing(at: #(103.0, 20.0, 204.0)),
        positions: prerequisite.NotPlaced,
      ),
    )
    == NotRead(prerequisite_type: 16)
    as "a first unit with no place held is not read either"
  assert decided(
      condition:,
      locations: [here()],
      subject: Subject(..standing(at: #(103.0, 20.0, 204.0)), player: None),
    )
    == NotRead(prerequisite_type: 16)
    as "a check with no player has no current world to compare, so it is not read"
}
