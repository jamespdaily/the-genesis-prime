//// Which map a character joins by the residence it holds, and what a `!go` does about it
//// (`genesis_prime/character/residence/residence_map`). Expected values come from these places.
//// - `HousingMapInfo 1`, `World 1229` (`skyplot_property_test`): the Skyplot is World 1229, and
////   `WorldLocation2 17419` is a place in it.
//// - `opcode.0xad`: a map change is the client's world change; a `!go` into the Skyplot with no
////   residence has no house map to take the player to, so the design's choice is one system line
////   and no move (the issue's decision).
//// - The residence id is the map's instance (the issue's decision); the instance of a place
////   outside the Skyplot, or of a character with no residence, is 0 (a marked guess: the map
////   registry starts one map per `MapId`).

import character/world_entry_support as support
import genesis_prime/character/residence/residence_map.{Leaves, Refused, Stays}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/store/store.{HeldResidence}
import gleam/list
import gleam/option.{type Option, None, Some}
import support/place_support
import tools/owned_test

/// A place in World 426, the world of WorldLocation2 rows the other entry tests move to.
fn in_world_426() -> Place {
  place_support.at(
    world_id: 426,
    world_zone_id: 648,
    x: 4098.16015625,
    y: -665.9780883789062,
    z: -5165.10009765625,
  )
}

type Row {
  Row(
    current: MapId,
    place: Place,
    holding: Option(store.HeldResidence),
    outcome: residence_map.GoOutcome,
    why: String,
  )
}

pub fn a_go_outcome_refuses_the_skyplot_without_a_residence_and_stays_only_in_the_same_map_test() -> Nil {
  use <- owned_test.run(10_000)
  let skyplot = support.skyplot_place()
  let held = Some(HeldResidence(residence_id: 5, housing_property_info_id: 35))
  list.each(
    [
      Row(
        current: MapId(world_id: 1229, instance: 0),
        place: skyplot,
        holding: held,
        outcome: Leaves,
        why: "the same world, but the map of residence 5 is another map than instance 0: the player leaves",
      ),
      Row(
        current: MapId(world_id: 1229, instance: 5),
        place: skyplot,
        holding: held,
        outcome: Stays,
        why: "the map the player would join is the map it is in",
      ),
      Row(
        current: MapId(world_id: 1229, instance: 5),
        place: in_world_426(),
        holding: held,
        outcome: Leaves,
        why: "a place in another world is another map",
      ),
      Row(
        current: MapId(world_id: 426, instance: 0),
        place: in_world_426(),
        holding: None,
        outcome: Stays,
        why: "outside the Skyplot, with no residence, instance 0 is the map the player is in",
      ),
      Row(
        current: MapId(world_id: 1229, instance: 0),
        place: skyplot,
        holding: None,
        outcome: Refused,
        why: "the Skyplot with no residence has no map to join: refused, even from the Skyplot",
      ),
      Row(
        current: MapId(world_id: 426, instance: 0),
        place: skyplot,
        holding: None,
        outcome: Refused,
        why: "the Skyplot with no residence has no map to join: refused from another world",
      ),
    ],
    fn(row) {
      assert residence_map.go_outcome(
          current: row.current,
          place: row.place,
          residence: row.holding,
        )
        == row.outcome
        as row.why
    },
  )
}
