//// What a path mission of the Soldier's and the Explorer's kill and use types counts: its
//// object row's creature or target group and count. The types are PathMission's
//// `pathMissionTypeEnum` 4 (assassinate), 5 and 6 (activate), 7 (SWAT) and 17 (the
//// Explorer's activate); a creature whose `pathMissionIdSoldier` names a mission of types 4
//// to 7 is that mission's beacon (client `0x140570810`).

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2Id, PathExplorerActivateId, PathSoldierActivateId,
  PathSoldierAssassinateId, PathSoldierSWATId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_explorer_activate
import genesis_prime/data/table/path_mission.{type PathMission}
import genesis_prime/data/table/path_soldier_activate
import genesis_prime/data/table/path_soldier_assassinate
import genesis_prime/data/table/path_soldier_swat
import genesis_prime/data/world/target_group
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// How a mission counts a target.
pub type Counting {
  /// One for each kill.
  Kills
  /// One for each use (`soldierActivateModeEnum` 0).
  Uses
  /// One bit for each unit used, at the checklist index its unit carries
  /// (`soldierActivateModeEnum` 1 and 2, and every Explorer's activate mission).
  Checklist
}

/// What one mission names: a creature (0 for none) or a target group (0 for none), how many
/// times and how they are counted.
pub type Target {
  Target(creature_id: Int, group_id: Int, count: Int, counting: Counting)
}

const assassinate = 4

const activate = 5

const timed_activate = 6

const swat = 7

const explorer_activate = 17

/// The types a Soldier's beacon starts.
const beacon_types = [assassinate, activate, timed_activate, swat]

/// The types a player counts by using a unit.
const use_types = [activate, timed_activate, explorer_activate]

/// What the mission counts, or `Error(Nil)` for a mission of another type, one whose object
/// row is missing and one that names neither a creature nor a group.
pub fn of_mission(
  tables tables: table_store.Tables,
  mission mission: PathMission,
) -> Result(Target, Nil) {
  let object = mission.object_id
  use target <- result.try(case mission.path_mission_type_enum {
    type_ if type_ == assassinate ->
      path_soldier_assassinate.get(
        tables:,
        id: PathSoldierAssassinateId(object),
      )
      |> result.map(fn(row) {
        Target(row.creature2_id, row.target_group_id, row.count, Kills)
      })
    type_ if type_ == swat ->
      path_soldier_swat.get(tables:, id: PathSoldierSWATId(object))
      |> result.map(fn(row) {
        Target(row.creature2_id, row.target_group_id, row.count, Kills)
      })
    type_ if type_ == activate || type_ == timed_activate ->
      path_soldier_activate.get(tables:, id: PathSoldierActivateId(object))
      |> result.map(fn(row) {
        let counting = case row.soldier_activate_mode_enum {
          0 -> Uses
          _ -> Checklist
        }
        Target(row.creature2_id, row.target_group_id, row.count, counting)
      })
    type_ if type_ == explorer_activate ->
      path_explorer_activate.get(tables:, id: PathExplorerActivateId(object))
      |> result.map(fn(row) {
        Target(row.creature2_id, row.target_group_id, row.count, Checklist)
      })
    _ -> Error(Nil)
  })
  case target.creature_id, target.group_id {
    0, 0 -> Error(Nil)
    _, _ -> Ok(target)
  }
}

/// Whether the target names the unit: by its creature, or as a member of its group.
pub fn names(
  tables tables: table_store.Tables,
  target target: Target,
  unit unit: target_group.Unit,
) -> Bool {
  unit.creature_id.value == target.creature_id
  || target.group_id != 0
  && target_group.contains(tables:, group: target.group_id, unit:)
}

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
        && case of_mission(tables:, mission:) {
          Ok(target) -> names(tables:, target:, unit:)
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
