//// The drop tables (`retail_drop_import`, `creature_drop_list` and `creature_drop`, migration
//// 0056) on databases of the test's own. Expected values come from these places.
//// - The migration's own checks, each named for the rule it keeps: `creature_drop_list` is
////   one list for each creature among the lists no run has retired; a row holds its list's
////   kills and source, forced equal by one composite foreign key, so "drops at most kills" and
////   "a row has the source of its list" are the database's rules; a run is written and
////   retired only for a `retail_record` list.
//// - A creature id is within 18 bits (`creature_drop_list_creature_id_is_a_creature`, as
////   `creature_auto_attack`'s check), and a capture stamp is 14 digits (every page of the
////   record's file has one).
//// - The spell import's tables: migration 0056 changes none of them, and each import
////   writes and retires only its own (`tools/import_retail_record`,
////   `tools/retail_drop_import`).
//// - The load's query reads the lists no run has retired, creature and item order.

import genesis_prime/root/content/creature_drop as content_creature_drop
import genesis_prime/shared/creature/creature_drop
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import pog
import root/ask_support
import support/content_support
import support/database_support
import support/retail_drops_support as support
import tools/import_retail_record/sql as spell_sql
import tools/owned_test
import tools/retail_drop_import.{Write}

/// The constraint the database names for a statement it refuses, or "none" when the
/// statement is accepted.
fn refused_by(database database: String, sql sql: String) -> String {
  case
    pog.query(sql)
    |> pog.timeout(ask_support.beyond_the_test_ms)
    |> pog.execute(content_support.connect(database:))
  {
    Error(pog.ConstraintViolated(constraint:, ..)) -> constraint
    Error(error) -> "another error: " <> string.inspect(error)
    Ok(_) -> "none"
  }
}

/// An insert of a list of creature 102 unless the values say otherwise; the arguments are
/// SQL text: creature, kills, captured, version, source, import_id and retired_by_import.
fn a_list(
  creature: String,
  kills: String,
  captured: String,
  version: String,
  source: String,
  import_id: String,
  retired: String,
) -> String {
  "insert into creature_drop_list (creature_id, kills, page_url, captured, version, source, import_id, retired_by_import) values ("
  <> string.join(
    [creature, kills, "'u'", captured, version, source, import_id, retired],
    ", ",
  )
  <> ")"
}

/// An insert of a row of creature 101's list: the arguments are SQL text, kills, source, item and
/// drops. The list is read by its creature, since a migrated database holds a list of its own.
fn a_drop(
  kills: String,
  source: String,
  item: String,
  drops: String,
) -> String {
  "insert into creature_drop (list_id, kills, source, item2_id, drops) values ("
  <> string.join(
    [content_support.list_of(creature: 101), kills, source, item, drops],
    ", ",
  )
  <> ")"
}

