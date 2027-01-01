//// Where the tables live: each in the schema of its group (`account`, `character`,
//// `content`, `migration`), none in `public`, and a database that has the move applied
//// is the same as one built with it. Expected values come from these places.
//// - The groups: a table is in the schema of its writer and reader set; every foreign key
////   but `character -> account` stays inside one group (the step's Map on its issue, measured
////   with `pg_constraint`).
//// - The database's `search_path` (`public, account, "character", content, migration`) names
////   the schemas so no query names one; `public` is first and empty so a table made with no
////   schema name lands there and the layout test below fails on it.
//// - A moved database keeps its rows, keys and sequences: `alter table ... set schema` moves
////   a table with its identity sequences, indexes and constraints (the Postgres
////   documentation, ALTER TABLE).
//// - The move is the migration whose name ends `_named_schemas`, found by that name so its
////   number is no part of a test.

import gleam/int
import gleam/list
import gleam/result
import gleam/string
import support/database_support.{type Shared}
import tools/owned_test
import unitest

/// Every table of ours and the schema it lives in.
const table_schemas = [
  #("account", "account"),
  #("account_costume_item", "account"),
  #("account_currency", "account"),
  #("account_daily_login", "account"),
  #("account_entitlement", "account"),
  #("account_friend_invite", "account"),
  #("account_friendship", "account"),
  #("account_generic_unlock", "account"),
  #("account_item", "account"),
  #("account_key_binding", "account"),
  #("account_purchase", "account"),
  #("account_social", "account"),
  #("realm_bank_item", "account"),
  #("character", "character"),
  #("character_ability_tier", "character"),
  #("character_achievement", "character"),
  #("character_action_amp", "character"),
  #("character_action_set_unlock", "character"),
  #("character_collected_spell", "character"),
  #("character_action_slot", "character"),
  #("character_chat_channel", "character"),
  #("character_chat_member", "character"),
  #("character_costume", "character"),
  #("character_currency", "character"),
  #("character_current_craft", "character"),
  #("character_friendship", "character"),
  #("character_hidden_centre", "character"),
  #("character_item", "character"),
  #("character_key_binding", "character"),
  #("character_mail", "character"),
  #("character_path_mission", "character"),
  #("character_path_reward", "character"),
  #("character_quest", "character"),
  #("character_reputation", "character"),
  #("character_reward_track", "character"),
  #("character_schematic", "character"),
  #("character_supply_satchel", "character"),
  #("character_taxi_node", "character"),
  #("character_title", "character"),
  #("character_tradeskill", "character"),
  #("character_tradeskill_talent", "character"),
  #("crafted_item", "character"),
  #("item_runes", "character"),
  #("guild", "character"),
  #("guild_bank_item", "character"),
  #("guild_bank_log", "character"),
  #("guild_bank_tab", "character"),
  #("guild_bank_use", "character"),
  #("guild_member", "character"),
  #("guild_news", "character"),
  #("guild_perk", "character"),
  #("guild_rank", "character"),
  #("mail_item", "character"),
  #("market_auction", "character"),
  #("market_order", "character"),
  #("residence", "character"),
  #("residence_decor", "character"),
  #("residence_neighbour", "character"),
  #("residence_plug", "character"),
  #("service_writer", "character"),
  #("support_report", "character"),
  #("arrival_objective", "content"),
  #("boss_ability", "content"),
  #("cave_entrance", "content"),
  #("class_resource", "content"),
  #("class_resource_name", "content"),
  #("click_objective", "content"),
  #("content_import", "content"),
  #("content_source", "content"),
  #("creature_auto_attack", "content"),
  #("creature_drop", "content"),
  #("creature_drop_list", "content"),
  #("creature_faction", "content"),
  #("creature_kind", "content"),
  #("creature_set", "content"),
  #("creature_special", "content"),
  #("dungeon", "content"),
  #("dungeon_door", "content"),
  #("dungeon_door_goal", "content"),
  #("dungeon_entrance", "content"),
  #("dungeon_event", "content"),
  #("dungeon_goal", "content"),
  #("dungeon_pad", "content"),
  #("dungeon_quest_goal", "content"),
  #("dungeon_walk", "content"),
  #("dungeon_walk_ambush", "content"),
  #("dungeon_walk_part", "content"),
  #("dungeon_window", "content"),
  #("game_number", "content"),
  #("game_number_name", "content"),
  #("harvest_node_step", "content"),
  #("harvest_tool_grant", "content"),
  #("harvest_yield", "content"),
  #("held_objective", "content"),
  #("kill_objective", "content"),
  #("place_goal_marker", "content"),
  #("loot_bag_content", "content"),
  #("projector_landing", "content"),
  #("public_event_goal", "content"),
  #("public_event_run", "content"),
  #("public_event_unit", "content"),
  #("retail_drop_import", "content"),
  #("retail_giver_import", "content"),
  #("retail_record_import", "content"),
  #("server_proxy", "content"),
  #("soldier_event", "content"),
  #("soldier_event_attacker", "content"),
  #("soldier_event_defended", "content"),
  #("spawn", "content"),
  #("spawn_route", "content"),
  #("spawn_stat", "content"),
  #("standing_creature", "content"),
  #("step_on_spell", "content"),
  #("store_category", "content"),
  #("store_group", "content"),
  #("store_offer", "content"),
  #("teleporter_pad", "content"),
  #("tool_objective", "content"),
  #("tutorial_quest", "content"),
  #("vendor", "content"),
  #("vendor_item", "content"),
  #("zone_exit", "content"),
  #("zone_welcome", "content"),
  #("schema_migration", "migration"),
]

