//// What a content table keeps beside a row's values: its `source` and nothing that says
//// why. A content table is each table with a `source` column and a
//// `<table>_source_is_a_content_source` constraint (migration 0008 and its siblings), found
//// from the schema. Expected values come from these places.
//// - Migration 0053 drops the `reason` column of the 17 tables that held one; a table
////   constraint on a dropped column goes with it (the Postgres documentation, ALTER TABLE
////   DROP COLUMN), so the 34 checks on `reason` are gone too.
//// - The schema (`information_schema.columns`, `pg_constraint`) is the second source for
////   the set of tables: no literal list of them is kept here.
//// - Each table's own insert is the valid row of its refusal test: the keys the table's
////   other checks and its name tables allow (`game_number_name` lists the names a number
////   may take).
//// - The rule that gave a special's cooldown (migration 0066, `creature_special.cooldown_source`):
////   `client` for Spell4's `spellCoolDown` and `server_choice` for the guess. The rows of
////   migrations 0035 and 0037 hold 10 000 ms on the Spell4 55283, 55296, 55308, 55317, 55327
////   and 55330, whose `spellCoolDown` is 0 in the client's table, so they are `server_choice`.

import gleam/int
import gleam/list
import gleam/string
import support/content_support
import support/database_support
import tools/owned_test

/// The content tables found from the schema: each table with a `source` column and a
/// constraint named `<table>_source_is_a_content_source`.
const content_tables =
  "select c.table_name from information_schema.columns c where c.table_schema = 'content' and c.column_name = 'source' and exists (select 1 from pg_constraint k where k.conrelid = format('content.%I', c.table_name)::regclass and k.conname = c.table_name || '_source_is_a_content_source') order by 1"

pub fn the_migrations_leave_no_reason_column_on_a_content_table_test() -> Nil {
  use <- owned_test.run(10_000)
  let database = database_support.new_database(on: database_support.shared())
  let tables =
    content_support.psql(database:, sql: content_tables)
    |> string.split("\n")
  assert list.length(tables) >= 17
    as "the schema's content tables were found: migrations 0008 to 0047 give 17 tables a source constraint"
  assert content_support.count(
      database:,
      sql: "select count(*) from information_schema.columns where table_schema = 'content' and column_name = 'reason' and table_name in ("
        <> content_tables
        <> ")",
    )
    == 0
    as "no content table has a reason column"
  assert content_support.count(
      database:,
      sql: "select count(*) from pg_constraint where conrelid in (select format('content.%I', table_name)::regclass from ("
        <> content_tables
        <> ") as t (table_name)) and (conname like '%reason%' or pg_get_constraintdef(oid) like '%reason%')",
    )
    == 0
    as "no check on a content table is named for a reason or reads one"
}

/// A content table's name, an insert of a row whose only text beside its values is its
/// source.
type Row {
  Row(table: String, insert: String)
}

