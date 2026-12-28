//// Which map a character joins at a place, and what a `!go` does about it.
////
//// ```
//// place in the Skyplot, residence held  ─▶ MapId(1229, residence id)
//// place in the Skyplot, no residence    ─▶ no map (a `!go` is refused)
//// place in a built dungeon, alone      ─▶ MapId(world, character id)
//// place in a built dungeon, in a group ─▶ MapId(world, minus the group id)
//// place in another dungeon             ─▶ MapId(world, character id)
//// any other place                       ─▶ MapId(world, 0)
//// ```
////
//// - The client keeps no map of its own for a residence: a map change is its world change
////   (`opcode.0xad`), so the server picks the map. The map registry starts one map per
////   `MapId`, so the residence id as the instance gives each residence its own map. It is this
////   project's marked guess: no table or recording names an instance.
//// - A built dungeon (genesis_prime/data/world/dungeon) has one copy for each player alone and
////   one for each group, so no registry of copies is needed. Character ids and group ids are
////   positive, so the two never share a number. A group id is not used again while the server
////   runs (`groups_rule`), and a saved place may hold one for longer, so a login also asks
////   whether the copy was made new since its save (genesis_prime/map/dungeon_copy `in_use`).
////   The number stays inside the server: no message carries it.
//// - A move inside a built dungeon (the Holocrypt, a lost map, a `!go`) stays in the copy the
////   player is in, whatever its group is by then.
//// - A dungeon-kind world that is not built gives each character its own copy.
//// - Instance 0, for a place outside the Skyplot and the dungeons, or a character with no
////   residence, is the open world's one map. It is this project's marked guess: no table or
////   recording names an instance.
//// - The Skyplot's world id is the one `skyplot_property` finds in the tables; a test holds the
////   two equal.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/store/store
import gleam/bool
import gleam/option.{type Option, None, Some}
import gleam/result

/// The Skyplot's World.
pub const skyplot_world_id = start_place.skyplot_world

/// Whether a place is in the Skyplot, the world of every home's plot.
pub fn on_a_plot(place place: Place) -> Bool {
  start_place.world_id(place) == skyplot_world_id
}

/// The type of the player's own residence in the 0x04DF record. The client reads 5 as a
/// community residence, 2 as one that takes contributions and 3 as one that skips the distance
/// logic; 0, 1 and 4 act alike for an owner. 1 is bezgelor's value for an owned house, taken as
/// this project's marked guess.
pub const own_residence_type = 1

/// The map a place gives a character: the residence's own map in the Skyplot, none there with
/// no residence, the copy of a dungeon for the player in the group `group_id` (0 for none),
/// else the open world's map. A dungeon that is not built has no group's copy.
fn map_in(
  tables tables: table_store.Tables,
  world_id world_id: Int,
  residence residence: Option(store.HeldResidence),
  character_id character_id: store.CharacterId,
  group_id group_id: Int,
) -> Option(MapId) {
  case world_id == skyplot_world_id, residence {
    True, Some(held) -> Some(MapId(world_id:, instance: held.residence_id))
    True, None -> None
    False, _ -> {
      let instance = case
        is_built_dungeon(tables:, world_id:),
        dungeon.is_dungeon(tables:, world_id:)
      {
        True, _ -> copy_instance(character_id:, group_id:)
        False, True -> store.character_id_number(character_id)
        False, False -> 0
      }
      Some(MapId(world_id:, instance:))
    }
  }
}

fn is_built_dungeon(
  tables tables: table_store.Tables,
  world_id world_id: Int,
) -> Bool {
  result.is_ok(dungeon.by_world(tables:, world_id:))
}

/// What a map is to the groups: no copy of a built dungeon, one player's own, or a group's.
pub type Stand {
  NoDungeonCopy
  OwnCopy
  GroupCopy(group_id: Int)
}

/// What the map is to the groups.
pub fn stand(tables tables: table_store.Tables, map map: MapId) -> Stand {
  case is_built_dungeon(tables:, world_id: map.world_id), map.instance < 0 {
    False, _ -> NoDungeonCopy
    True, True -> GroupCopy(group_id: -map.instance)
    True, False -> OwnCopy
  }
}

/// The instance of the copy of a built dungeon that the character enters, in the group
/// `group_id` (0 for none).
pub fn copy_instance(
  character_id character_id: store.CharacterId,
  group_id group_id: Int,
) -> Int {
  instance_of(number: store.character_id_number(character_id), group_id:)
}

/// `copy_instance` of the character of this number, as the groups service names one.
pub fn instance_of(number number: Int, group_id group_id: Int) -> Int {
  case group_id {
    0 -> number
    _ -> group_instance(group_id:)
  }
}

/// The instance of the copy of a built dungeon that the group `group_id` shares.
pub fn group_instance(group_id group_id: Int) -> Int {
  -group_id
}

/// The map a character joins at `place`: the built dungeon's copy `held` that it is in or was
/// saved in, when the place lies in that dungeon, else the map of the place for a player in the
/// group `group_id`. A place in the Skyplot with no residence joins instance 0 (a marked
/// guess), which nothing should reach: a `!go` and the house recall refuse that case, and a
/// login with no residence of its own either leaves the plots or enters another player's home,
/// whose residence is the one given here.
pub fn map_of(
  tables tables: table_store.Tables,
  place place: Place,
  residence residence: Option(store.HeldResidence),
  character_id character_id: store.CharacterId,
  group_id group_id: Int,
  held held: Option(MapId),
) -> MapId {
  let world_id = start_place.world_id(place)
  let built = is_built_dungeon(tables:, world_id:)
  case held {
    Some(held) if built && held.world_id == world_id -> held
    Some(_) | None ->
      map_in(tables:, world_id:, residence:, character_id:, group_id:)
      |> option.unwrap(MapId(world_id:, instance: 0))
  }
}

/// What a `!go` to a place does for a character in a map.
pub type GoOutcome {
  /// One system line and no move.
  Refused
  /// The player is placed in the map it is in.
  Stays
  /// The player leaves the map for the map of the place.
  Leaves
}

/// What a `!go` to `place` does for a character in the map `current` holding `residence`: it
/// is refused when the place is in the Skyplot and there is no residence, stays in the built
/// dungeon it is in or when the map the character would join is the map it is in, and otherwise
/// leaves it.
pub fn go_outcome(
  tables tables: table_store.Tables,
  current current: MapId,
  place place: Place,
  residence residence: Option(store.HeldResidence),
  character_id character_id: store.CharacterId,
) -> GoOutcome {
  let world_id = start_place.world_id(place)
  use <- bool.guard(
    when: current.world_id == world_id && is_built_dungeon(tables:, world_id:),
    return: Stays,
  )
  case map_in(tables:, world_id:, residence:, character_id:, group_id: 0) {
    None -> Refused
    Some(map) if map == current -> Stays
    Some(_) -> Leaves
  }
}
