//// The talk, use, choice and checklist objectives of the client's quests, by what the placement
//// does for each objective's creature.

import genesis_prime/data/table/loader/store
import genesis_prime/map/objective_spawn.{type StepGroup}
import genesis_prime/shared/creature/spawn.{type Row}

/// What the placement does for the steps: the objective ids of each group and the quests
/// whose every step objective has a stand.
pub type Placement {
  Placement(
    groups: List(#(StepGroup, List(Int))),
    quests: Int,
    quests_closed: Int,
  )
}

/// The placement's outcome for each step objective, given the stored rows.
pub fn placement(
  tables tables: store.Tables,
  stored stored: List(Row),
) -> Placement {
  let _ = tables
  let _ = stored
  Placement(groups: [], quests: 0, quests_closed: 0)
}

/// The placement as the coverage output prints it.
pub fn render_placement(placement placement: Placement) -> String {
  let _ = placement
  ""
}

/// The quest ids of this group.
pub fn placement_ids(
  placement placement: Placement,
  group group: StepGroup,
) -> List(Int) {
  let _ = placement
  let _ = group
  []
}

/// The plain name of a group, as the coverage prints it.
pub fn group_label(group group: StepGroup) -> String {
  let _ = group
  ""
}