pub fn a_server_choice_row_is_stored_with_only_its_source_test() -> Nil {
  use <- owned_test.run(10_000)
  let database = database_support.new_database(on: database_support.shared())
  let rows = [
    Row(
      "arrival_objective",
      "insert into arrival_objective (objective_id, source) values (1, 'server_choice')",
    ),
    Row(
      "class_resource",
      "insert into class_resource (class_id, name, value, unit, source) values (6, 'max', 1, 'points', 'server_choice')",
    ),
    Row(
      "boss_ability",
      "insert into boss_ability (creature_id, spell4_id, slot, order_index, first_ms, every_ms, health_above, health_at_most, source) values (1, 2, 'auto', 0, 0, 0, 0, 100, 'server_choice')",
    ),
    Row(
      "click_objective",
      "insert into click_objective (objective_id, source) values (1, 'server_choice')",
    ),
    Row(
      "tool_objective",
      "insert into tool_objective (objective_id, source) values (1, 'server_choice')",
    ),
    Row(
      "kill_objective",
      "insert into kill_objective (objective_id, source) values (1, 'server_choice')",
    ),
    Row(
      "harvest_node_step",
      "insert into harvest_node_step (creature_id, level, health_step, source) values (1, 1, 1, 'server_choice')",
    ),
    Row(
      "harvest_tool_grant",
      "insert into harvest_tool_grant (quest_objective_id, item2_id, source) values (1, 5, 'server_choice')",
    ),
    Row(
      "harvest_yield",
      "insert into harvest_yield (tradeskill_tier_id, item2_id, role, drops, \"of\", source) values (1, 5, 'primary', 1, 1, 'server_choice')",
    ),
    Row(
      "held_objective",
      "insert into held_objective (objective_id, kind, source) values (1, 'instance_run', 'server_choice')",
    ),
    Row(
      "creature_faction",
      "insert into creature_faction (creature_id, faction_id, source) values (73464, 233, 'server_choice')",
    ),
    Row(
      "creature_set",
      "insert into creature_set (creature_id, set_id, source) values (1, 1, 'server_choice')",
    ),
    Row(
      "creature_kind",
      "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, source) values (73464, 5000, 5649, 1500, 'server_choice')",
    ),
    Row(
      "game_number",
      "insert into game_number_name (name, unit) values ('evade_range', 'units'); insert into game_number (name, value, unit, source) values ('evade_range', 30, 'units', 'server_choice')",
    ),
    Row(
      "server_proxy",
      "insert into server_proxy (spell4_base_id, phase, spell4_id, source) values (1, 0, 2, 'server_choice')",
    ),
    Row(
      "vendor",
      "insert into vendor (creature_id, source) values (200001, 'server_choice')",
    ),
    Row(
      "vendor_item",
      "insert into vendor_item (creature_id, position, item_id, source) values (200001, 1, 5, 'server_choice')",
    ),
    Row(
      "projector_landing",
      "insert into projector_landing (creature_id, faction_enum, objective_id, world_location2_id, source) values (1, 1, 1, 1, 'server_choice')",
    ),
    Row(
      "tutorial_quest",
      "insert into tutorial_quest (quest_id, follows_quest_id, source) values (1, null, 'server_choice')",
    ),
    Row(
      "zone_exit",
      "insert into zone_exit (creature_id, world_location2_id, objective_id, source) values (1, 1, 1, 'server_choice')",
    ),
    Row(
      "zone_welcome",
      "insert into zone_welcome (world_zone_id, tutorial_id, source) values (1, 1, 'server_choice')",
    ),
    Row(
      "spawn",
      "insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) values ('server_choice', 0, 73464, 3460, 0, 0, 0, 0, 0, 0, 0, 26565, 0, 1441, 0, 0, 0)",
    ),
    Row(
      "soldier_event",
      "insert into soldier_event (event_id, starter_creature_id, pause_ms, source) values (92, 17748, 5000, 'server_choice')",
    ),
    Row(
      "soldier_event_attacker",
      "insert into soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source) values (92, 1, 17974, 9, 51, 21, 0, 0, 0, false, 'server_choice')",
    ),
    Row(
      "soldier_event_defended",
      "insert into soldier_event_defended (event_id, position, creature_id, level, world_id, world_zone_id, x, y, z, source) values (92, 1, 33385, 9, 51, 21, 0, 0, 0, 'server_choice')",
    ),
    Row(
      "creature_auto_attack",
      "insert into creature_auto_attack (creature_id, spell4_id, order_index, source) values (1, 2, 0, 'retail_record')",
    ),
    Row(
      "creature_special",
      "insert into creature_special (creature_id, spell4_id, order_index, cooldown_ms, cooldown_source, source) values (1, 2, 0, 10000, 'server_choice', 'retail_record')",
    ),
    Row(
      "creature_drop_list",
      "insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (1, 10, 'u', '20170902095552', 'server_choice')",
    ),
    Row(
      "creature_drop",
      "insert into creature_drop (list_id, kills, source, item2_id, drops) values ("
        <> content_support.list_of(creature: 1)
        <> ", 10, 'server_choice', 5, 3)",
    ),
    Row(
      "loot_bag_content",
      "insert into loot_bag_content (bag_item2_id, item2_id, kills, drops, page_url, captured, source) values (1, 2, 10, 3, 'u', '20170902095552', 'retail_record')",
    ),
    Row(
      "cave_entrance",
      "insert into cave_entrance (public_event_id, surface_spawn_id, cave_spawn_id, arrival_world_location2_id, source) values (1, 1, 2, 3, 'server_choice')",
    ),
    Row(
      "teleporter_pad",
      "insert into teleporter_pad (from_world_location2_id, to_world_location2_id, source) values (1, 2, 'server_choice')",
    ),
    Row(
      "step_on_spell",
      "insert into step_on_spell (creature_id, spell4_id, height, radius, source) values (1, 2, 1, 1, 'server_choice')",
    ),
    Row(
      "public_event_run",
      "insert into public_event_run (public_event_id, start_kind, world_zone_id, rest_ms, source, reward_type, reward_source) values (1, 'zone', 1, 1, 'server_choice', 0, 'server_choice')",
    ),
    Row(
      "public_event_goal",
      "insert into public_event_goal (public_event_id, objective_id, step, needed, may_fail, source) values (1, 1, 1, true, false, 'server_choice')",
    ),
    Row(
      "store_category",
      "insert into store_category (category_id, parent_id, position, visible, name, description, source) values (1, 26, 1, true, 'n', 'd', 'server_choice')",
    ),
    Row(
      "store_group",
      "insert into store_group (group_id, name, description, display_flags, display_info_id, category_ids, positions, source) values (1, 'n', 'd', 0, 0, '{1}', '{1}', 'server_choice')",
    ),
    Row(
      "store_offer",
      "insert into store_offer (offer_id, group_id, name, description, display_flags, omnibits, omnibits_list, account_item_ids, counts, source) values (1, 1, 'n', 'd', 0, 1, 1, '{1}', '{1}', 'server_choice')",
    ),
    Row(
      "public_event_unit",
      "insert into public_event_unit (public_event_id, unit_number, objective_id, creature2_id, origin, x, y, z, facing, creature_source, source) values (1, 1, 1, 1, 'spawned', 0, 0, 0, 0, 'server_choice', 'server_choice')",
    ),
    Row(
      "dungeon",
      "insert into dungeon (world_id, start_location_id, exit_creature_id, clicked, source) values (1, 1, 1, false, 'server_choice')",
    ),
    Row(
      "dungeon_entrance",
      "insert into dungeon_entrance (creature_id, world_id, position, return_location_id, source) values (1, 1, 1, 1, 'server_choice')",
    ),
    Row(
      "dungeon_event",
      "insert into dungeon_event (event_id, world_id, timer_objective_id, timer_within_ms, source) values (1, 1, 1, 1, 'server_choice')",
    ),
    Row(
      "dungeon_goal",
      "insert into dungeon_goal (objective_id, event_id, step, position, kind, source) values (1, 1, 1, 1, 'counted', 'server_choice')",
    ),
    Row(
      "dungeon_pad",
      "insert into dungeon_pad (creature_id, world_id, landing_location_id, source) values (2, 1, 1, 'server_choice')",
    ),
    Row(
      "dungeon_door",
      "insert into dungeon_door (event_id, creature_id, prop, source) values (1, 3, 0, 'server_choice')",
    ),
    Row(
      "dungeon_door_goal",
      "insert into dungeon_door_goal (event_id, creature_id, prop, objective_id, source) values (1, 3, 0, 1, 'server_choice')",
    ),
    Row(
      "dungeon_walk",
      "insert into dungeon_walk (event_id, creature_id, opens_goal_id, with_group, source) values (1, 4, 1, false, 'server_choice')",
    ),
    Row(
      "dungeon_walk_part",
      "insert into dungeon_walk_part (event_id, creature_id, position, spline_id, source) values (1, 4, 1, 1, 'server_choice')",
    ),
    Row(
      "dungeon_walk_ambush",
      "insert into dungeon_walk_ambush (event_id, creature_id, position, node_event_id, ambusher_ids, at_most_ms, at_most_source, source) values (1, 4, 1, 1, '{1}', 1, 'server_choice', 'server_choice')",
    ),
    Row(
      "dungeon_window",
      "insert into dungeon_window (event_id, creature_id, from_goal_id, source) values (1, 5, 1, 'server_choice')",
    ),
    Row(
      "dungeon_quest_goal",
      "insert into dungeon_quest_goal (quest2_id, objective_id, event_id, source) values (1, 1, 1, 'server_choice')",
    ),
    Row(
      "place_goal_marker",
      "insert into place_goal_marker (objective_id, world_location2_id, source) values (1, 1, 'server_choice')",
    ),
    Row(
      "standing_creature",
      "insert into standing_creature (creature_id, objective_id, source) values (1, 1, 'server_choice')",
    ),
  ]
  assert list.sort(list.map(rows, fn(row) { row.table }), string.compare)
    == string.split(content_support.psql(database:, sql: content_tables), "\n")
    as "a row is listed for each content table the schema holds"
  list.each(rows, fn(row) {
    let before =
      content_support.count(
        database:,
        sql: "select count(*) from " <> row.table,
      )
    content_support.change(database:, sql: row.insert)
    assert content_support.count(
        database:,
        sql: "select count(*) from " <> row.table,
      )
      == before + 1
      as {
        row.table <> ": the row is stored with its source and no other text"
      }
  })
}

