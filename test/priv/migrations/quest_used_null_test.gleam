//// The migration that makes the two arrays of the objects a quest counted NULL on a quest row
//// that is not active, over a database that already holds quest rows. Expected values come
//// from these places.
//// - The states: the client's quest list has states 1 to 7 and 1 and 2 are its active list
////   (migration 0021, `character_quest_state_is_known`, `character_quest_active_has_its_entry`).
//// - The arrays an existing row holds: migration 0052 gave every row two empty arrays and its
////   `character_quest_used_only_when_active` kept a row not active empty.
//// - The migration is the file whose name ends `_character_quest_used_null`, found by that name
////   so its number is no part of the test.

import gleam/int
import gleam/list
import gleam/string
import support/database_support
import tools/owned_test
import unitest

/// One quest row of each state as migration 0052 left it, each as: the state, its two arrays as
/// SQL, the arrays the migration must leave (`objectives:spawns`, NULL when none) and the rule
/// that row checks.
const rows = [
  #(
    1,
    "'{0,1}', '{5,9}'",
    "{0,1}:{5,9}",
    "state 1 is the client's accepted state, an active one that counted two objects: nothing to change",
  ),
  #(
    2,
    "'{}', '{}'",
    "{}:{}",
    "state 2 is the client's achieved state, active, that counted none: its empty arrays are the form of an active row",
  ),
  #(
    3,
    "'{}', '{}'",
    "NULL:NULL",
    "state 3 is completed: 0052 held it empty, the form of a row not active is NULL",
  ),
  #(4, "'{}', '{}'", "NULL:NULL", "state 4 is a known state, not active"),
  #(5, "'{}', '{}'", "NULL:NULL", "state 5 is a known state, not active"),
  #(6, "'{}', '{}'", "NULL:NULL", "state 6 is a known state, not active"),
  #(7, "'{}', '{}'", "NULL:NULL", "state 7 is a known state, not active"),
]

/// The insert of one quest row of `state` for the character `character_id`, after migration 0052.
fn quest_insert(state: Int, arrays: String) -> String {
  let id = int.to_string(1000 + state)
  case state {
    1 | 2 ->
      "insert into character_quest (character_id, quest_id, state, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) select character_id, "
      <> id
      <> ", "
      <> int.to_string(state)
      <> ", 0, true, 0, '{0,0}', 0, '{0,0}', '{0,0,0,0,0,0}', "
      <> arrays
      <> " from character;"
    3 ->
      "insert into character_quest (character_id, quest_id, state, completed_at, used_objective, used_spawn) select character_id, "
      <> id
      <> ", 3, now(), "
      <> arrays
      <> " from character;"
    _ ->
      "insert into character_quest (character_id, quest_id, state, used_objective, used_spawn) select character_id, "
      <> id
      <> ", "
      <> int.to_string(state)
      <> ", "
      <> arrays
      <> " from character;"
  }
}

pub fn a_migration_over_existing_quest_rows_nulls_the_used_arrays_of_a_row_not_active_and_keeps_every_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database =
    database_support.database_before_migration(
      on: shared,
      called: "character_quest_used_null",
    )
  let print = fn(query: String) {
    database_support.printed(shared:, database:, query:)
  }
  let assert Ok(_) =
    database_support.psql(with: shared.settings, database:, arguments: [
      "-c",
      "insert into account (login_name, srp_salt, srp_verifier, game_account_id) values ('quest_used_null', '\\x00', '\\x00', gen_random_uuid()); insert into character (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z, unlocked_paths) select account_id, 'Cora Bell', 0, 1, 1, 166, 1, 0, 1, 1, 0, 0, 0, 1 from account where login_name = 'quest_used_null';"
        <> string.join(
        list.map(rows, fn(row) { quest_insert(row.0, row.1) }),
        "",
      ),
    ])
    as "a character with a quest row of each state, as migration 0052 left them"
  // The columns the migration must not touch, read from the schema: every column but the arrays.
  let other_columns =
    print(
      "select string_agg(column_name, ', ' order by ordinal_position) from information_schema.columns where table_name = 'character_quest' and column_name not in ('used_objective', 'used_spawn')",
    )
  let everything_else =
    "select count(*) || ' rows, ' || md5(string_agg(row("
    <> other_columns
    <> ")::text, '|' order by character_id, quest_id)) from character_quest"
  let arrays_of =
    "select string_agg(state || '=' || coalesce(used_objective::text, 'NULL') || ':' || coalesce(used_spawn::text, 'NULL'), ' ' order by state) from character_quest"
  let kept_before = print(everything_else)
  assert string.starts_with(kept_before, "7 rows, ")
    as "a row of each of the seven states was inserted"
  assert print(arrays_of)
    == "1={0,1}:{5,9} 2={}:{} 3={}:{} 4={}:{} 5={}:{} 6={}:{} 7={}:{}"
    as "before the migration every row not active holds the empty arrays"
  let assert Ok(_) =
    database_support.migrate_over(
      shared:,
      database:,
      extra: database_support.migration_files_through(
        called: "character_quest_used_null",
      ),
    )
    as "the migration applied over the rows"
  list.each(rows, fn(row) {
    assert print(
        "select coalesce(used_objective::text, 'NULL') || ':' || coalesce(used_spawn::text, 'NULL') from character_quest where state = "
        <> int.to_string(row.0),
      )
      == row.2
      as row.3
  })
  assert print(everything_else) == kept_before
    as "every row is kept, and every column but the two arrays is as it was"
  assert print(
      "select string_agg(column_name || ' ' || is_nullable || ' ' || coalesce(column_default, 'no default'), ', ' order by column_name) from information_schema.columns where table_name = 'character_quest' and column_name in ('used_objective', 'used_spawn')",
    )
    == "used_objective YES no default, used_spawn YES no default"
    as "the two columns allow NULL and give no default, so a row that is made says which form it is"
  assert print(
      "select count(*) from pg_constraint where conrelid = 'character_quest'::regclass and conname = 'character_quest_used_only_when_active'",
    )
    == "0"
    as "the check that held a row not active to empty arrays is gone"
  assert print(
      "select count(*) from pg_constraint where conrelid = 'character_quest'::regclass and conname = 'character_quest_active_has_its_used_objects' and contype = 'c' and convalidated",
    )
    == "1"
    as "the check that holds the arrays present exactly when the row is active is enforced over the rows"
}
