//// What a path mission of the Soldier's and the Explorer's kill and use types counts: its
//// object row's creature or target group and count. The types are PathMission's
//// `pathMissionTypeEnum` 4 (assassinate), 5 and 6 (activate), 7 (SWAT) and 17 (the
//// Explorer's activate). Read by the count of a mission and by the checklist index of the
//// spawns a checklist mission names.

import genesis_prime/data/table/id.{
  PathExplorerActivateId, PathSoldierActivateId, PathSoldierAssassinateId,
  PathSoldierSWATId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_explorer_activate
import genesis_prime/data/table/path_mission.{type PathMission}
import genesis_prime/data/table/path_soldier_activate
import genesis_prime/data/table/path_soldier_assassinate
import genesis_prime/data/table/path_soldier_swat
import genesis_prime/data/world/target_group
import gleam/result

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

pub const assassinate = 4

pub const activate = 5

pub const timed_activate = 6

pub const swat = 7

pub const explorer_activate = 17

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