pub fn a_creature_special_names_the_rule_that_gave_its_cooldown_test() -> Nil {
  use <- owned_test.run(10_000)
  let database = database_support.new_database(on: database_support.shared())
  // the insert of a special of the creature that names its cooldown_source, or none
  let special = fn(creature_id: Int, cooldown_source: Result(String, Nil)) {
    let #(column, value) = case cooldown_source {
      Ok(name) -> #(", cooldown_source", ", '" <> name <> "'")
      Error(Nil) -> #("", "")
    }
    "insert into creature_special (creature_id, spell4_id, order_index, cooldown_ms, source"
    <> column
    <> ") values ("
    <> int.to_string(creature_id)
    <> ", 2, 0, 10000, 'retail_record'"
    <> value
    <> ")"
  }
  assert content_support.count(
      database:,
      sql: "select count(*) from creature_special",
    )
    > 0
    as "the migrations wrote special rows"
  assert content_support.count(
      database:,
      sql: "select count(*) from creature_special where cooldown_source is distinct from 'server_choice'",
    )
    == 0
    as "every row the migrations wrote holds server_choice: its 10000 ms is a guess"
  let without =
    content_support.refused(database:, statement: special(1, Error(Nil)))
  assert string.contains(without, "cooldown_source")
    as {
      "a row with no cooldown_source is refused; Postgres said: " <> without
    }
  let other =
    content_support.refused(
      database:,
      statement: special(1, Ok("world_database")),
    )
  assert string.contains(
    other,
    "\"creature_special_cooldown_source_is_client_or_server_choice\"",
  )
    as {
      "a content source that is neither client nor server_choice is refused; Postgres said: "
      <> other
    }
  // a name that is no content source fails the check first (Postgres runs a row's checks
  // before its foreign keys), and the foreign key stands behind it
  let unknown =
    content_support.refused(database:, statement: special(1, Ok("a guess")))
  assert string.contains(
    unknown,
    "\"creature_special_cooldown_source_is_client_or_server_choice\"",
  )
    as {
      "a name that is no content source is refused; Postgres said: " <> unknown
    }
  assert content_support.count(
      database:,
      sql: "select count(*) from pg_constraint where conrelid = 'creature_special'::regclass and contype = 'f' and conname = 'creature_special_cooldown_source_is_a_content_source'",
    )
    == 1
    as "the cooldown source is a foreign key to content_source"
  // the two rules are stored, one row each (a creature with no other special)
  content_support.change(database:, sql: special(1, Ok("client")))
  content_support.change(database:, sql: special(3, Ok("server_choice")))
  assert content_support.count(
      database:,
      sql: "select count(*) from creature_special where creature_id in (1, 3) and cooldown_source = case creature_id when 1 then 'client' else 'server_choice' end",
    )
    == 2
    as "client and server_choice are each stored"
}

