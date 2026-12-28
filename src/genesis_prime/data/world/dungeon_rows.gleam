//// The rows of the dungeon tables made into the records the rules walk
//// (genesis_prime/data/world/dungeon, dungeon_event), and held to the client's rows.
////
//// ```
//// rows ─▶ each row against the client's rows and the other rows ─▶ all refusals, or
////                                                                  the records
//// ```

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon.{type Dungeon, type Pad}
import genesis_prime/data/world/dungeon_event.{type DungeonEvent}
import gleam/option.{type Option}

/// A row of `dungeon`.
pub type DungeonRow {
  DungeonRow(
    world_id: Int,
    start_location_id: Int,
    exit_creature_id: Int,
    clicked: Bool,
    circle_x: Option(Float),
    circle_z: Option(Float),
    circle_radius: Option(Float),
    fall_height: Option(Float),
    finder_map_id: Option(Int),
  )
}

/// A row of `dungeon_entrance`.
pub type EntranceRow {
  EntranceRow(
    creature_id: Int,
    world_id: Int,
    position: Int,
    return_location_id: Int,
    faction_id: Option(Int),
  )
}

/// A row of `dungeon_event`.
pub type EventRow {
  EventRow(
    event_id: Int,
    world_id: Int,
    timer_objective_id: Int,
    timer_within_ms: Int,
    medal_bronze: Option(Int),
    medal_silver: Option(Int),
    medal_gold: Option(Int),
  )
}

/// A row of `dungeon_goal`.
pub type GoalRow {
  GoalRow(
    objective_id: Int,
    event_id: Int,
    step: Option(Int),
    position: Int,
    kind: String,
    creature_ids: List(Int),
    location_id: Option(Int),
    spent: Bool,
    held: Bool,
    walker_id: Option(Int),
    walk_mark: Option(String),
    opens_with_id: Option(Int),
    opens_after_id: Option(Int),
  )
}

/// A row of `dungeon_pad`.
pub type PadRow {
  PadRow(
    creature_id: Int,
    world_id: Int,
    landing_location_id: Int,
    after_goal_id: Option(Int),
  )
}

/// A row of `dungeon_door`.
pub type DoorRow {
  DoorRow(
    event_id: Int,
    creature_id: Int,
    prop: Int,
    used_creature_id: Option(Int),
  )
}

/// A row of `dungeon_door_goal`.
pub type DoorGoalRow {
  DoorGoalRow(event_id: Int, creature_id: Int, prop: Int, objective_id: Int)
}

/// A row of `dungeon_walk`.
pub type WalkRow {
  WalkRow(event_id: Int, creature_id: Int, opens_goal_id: Int, with_group: Bool)
}

/// A row of `dungeon_walk_part`.
pub type PartRow {
  PartRow(
    event_id: Int,
    creature_id: Int,
    position: Int,
    spline_id: Option(Int),
    location_id: Option(Int),
    pause_ms: Option(Int),
  )
}

/// A row of `dungeon_walk_ambush`.
pub type AmbushRow {
  AmbushRow(
    event_id: Int,
    creature_id: Int,
    position: Int,
    node_event_id: Int,
    ambusher_ids: List(Int),
    at_most_ms: Int,
  )
}

/// A row of `dungeon_window`.
pub type WindowRow {
  WindowRow(
    event_id: Int,
    creature_id: Int,
    from_goal_id: Option(Int),
    until_goal_id: Option(Int),
  )
}

/// Every row of the dungeon tables.
pub type Rows {
  Rows(
    dungeons: List(DungeonRow),
    entrances: List(EntranceRow),
    events: List(EventRow),
    goals: List(GoalRow),
    pads: List(PadRow),
    doors: List(DoorRow),
    door_goals: List(DoorGoalRow),
    walks: List(WalkRow),
    parts: List(PartRow),
    ambushes: List(AmbushRow),
    windows: List(WindowRow),
  )
}

/// The records of the rows.
pub type Selected {
  Selected(dungeons: List(Dungeon), pads: List(Pad), events: List(DungeonEvent))
}

/// The records the rows make, or every refusal of every row.
pub fn select(
  rows _rows: Rows,
  tables _tables: table_store.Tables,
) -> Result(Selected, List(Refusal)) {
  Error([])
}
