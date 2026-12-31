//// The dungeon tables as the server reads them: a query each, the rows handed to the pure
//// check (genesis_prime/data/world/dungeon_rows `select`), and the dungeons and their events
//// put as two content terms under a load's key. Tables that name the key read them.
////
//// ```
//// content.load ─▶ rows ─▶ select ─▶ put(key); its tables name the key (`store.with_content`)
//// a rule that holds those tables ─▶ genesis_prime/data/world/dungeon, dungeon_event: read
//// ```
////
//// - **The queries** are `sql/load_dungeon*.sql`, run before the tree starts; nothing queries
////   the tables during play.

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/dungeon_event
import genesis_prime/data/world/dungeon_rows.{
  type Rows, type Selected, Rows, Selected,
}
import genesis_prime/platform/store/worker
import genesis_prime/root/content/sql
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import pog

/// Every row of the dungeon tables, or what `failed` makes of the first query that fails.
pub fn rows(
  db db: pog.Connection,
  failed failed: fn(String) -> fn(pog.QueryError) -> error,
) -> Result(Rows, error) {
  use dungeons <- result.try(
    sql.load_dungeons(db) |> result.map_error(failed("dungeon")),
  )
  use entrances <- result.try(
    sql.load_dungeon_entrances(db)
    |> result.map_error(failed("dungeon_entrance")),
  )
  use events <- result.try(
    sql.load_dungeon_events(db) |> result.map_error(failed("dungeon_event")),
  )
  use goals <- result.try(
    sql.load_dungeon_goals(db) |> result.map_error(failed("dungeon_goal")),
  )
  use pads <- result.try(
    sql.load_dungeon_pads(db) |> result.map_error(failed("dungeon_pad")),
  )
  use doors <- result.try(
    sql.load_dungeon_doors(db) |> result.map_error(failed("dungeon_door")),
  )
  use door_goals <- result.try(
    sql.load_dungeon_door_goals(db)
    |> result.map_error(failed("dungeon_door_goal")),
  )
  use walks <- result.try(
    sql.load_dungeon_walks(db) |> result.map_error(failed("dungeon_walk")),
  )
  use parts <- result.try(
    sql.load_dungeon_walk_parts(db)
    |> result.map_error(failed("dungeon_walk_part")),
  )
  use ambushes <- result.try(
    sql.load_dungeon_walk_ambushes(db)
    |> result.map_error(failed("dungeon_walk_ambush")),
  )
  use windows <- result.try(
    sql.load_dungeon_windows(db) |> result.map_error(failed("dungeon_window")),
  )
  use quest_goals <- result.map(
    sql.load_dungeon_quest_goals(db)
    |> result.map_error(failed("dungeon_quest_goal")),
  )
  Rows(
    dungeons: list.map(dungeons.rows, fn(row) {
      dungeon_rows.DungeonRow(
        world_id: row.world_id,
        start_location_id: row.start_location_id,
        exit_creature_id: row.exit_creature_id,
        clicked: row.clicked,
        circle_x: row.circle_x,
        circle_z: row.circle_z,
        circle_radius: row.circle_radius,
        fall_height: row.fall_height,
        finder_map_id: row.finder_map_id,
      )
    }),
    entrances: list.map(entrances.rows, fn(row) {
      dungeon_rows.EntranceRow(
        creature_id: row.creature_id,
        world_id: row.world_id,
        position: row.position,
        return_location_id: row.return_location_id,
        faction_id: row.faction_id,
      )
    }),
    events: list.map(events.rows, fn(row) {
      dungeon_rows.EventRow(
        event_id: row.event_id,
        world_id: row.world_id,
        timer_objective_id: row.timer_objective_id,
        timer_within_ms: row.timer_within_ms,
        medal_bronze: row.medal_bronze,
        medal_silver: row.medal_silver,
        medal_gold: row.medal_gold,
      )
    }),
    goals: list.map(goals.rows, fn(row) {
      dungeon_rows.GoalRow(
        objective_id: row.objective_id,
        event_id: row.event_id,
        step: row.step,
        position: row.position,
        kind: kind_of(row.kind),
        creature_ids: row.creature_ids,
        creature_weights: row.creature_weights,
        location_id: row.location_id,
        landing_location_id: row.landing_location_id,
        area_zone_id: row.area_zone_id,
        area_x: row.area_x,
        area_z: row.area_z,
        area_radius: row.area_radius,
        spent: row.spent,
        held: row.held,
        walker_id: row.walker_id,
        walk_mark: option.map(row.walk_mark, mark_of),
        opens_with_id: row.opens_with_id,
        opens_after_id: row.opens_after_id,
        spell_ids: row.spell_ids,
        opens_near_radius: row.opens_near_radius,
        opens_near_location_id: row.opens_near_location_id,
        opens_near_x: row.opens_near_x,
        opens_near_z: row.opens_near_z,
      )
    }),
    pads: list.map(pads.rows, fn(row) {
      dungeon_rows.PadRow(
        creature_id: row.creature_id,
        world_id: row.world_id,
        landing_location_id: row.landing_location_id,
        after_goal_id: row.after_goal_id,
      )
    }),
    doors: list.map(doors.rows, fn(row) {
      dungeon_rows.DoorRow(
        event_id: row.event_id,
        creature_id: row.creature_id,
        prop: row.prop,
        used_creature_id: row.used_creature_id,
      )
    }),
    door_goals: list.map(door_goals.rows, fn(row) {
      dungeon_rows.DoorGoalRow(
        event_id: row.event_id,
        creature_id: row.creature_id,
        prop: row.prop,
        objective_id: row.objective_id,
      )
    }),
    walks: list.map(walks.rows, fn(row) {
      dungeon_rows.WalkRow(
        event_id: row.event_id,
        creature_id: row.creature_id,
        opens_goal_id: row.opens_goal_id,
        with_group: row.with_group,
      )
    }),
    parts: list.map(parts.rows, fn(row) {
      dungeon_rows.PartRow(
        event_id: row.event_id,
        creature_id: row.creature_id,
        position: row.position,
        spline_id: row.spline_id,
        location_id: row.location_id,
        pause_ms: row.pause_ms,
      )
    }),
    ambushes: list.map(ambushes.rows, fn(row) {
      dungeon_rows.AmbushRow(
        event_id: row.event_id,
        creature_id: row.creature_id,
        position: row.position,
        node_event_id: row.node_event_id,
        ambusher_ids: row.ambusher_ids,
        at_most_ms: row.at_most_ms,
      )
    }),
    windows: list.map(windows.rows, fn(row) {
      dungeon_rows.WindowRow(
        event_id: row.event_id,
        creature_id: row.creature_id,
        from_goal_id: row.from_goal_id,
        until_goal_id: row.until_goal_id,
      )
    }),
    quest_goals: list.map(quest_goals.rows, fn(row) {
      dungeon_rows.QuestGoalRow(
        quest_id: row.quest2_id,
        objective_id: row.objective_id,
        event_id: row.event_id,
        opens_goal_id: row.opens_goal_id,
      )
    }),
  )
}