pub fn retail_page_by_name_is_a_content_source_and_both_creature_spell_tables_let_only_it_and_retail_record_carry_a_run_test() -> Nil {
  use <- owned_test.run(10_000)
  let database = database_support.new_database(on: database_support.shared())
  assert content_support.count(
      database:,
      sql: "select count(*) from content_source where name = 'retail_page_by_name'",
    )
    == 1
    as "the retail page by name is a content source"
  // The creature spell tables whose rows may carry a run are found from the schema: each holds
  // a check whose name says a row has a run (the drop list's check says a record has one).
  let tables =
    content_support.psql(
      database:,
      sql: "select distinct conrelid::regclass::text from pg_constraint where contype = 'c' and conname like '%\\_row\\_has\\_a\\_run' order by 1",
    )
    |> string.split("\n")
  assert tables == ["creature_auto_attack", "creature_special"]
    as "the two creature spell tables are the ones whose rows carry a run"
  // A row of a source with a run, in the table's own columns (a creature with no other row).
  let with_run = fn(table: String, source: String, cooldown_source: String) {
    let run =
      "with run as (insert into retail_record_import (input_sha256, auto_attacks_added, auto_attacks_retired, auto_attacks_kept, specials_added, specials_retired, specials_kept) values (repeat('a', 64), 0, 0, 0, 0, 0, 0) returning id) "
    case table {
      "creature_auto_attack" ->
        run
        <> "insert into creature_auto_attack (creature_id, spell4_id, order_index, source, import_id) select 1, 2, 0, '"
        <> source
        <> "', run.id from run"
      "creature_special" ->
        run
        <> "insert into creature_special (creature_id, spell4_id, order_index, cooldown_ms, cooldown_source, source, import_id) select 1, 2, 0, 10000, '"
        <> cooldown_source
        <> "', '"
        <> source
        <> "', run.id from run"
      _ -> panic as { "the test has no row for the table " <> table }
    }
  }
  list.each(tables, fn(table) {
    let before =
      content_support.count(database:, sql: "select count(*) from " <> table)
    content_support.change(
      database:,
      sql: with_run(table, "retail_page_by_name", "client"),
    )
    assert content_support.count(
        database:,
        sql: "select count(*) from " <> table,
      )
      == before + 1
      as { table <> ": a row of the retail page by name with a run is stored" }
    list.each(["world_database", "server_choice"], fn(source) {
      let refusal =
        content_support.refused(
          database:,
          statement: with_run(table, source, "server_choice"),
        )
      assert string.contains(refusal, "has_a_run\"")
        as {
          table
          <> ": a row of "
          <> source
          <> " with a run is refused by the check on runs; Postgres said: "
          <> refusal
        }
    })
  })
  // The by-name rule gives a special no new cooldown source.
  let cooldown =
    content_support.refused(
      database:,
      statement: with_run(
        "creature_special",
        "retail_page_by_name",
        "retail_page_by_name",
      ),
    )
  assert string.contains(
    cooldown,
    "\"creature_special_cooldown_source_is_client_or_server_choice\"",
  )
    as {
      "a special's cooldown source stays client or server_choice; Postgres said: "
      <> cooldown
    }
}

