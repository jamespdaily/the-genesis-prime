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
//// - `World 1336`: the Ruins of Kel Voreth, type 11, a dungeon. A dungeon's instance is the
////   character's id, so each character has its own copy (a marked guess: a player enters alone,
////   the issue's decision).

import character/world_entry_support as support
import genesis_prime/character/residence/residence_map.{Leaves, Refused, Stays}
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/store/store.{HeldResidence}
import gleam/list
import gleam/option.{type Option, None, Some}
import support/fixture_tables
import support/place_support
import tools/owned_test

type Row {
  Row(
    current: MapId,
    place: Place,
    dungeon: Bool,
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
        dungeon: False,
        holding: held,
        outcome: Leaves,
        why: "the same world, but the map of residence 5 is another map than instance 0: the player leaves",
      ),
      Row(
        current: MapId(world_id: 1229, instance: 5),
        place: skyplot,
        dungeon: False,
        holding: held,
        outcome: Stays,
        why: "the map the player would join is the map it is in",
      ),
      Row(
        current: MapId(world_id: 1229, instance: 5),
        place: support.landing_place(),
        dungeon: False,
        holding: held,
        outcome: Leaves,
        why: "a place in another world is another map",
      ),
      Row(
        current: MapId(world_id: 426, instance: 0),
        place: support.landing_place(),
        dungeon: False,
        holding: None,
        outcome: Stays,
        why: "outside the Skyplot, with no residence, instance 0 is the map the player is in",
      ),
      Row(
        current: MapId(world_id: 1229, instance: 0),
        place: skyplot,
        dungeon: False,
        holding: None,
        outcome: Refused,
        why: "the Skyplot with no residence has no map to join: refused, even from the Skyplot",
      ),
      Row(
        current: MapId(world_id: 426, instance: 0),
        place: skyplot,
        dungeon: False,
        holding: None,
        outcome: Refused,
        why: "the Skyplot with no residence has no map to join: refused from another world",
      ),
      Row(
        current: MapId(world_id: 1336, instance: 7),
        place: kel_voreth_place(),
        dungeon: True,
        holding: None,
        outcome: Stays,
        why: "a place in the character's own copy of the dungeon is in the map it is in",
      ),
    ],
    fn(row) {
      assert residence_map.go_outcome(
          current: row.current,
          place: row.place,
          residence: row.holding,
          character_id: 7,
          dungeon: row.dungeon,
        )
        == row.outcome
        as row.why
    },
  )
}

/// The dungeon's start, WorldLocation2 40297 to the metre.
fn kel_voreth_place() -> Place {
  place_support.at(
    world_id: 1336,
    world_zone_id: 1662,
    x: 116.5,
    y: -873.8,
    z: 64.9,
  )
}

/// A place in World 22, beside the dungeon's entrance.
fn entrance_side_place() -> Place {
  place_support.at(
    world_id: 22,
    world_zone_id: 1551,
    x: -756.6,
    y: -795.0,
    z: -435.7,
  )
}

pub fn a_dungeon_gives_each_character_its_own_copy_and_other_worlds_give_the_shared_map_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let held = Some(HeldResidence(residence_id: 5, housing_property_info_id: 35))
  let map = fn(place: Place, character_id: Int) {
    residence_map.map_of(
      place:,
      residence: held,
      character_id:,
      dungeon: dungeon.is_dungeon(
        tables:,
        world_id: start_place.world_id(place),
      ),
    )
  }
  assert map(kel_voreth_place(), 7) == MapId(world_id: 1336, instance: 7)
    as "a stored place inside the dungeon is in the character's own copy"
  assert map(kel_voreth_place(), 8) == MapId(world_id: 1336, instance: 8)
    as "another character has another copy"
  assert map(entrance_side_place(), 7) == MapId(world_id: 22, instance: 0)
    as "an open world is the one shared map"
  assert map(support.skyplot_place(), 7) == MapId(world_id: 1229, instance: 5)
    as "the Skyplot is still the residence's map"
  let go = fn(current: MapId, place: Place) {
    residence_map.go_outcome(
      current:,
      place:,
      residence: None,
      character_id: 7,
      dungeon: dungeon.is_dungeon(
        tables:,
        world_id: start_place.world_id(place),
      ),
    )
  }
  assert go(MapId(world_id: 1336, instance: 7), kel_voreth_place()) == Stays
    as "`!go` inside one's own copy stays in it"
  assert go(MapId(world_id: 22, instance: 0), kel_voreth_place()) == Leaves
    as "`!go` from outside leaves for one's own copy"
  assert go(MapId(world_id: 1336, instance: 8), kel_voreth_place()) == Leaves
    as "another character's copy is another map"
  assert go(MapId(world_id: 1336, instance: 7), entrance_side_place()) == Leaves
    as "a place outside the dungeon leaves it"
}