pub fn the_drop_tables_refuse_what_their_checks_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "insert into retail_drop_import (input_sha256, lists_added, lists_retired, lists_kept) values (repeat('a', 64), 0, 0, 0)",
  )
  content_support.change(
    database:,
    sql: "insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (101, 10, 'u', '20170902095552', 'server_choice')",
  )
  content_support.change(
    database:,
    sql: a_drop("10", "'server_choice'", "5001", "3"),
  )
  let lists = [
    #(
      "creature_drop_list_kills_is_positive",
      a_list(
        "102",
        "0",
        "'20170902095552'",
        "null",
        "'server_choice'",
        "null",
        "null",
      ),
    ),
    #(
      "creature_drop_list_creature_id_is_a_creature",
      a_list(
        "0",
        "10",
        "'20170902095552'",
        "null",
        "'server_choice'",
        "null",
        "null",
      ),
    ),
    #(
      "creature_drop_list_creature_id_is_a_creature",
      a_list(
        "262144",
        "10",
        "'20170902095552'",
        "null",
        "'server_choice'",
        "null",
        "null",
      ),
    ),
    #(
      "creature_drop_list_captured_is_a_stamp",
      a_list(
        "102",
        "10",
        "'2017090209555'",
        "null",
        "'server_choice'",
        "null",
        "null",
      ),
    ),
    #(
      "creature_drop_list_version_is_known",
      a_list(
        "102",
        "10",
        "'20170902095552'",
        "'Drop 3'",
        "'server_choice'",
        "null",
        "null",
      ),
    ),
    #(
      "creature_drop_list_version_is_known",
      a_list(
        "102",
        "10",
        "'20170902095552'",
        "'all times'",
        "'server_choice'",
        "null",
        "null",
      ),
    ),
    #(
      "creature_drop_list_source_is_a_content_source",
      a_list(
        "102",
        "10",
        "'20170902095552'",
        "null",
        "'nowhere'",
        "null",
        "null",
      ),
    ),
    #(
      "creature_drop_list_only_a_retail_record_has_a_run",
      a_list(
        "102",
        "10",
        "'20170902095552'",
        "null",
        "'server_choice'",
        "1",
        "null",
      ),
    ),
    #(
      "creature_drop_list_only_a_retail_record_is_a_rank_guess",
      "insert into creature_drop_list (creature_id, kills, page_url, captured, source, rank_guess) values (102, 10, 'u', '20170902095552', 'server_choice', true)",
    ),
    #(
      "creature_drop_list_import_id_is_a_run",
      a_list(
        "102",
        "10",
        "'20170902095552'",
        "null",
        "'retail_record'",
        "999",
        "null",
      ),
    ),
    #(
      "creature_drop_list_retired_by_import_is_a_run",
      a_list(
        "102",
        "10",
        "'20170902095552'",
        "null",
        "'retail_record'",
        "1",
        "999",
      ),
    ),
    #(
      "creature_drop_list_creature_id_is_unique",
      a_list(
        "101",
        "10",
        "'20170902095552'",
        "null",
        "'server_choice'",
        "null",
        "null",
      ),
    ),
  ]
  let rows = [
    #(
      "creature_drop_drops_is_within_kills",
      a_drop("10", "'server_choice'", "5002", "0"),
    ),
    #(
      "creature_drop_drops_is_within_kills",
      a_drop("10", "'server_choice'", "5002", "11"),
    ),
    #(
      "creature_drop_list_has_this_kills_and_source",
      a_drop("9", "'server_choice'", "5002", "3"),
    ),
    #("creature_drop_pkey", a_drop("10", "'server_choice'", "5001", "3")),
    #(
      "creature_drop_item2_id_is_positive",
      a_drop("10", "'server_choice'", "0", "3"),
    ),
    #(
      "creature_drop_list_has_this_kills_and_source",
      a_drop("10", "'retail_record'", "5002", "3"),
    ),
    #(
      "creature_drop_source_is_a_content_source",
      a_drop("10", "'nowhere'", "5002", "3"),
    ),
  ]
  let runs = [
    #(
      "retail_drop_import_input_sha256_is_a_digest",
      "insert into retail_drop_import (input_sha256, lists_added, lists_retired, lists_kept) values ('not a digest', 0, 0, 0)",
    ),
    #(
      "retail_drop_import_counts_are_not_negative",
      "insert into retail_drop_import (input_sha256, lists_added, lists_retired, lists_kept) values (repeat('a', 64), -1, 0, 0)",
    ),
    #(
      "retail_drop_import_counts_are_not_negative",
      "insert into retail_drop_import (input_sha256, lists_added, lists_retired, lists_kept) values (repeat('a', 64), 0, -1, 0)",
    ),
    #(
      "retail_drop_import_counts_are_not_negative",
      "insert into retail_drop_import (input_sha256, lists_added, lists_retired, lists_kept) values (repeat('a', 64), 0, 0, -1)",
    ),
  ]
  list.each(list.flatten([lists, rows, runs]), fn(case_) {
    let #(constraint, sql) = case_
    assert refused_by(database:, sql:) == constraint
      as { "the statement is refused by " <> constraint <> ": " <> sql }
  })
}

/// Counts of the spell import's runs and active rows.
fn held(database database: String) -> List(Int) {
  list.map(
    [
      "select count(*) from retail_record_import",
      "select count(*) from creature_auto_attack where source = 'retail_record' and retired_by_import is null",
      "select count(*) from creature_special where source = 'retail_record' and retired_by_import is null",
    ],
    fn(sql) { content_support.count(database:, sql:) },
  )
}

/// Counts of the drop import's runs and active lists.
fn dropped(database database: String) -> List(Int) {
  list.map(
    [
      "select count(*) from retail_drop_import",
      "select count(*) from creature_drop_list where retired_by_import is null",
    ],
    fn(sql) { content_support.count(database:, sql:) },
  )
}

