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
//// - `World 1336`: the Ruins of Kel Voreth, type 11, a dungeon, the one that is built. A
////   player alone has its own copy, the instance its character's id; a group shares one copy,
////   the instance the group's id below zero, so it is none of a character's (the issue's
////   decision). `World 3009` is a dungeon that is not built: each character keeps its own.

import character/world_entry_support as support
import genesis_prime/character/character
import genesis_prime/character/group/group
import genesis_prime/character/residence/residence_map.{
  GroupCopy, Leaves, NoDungeonCopy, OwnCopy, Refused, Stays,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{HeldResidence}
import gleam/list
import gleam/option.{type Option, None, Some}
import qcheck
import support/fixture_tables
import support/group_feature_support as feature_support
import support/groups_rule_support as groups
import support/place_support
import support/visit_support
import tools/owned_test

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
        place: support.landing_place(),
        holding: held,
        outcome: Leaves,
        why: "a place in another world is another map",
      ),
      Row(
        current: MapId(world_id: 426, instance: 0),
        place: support.landing_place(),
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
      Row(
        current: MapId(world_id: 1336, instance: 7),
        place: place_support.in_kel_voreth(),
        holding: None,
        outcome: Stays,
        why: "a place in the character's own copy of the dungeon is in the map it is in",
      ),
    ],
    fn(row) {
      assert residence_map.go_outcome(
          tables: fixture_tables.shared(),
          current: row.current,
          place: row.place,
          residence: row.holding,
          character_id: store.character_id(7),
        )
        == row.outcome
        as row.why
    },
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
      tables:,
      place:,
      residence: held,
      character_id: store.character_id(character_id),
      group_id: 0,
      held: None,
    )
  }
  assert map(place_support.in_kel_voreth(), 7)
    == MapId(world_id: 1336, instance: 7)
    as "a stored place inside the dungeon is in the character's own copy"
  assert map(place_support.in_kel_voreth(), 8)
    == MapId(world_id: 1336, instance: 8)
    as "another character has another copy"
  assert map(entrance_side_place(), 7) == MapId(world_id: 22, instance: 0)
    as "an open world is the one shared map"
  assert map(support.skyplot_place(), 7) == MapId(world_id: 1229, instance: 5)
    as "the Skyplot is still the residence's map"
  // A visit hands the home it enters in the place of the player's own.
  assert residence_map.map_of(
      tables:,
      place: support.skyplot_place(),
      residence: Some(visit_support.yard()),
      character_id: store.character_id(7),
      group_id: 0,
      held: None,
    )
    == visit_support.map_of(visit_support.visited_id)
    as "the home entered's map, whoever joins it"
  let go = fn(current: MapId, place: Place) {
    residence_map.go_outcome(
      tables:,
      current:,
      place:,
      residence: None,
      character_id: store.character_id(7),
    )
  }
  assert go(MapId(world_id: 1336, instance: 7), place_support.in_kel_voreth())
    == Stays
    as "`!go` inside one's own copy stays in it"
  assert go(MapId(world_id: 22, instance: 0), place_support.in_kel_voreth())
    == Leaves
    as "`!go` from outside leaves for one's own copy"
  assert go(MapId(world_id: 1336, instance: 8), place_support.in_kel_voreth())
    == Stays
    as "a move inside a dungeon stays in the copy it is in, whosever it is"
  assert go(MapId(world_id: 1336, instance: 7), entrance_side_place()) == Leaves
    as "a place outside the dungeon leaves it"
}

/// A place inside World 3009, a dungeon that is not built.
fn unbuilt_dungeon_place() -> Place {
  place_support.at(world_id: 3009, world_zone_id: 0, x: 0.0, y: 0.0, z: 0.0)
}

type Owned {
  Owned(
    place: Place,
    group_id: Int,
    map: MapId,
    stand: residence_map.Stand,
    why: String,
  )
}

