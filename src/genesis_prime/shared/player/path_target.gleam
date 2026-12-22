//// Which creatures and units a Soldier's or an Explorer's path missions make usable: a
//// creature whose `pathMissionIdSoldier` names a mission of types 4 to 7 is that mission's
//// beacon (client `0x140570810`), and a mission that counts a use offers it. What a mission
//// counts is genesis_prime/data/world/path_mission_target.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_mission.{type PathMission}
import genesis_prime/data/world/path_mission_target
import genesis_prime/data/world/target_group
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// The types a Soldier's beacon starts.
const beacon_types = [
  path_mission_target.assassinate,
  path_mission_target.activate,
  path_mission_target.timed_activate,
  path_mission_target.swat,
]

/// The types a player counts by using a unit.
const use_types = [
  path_mission_target.activate,
  path_mission_target.timed_activate,
  path_mission_target.explorer_activate,
]

/// Whether a player of the path is offered the unit's use for a path mission: it is the
/// beacon of a mission of the path, or a mission of the path counts its use. Whether the
/// character still needs it is the client's to show and the count's to decide.
pub fn offers(
  tables tables: table_store.Tables,
  path path: Int,
  unit unit: target_group.Unit,
) -> Bool {
  case beacon_mission(tables:, creature_id: unit.creature_id.value) {
    Ok(mission) if mission.path_type_enum == path -> True
    Ok(_) | Error(Nil) ->
      list.any(path_mission.all(tables), fn(mission) {
        mission.path_type_enum == path
        && list.contains(use_types, mission.path_mission_type_enum)
        && case path_mission_target.of_mission(tables:, mission:) {
          Ok(target) -> path_mission_target.names(tables:, target:, unit:)
          Error(Nil) -> False
        }
      })
  }
}

/// The mission the creature is the beacon of.
pub fn beacon_mission(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
) -> Result(PathMission, Nil) {
  use creature <- result.try(creature2.get(
    tables:,
    id: Creature2Id(creature_id),
  ))
  use mission <- result.try(path_mission.get(
    tables:,
    id: creature2.path_mission_id_soldier(creature),
  ))
  case list.contains(beacon_types, mission.path_mission_type_enum) {
    True -> Ok(mission)
    False -> Error(Nil)
  }
}

/// The missions whose beacons are among the creatures.
pub fn beaconed(
  tables tables: table_store.Tables,
  creature_ids creature_ids: List(Int),
) -> Set(Int) {
  list.fold(creature_ids, set.new(), fn(missions, creature_id) {
    case beacon_mission(tables:, creature_id:) {
      Ok(mission) -> set.insert(missions, mission.id)
      Error(Nil) -> missions
    }
  })
}