fn kind_of(kind: String) -> dungeon_rows.Kind {
  case kind {
    "counted" -> dungeon_rows.KillsOfItsGroup
    "named" -> dungeon_rows.DeathsOfNamed
    "used" -> dungeon_rows.UsesOfItsGroup
    "used_of" -> dungeon_rows.UsesOfNamed
    "arrived" -> dungeon_rows.Arrival
    "walked" -> dungeon_rows.WalkToMark
    "unhit" -> dungeon_rows.NoHitBySpells
    other -> panic as { "dungeon_goal_kind_is_known holds, not " <> other }
  }
}

fn mark_of(mark: String) -> dungeon_event.Mark {
  case mark {
    "pause" -> dungeon_event.AtPause
    "end" -> dungeon_event.AtEnd
    other -> panic as { "dungeon_goal_mark_is_known holds, not " <> other }
  }
}

/// Puts the dungeons and their events under the key, once.
pub fn put(key key: Key, selected selected: Selected) -> Nil {
  let Selected(dungeons:, pads:, events:) = selected
  store.put_content(
    key:,
    table: dungeon.content_table,
    id: 0,
    value: dungeon.indexed(records: dungeons, pads:),
  )
  store.put_content(
    key:,
    table: dungeon_event.content_table,
    id: 0,
    value: dungeon_event.indexed(records: events),
  )
}

/// `tables` naming a key of their own that holds them, for a tool that reads dungeons and runs
/// no content load. The terms stay for the life of the VM, so it is called once in a run.
pub fn beside(
  tables tables: store.Tables,
  selected selected: Selected,
) -> store.Tables {
  let key = store.new_key()
  put(key:, selected:)
  store.with_content(tables:, key:)
}

/// Why the dungeon tables give no records.
pub type LoadFailure {
  Unreadable(table: String, error: pog.QueryError)
  Refused(refusals: List(Refusal))
}

/// The records of the dungeon tables, held to the client's rows, for a reader that runs no
/// content load.
pub fn load(
  db db: pog.Connection,
  tables tables: store.Tables,
) -> Result(Selected, LoadFailure) {
  use found <- result.try(rows(db:, failed: fn(table) { Unreadable(table, _) }))
  dungeon_rows.select(rows: found, tables:)
  |> result.map_error(Refused)
}

/// The failure in words.
pub fn describe(failure failure: LoadFailure) -> String {
  case failure {
    Unreadable(table:, error:) ->
      "the table "
      <> table
      <> " could not be read: "
      <> worker.describe_query_error(error)
    Refused(refusals:) ->
      string.join(list.map(refusals, refusal.describe), "; ")
  }
}