pub fn the_new_migration_and_the_existing_import_work_on_one_populated_database_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  // The database holds a run of the spell import, auto-attack rows and special rows.
  content_support.change(
    database:,
    sql: "insert into retail_record_import (input_sha256, auto_attacks_added, auto_attacks_retired, auto_attacks_kept, specials_added, specials_retired, specials_kept) values (repeat('b', 64), 1, 0, 0, 1, 0, 0)",
  )
  // Migration 0056 is applied over it: the three tables go and the file runs again.
  content_support.change(
    database:,
    sql: "drop table creature_drop; drop table creature_drop_list; drop table retail_drop_import; delete from schema_migration where name like '0056%'",
  )
  let before = held(database:)
  assert before == [1, 20, 11]
    as "the populated database holds a spell run and the 20 auto-attack and 11 special retail rows the migrations wrote"
  let assert Ok(_) =
    database_support.psql(
      with: database_support.settings(),
      database:,
      arguments: ["-f", "priv/migrations/0056_creature_drop.sql"],
    )
    as "migration 0056 applies over the populated database"
  assert held(database:) == before as "the old rows and runs are unchanged"
  // the loot import writes and retires only its own tables
  support.plant_spawns(database:, spawns: [#(101, 0, 100)])
  let assert Ok(_) =
    retail_drop_import.run(
      db: content_support.connect(database:),
      text: support.file(pages: [
        support.listed_page(name: "Ant", url: "page/ant", drops: 4),
      ]),
      context: support.context(creatures: [#(101, "Ant")]),
      mode: Write(accept_smaller: False),
    )
    as "the drop import runs"
  assert held(database:) == before
    as "the spell import's rows and run are as they were"
  assert dropped(database:) == [1, 1] as "it recorded one run and one list"
  // the existing import runs after it and touches only its own tables
  // a run of the spell import that keeps every row, by the import's own query
  let assert Ok(_) =
    spell_sql.start_import(
      content_support.connect(database:),
      string.repeat("c", 64),
      0,
      0,
      20,
      0,
      0,
      11,
    )
    as "the spell import records its run"
  assert held(database:) == [2, 20, 11]
    as "a run of the spell import changes the spell tables only"
  assert dropped(database:) == [1, 1] as "and not the drop tables"
}

pub fn the_load_query_reads_unretired_lists_in_creature_and_item_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let read = fn() {
    let assert Ok(rows) =
      content_creature_drop.rows(db: content_support.connect(database:))
      as "the load's query ran"
    rows
  }
  // of the migrated database's hand-written lists, only the Xenobreeder's (migration 0072, the
  // table's list 1) is kept: those of migrations 0183 and 0188 took ids 2 to 9, so the lists below take the
  // ids 10 to 13
  content_support.without_the_start_drop_lists(database:)
  let xenobreeder = [
    creature_drop.Row(36_884, 1, 126, False, Some(6954), Some(83)),
    creature_drop.Row(36_884, 1, 126, False, Some(8195), Some(12)),
    creature_drop.Row(36_884, 1, 126, False, Some(14_516), Some(23)),
    creature_drop.Row(36_884, 1, 126, False, Some(50_806), Some(4)),
    creature_drop.Row(36_884, 1, 126, False, Some(50_848), Some(1)),
    creature_drop.Row(36_884, 1, 126, False, Some(50_867), Some(1)),
    creature_drop.Row(36_884, 1, 126, False, Some(50_882), Some(1)),
    creature_drop.Row(36_884, 1, 126, False, Some(51_172), Some(1)),
  ]
  assert read() == xenobreeder
    as "a database no test has added to reads the Xenobreeder's list and no other"
  content_support.change(
    database:,
    sql: "insert into retail_drop_import (input_sha256, lists_added, lists_retired, lists_kept) values (repeat('a', 64), 1, 0, 0)",
  )
  // creature 200: a retired list and the list that replaced it; creature 100: two rows
  // written out of order; creature 150: a list with no row
  content_support.change(
    database:,
    sql: "insert into creature_drop_list (creature_id, kills, page_url, captured, source, import_id, retired_by_import) values (200, 10, 'old', '20170902095552', 'retail_record', 1, 1);
insert into creature_drop (list_id, kills, source, item2_id, drops) values (currval(pg_get_serial_sequence('creature_drop_list', 'id')), 10, 'retail_record', 7, 1);
insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (200, 20, 'new', '20170902095552', 'server_choice');
insert into creature_drop (list_id, kills, source, item2_id, drops) values (currval(pg_get_serial_sequence('creature_drop_list', 'id')), 20, 'server_choice', 9, 5);
insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (100, 10, 'u', '20170902095552', 'server_choice');
insert into creature_drop (list_id, kills, source, item2_id, drops) values (currval(pg_get_serial_sequence('creature_drop_list', 'id')), 10, 'server_choice', 8, 2), (currval(pg_get_serial_sequence('creature_drop_list', 'id')), 10, 'server_choice', 6, 4);
insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (150, 10, 'u', '20170902095552', 'server_choice');",
  )
  assert read()
    == [
      creature_drop.Row(100, 12, 10, False, Some(6), Some(4)),
      creature_drop.Row(100, 12, 10, False, Some(8), Some(2)),
      creature_drop.Row(150, 13, 10, False, None, None),
      creature_drop.Row(200, 11, 20, False, Some(9), Some(5)),
      ..xenobreeder
    ]
    as "creature then item order, the Xenobreeder's rows last; the retired list's row is not read; a list with no row comes back with no item"
}
