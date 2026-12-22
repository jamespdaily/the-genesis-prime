//// What a path mission of the Soldier's and the Explorer's kill and use types counts.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_mission.{type PathMission}
import genesis_prime/data/world/target_group
import gleam/set.{type Set}

/// How a mission counts a target.
pub type Counting {
  Kills
  Uses
  Checklist
}

/// What one mission names: a creature (0 for none) or a target group (0 for none), how many
/// times and how they are counted.
pub type Target {
  Target(creature_id: Int, group_id: Int, count: Int, counting: Counting)
}

pub fn of_mission(
  tables _tables: table_store.Tables,
  mission _mission: PathMission,
) -> Result(Target, Nil) {
  Error(Nil)
}

pub fn names(
  tables _tables: table_store.Tables,
  target _target: Target,
  unit _unit: target_group.Unit,
) -> Bool {
  False
}

pub fn offers(
  tables _tables: table_store.Tables,
  path _path: Int,
  unit _unit: target_group.Unit,
) -> Bool {
  False
}

pub fn beaconed(
  tables _tables: table_store.Tables,
  creature_ids _creature_ids: List(Int),
) -> Set(Int) {
  set.new()
}
