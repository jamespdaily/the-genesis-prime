//// The migration that writes a plan: its spawns, kit rows and dungeon rows, in the
//// plan's order, so the same files give the same bytes. It is a new file; the
//// hash rule of the migrations covers it once it has its hash file.

import genesis_prime/data/world/dungeon_rows
import genesis_prime/shared/creature/boss_ability
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import simplifile
import tools/import_place/goals
import tools/import_place/grade
import tools/import_place/plan.{type Plan}

pub type Target {
  DryRun
  ToFile(path: String)
}

/// Writes a file the migrator takes. It takes every .sql file, so a run cut off must
/// leave none.
pub fn write(
  path path: String,
  text text: String,
) -> Result(Nil, simplifile.FileError) {
  simplifile.write(path <> ".part", text)
  |> result.try(fn(_) { simplifile.rename(at: path <> ".part", to: path) })
}

/// What the report's `missing` lines name is written by a person, under this.
const hand_written = "-- Written by hand below: what the import has no home for."

/// The migration's text, `None` for a dry run and for a plan that stops. `header`
/// is the command line and the commit of the files.
pub fn text(
  plan plan: Plan,
  header header: List(String),
  target target: Target,
) -> Option(String) {
  use <- bool.guard(target == DryRun || plan.stops != [], None)
  let statements =
    [
      spawns(plan),
      abilities(plan),
      dungeons(plan),
      entrances(plan),
      events(plan),
      goal_rows(plan),
      doors(plan),
      door_goals(plan),
      windows(plan),
    ]
    |> list.filter(fn(statement) { statement != "" })
  Some(
    string.join(list.flatten([header, statements, ["", hand_written]]), "\n")
    <> "\n",
  )
}

/// An insert of the rows, empty for none.
fn insert(table: String, columns: String, rows: List(List(String))) -> String {
  case rows {
    [] -> ""
    _ ->
      "\ninsert into content."
      <> table
      <> " ("
      <> columns
      <> ")\nvalues\n"
      <> string.join(
        list.map(rows, fn(row) { "  (" <> string.join(row, ", ") <> ")" }),
        ",\n",
      )
      <> ";"
  }
}

fn quoted(value: String) -> String {
  "'" <> string.replace(value, "'", "''") <> "'"
}

fn maybe(value: Option(a), write: fn(a) -> String) -> String {
  option.map(value, write) |> option.unwrap("null")
}

fn boolean(value: Bool) -> String {
  case value {
    True -> "true"
    False -> "false"
  }
}

fn array(numbers: List(Int)) -> String {
  quoted("{" <> string.join(list.map(numbers, int.to_string), ",") <> "}")
}

/// A coordinate or a turn to the fourth place, more than a `real` holds.
fn number(value: Float) -> String {
  float.to_precision(value, 4) |> float.to_string
}

fn spawns(plan: Plan) -> String {
  stands(
    world_id: plan.world_id,
    placed: list.append(plan.spawns.placed, plan.doors.placed),
  )
}

/// The insert of the stands into `content.spawn`, empty for none.
pub fn stands(
  world_id world_id: Int,
  placed placed: List(grade.Placed),
) -> String {
  placed
  |> list.map(fn(one) {
    let #(page, captured) = case one.source {
      grade.RetailRecord(sighting) -> #(
        quoted(sighting.page_url),
        quoted(sighting.captured),
      )
      grade.Client | grade.Bezgelor | grade.BezgelorGuess -> #("null", "null")
    }
    let creature = one.creature
    let faction = int.to_string(creature.faction_id)
    [
      quoted(grade.source_name(one.source)),
      int.to_string(creature.entity_type),
      int.to_string(creature.id),
      int.to_string(world_id),
      int.to_string(one.area_id),
      number(one.at.x),
      number(one.at.y),
      number(one.at.z),
      number(one.rotation),
      "0",
      "0",
      int.to_string(creature.display_info_id),
      int.to_string(creature.outfit_info_id),
      faction,
      faction,
      int.to_string(one.stand.prop),
      "0",
      page,
      captured,
      boolean(one.facing_guess),
    ]
  })
  |> insert(
    "spawn",
    "source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess",
    _,
  )
}

