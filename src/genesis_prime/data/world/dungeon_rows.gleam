//// The rows of the dungeon tables made into the records the rules walk
//// (genesis_prime/data/world/dungeon, dungeon_event), and held to the client's rows.
////
//// ```
//// rows ─▶ each row against the client's rows and the other rows ─▶ all refusals, or
////                                                                  the records
//// ```
////
//// The schema refuses what a row alone, or a key, settles (migrations 0158, 0161 and 0164). A row is refused
//// here for what takes the client's rows or several rows to see.

import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId, RowName}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type PublicEventObjectiveId, Creature2Id, Faction2Id, MatchingGameMapId,
  PublicEventId, PublicEventObjectiveId, Quest2Id, QuestObjectiveId, Spell4Id,
  Spline2Id, WorldLocation2Id, WorldZoneId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/matching_game_map
import genesis_prime/data/table/public_event
import genesis_prime/data/table/public_event_objective.{
  type PublicEventObjective,
}
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spline2
import genesis_prime/data/table/spline2_node.{type Spline2Node}
import genesis_prime/data/table/world_zone
import genesis_prime/data/world/checklist_index
import genesis_prime/data/world/dungeon.{type Dungeon, type Pad, Dungeon}
import genesis_prime/data/world/dungeon_event.{
  type DungeonEvent, type Goal, type Mark, type QuestGoal, DungeonEvent,
  QuestGoal,
}
import genesis_prime/data/world/public_event as event_rows
import genesis_prime/data/world/start_place.{type Place}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/pair
import gleam/result
import gleam/string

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
    timer_objective_id: Option(Int),
    timer_within_ms: Option(Int),
    medal_bronze: Option(Int),
    medal_silver: Option(Int),
    medal_gold: Option(Int),
  )
}

/// What finishes a goal, its row's `kind`.
pub type Kind {
  KillsOfItsGroup
  DeathsOfNamed
  UsesOfItsGroup
  UsesOfNamed
  Arrival
  WalkToMark
  NoHitBySpells
}