pub fn a_dungeon_copy_belongs_to_the_group_or_to_the_player_alone_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  list.each(
    [
      Owned(
        place: place_support.in_kel_voreth(),
        group_id: 0,
        map: MapId(world_id: 1336, instance: 7),
        stand: OwnCopy,
        why: "alone: its own copy",
      ),
      Owned(
        place: place_support.in_kel_voreth(),
        group_id: 5,
        map: MapId(world_id: 1336, instance: -5),
        stand: GroupCopy(group_id: 5),
        why: "in a group: the group's copy",
      ),
      Owned(
        place: entrance_side_place(),
        group_id: 5,
        map: MapId(world_id: 22, instance: 0),
        stand: NoDungeonCopy,
        why: "an open world is the one shared map, group or not",
      ),
      Owned(
        place: support.skyplot_place(),
        group_id: 5,
        map: MapId(world_id: 1229, instance: 5),
        stand: NoDungeonCopy,
        why: "the Skyplot is still the residence's map",
      ),
      Owned(
        place: unbuilt_dungeon_place(),
        group_id: 5,
        map: MapId(world_id: 3009, instance: 7),
        stand: NoDungeonCopy,
        why: "a dungeon that is not built gives each character its own copy",
      ),
    ],
    fn(row) {
      let map =
        residence_map.map_of(
          tables:,
          place: row.place,
          residence: Some(HeldResidence(
            residence_id: 5,
            housing_property_info_id: 35,
          )),
          character_id: store.character_id(7),
          group_id: row.group_id,
          held: None,
        )
      assert #(map, residence_map.stand(tables:, map:)) == #(row.map, row.stand)
        as row.why
    },
  )
}

pub fn no_group_and_no_character_share_a_copy_test() -> Nil {
  use <- owned_test.run(10_000)
  // Small ids, so that the two often name one group or one character.
  let player =
    qcheck.tuple2(
      qcheck.bounded_int(from: 1, to: 6),
      qcheck.bounded_int(from: 0, to: 6),
    )
  use #(first, second) <- qcheck.given(qcheck.tuple2(player, player))
  let owner = fn(row: #(Int, Int)) {
    case row.1 {
      0 -> Ok(row.0)
      group_id -> Error(group_id)
    }
  }
  let copy = fn(row: #(Int, Int)) {
    residence_map.copy_instance(
      character_id: store.character_id(row.0),
      group_id: row.1,
    )
  }
  assert { copy(first) == copy(second) } == { owner(first) == owner(second) }
    as "one address for one owner, and never one address for two"
}

/// The map the join of a move inside the world asks for, from a character whose group
/// feature holds that it stands in `map`, in the group of `group_id` (0 for none).
fn rejoins(map map: MapId, group_id group_id: Int) -> MapId {
  let #(_, played, unit) = support.entering_played(class_id: 4, level: 22)
  let #(feature, _) =
    group.entered(
      group: played.group,
      connection: ConnectionId(1),
      card: groups.card(1),
      map:,
      stand: residence_map.stand(tables: fixture_tables.shared(), map:),
    )
  let group = case group_id {
    0 -> feature
    _ ->
      feature_support.in_group(
        state: feature,
        number: group_id,
        leader: groups.id(1),
        others: [],
      )
  }
  let played = character.State(..played, group:)
  let assert [asked] =
    support.rejoin_maps(
      character: played,
      entered: unit,
      landing: place_support.in_kel_voreth(),
    )
    as "one map is asked"
  asked
}

pub fn a_move_inside_a_dungeon_stays_in_its_copy_test() -> Nil {
  use <- owned_test.run(60_000)
  let group_copy = MapId(world_id: 1336, instance: -5)
  // The rows of the join: the Holocrypt of a dungeon and the join after a lost map are both
  // this one, with the group the character is in when it asks.
  list.each(
    [
      #(group_copy, 0, "it left the group since"),
      #(group_copy, 9, "it is in another group since"),
      #(MapId(world_id: 1336, instance: 42), 9, "it joined a group since"),
    ],
    fn(row) {
      let #(map, group_id, why) = row
      assert rejoins(map:, group_id:) == map as why
    },
  )
  // A `!go` to a place of the dungeon it stands in.
  list.each([group_copy, MapId(world_id: 1336, instance: 8)], fn(current) {
    assert residence_map.go_outcome(
        tables: fixture_tables.shared(),
        current:,
        place: place_support.in_kel_voreth(),
        residence: None,
        character_id: store.character_id(7),
      )
      == Stays
      as "`!go` in the dungeon stays in the copy"
  })
}