/// The schemas of ours, as the `search_path` names them after `public`.
const our_schemas = "'account', 'character', 'content', 'migration'"

/// What the database holds in `public`: the objects, and the types and functions that are
/// ours to make.
fn left_in_public(shared: Shared, database: String) -> String {
  database_support.printed(
    shared:,
    database:,
    query: "select (select count(*) from pg_class where relnamespace = 'public'::regnamespace) || ' objects, ' || (select count(*) from pg_type where typnamespace = 'public'::regnamespace and typtype in ('e', 'd', 'r', 'm')) || ' types, ' || (select count(*) from pg_proc where pronamespace = 'public'::regnamespace) || ' functions'",
  )
}

/// A table of the database as `schema.table`, in order.
fn tables_of(shared: Shared, database: String) -> List(String) {
  database_support.printed(
    shared:,
    database:,
    query: "select table_schema || '.' || table_name from information_schema.tables where table_type = 'BASE TABLE' and table_schema not in ('pg_catalog', 'information_schema')",
  )
  |> string.split("\n")
  |> list.sort(string.compare)
}

pub fn every_table_of_ours_lives_in_its_listed_schema_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let listed =
    table_schemas
    |> list.map(fn(row) { row.1 <> "." <> row.0 })
    |> list.sort(string.compare)
  assert tables_of(shared, database) == listed
    as "each table is in the schema its row names, and no table has no row: a step that adds a table lists it here"
  assert left_in_public(shared, database) == "0 objects, 0 types, 0 functions"
    as "no table, sequence, index, enum, domain or function of ours is in public"
}

/// The statements that make an account, one character of it, one item of the character and
/// one content row, by the plain names the database's `search_path` resolves before and
/// after the move.
const rows_of_each_group =
  "
insert into account (login_name, srp_salt, srp_verifier, game_account_id) values ('named_schemas', '\\x00', '\\x00', gen_random_uuid());
insert into character (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z, unlocked_paths) select account_id, 'Cora Bell', 0, 1, 1, 166, 1, 0, 1, 1, 0, 0, 0, 1 from account where login_name = 'named_schemas';
insert into character_item (character_id, item2_id, location, bag_index, stack_count) select character_id, 1, 0, 0, 1 from character where name = 'Cora Bell';
insert into content_source (name) values ('named_schemas');
"

/// Another character of the same account, whose id the sequence gives.
const another_character =
  "
insert into character (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z, unlocked_paths) select account_id, 'Dana Moss', 0, 1, 1, 166, 1, 0, 1, 1, 0, 0, 0, 1 from account where login_name = 'named_schemas' returning character_id;
"

/// How many constraints and indexes the database holds in `schemas` (SQL list text).
fn constraints_and_indexes(
  shared: Shared,
  database: String,
  schemas schemas: String,
) -> String {
  database_support.printed(
    shared:,
    database:,
    query: "select (select count(*) from pg_constraint c join pg_namespace n on n.oid = c.connamespace where n.nspname in ("
      <> schemas
      <> ")) || ' constraints, ' || (select count(*) from pg_indexes where schemaname in ("
      <> schemas
      <> ")) || ' indexes'",
  )
}