/// A row of `dungeon_goal`.
pub type GoalRow {
  GoalRow(
    objective_id: Int,
    event_id: Int,
    step: Option(Int),
    position: Int,
    kind: Kind,
    creature_ids: List(Int),
    /// What one death of each creature counts for, in the order of `creature_ids`;
    /// `None` for a goal where each counts 1.
    creature_weights: Option(List(Int)),
    location_id: Option(Int),
    /// The WorldLocation2 row the group is taken to when the goal opens.
    landing_location_id: Option(Int),
    area_zone_id: Option(Int),
    area_x: Option(Float),
    area_z: Option(Float),
    area_radius: Option(Float),
    spent: Bool,
    held: Bool,
    walker_id: Option(Int),
    walk_mark: Option(Mark),
    opens_with_id: Option(Int),
    opens_after_id: Option(Int),
    /// The spells a blow of which loses the goal.
    spell_ids: List(Int),
    /// The circle whose reaching opens the goal: its radius, with either a WorldLocation2
    /// row or a point on the ground.
    opens_near_radius: Option(Float),
    opens_near_location_id: Option(Int),
    opens_near_x: Option(Float),
    opens_near_z: Option(Float),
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

/// A row of `dungeon_quest_goal`.
pub type QuestGoalRow {
  QuestGoalRow(
    quest_id: Int,
    objective_id: Int,
    event_id: Int,
    /// The goal of the event whose opening counts; `None` for the event's win.
    opens_goal_id: Option(Int),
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
    quest_goals: List(QuestGoalRow),
  )
}

/// The records of the rows.
pub type Selected {
  Selected(dungeons: List(Dungeon), pads: List(Pad), events: List(DungeonEvent))
}

/// No dungeons, which a load with a refused dungeon row goes on with.
pub const none = Selected(dungeons: [], pads: [], events: [])

/// The rule a row breaks, in the words its refusal gives.
type Broken {
  Broken(rule: String)
}

/// The records the rows make, or every refused row, each named with the first rule it breaks.
pub fn select(
  rows rows: Rows,
  tables tables: table_store.Tables,
) -> Result(Selected, List(Refusal)) {
  let refusals =
    list.flatten([
      refused(
        "dungeon",
        rows.dungeons,
        fn(row) { RowId(row.world_id) },
        dungeon_rule(rows, tables, _),
      ),
      refused(
        "dungeon_entrance",
        rows.entrances,
        fn(row) { RowId(row.creature_id) },
        entrance_rule(tables, _),
      ),
      refused(
        "dungeon_event",
        rows.events,
        fn(row) { RowId(row.event_id) },
        event_rule(rows, tables, _),
      ),
      refused(
        "dungeon_goal",
        rows.goals,
        fn(row) { RowId(row.objective_id) },
        goal_rule(rows, tables, _),
      ),
      refused(
        "dungeon_pad",
        rows.pads,
        fn(row) { key([row.world_id, row.creature_id]) },
        pad_rule(rows, tables, _),
      ),
      refused(
        "dungeon_door",
        rows.doors,
        fn(row) { key([row.event_id, row.creature_id, row.prop]) },
        door_rule(rows, tables, _),
      ),
      refused(
        "dungeon_walk",
        rows.walks,
        fn(row) { key([row.event_id, row.creature_id]) },
        fn(row) { creature(tables, row.creature_id) },
      ),
      refused(
        "dungeon_walk_part",
        rows.parts,
        fn(row) { key([row.event_id, row.creature_id, row.position]) },
        part_rule(rows, tables, _),
      ),
      refused(
        "dungeon_walk_ambush",
        rows.ambushes,
        fn(row) {
          key([
            row.event_id,
            row.creature_id,
            row.position,
            row.node_event_id,
          ])
        },
        ambush_rule(rows, tables, _),
      ),
      refused(
        "dungeon_window",
        rows.windows,
        fn(row) { key([row.event_id, row.creature_id]) },
        fn(row) { creature(tables, row.creature_id) },
      ),
      refused(
        "dungeon_quest_goal",
        rows.quest_goals,
        fn(row) { key([row.quest_id, row.objective_id]) },
        quest_goal_rule(rows, tables, _),
      ),
    ])
  case refusals {
    [] -> Ok(records(rows, tables))
    _ -> Error(refusals)
  }
}

/// `select` for the content load, whose tables hold the client's splines too: a walk along a
/// spline the client lacks is refused with the other rows.
pub fn select_with_splines(
  rows rows: Rows,
  tables tables: table_store.Tables,
) -> Result(Selected, List(Refusal)) {
  let part_refusals =
    refused(
      "dungeon_walk_part",
      rows.parts,
      fn(row) { key([row.event_id, row.creature_id, row.position]) },
      fn(row) {
        case row.spline_id {
          Some(spline_id) ->
            holds(
              result.is_ok(spline2.get(tables, Spline2Id(spline_id))),
              "Spline2 " <> int.to_string(spline_id) <> " has no row",
            )
          None -> Ok(Nil)
        }
      },
    )
  // Read once, since the client has 380,576 node rows.
  let nodes =
    list.filter(spline2_node.all(tables), fn(node) { node.event_id != 0 })
  let ambush_refusals =
    refused(
      "dungeon_walk_ambush",
      rows.ambushes,
      fn(row) {
        key([row.event_id, row.creature_id, row.position, row.node_event_id])
      },
      fn(row) {
        case spline_of(rows, row) {
          Ok(spline_id) -> ambush_node(nodes, rows, spline_id, row)
          // `select` refuses it.
          Error(Nil) -> Ok(Nil)
        }
      },
    )
  case select(rows:, tables:), list.append(part_refusals, ambush_refusals) {
    selected, [] -> selected
    Ok(_), refusals -> Error(refusals)
    Error(others), refusals -> Error(list.append(others, refusals))
  }
}

/// Whether the spline has the node the walker stops at, further along than those of the
/// ambushes before it: they are met in the order of their node event ids.
fn ambush_node(
  nodes: List(Spline2Node),
  rows: Rows,
  spline_id: Int,
  row: AmbushRow,
) -> Result(Nil, Broken) {
  let ordinal_of = fn(event_id: Int) {
    list.find(nodes, fn(node) {
      node.spline_id == spline_id && node.event_id == event_id
    })
    |> result.map(fn(node) { node.ordinal })
  }
  case ordinal_of(row.node_event_id) {
    Error(Nil) ->
      Error(Broken(
        "Spline2 "
        <> int.to_string(spline_id)
        <> " has no node of eventId "
        <> int.to_string(row.node_event_id),
      ))
    Ok(ordinal) ->
      holds(
        !list.any(rows.ambushes, fn(other) {
          other.event_id == row.event_id
          && other.creature_id == row.creature_id
          && other.position == row.position
          && other.node_event_id < row.node_event_id
          && result.unwrap(ordinal_of(other.node_event_id), ordinal - 1)
          >= ordinal
        }),
        "its node lies before that of an ambush met earlier",
      )
  }
}

/// The spline of the part the ambush is on, `Error(Nil)` for a part that is none.
fn spline_of(rows: Rows, row: AmbushRow) -> Result(Int, Nil) {
  use part <- list.find_map(rows.parts)
  case
    part.event_id == row.event_id
    && part.creature_id == row.creature_id
    && part.position == row.position
  {
    True -> option.to_result(part.spline_id, Nil)
    False -> Error(Nil)
  }
}

fn refused(
  table: String,
  rows: List(row),
  key_of: fn(row) -> refusal.Row,
  check: fn(row) -> Result(Nil, Broken),
) -> List(Refusal) {
  use row <- list.filter_map(rows)
  case check(row) {
    Ok(Nil) -> Error(Nil)
    Error(Broken(rule:)) -> Ok(Refusal(table:, row: key_of(row), rule:))
  }
}

/// A key of several columns, in the order of the table's own.
fn key(columns: List(Int)) -> refusal.Row {
  RowName(string.join(list.map(columns, int.to_string), "/"))
}

fn holds(held: Bool, broken: String) -> Result(Nil, Broken) {
  case held {
    True -> Ok(Nil)
    False -> Error(Broken(broken))
  }
}

fn creature(
  tables: table_store.Tables,
  creature_id: Int,
) -> Result(Nil, Broken) {
  holds(
    result.is_ok(creature2.get(tables:, id: Creature2Id(creature_id))),
    "Creature2 " <> int.to_string(creature_id) <> " has no row",
  )
}

fn creatures(
  tables: table_store.Tables,
  creature_ids: List(Int),
) -> Result(Nil, Broken) {
  list.try_each(creature_ids, creature(tables, _))
}

/// The place of a WorldLocation2 row a player can be put at.
fn place(
  tables: table_store.Tables,
  location_id: Int,
) -> Result(Place, Broken) {
  start_place.place_of_row(tables:, location_id:)
  |> result.replace_error(Broken(
    "WorldLocation2 " <> int.to_string(location_id) <> " has no row",
  ))
}

/// A WorldLocation2 row of the world.
fn place_in(
  tables: table_store.Tables,
  world_id: Int,
  location_id: Int,
) -> Result(Nil, Broken) {
  use found <- result.try(place(tables, location_id))
  holds(
    start_place.world_id(found) == world_id,
    "WorldLocation2 "
      <> int.to_string(location_id)
      <> " is not in World "
      <> int.to_string(world_id),
  )
}

/// A WorldLocation2 row of the world of the event's dungeon.
fn place_in_dungeon(
  rows: Rows,
  tables: table_store.Tables,
  event_id: Int,
  location_id: Int,
) -> Result(Nil, Broken) {
  use world_id <- result.try(world_of(rows, event_id))
  place_in(tables, world_id, location_id)
}

/// The World of the event's dungeon.
fn world_of(rows: Rows, event_id: Int) -> Result(Int, Broken) {
  list.find(rows.events, fn(event) { event.event_id == event_id })
  |> result.map(fn(event) { event.world_id })
  |> result.replace_error(Broken("its event has no dungeon_event row"))
}

/// The row of an objective of the event.
fn objective(
  tables: table_store.Tables,
  objective_id: Int,
  event_id: Int,
) -> Result(PublicEventObjective, Broken) {
  case
    public_event_objective.get(
      tables:,
      id: PublicEventObjectiveId(objective_id),
    )
  {
    Ok(row) if row.public_event_id == event_id -> Ok(row)
    Ok(_) | Error(Nil) ->
      Error(Broken(
        "PublicEventObjective "
        <> int.to_string(objective_id)
        <> " is no objective of PublicEvent "
        <> int.to_string(event_id),
      ))
  }
}

fn dungeon_rule(
  rows: Rows,
  tables: table_store.Tables,
  row: DungeonRow,
) -> Result(Nil, Broken) {
  use Nil <- result.try(creature(tables, row.exit_creature_id))
  use Nil <- result.try(place_in(tables, row.world_id, row.start_location_id))
  use Nil <- result.try(case row.finder_map_id {
    None -> Ok(Nil)
    Some(map_id) ->
      holds(
        case matching_game_map.get(tables:, id: MatchingGameMapId(map_id)) {
          Ok(map) -> map.world_id == row.world_id
          Error(Nil) -> False
        },
        "MatchingGameMap "
          <> int.to_string(map_id)
          <> " is no row of World "
          <> int.to_string(row.world_id),
      )
  })
  use faction <- list.try_each([start_place.exile, start_place.dominion])
  holds(
    list.any(rows.entrances, fn(entrance) {
      entrance.world_id == row.world_id
      && dungeon.serves(entrance_of(entrance), Faction2Id(faction))
    }),
    "faction " <> int.to_string(faction) <> " has no entrance",
  )
}

fn entrance_rule(
  tables: table_store.Tables,
  row: EntranceRow,
) -> Result(Nil, Broken) {
  use Nil <- result.try(creature(tables, row.creature_id))
  place(tables, row.return_location_id) |> result.replace(Nil)
}

fn event_rule(
  rows: Rows,
  tables: table_store.Tables,
  row: EventRow,
) -> Result(Nil, Broken) {
  use Nil <- result.try(holds(
    case public_event.get(tables:, id: PublicEventId(row.event_id)) {
      Ok(event) -> event.world_id == row.world_id
      Error(Nil) -> False
    },
    "PublicEvent "
      <> int.to_string(row.event_id)
      <> " is no event of World "
      <> int.to_string(row.world_id),
  ))
  use Nil <- result.try(case row.timer_objective_id {
    None -> Ok(Nil)
    Some(timer) -> objective(tables, timer, row.event_id) |> result.replace(Nil)
  })
  use Nil <- result.try(holds(
    list.any(rows.goals, fn(goal) {
      goal.event_id == row.event_id && goal.step != None
    }),
    "the event has no step",
  ))
  holds(
    !list.any(rows.goals, fn(goal) {
      Some(goal.objective_id) == row.timer_objective_id
    }),
    "its timer's objective is a goal too",
  )
}

fn goal_rule(
  rows: Rows,
  tables: table_store.Tables,
  row: GoalRow,
) -> Result(Nil, Broken) {
  use found <- result.try(objective(tables, row.objective_id, row.event_id))
  // The run would take a goal that needs -1 as done when it opens.
  use Nil <- result.try(holds(
    found.count != -1,
    "PublicEventObjective "
      <> int.to_string(row.objective_id)
      <> " never completes",
  ))
  use Nil <- result.try(creatures(tables, row.creature_ids))
  use Nil <- result.try(opening_place(rows, tables, row))
  use _ <- result.try(
    list.try_map(row.spell_ids, fn(id) {
      holds(
        result.is_ok(spell4.get(tables:, id: Spell4Id(id))),
        "Spell4 " <> int.to_string(id) <> " has no row",
      )
    }),
  )
  use Nil <- result.try(case row.kind {
    Arrival -> arrival_place(rows, tables, row, found)
    KillsOfItsGroup
    | DeathsOfNamed
    | UsesOfItsGroup
    | UsesOfNamed
    | WalkToMark
    | NoHitBySpells -> Ok(Nil)
  })
  use Nil <- result.try(case row.landing_location_id {
    None -> Ok(Nil)
    Some(location_id) ->
      place_in_dungeon(rows, tables, row.event_id, location_id)
  })
  use Nil <- result.try(case row.area_zone_id {
    None -> Ok(Nil)
    Some(zone) ->
      holds(
        result.is_ok(world_zone.get(tables:, id: WorldZoneId(zone))),
        "WorldZone " <> int.to_string(zone) <> " has no row",
      )
  })
  use Nil <- result.try(case row.walk_mark, row.walker_id {
    Some(dungeon_event.AtPause), Some(walker) ->
      holds(
        list.any(rows.parts, fn(part) {
          part.event_id == row.event_id
          && part.creature_id == walker
          && part.pause_ms != None
        }),
        "the walk of Creature2 " <> int.to_string(walker) <> " has no pause",
      )
    _, _ -> Ok(Nil)
  })
  use Nil <- result.try(holds(
    list.all(rows.walks, fn(walk) {
      walk.event_id != row.event_id
      || Some(walk.creature_id) != row.walker_id
      || sets_out_in_time(rows, walk, row)
    }),
    "its walk does not set out before it is needed",
  ))
  // Bonus goals are judged in their order, so one waits only for one judged before it.
  let waited = option.or(row.opens_with_id, row.opens_after_id)
  holds(
    !list.any(rows.goals, fn(other) {
      waited == Some(other.objective_id)
      && other.step == None
      && other.position >= row.position
    }),
    "it waits for a bonus goal that is judged after it",
  )
}

/// Whether the walk opens with a goal that opens without `row`: a step waits for a walk that
/// sets out in it or in an earlier step, and only a walked goal may be the one its walk opens
/// with.
fn sets_out_in_time(rows: Rows, walk: WalkRow, row: GoalRow) -> Bool {
  let opens_with_itself = walk.opens_goal_id == row.objective_id
  let sets_out =
    list.find(rows.goals, fn(goal) { goal.objective_id == walk.opens_goal_id })
    |> result.map(fn(goal) { goal.step })
    |> result.unwrap(None)
  case row.step, sets_out {
    Some(own), Some(first) -> first <= own
    Some(_), None -> False
    None, Some(_) | None, None -> True
  }
  && { !opens_with_itself || row.kind == WalkToMark }
}

/// The circle of an arrival is the row's place, else its objective row's.
fn arrival_place(
  rows: Rows,
  tables: table_store.Tables,
  row: GoalRow,
  found: PublicEventObjective,
) -> Result(Nil, Broken) {
  let location =
    dungeon_event.arrival_location(
      row: found,
      place: option.map(row.location_id, WorldLocation2Id),
    )
  case location.value {
    0 -> Error(Broken("an arrival with no place"))
    location_id -> place_in_dungeon(rows, tables, row.event_id, location_id)
  }
}

fn pad_rule(
  rows: Rows,
  tables: table_store.Tables,
  row: PadRow,
) -> Result(Nil, Broken) {
  use Nil <- result.try(creature(tables, row.creature_id))
  use Nil <- result.try(place_in(tables, row.world_id, row.landing_location_id))
  holds(
    !list.any(rows.goals, fn(goal) {
      row.after_goal_id == Some(goal.objective_id)
      && world_of(rows, goal.event_id) != Ok(row.world_id)
    }),
    "it waits for a goal of another dungeon",
  )
}

fn door_rule(
  rows: Rows,
  tables: table_store.Tables,
  row: DoorRow,
) -> Result(Nil, Broken) {
  use Nil <- result.try(creature(tables, row.creature_id))
  use Nil <- result.try(case row.used_creature_id {
    None -> Ok(Nil)
    Some(used) -> {
      use Nil <- result.try(creature(tables, used))
      holds(door_goals(rows, row) == [], "it opens by goals and by a use")
    }
  })
  holds(
    row.prop == 0
      || !list.any(rows.doors, fn(other) {
      other.event_id == row.event_id
      && other.creature_id == row.creature_id
      && other.prop == 0
    }),
    "its creature has a rule with a prop beside one without",
  )
}

fn door_goals(rows: Rows, door: DoorRow) -> List(PublicEventObjectiveId) {
  use goal <- list.filter_map(rows.door_goals)
  case
    goal.event_id == door.event_id
    && goal.creature_id == door.creature_id
    && goal.prop == door.prop
  {
    True -> Ok(PublicEventObjectiveId(goal.objective_id))
    False -> Error(Nil)
  }
}

fn part_rule(
  rows: Rows,
  tables: table_store.Tables,
  row: PartRow,
) -> Result(Nil, Broken) {
  case row.location_id {
    Some(location_id) ->
      place_in_dungeon(rows, tables, row.event_id, location_id)
    None -> Ok(Nil)
  }
}

fn ambush_rule(
  rows: Rows,
  tables: table_store.Tables,
  row: AmbushRow,
) -> Result(Nil, Broken) {
  use _spline <- result.try(
    spline_of(rows, row)
    |> result.replace_error(Broken("its part is no spline")),
  )
  use Nil <- result.try(creatures(tables, row.ambusher_ids))
  // An ambusher of two ambushes of an event would stand at the first.
  let earlier =
    list.take_while(rows.ambushes, fn(other) { other != row })
    |> list.filter(fn(other) { other.event_id == row.event_id })
    |> list.flat_map(fn(other) { other.ambusher_ids })
  list.try_fold(row.ambusher_ids, earlier, fn(taken, ambusher) {
    case list.contains(taken, ambusher) {
      True ->
        Error(Broken(
          "Creature2 " <> int.to_string(ambusher) <> " lies in two ambushes",
        ))
      False -> Ok([ambusher, ..taken])
    }
  })
  |> result.replace(Nil)
}

/// A player who arrives after the win learns of the goals of the steps alone
/// (genesis_prime/map/public_event), so a quest goal waits for one of those or for the win.
fn quest_goal_rule(
  rows: Rows,
  tables: table_store.Tables,
  row: QuestGoalRow,
) -> Result(Nil, Broken) {
  use _goal <- result.try(quest_goal_of(tables, row))
  case row.opens_goal_id {
    None -> Ok(Nil)
    Some(goal) ->
      case
        list.any(rows.goals, fn(one) {
          one.objective_id == goal && one.step != None
        })
      {
        True -> Ok(Nil)
        False ->
          Error(Broken(
            "PublicEventObjective "
            <> int.to_string(goal)
            <> " is a goal of no step",
          ))
      }
  }
}

/// The row's goal as its quest lists it, with the count its QuestObjective row needs.
fn quest_goal_of(
  tables: table_store.Tables,
  row: QuestGoalRow,
) -> Result(QuestGoal, Broken) {
  let unlisted =
    Broken(
      "Quest2 "
      <> int.to_string(row.quest_id)
      <> " does not list QuestObjective "
      <> int.to_string(row.objective_id),
    )
  use quest <- result.try(
    quest2.get(tables:, id: Quest2Id(row.quest_id))
    |> result.replace_error(unlisted),
  )
  use index <- result.try(
    checklist_index.objective_ids(quest:)
    |> list.index_map(fn(objective_id, index) { #(objective_id, index) })
    |> list.key_find(row.objective_id)
    |> result.replace_error(unlisted),
  )
  use objective <- result.map(
    quest_objective.get(tables:, id: QuestObjectiveId(row.objective_id))
    |> result.replace_error(Broken(
      "QuestObjective " <> int.to_string(row.objective_id) <> " has no row",
    )),
  )
  QuestGoal(
    quest_id: Quest2Id(row.quest_id),
    objective_index: index,
    amount: objective.count,
    moment: case row.opens_goal_id {
      Some(goal) -> dungeon_event.AtOpening(PublicEventObjectiveId(goal))
      None -> dungeon_event.AtWin
    },
  )
}

/// The records of rows that no rule refuses.
fn records(rows: Rows, tables: table_store.Tables) -> Selected {
  Selected(
    dungeons: list.map(rows.dungeons, dungeon_of(rows, _)),
    pads: list.map(rows.pads, fn(row) {
      dungeon.Pad(
        world_id: row.world_id,
        creature_id: row.creature_id,
        landing_location_id: row.landing_location_id,
        after: option.map(row.after_goal_id, PublicEventObjectiveId),
      )
    }),
    events: list.map(rows.events, event_of(rows, tables, _)),
  )
}

fn dungeon_of(rows: Rows, row: DungeonRow) -> Dungeon {
  Dungeon(
    world_id: row.world_id,
    entrances: rows.entrances
      |> list.filter(fn(entrance) { entrance.world_id == row.world_id })
      |> list.sort(fn(first, second) {
        int.compare(first.position, second.position)
      })
      |> list.map(entrance_of),
    exit_creature_id: row.exit_creature_id,
    start_location_id: row.start_location_id,
    entry: case row.clicked {
      True -> dungeon.Clicked(reach: dungeon.clicked_reach)
      False ->
        dungeon.WalkedInto(case row.circle_x, row.circle_z, row.circle_radius {
          Some(x), Some(z), Some(radius) ->
            Some(event_rows.Circle(x:, z:, radius:))
          _, _, _ -> None
        })
    },
    fall_height: row.fall_height,
    finder_map_id: row.finder_map_id,
    landings: landings_of(rows, row.world_id),
  )
}

/// The landings of the goals of the world's events, in the order the run reaches the goals.
fn landings_of(rows: Rows, world_id: Int) -> List(dungeon.Landing) {
  rows.goals
  |> list.filter_map(fn(goal) {
    case
      goal.landing_location_id,
      goal.step,
      world_of(rows, goal.event_id) == Ok(world_id)
    {
      Some(location_id), Some(step), True ->
        Ok(#(
          #(step, goal.position),
          dungeon.Landing(
            PublicEventObjectiveId(goal.objective_id),
            location_id,
          ),
        ))
      _, _, _ -> Error(Nil)
    }
  })
  |> list.sort(fn(first, second) {
    let #(#(step, position), _) = first
    let #(#(other_step, other_position), _) = second
    int.compare(step, other_step)
    |> order.break_tie(int.compare(position, other_position))
  })
  |> list.map(pair.second)
}

fn entrance_of(row: EntranceRow) -> dungeon.Entrance {
  dungeon.Entrance(
    creature_id: row.creature_id,
    return_location_id: row.return_location_id,
    faction: option.map(row.faction_id, Faction2Id),
  )
}

fn event_of(
  rows: Rows,
  tables: table_store.Tables,
  row: EventRow,
) -> DungeonEvent {
  let goals =
    rows.goals
    |> list.filter(fn(goal) { goal.event_id == row.event_id })
    |> list.sort(fn(first, second) {
      int.compare(first.position, second.position)
    })
  let steps =
    goals
    |> list.filter_map(fn(goal) {
      option.to_result(goal.step, Nil)
      |> result.map(fn(step) { #(step, goal) })
    })
    |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
    |> list.chunk(fn(entry) { entry.0 })
    |> list.map(list.map(_, fn(entry) { goal_of(entry.1) }))
  DungeonEvent(
    event_id: PublicEventId(row.event_id),
    steps:,
    bonus: list.filter_map(goals, fn(goal) {
      case goal.step {
        Some(_) -> Error(Nil)
        None -> Ok(dungeon_event.Bonus(goal_of(goal), opening_of(goal)))
      }
    }),
    timer: case row.timer_objective_id, row.timer_within_ms {
      Some(timer), Some(within_ms) ->
        Some(dungeon_event.TimerBonus(PublicEventObjectiveId(timer), within_ms:))
      _, _ -> None
    },
    medals: case row.medal_bronze, row.medal_silver, row.medal_gold {
      Some(bronze), Some(silver), Some(gold) ->
        Some(dungeon_event.Medals(bronze:, silver:, gold:))
      _, _, _ -> None
    },
    held: list.filter_map(goals, fn(goal) {
      case goal.held {
        True -> Ok(PublicEventObjectiveId(goal.objective_id))
        False -> Error(Nil)
      }
    }),
    doors: rows.doors
      |> list.filter(fn(door) { door.event_id == row.event_id })
      |> list.map(door_of(rows, _)),
    walks: rows.walks
      |> list.filter(fn(walk) { walk.event_id == row.event_id })
      |> list.map(walk_of(rows, _)),
    windows: rows.windows
      |> list.filter(fn(window) { window.event_id == row.event_id })
      |> list.map(fn(window) {
        dungeon_event.Window(
          creature: Creature2Id(window.creature_id),
          from: option.map(window.from_goal_id, PublicEventObjectiveId),
          until: option.map(window.until_goal_id, PublicEventObjectiveId),
        )
      }),
    // A walked goal's mark is what finishes it; any other goal's mark is what it waits for.
    waits: list.filter_map(goals, fn(goal) {
      case goal.kind == WalkToMark, goal.walker_id, goal.walk_mark {
        False, Some(walker), Some(mark) ->
          Ok(dungeon_event.Wait(
            PublicEventObjectiveId(goal.objective_id),
            creature: Creature2Id(walker),
            mark:,
          ))
        _, _, _ -> Error(Nil)
      }
    }),
    // A row the tables deny was refused before the records are made.
    quest_goals: rows.quest_goals
      |> list.filter(fn(goal) { goal.event_id == row.event_id })
      |> list.filter_map(quest_goal_of(tables, _))
      |> list.sort(fn(first, second) {
        int.compare(first.quest_id.value, second.quest_id.value)
        |> order.break_tie(int.compare(
          first.objective_index,
          second.objective_index,
        ))
      }),
  )
}

/// The place that opens a goal, where one does: a circle of a radius about a WorldLocation2
/// row of the dungeon's world or a ground point, and the goal's only opening.
fn opening_place(
  rows: Rows,
  tables: table_store.Tables,
  row: GoalRow,
) -> Result(Nil, Broken) {
  case
    row.opens_near_radius,
    row.opens_near_location_id,
    row.opens_near_x,
    row.opens_near_z
  {
    None, None, None, None -> Ok(Nil)
    Some(radius), Some(_), None, None | Some(radius), None, Some(_), Some(_) -> {
      use Nil <- result.try(holds(radius >. 0.0, "a place's radius is above 0"))
      use Nil <- result.try(holds(
        option.values([row.step, row.opens_with_id, row.opens_after_id]) == [],
        "it has a second opening beside its place",
      ))
      case row.opens_near_location_id {
        Some(location_id) ->
          place_in_dungeon(rows, tables, row.event_id, location_id)
        None -> Ok(Nil)
      }
    }
    _, _, _, _ ->
      Error(Broken(
        "a place is one WorldLocation2 or one x and z, with its radius",
      ))
  }
}

/// What opens a bonus goal. The load's checks give it one opening at most.
fn opening_of(goal: GoalRow) -> dungeon_event.BonusOpening {
  let spot = case
    goal.opens_near_location_id,
    goal.opens_near_x,
    goal.opens_near_z
  {
    Some(location_id), _, _ ->
      Some(dungeon_event.AtLocation(WorldLocation2Id(location_id)))
    None, Some(x), Some(z) -> Some(dungeon_event.AtGround(x:, z:))
    None, _, _ -> None
  }
  case spot, goal.opens_near_radius {
    Some(spot), Some(radius) -> dungeon_event.AtPlace(spot:, radius:)
    _, _ ->
      case goal.opens_with_id, goal.opens_after_id {
        Some(with), _ -> dungeon_event.WithGoal(PublicEventObjectiveId(with))
        None, Some(after) ->
          dungeon_event.AfterGoal(PublicEventObjectiveId(after))
        None, None -> dungeon_event.WithEvent
      }
  }
}

/// The schema's checks give a walked goal its walker and mark, so one without is a bug.
fn goal_of(row: GoalRow) -> Goal {
  let objective = PublicEventObjectiveId(row.objective_id)
  let creatures = list.map(row.creature_ids, Creature2Id)
  case row.kind, row.walker_id, row.walk_mark {
    KillsOfItsGroup, _, _ -> dungeon_event.Counted(objective)
    DeathsOfNamed, _, _ ->
      dungeon_event.Named(objective, creatures: case row.creature_weights {
        // The schema holds one weight for each creature.
        Some(weights) -> list.map2(creatures, weights, dungeon_event.Weighed)
        None -> dungeon_event.each_once(creatures)
      })
    UsesOfNamed, _, _ ->
      dungeon_event.UsedOf(objective, creatures:, spent: row.spent)
    UsesOfItsGroup, _, _ -> dungeon_event.Used(objective)
    Arrival, _, _ ->
      dungeon_event.Arrived(
        objective,
        place: option.map(row.location_id, WorldLocation2Id),
        further: further_of(row),
      )
    WalkToMark, Some(walker), Some(mark) ->
      dungeon_event.Walked(objective, creature: Creature2Id(walker), mark:)
    WalkToMark, _, _ -> panic as "dungeon_goal_a_walked_goal_has_a_mark holds"
    NoHitBySpells, _, _ ->
      case option.or(row.opens_with_id, row.opens_after_id) {
        Some(boss) ->
          dungeon_event.Unhit(
            objective,
            spells: list.map(row.spell_ids, Spell4Id),
            boss: PublicEventObjectiveId(boss),
          )
        None -> panic as "dungeon_goal_an_unhit_goal_has_one_opener holds"
      }
  }
}

/// The schema's checks let an arrival have a zone, a whole circle or neither.
fn further_of(row: GoalRow) -> Option(dungeon_event.ArrivalArea(Int)) {
  case row.area_zone_id, row.area_x, row.area_z, row.area_radius {
    Some(zone), _, _, _ -> Some(dungeon_event.InZone(zone))
    None, Some(x), Some(z), Some(radius) ->
      Some(dungeon_event.InCircle(event_rows.Circle(x:, z:, radius:)))
    None, _, _, _ -> None
  }
}

fn door_of(rows: Rows, row: DoorRow) -> dungeon_event.Door {
  let creature = Creature2Id(row.creature_id)
  case row.prop, row.used_creature_id {
    0, _ -> dungeon_event.Door(creature, opened_by: door_goals(rows, row))
    prop, Some(used) ->
      dungeon_event.PropDoor(
        creature,
        prop:,
        opens: dungeon_event.AfterUse(used: Creature2Id(used)),
      )
    prop, None ->
      dungeon_event.PropDoor(
        creature,
        prop:,
        opens: dungeon_event.AfterGoals(door_goals(rows, row)),
      )
  }
}

fn walk_of(rows: Rows, row: WalkRow) -> dungeon_event.Walk {
  let parts =
    rows.parts
    |> list.filter(fn(part) {
      part.event_id == row.event_id && part.creature_id == row.creature_id
    })
    |> list.sort(fn(first, second) {
      int.compare(first.position, second.position)
    })
  dungeon_event.Walk(
    creature: Creature2Id(row.creature_id),
    opens: PublicEventObjectiveId(row.opens_goal_id),
    company: case row.with_group {
      True -> dungeon_event.WithTheGroup
      False -> dungeon_event.Alone
    },
    parts: list.map(parts, part_of(rows, _)),
  )
}

fn part_of(rows: Rows, row: PartRow) -> dungeon_event.Part {
  case row.spline_id, row.location_id, row.pause_ms {
    Some(id), _, _ ->
      dungeon_event.Spline(
        id:,
        ambushes: rows.ambushes
          |> list.filter(fn(ambush) {
            ambush.event_id == row.event_id
            && ambush.creature_id == row.creature_id
            && ambush.position == row.position
          })
          |> list.sort(fn(first, second) {
            int.compare(first.node_event_id, second.node_event_id)
          })
          |> list.map(fn(ambush) {
            dungeon_event.Ambush(
              event_id: ambush.node_event_id,
              creatures: list.map(ambush.ambusher_ids, Creature2Id),
              at_most_ms: ambush.at_most_ms,
            )
          }),
      )
    None, Some(location_id), _ ->
      dungeon_event.Straight(to: WorldLocation2Id(location_id))
    None, None, Some(ms) -> dungeon_event.Pause(ms)
    None, None, None -> panic as "the schema's check makes a part one thing"
  }
}