/// The statement that gives the stands of the place file `place` their creature's
/// level (stat 10), empty for none.
pub fn levels(place place: String, levels levels: List(#(Int, Int))) -> String {
  case levels {
    [] -> ""
    _ ->
      "\ninsert into content.spawn_stat (spawn_id, stat, value)\nselect stand.id, 10, its.level\nfrom content.spawn as stand\njoin (values\n"
      <> string.join(
        list.map(levels, fn(one) {
          "  (" <> int.to_string(one.0) <> ", " <> int.to_string(one.1) <> ")"
        }),
        ",\n",
      )
      <> "\n) as its (creature_id, level) using (creature_id)\nwhere stand.place = "
      <> quoted(place)
      <> ";"
  }
}

/// The insert of the kill table's rows, each under a comment that states its reason,
/// empty for none. The table holds no reason. Each row is this server's choice.
pub fn kill_objectives(rows rows: List(#(Int, String))) -> String {
  case rows {
    [] -> ""
    _ -> {
      let reasons =
        list.map(rows, fn(row) {
          "-- "
          <> int.to_string(row.0)
          <> ": "
          <> string.replace(row.1, "\n", " ")
          <> "\n"
        })
        |> string.concat
      let statement =
        insert(
          "kill_objective",
          "objective_id, source",
          list.map(rows, fn(row) {
            [int.to_string(row.0), quoted("server_choice")]
          }),
        )
      // `insert` starts with the blank line, which goes above the reasons.
      "\n" <> reasons <> string.drop_start(statement, 1)
    }
  }
}

fn abilities(plan: Plan) -> String {
  list.map(plan.kit.rows, fn(row) {
    let #(slot, first, every, above, at_most) = case row.slot {
      boss_ability.Auto -> #("auto", 0, 0, 0, 100)
      boss_ability.Special(first_ms:, every_ms:, health_above:, health_at_most:) -> #(
        "special",
        first_ms,
        every_ms,
        health_above,
        health_at_most,
      )
    }
    [
      int.to_string(row.creature_id),
      int.to_string(row.spell4_id),
      quoted(slot),
      int.to_string(row.order_index),
      int.to_string(first),
      int.to_string(every),
      int.to_string(above),
      int.to_string(at_most),
      quoted("bezgelor_guess"),
    ]
  })
  |> insert(
    "boss_ability",
    "creature_id, spell4_id, slot, order_index, first_ms, every_ms, health_above, health_at_most, source",
    _,
  )
}

fn dungeons(plan: Plan) -> String {
  list.map(plan.rows.dungeons, fn(row) {
    [
      int.to_string(row.world_id),
      int.to_string(row.start_location_id),
      int.to_string(row.exit_creature_id),
      boolean(row.clicked),
      maybe(row.circle_x, number),
      maybe(row.circle_z, number),
      maybe(row.circle_radius, number),
      maybe(plan.circle_source, quoted),
      "null",
      "null",
      maybe(row.finder_map_id, int.to_string),
      quoted(plan.dungeon_source),
    ]
  })
  |> insert(
    "dungeon",
    "world_id, start_location_id, exit_creature_id, clicked, circle_x, circle_z, circle_radius, circle_source, fall_height, fall_height_source, finder_map_id, source",
    _,
  )
}

fn entrances(plan: Plan) -> String {
  list.map(plan.rows.entrances, fn(row) {
    [
      int.to_string(row.creature_id),
      int.to_string(row.world_id),
      int.to_string(row.position),
      int.to_string(row.return_location_id),
      maybe(row.faction_id, int.to_string),
      quoted("server_choice"),
    ]
  })
  |> insert(
    "dungeon_entrance",
    "creature_id, world_id, position, return_location_id, faction_id, source",
    _,
  )
}