pub fn a_moved_database_keeps_its_rows_keys_and_sequences_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database =
    database_support.database_before_migration(
      on: shared,
      called: "named_schemas",
    )
  let psql = fn(sql) {
    database_support.psql(with: shared.settings, database:, arguments: [
      "-At",
      "-c",
      sql,
    ])
  }
  let assert Ok(_) = psql(rows_of_each_group)
    as "the rows were made before the move"
  let last_character =
    database_support.printed(
      shared:,
      database:,
      query: "select max(character_id) from character",
    )
  let before = constraints_and_indexes(shared, database, schemas: "'public'")
  let assert Ok(_) =
    database_support.migrate_over(
      shared:,
      database:,
      extra: database_support.migration_files_through(called: "named_schemas"),
    )
    as "the move applied, and no later file"
  let count = fn(table) {
    database_support.printed(
      shared:,
      database:,
      query: "select count(*) from " <> table <> " where true",
    )
  }
  assert count("account.account") == "1"
    as "the account is in the schema account"
  assert count("\"character\".\"character\"") == "1"
    as "the character is in the schema character"
  assert count("\"character\".character_item") == "1" as "its item is there too"
  assert database_support.printed(
      shared:,
      database:,
      query: "select count(*) from content.content_source where name = 'named_schemas'",
    )
    == "1"
    as "the content row is in the schema content"
  let assert Ok(next) = psql(another_character)
    as "a character is made after the move"
  assert int.parse(string.trim(
      string.split(next, "\n") |> list.first |> result.unwrap(""),
    ))
    == result.map(int.parse(last_character), fn(last) { last + 1 })
    as "the sequence moved with its table: the next character id follows the last"
  let assert Error(database_support.CommandFailed(output:)) =
    psql(
      "insert into character_item (character_id, item2_id, location, bag_index, stack_count) values (999999, 1, 0, 0, 1)",
    )
    as "an item for a character that is not there"
  assert string.contains(output, "character_item_character_exists")
    as "is refused by the key the table had before the move"
  assert constraints_and_indexes(shared, database, schemas: our_schemas)
    == before
    as "the constraints and the indexes moved with their tables, none lost or made"
}

/// Everything the catalog says of the database's layout, one line each, in order: the
/// schemas, tables, columns, constraints, indexes and the database's own settings.
fn layout_of(shared: Shared, database: String) -> List(String) {
  database_support.printed(
    shared:,
    database:,
    query: "select line from (
      select 'schema ' || nspname as line from pg_namespace where nspname not like 'pg\\_%' and nspname <> 'information_schema'
      union all select 'table ' || table_schema || '.' || table_name || ' ' || table_type from information_schema.tables where table_schema not in ('pg_catalog', 'information_schema')
      union all select 'column ' || table_schema || '.' || table_name || '.' || column_name || ' ' || ordinal_position || ' ' || data_type || ' ' || is_nullable || ' ' || coalesce(column_default, '') || ' ' || coalesce(identity_generation, '') from information_schema.columns where table_schema not in ('pg_catalog', 'information_schema')
      union all select 'constraint ' || n.nspname || '.' || conname || ' ' || conrelid::regclass::text || ' ' || pg_get_constraintdef(c.oid) from pg_constraint c join pg_namespace n on n.oid = c.connamespace where n.nspname not in ('pg_catalog', 'information_schema')
      union all select 'index ' || schemaname || '.' || indexname || ' ' || indexdef from pg_indexes where schemaname not in ('pg_catalog', 'information_schema')
      union all select 'setting ' || unnest(setconfig) from pg_db_role_setting s join pg_database d on d.oid = s.setdatabase where d.datname = current_database() and s.setrole = 0
    ) as layout",
  )
  |> string.split("\n")
  |> list.sort(string.compare)
}

pub fn a_moved_database_and_a_fresh_one_have_the_same_layout_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let moved =
    database_support.database_before_migration(
      on: shared,
      called: "named_schemas",
    )
  let assert Ok(_) =
    database_support.migrate(
      with: shared.settings,
      database: moved,
      arguments: [],
    )
    as "the move applied"
  let fresh = database_support.new_database(on: shared)
  let from_move = layout_of(shared, moved)
  assert list.length(from_move) > 1000
    as "the catalog was read: about 1,100 lines of schemas, tables, columns, constraints and indexes"
  assert from_move == layout_of(shared, fresh)
    as "a database that was moved and one that was built with the move have one layout"
}

pub fn a_new_session_finds_each_table_without_a_schema_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  assert database_support.printed(shared:, database:, query: "show search_path")
    == "public, account, \"character\", content, migration"
    as "the database names the schemas, public first"
  list.each(
    ["account", "character", "content_source", "schema_migration"],
    fn(table) {
      let assert Ok(_) =
        database_support.psql(with: shared.settings, database:, arguments: [
          "-At",
          "-c",
          "select count(*) from " <> table,
        ])
        as { "a plain select of " <> table <> " found the table" }
    },
  )
  assert database_support.printed(
      shared:,
      database:,
      query: "begin; create table stray (a int); select table_schema from information_schema.tables where table_name = 'stray'; rollback;",
    )
    == "public"
    as "a table made with no schema name lands in public, where the layout test finds it"
}
