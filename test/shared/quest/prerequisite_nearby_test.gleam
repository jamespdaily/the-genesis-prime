//// Prerequisite type 31 (genesis_prime/shared/quest/prerequisite): whether the checking
//// player holds a unit of a Creature2 row within the value of itself. Expected values come from
//// these places.
//// - `0x14049ed50`: every unit the client holds is searched, dead ones too; the distance is
////   from the player, in x, y and z, with no hit radius, and a distance equal to the value counts
////   as within. Comparison 1 passes when one is found, 2 when none is, any other fails
////   (`Prerequisite.prerequisiteTypeId.31`).
//// - Prerequisite 11604: type 31, comparison 2, Creature2 31923, value 128.

import genesis_prime/data/table/id.{Creature2Id, PrerequisiteId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/quest/prerequisite.{type Prerequisite, type Subject}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support
import support/character_tables
import support/place_support
import support/shown_creature_support
import tools/owned_test

const brinlanya = 31_923

const another_creature = 31_924

/// A place so far from the player along x and y.
fn away(x x: Float, y y: Float) -> Place {
  place_support.at(
    world_id: 22,
    world_zone_id: 1548,
    x: 100.0 +. x,
    y: 50.0 +. y,
    z: 10.0,
  )
}

fn unit(creature2_id: Int, at: Place, alive: Bool) -> shown.Shown {
  let assert shown.ShownCreature(..) as creature =
    shown_creature_support.a_creature(at:, face: None, faced_yaw: None)
  shown.ShownCreature(
    ..creature,
    creature_id: Creature2Id(creature2_id),
    alive:,
  )
}

/// A player at the origin of `away` whose client holds these units.
fn holding(units: List(shown.Shown)) -> Subject {
  let picture =
    list.index_map(units, fn(unit, index) { #(index + 1, unit) })
    |> dict.from_list
  prerequisite.Subject(
    ..prerequisite_support.holding(held: [], second_unit: None),
    surroundings: Some(
      prerequisite.Surroundings(
        player: away(x: 0.0, y: 0.0),
        held: fn(creature_id) {
          shown.places_of(picture:, creature_id:, now_ms: 0)
        },
      ),
    ),
  )
}

/// The gate of type 31 with this comparison for Creature2 31923 within 128.
fn within_128(comparison: Int) -> Prerequisite {
  prerequisite_support.single(id: 11_604, condition: #(
    31,
    comparison,
    brinlanya,
    128,
  ))
}

pub fn prerequisite_type_31_compares_as_the_client_does_test() -> Nil {
  use <- owned_test.run(60_000)
  let near = unit(brinlanya, away(x: 10.0, y: 0.0), True)
  let corpse = unit(brinlanya, away(x: 10.0, y: 0.0), False)
  let at_the_value = unit(brinlanya, away(x: 128.0, y: 0.0), True)
  let past_the_value = unit(brinlanya, away(x: 128.5, y: 0.0), True)
  let high = unit(brinlanya, away(x: 100.0, y: 100.0), True)
  let above = unit(brinlanya, away(x: 0.0, y: 127.0), True)
  let other = unit(another_creature, away(x: 10.0, y: 0.0), True)
  let pass = prerequisite.Passes
  let fail = prerequisite.Fails
  list.each(
    [
      #(1, [near], pass, "comparison 1, one held"),
      #(1, [], fail, "comparison 1, none held"),
      #(2, [near], fail, "comparison 2, one held"),
      #(2, [], pass, "comparison 2, none held"),
      #(1, [at_the_value], pass, "a distance equal to the value counts"),
      #(2, [at_the_value], fail, "a distance equal to the value counts"),
      #(2, [past_the_value], pass, "past the value"),
      #(2, [high], pass, "141 away in three dimensions, 100 on the ground"),
      #(2, [above], fail, "127 straight above"),
      #(1, [corpse], pass, "a corpse is held until the server removes it"),
      #(2, [corpse], fail, "a corpse is held until the server removes it"),
      #(2, [other], pass, "a unit of another Creature2 row"),
      #(2, [past_the_value, near], fail, "any one of the units held"),
      #(3, [near], fail, "another comparison, one held"),
      #(3, [], fail, "another comparison, none held"),
    ],
    fn(row) {
      let #(comparison, units, verdict, reason) = row
      assert prerequisite.check(
          prerequisite: within_128(comparison),
          subject: holding(units),
        )
        == verdict
        as reason
    },
  )
  // The client's own row.
  let assert Ok(gate) =
    prerequisite.load(
      id: PrerequisiteId(11_604),
      lookups: prerequisite.lookups_of(tables: character_tables.shared()),
    )
    as "the fixture holds Prerequisite 11604"
  assert prerequisite.check(prerequisite: gate, subject: holding([near]))
    == fail
  assert prerequisite.check(prerequisite: gate, subject: holding([])) == pass
  // With no picture of the player's units the condition is not decided.
  assert prerequisite.check(
      prerequisite: gate,
      subject: prerequisite_support.holding(held: [], second_unit: None),
    )
    == prerequisite.NotRead(prerequisite_type: 31)
  // A visibility prerequisite of this type stays undecided, so its unit stays shown.
  assert prerequisite.check_for_visibility(
      prerequisite: gate,
      subject: holding([near]),
    )
    == prerequisite.NotRead(prerequisite_type: 31)
    as "the server decides no unit's visibility by the units the player holds"
  Nil
}