fn events(plan: Plan) -> String {
  list.map(plan.rows.events, fn(row) {
    [
      int.to_string(row.event_id),
      int.to_string(row.world_id),
      maybe(row.timer_objective_id, int.to_string),
      maybe(row.timer_within_ms, int.to_string),
      maybe(row.medal_bronze, int.to_string),
      maybe(row.medal_silver, int.to_string),
      maybe(row.medal_gold, int.to_string),
      maybe(row.medal_gold, fn(_) { quoted(plan.goals.source) }),
      quoted(plan.event_source),
    ]
  })
  |> insert(
    "dungeon_event",
    "event_id, world_id, timer_objective_id, timer_within_ms, medal_bronze, medal_silver, medal_gold, medal_source, source",
    _,
  )
}

fn kind(kind: dungeon_rows.Kind) -> String {
  case kind {
    dungeon_rows.KillsOfItsGroup -> "counted"
    dungeon_rows.DeathsOfNamed -> "named"
    dungeon_rows.UsesOfItsGroup -> "used"
    dungeon_rows.UsesOfNamed -> "used_of"
    dungeon_rows.Arrival -> "arrived"
    dungeon_rows.WalkToMark -> "walked"
    dungeon_rows.NoHitBySpells -> "unhit"
  }
}

fn goal_rows(plan: Plan) -> String {
  list.map(plan.goals.goals, fn(goal: goals.Goal) {
    let row = goal.row
    let has_area = row.area_zone_id != None || row.area_x != None
    [
      int.to_string(row.objective_id),
      int.to_string(row.event_id),
      maybe(row.step, int.to_string),
      int.to_string(row.position),
      quoted(kind(row.kind)),
      array(row.creature_ids),
      case row.creature_ids {
        [] -> "null"
        _ -> quoted(goal.source)
      },
      maybe(row.creature_weights, array),
      maybe(row.creature_weights, fn(_) { quoted(goal.source) }),
      maybe(row.location_id, int.to_string),
      maybe(row.location_id, fn(_) { quoted(plan.goals.source) }),
      maybe(row.landing_location_id, int.to_string),
      maybe(row.landing_location_id, fn(_) { quoted(plan.goals.landing_source) }),
      maybe(row.area_zone_id, int.to_string),
      maybe(row.area_x, number),
      maybe(row.area_z, number),
      maybe(row.area_radius, number),
      case has_area {
        True -> quoted(plan.goals.source)
        False -> "null"
      },
      quoted(goal.source),
    ]
  })
  |> insert(
    "dungeon_goal",
    "objective_id, event_id, step, position, kind, creature_ids, creature_source, creature_weights, weight_source, location_id, location_source, landing_location_id, landing_source, area_zone_id, area_x, area_z, area_radius, area_source, source",
    _,
  )
}

fn doors(plan: Plan) -> String {
  list.map(plan.door_sources, fn(entry) {
    let #(row, source) = entry
    [
      int.to_string(row.event_id),
      int.to_string(row.creature_id),
      int.to_string(row.prop),
      quoted(source),
    ]
  })
  |> insert("dungeon_door", "event_id, creature_id, prop, source", _)
}

fn door_goals(plan: Plan) -> String {
  list.map(plan.door_goal_sources, fn(entry) {
    let #(row, source) = entry
    [
      int.to_string(row.event_id),
      int.to_string(row.creature_id),
      int.to_string(row.prop),
      int.to_string(row.objective_id),
      quoted(source),
    ]
  })
  |> insert(
    "dungeon_door_goal",
    "event_id, creature_id, prop, objective_id, source",
    _,
  )
}

fn windows(plan: Plan) -> String {
  list.map(plan.goals.windows, fn(row) {
    [
      int.to_string(row.event_id),
      int.to_string(row.creature_id),
      maybe(row.from_goal_id, int.to_string),
      maybe(row.until_goal_id, int.to_string),
      quoted(plan.goals.source),
    ]
  })
  |> insert(
    "dungeon_window",
    "event_id, creature_id, from_goal_id, until_goal_id, source",
    _,
  )
}