pub fn every_source_column_of_the_dungeon_tables_refuses_an_unknown_source_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  // Each update changes migrated rows: the table, its source column, what is set and where.
  [
    #("dungeon", "source", "source = 'nobody'", ""),
    #(
      "dungeon",
      "circle_source",
      "circle_x = 1, circle_z = 1, circle_radius = 1, circle_source = 'nobody'",
      " where not clicked",
    ),
    #(
      "dungeon",
      "fall_height_source",
      "fall_height = 1, fall_height_source = 'nobody'",
      "",
    ),
    #("dungeon_entrance", "source", "source = 'nobody'", ""),
    #("dungeon_event", "source", "source = 'nobody'", ""),
    #(
      "dungeon_event",
      "medal_source",
      "medal_bronze = 1, medal_silver = 2, medal_gold = 3, medal_source = 'nobody'",
      "",
    ),
    #("dungeon_goal", "source", "source = 'nobody'", ""),
    #(
      "dungeon_goal",
      "creature_source",
      "creature_source = 'nobody'",
      " where creature_source is not null",
    ),
    #(
      "dungeon_goal",
      "weight_source",
      "creature_weights = array_fill(1, array[cardinality(creature_ids)]), weight_source = 'nobody'",
      " where kind = 'named'",
    ),
    #(
      "dungeon_goal",
      "location_source",
      "location_source = 'nobody'",
      " where location_source is not null",
    ),
    #(
      "dungeon_goal",
      "landing_source",
      "landing_location_id = 1, landing_source = 'nobody'",
      " where step is not null",
    ),
    #(
      "dungeon_goal",
      "area_source",
      "area_zone_id = 1, area_x = null, area_z = null, area_radius = null, area_source = 'nobody'",
      " where kind = 'arrived'",
    ),
    #("dungeon_pad", "source", "source = 'nobody'", ""),
    #("dungeon_door", "source", "source = 'nobody'", ""),
    #("dungeon_door_goal", "source", "source = 'nobody'", ""),
    #("dungeon_walk", "source", "source = 'nobody'", ""),
    #("dungeon_walk_part", "source", "source = 'nobody'", ""),
    #("dungeon_walk_ambush", "source", "source = 'nobody'", ""),
    #("dungeon_walk_ambush", "at_most_source", "at_most_source = 'nobody'", ""),
    #("dungeon_window", "source", "source = 'nobody'", ""),
    #("dungeon_quest_goal", "source", "source = 'nobody'", ""),
  ]
  |> list.each(fn(row) {
    let #(table, column, set, where) = row
    let refused =
      content_support.refused(
        database:,
        statement: "update " <> table <> " set " <> set <> where,
      )
    let constraint = case column {
      "source" -> table <> "_source_is_a_content_source"
      _ -> table <> "_" <> column <> "_is_a_content_source"
    }
    assert string.contains(refused, constraint)
      as { table <> " " <> column <> ": " <> refused }
  })
}
