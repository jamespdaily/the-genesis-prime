//// The retail-record import's change detection and writes (`tools/import_retail_record`:
//// the queries `count_*`, `retire_stale_*` and `insert_new_*` of both creature-spell tables),
//// on the retail rows migrations 0035 and 0036 hold. Expected values come from these places.
//// - A creature spell is keyed by its creature and its spell: the unique indexes
////   `creature_special_creature_id_spell4_id_is_unique` and
////   `creature_auto_attack_creature_id_spell4_id_is_unique` (migration 0036), on the rows no
////   run has retired. A row is the same when its order (and, for a special, its cooldown and
////   the mark of the rule that gave the cooldown) is the same; `source_row` is null on a retail-record row, by
////   `creature_special_world_database_row_has_a_source_row` and its twin, so it is no key.
//// - The migrated rows: Yeti Snowstalker (Creature2 51126) holds the auto-attacks Spell4 33251
////   at order 0 and 33252 at order 1; Rootbrute Grimspore (12212) holds the special Spell4
////   55317 at order 0 with a cooldown of 10 000 ms marked `server_choice` (migration 0035's
////   value; no other rule gave it).
//// - The import's header: rows of another source and rows a run has retired are not counted,
////   and a second run of the same rows writes nothing.
//// Each test runs on a database of its own, copied from the migrated template.

import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/shared/creature/creature_kind
import gleam/dict
import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import pog
import root/ask_support
import support/content_support
import support/database_support
import tools/dev_database
import tools/import_retail_record
import tools/import_retail_record/sql
import tools/jabbithole_page.{type Page, Ability, Page}
import tools/owned_test
import tools/retail_creature_spell.{
  type Auto, type Special, Auto, Client, HoldsAutoAttackOfAnotherSource,
  ListsNoAutoAttack, Matched, NoNameInTheClient, NoPageByName, PagesDisagree,
  Special, Unmatched,
}

/// Which table of creature spells a case runs on. A special holds a cooldown; an
/// auto-attack holds none.
type Table {
  Autos
  Specials
}

/// A creature spell as the import writes it: `cooldown_ms` is 0 and `cooldown_source` empty
/// for an auto-attack, which holds neither.
type Spell {
  Spell(
    creature_id: Int,
    spell4_id: Int,
    order_index: Int,
    cooldown_ms: Int,
    cooldown_source: String,
  )
}

/// What the import's count says of the rows it would write.
type Counts {
  Counts(inserted: Int, retired: Int, changed: Int, unchanged: Int)
}

/// What one run did: the counts, the rows each write touched and the run's id.
type Outcome {
  Outcome(counts: Counts, retired: Int, written: Int, run: Int)
}

fn table_name(table: Table) -> String {
  case table {
    Autos -> "creature_auto_attack"
    Specials -> "creature_special"
  }
}

/// The Yeti's first auto-attack, or Rootbrute Grimspore's special: the migrated row
/// the cases change.
fn the_row_the_case_changes(table: Table) -> Spell {
  case table {
    Autos ->
      Spell(
        creature_id: 51_126,
        spell4_id: 33_251,
        order_index: 0,
        cooldown_ms: 0,
        cooldown_source: "",
      )
    Specials ->
      Spell(
        creature_id: 12_212,
        spell4_id: 55_317,
        order_index: 0,
        cooldown_ms: 10_000,
        cooldown_source: "server_choice",
      )
  }
}

/// The rows a run that changes nothing writes: every active retail-record row of the table.
fn the_migrated_rows(
  database database: String,
  table table: Table,
) -> List(Spell) {
  let #(cooldown, source) = case table {
    Autos -> #("0", "''")
    Specials -> #("cooldown_ms", "cooldown_source")
  }
  let assert Ok(pog.Returned(rows:, ..)) =
    pog.query(
      "select creature_id, spell4_id, order_index::int, "
      <> cooldown
      <> ", "
      <> source
      <> " from "
      <> table_name(table)
      <> " where source = 'retail_record' and retired_by_import is null order by creature_id, spell4_id",
    )
    |> pog.returning({
      use creature_id <- decode.field(0, decode.int)
      use spell4_id <- decode.field(1, decode.int)
      use order_index <- decode.field(2, decode.int)
      use cooldown_ms <- decode.field(3, decode.int)
      use cooldown_source <- decode.field(4, decode.string)
      decode.success(Spell(
        creature_id:,
        spell4_id:,
        order_index:,
        cooldown_ms:,
        cooldown_source:,
      ))
    })
    |> pog.timeout(ask_support.beyond_the_test_ms)
    |> pog.execute(content_support.connect(database:))
    as "the migrated rows read"
  rows
}

/// One run of the import on `incoming`, in the order the import does it: count, record the
/// run, retire what it no longer writes, write what is new.
fn run_import(
  database database: String,
  table table: Table,
  incoming incoming: List(Spell),
) -> Outcome {
  let column = fn(read: fn(Spell) -> Int) { list.map(incoming, read) }
  let creature_ids = column(fn(row) { row.creature_id })
  let spell4_ids = column(fn(row) { row.spell4_id })
  let order_indexes = column(fn(row) { row.order_index })
  let cooldowns = column(fn(row) { row.cooldown_ms })
  let cooldown_sources = list.map(incoming, fn(row) { row.cooldown_source })
  let assert Ok(outcome) =
    dev_database.transaction(
      db: content_support.connect(database:),
      deadline_ms: ask_support.beyond_the_test_ms,
      work: fn(tx) {
        use counted <- result.try(case table {
          Autos ->
            sql.count_auto_attacks(
              tx,
              "retail_record",
              creature_ids,
              spell4_ids,
              order_indexes,
            )
            |> result.map(fn(returned) {
              list.map(returned.rows, fn(row) {
                Counts(row.inserted, row.retired, row.changed, row.unchanged)
              })
            })
          Specials ->
            sql.count_specials(
              tx,
              "retail_record",
              creature_ids,
              spell4_ids,
              order_indexes,
              cooldowns,
              cooldown_sources,
            )
            |> result.map(fn(returned) {
              list.map(returned.rows, fn(row) {
                Counts(row.inserted, row.retired, row.changed, row.unchanged)
              })
            })
        })
        let assert [counts] = counted as "the count gives one row"
        use started <- result.try(sql.start_import(
          tx,
          string.repeat("a", 64),
          0,
          0,
          0,
          0,
          0,
          0,
        ))
        let assert [sql.StartImportRow(id: run)] = started.rows
          as "the run's insert gives its id"
        use retired <- result.try(case table {
          Autos ->
            sql.retire_stale_auto_attacks(
              tx,
              run,
              "retail_record",
              creature_ids,
              spell4_ids,
              order_indexes,
            )
          Specials ->
            sql.retire_stale_specials(
              tx,
              run,
              "retail_record",
              creature_ids,
              spell4_ids,
              order_indexes,
              cooldowns,
              cooldown_sources,
            )
        })
        use written <- result.try(case table {
          Autos ->
            sql.insert_new_auto_attacks(
              tx,
              run,
              "retail_record",
              creature_ids,
              spell4_ids,
              order_indexes,
            )
          Specials ->
            sql.insert_new_specials(
              tx,
              run,
              "retail_record",
              creature_ids,
              spell4_ids,
              order_indexes,
              cooldowns,
              cooldown_sources,
            )
        })
        Ok(Outcome(
          counts:,
          retired: retired.count,
          written: written.count,
          run:,
        ))
      },
    )
    as "the run's statements ran"
  outcome
}

/// `rows` with the row of the same creature and spell as `replacement` swapped for it.
fn replacing(rows rows: List(Spell), with replacement: Spell) -> List(Spell) {
  list.map(rows, fn(row) {
    case
      row.creature_id == replacement.creature_id
      && row.spell4_id == replacement.spell4_id
    {
      True -> replacement
      False -> row
    }
  })
}

/// How many rows of the table hold the condition.
fn rows_where(
  database database: String,
  table table: Table,
  condition condition: String,
) -> Int {
  content_support.count(
    database:,
    sql: "select count(*) from " <> table_name(table) <> " where " <> condition,
  )
}

/// Each case runs on both tables unless its name says one.
fn on_each_table(case_: fn(Table) -> Nil) -> Nil {
  list.each([Autos, Specials], case_)
}

pub fn a_row_written_again_unchanged_is_counted_unchanged_and_nothing_is_retired_or_written_test() -> Nil {
  use <- owned_test.run(10_000)
  use table <- on_each_table
  let database = database_support.new_database(on: database_support.shared())
  let rows = the_migrated_rows(database:, table:)
  let outcome = run_import(database:, table:, incoming: rows)
  assert outcome.counts
    == Counts(inserted: 0, retired: 0, changed: 0, unchanged: list.length(rows))
    as { table_name(table) <> ": every row is the same row" }
  assert #(outcome.retired, outcome.written) == #(0, 0)
    as {
      table_name(table)
      <> ": a second run of the same rows retires and writes nothing"
    }
}

pub fn a_row_with_another_order_is_counted_changed_retired_and_written_again_test() -> Nil {
  use <- owned_test.run(10_000)
  use table <- on_each_table
  let database = database_support.new_database(on: database_support.shared())
  let changed = the_row_the_case_changes(table)
  let moved = Spell(..changed, order_index: 2)
  let rows = replacing(the_migrated_rows(database:, table:), with: moved)
  let outcome = run_import(database:, table:, incoming: rows)
  assert outcome.counts
    == Counts(
      inserted: 0,
      retired: 0,
      changed: 1,
      unchanged: list.length(rows) - 1,
    )
    as { table_name(table) <> ": one row has another order" }
  assert #(outcome.retired, outcome.written) == #(1, 1)
    as {
      table_name(table) <> ": the old row is retired and the new one written"
    }
  let place = fn(order_index, condition) {
    rows_where(
      database:,
      table:,
      condition: "creature_id = "
        <> int.to_string(changed.creature_id)
        <> " and spell4_id = "
        <> int.to_string(changed.spell4_id)
        <> " and order_index = "
        <> int.to_string(order_index)
        <> " and "
        <> condition,
    )
  }
  assert place(
      changed.order_index,
      "retired_by_import = " <> int.to_string(outcome.run),
    )
    == 1
    as { table_name(table) <> ": the old row is retired by the run" }
  assert place(
      moved.order_index,
      "retired_by_import is null and import_id = " <> int.to_string(outcome.run),
    )
    == 1
    as {
      table_name(table)
      <> ": the new row has the new order and the run that wrote it"
    }
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as { table_name(table) <> ": the content loads" }
  case table {
    Autos -> {
      let kind =
        creature_kind.kind_of(
          kinds: content_creature_kind.kinds(key:),
          creature2_id: changed.creature_id,
        )
      assert kind.attack_spell4_id == Spell4Id(33_252)
        && kind.alternate_spell4_ids == [Spell4Id(33_251)]
        as "the Yeti leads with the auto-attack that is now first: Slam (33252) at order 1 before 33251 at order 2"
    }
    Specials -> Nil
  }
}

pub fn a_special_with_another_cooldown_is_counted_changed_and_written_again_test() -> Nil {
  use <- owned_test.run(10_000)
  let database = database_support.new_database(on: database_support.shared())
  let changed = the_row_the_case_changes(Specials)
  let slower = Spell(..changed, cooldown_ms: 12_000)
  let rows =
    replacing(the_migrated_rows(database:, table: Specials), with: slower)
  let outcome = run_import(database:, table: Specials, incoming: rows)
  assert outcome.counts
    == Counts(
      inserted: 0,
      retired: 0,
      changed: 1,
      unchanged: list.length(rows) - 1,
    )
    as "one special has another cooldown"
  assert #(outcome.retired, outcome.written) == #(1, 1)
    as "the old special is retired and the new one written"
  assert rows_where(
      database:,
      table: Specials,
      condition: "creature_id = 12212 and spell4_id = 55317 and cooldown_ms = 12000 and cooldown_source = 'server_choice' and retired_by_import is null and import_id = "
        <> int.to_string(outcome.run),
    )
    == 1
    as "the new row holds the new cooldown, the mark of the rule that gave it and the run that wrote it"
  assert rows_where(
      database:,
      table: Specials,
      condition: "creature_id = 12212 and spell4_id = 55317 and cooldown_ms = 10000 and cooldown_source = 'server_choice' and retired_by_import = "
        <> int.to_string(outcome.run),
    )
    == 1
    as "the old row keeps its cooldown and its mark and is retired by the run"
}

pub fn a_special_with_the_same_cooldown_and_another_mark_is_counted_changed_and_written_again_test() -> Nil {
  use <- owned_test.run(10_000)
  let database = database_support.new_database(on: database_support.shared())
  let changed = the_row_the_case_changes(Specials)
  // The Spell4 46149 case: a row whose own column is exactly the guess's 10000 ms.
  let given_by_the_row = Spell(..changed, cooldown_source: "client")
  let rows =
    replacing(
      the_migrated_rows(database:, table: Specials),
      with: given_by_the_row,
    )
  let outcome = run_import(database:, table: Specials, incoming: rows)
  assert outcome.counts
    == Counts(
      inserted: 0,
      retired: 0,
      changed: 1,
      unchanged: list.length(rows) - 1,
    )
    as "one special has the same cooldown from another rule"
  assert #(outcome.retired, outcome.written) == #(1, 1)
    as "the old special is retired and the new one written"
  let place = fn(mark, condition) {
    rows_where(
      database:,
      table: Specials,
      condition: "creature_id = 12212 and spell4_id = 55317 and cooldown_ms = 10000 and cooldown_source = '"
        <> mark
        <> "' and "
        <> condition,
    )
  }
  assert place(
      "client",
      "retired_by_import is null and import_id = " <> int.to_string(outcome.run),
    )
    == 1
    as "the new row carries the mark client and the run that wrote it"
  assert place(
      "server_choice",
      "retired_by_import = " <> int.to_string(outcome.run),
    )
    == 1
    as "the old row keeps its stale mark and is retired by the run"
}

pub fn a_new_special_is_written_with_its_cooldown_and_the_mark_of_its_rule_test() -> Nil {
  use <- owned_test.run(10_000)
  let database = database_support.new_database(on: database_support.shared())
  // Rootbrute Grimspore's special becomes a new row: the migrated one is removed first.
  content_support.change(
    database:,
    sql: "delete from creature_special where creature_id = 12212 and spell4_id = 55317",
  )
  let guessed = the_row_the_case_changes(Specials)
  let given_by_the_row =
    Spell(
      creature_id: 99_001,
      spell4_id: 99_002,
      order_index: 0,
      cooldown_ms: 5000,
      cooldown_source: "client",
    )
  let rows = the_migrated_rows(database:, table: Specials)
  let outcome =
    run_import(database:, table: Specials, incoming: [
      guessed,
      given_by_the_row,
      ..rows
    ])
  assert outcome.counts
    == Counts(inserted: 2, retired: 0, changed: 0, unchanged: list.length(rows))
    as "both specials are new"
  assert #(outcome.retired, outcome.written) == #(0, 2)
    as "both are written and nothing is retired"
  let written = fn(spell: Spell) {
    rows_where(
      database:,
      table: Specials,
      condition: "creature_id = "
        <> int.to_string(spell.creature_id)
        <> " and spell4_id = "
        <> int.to_string(spell.spell4_id)
        <> " and cooldown_ms = "
        <> int.to_string(spell.cooldown_ms)
        <> " and cooldown_source = '"
        <> spell.cooldown_source
        <> "' and retired_by_import is null and import_id = "
        <> int.to_string(outcome.run),
    )
  }
  assert written(guessed) == 1
    as "the special whose spell row gives no cooldown holds 10000 and server_choice"
  assert written(given_by_the_row) == 1
    as "the special whose spell row gives 5000 holds 5000 and client"
}

pub fn a_row_the_import_no_longer_writes_is_counted_retired_and_retired_test() -> Nil {
  use <- owned_test.run(10_000)
  use table <- on_each_table
  let database = database_support.new_database(on: database_support.shared())
  let dropped = the_row_the_case_changes(table)
  let rows =
    the_migrated_rows(database:, table:)
    |> list.filter(fn(row) {
      row.creature_id != dropped.creature_id
      || row.spell4_id != dropped.spell4_id
    })
  let outcome = run_import(database:, table:, incoming: rows)
  assert outcome.counts
    == Counts(inserted: 0, retired: 1, changed: 0, unchanged: list.length(rows))
    as { table_name(table) <> ": one row is no longer written" }
  assert #(outcome.retired, outcome.written) == #(1, 0)
    as { table_name(table) <> ": the row is retired and nothing is written" }
  assert rows_where(
      database:,
      table:,
      condition: "creature_id = "
        <> int.to_string(dropped.creature_id)
        <> " and spell4_id = "
        <> int.to_string(dropped.spell4_id)
        <> " and retired_by_import = "
        <> int.to_string(outcome.run),
    )
    == 1
    as { table_name(table) <> ": the row is retired by the run" }
}

pub fn a_new_creature_and_spell_is_counted_inserted_and_written_as_a_retail_record_test() -> Nil {
  use <- owned_test.run(10_000)
  use table <- on_each_table
  let database = database_support.new_database(on: database_support.shared())
  let #(cooldown, source) = case table {
    Autos -> #(0, "")
    Specials -> #(10_000, "server_choice")
  }
  let new =
    Spell(
      creature_id: 99_001,
      spell4_id: 99_002,
      order_index: 0,
      cooldown_ms: cooldown,
      cooldown_source: source,
    )
  let rows = the_migrated_rows(database:, table:)
  let outcome = run_import(database:, table:, incoming: [new, ..rows])
  assert outcome.counts
    == Counts(inserted: 1, retired: 0, changed: 0, unchanged: list.length(rows))
    as { table_name(table) <> ": one row is new" }
  assert #(outcome.retired, outcome.written) == #(0, 1)
    as {
      table_name(table) <> ": the new row is written and nothing is retired"
    }
  assert rows_where(
      database:,
      table:,
      condition: "creature_id = 99001 and spell4_id = 99002 and source = 'retail_record' and source_row is null and retired_by_import is null and import_id = "
        <> int.to_string(outcome.run),
    )
    == 1
    as {
      table_name(table)
      <> ": the row is a retail record written by the run, with no source row"
    }
}

pub fn a_row_of_another_source_is_never_counted_or_retired_test() -> Nil {
  use <- owned_test.run(10_000)
  use table <- on_each_table
  let database = database_support.new_database(on: database_support.shared())
  let #(creature_id, columns, values) = case table {
    Autos -> #(51_126, "order_index", "9")
    Specials -> #(
      12_212,
      "order_index, cooldown_ms, cooldown_source",
      "1, 10000, 'server_choice'",
    )
  }
  let creature = int.to_string(creature_id)
  let table_text = table_name(table)
  content_support.change(
    database:,
    sql: "insert into "
      <> table_text
      <> " (creature_id, spell4_id, "
      <> columns
      <> ", source) values ("
      <> creature
      <> ", 99001, "
      <> values
      <> ", 'server_choice')",
  )
  content_support.change(
    database:,
    sql: "insert into retail_record_import (input_sha256, auto_attacks_added, auto_attacks_retired, auto_attacks_kept, specials_added, specials_retired, specials_kept) values (repeat('a', 64), 0, 0, 0, 0, 0, 0)",
  )
  content_support.change(
    database:,
    sql: "insert into "
      <> table_text
      <> " (creature_id, spell4_id, "
      <> columns
      <> ", source, import_id, retired_by_import) values ("
      <> creature
      <> ", 99002, "
      <> the_values_of_a_retired_row(table)
      <> ", 'retail_record', (select max(id) from retail_record_import), (select max(id) from retail_record_import))",
  )
  let rows = the_migrated_rows(database:, table:)
  let outcome = run_import(database:, table:, incoming: rows)
  assert outcome.counts
    == Counts(inserted: 0, retired: 0, changed: 0, unchanged: list.length(rows))
    as {
      table_text
      <> ": a row of another source and a retired retail row are not counted"
    }
  assert #(outcome.retired, outcome.written) == #(0, 0)
    as { table_text <> ": neither is retired or written" }
  assert rows_where(
      database:,
      table:,
      condition: "creature_id = "
        <> creature
        <> " and spell4_id = 99001 and source = 'server_choice' and retired_by_import is null",
    )
    == 1
    as { table_text <> ": the server's row stays" }
}

/// The values of a retired retail row: a place the creature's list does not use.
fn the_values_of_a_retired_row(table: Table) -> String {
  case table {
    Autos -> "8"
    Specials -> "2, 10000, 'server_choice'"
  }
}

// ---------------------------------------------------------------- rows taken by name

/// The creatures the by-name cases write for: Creature2 35608 and 38641, which no migrated
/// row names.
const by_name_creature = 35_608

const by_name_other = 38_641

/// A creature's two by-name auto-attacks, at the places their descriptions number them.
fn by_name_autos(creature_id creature_id: Int) -> List(Auto) {
  [
    Auto(creature_id:, spell4_id: 44_262, order_index: 0),
    Auto(creature_id:, spell4_id: 44_267, order_index: 1),
  ]
}

/// A creature's by-name special: Spell4 54838 holds a cooldown of 5000 ms of its own.
fn by_name_special(creature_id creature_id: Int) -> Special {
  Special(
    creature_id:,
    spell4_id: 54_838,
    order_index: 0,
    cooldown_ms: 5000,
    cooldown_source: Client,
  )
}

/// The rows of the retail page by name of these creatures.
fn by_name_plan(creatures creatures: List(Int)) -> import_retail_record.Plan {
  import_retail_record.Plan(
    source: import_retail_record.RetailPageByName,
    autos: list.flat_map(creatures, fn(creature_id) {
      by_name_autos(creature_id:)
    }),
    specials: list.map(creatures, fn(creature_id) {
      by_name_special(creature_id:)
    }),
  )
}

/// One run of the import's write over these plans, as the tool does it, and how each plan's
/// source stood before.
fn write(
  database database: String,
  plans plans: List(import_retail_record.Plan),
) -> List(import_retail_record.Counted) {
  let assert Ok(counted) =
    import_retail_record.write_plans(
      db: content_support.connect(database:),
      plans:,
      input_sha256: string.repeat("b", 64),
      mode: import_retail_record.Write(accept_smaller: True),
    )
    as "the write ran"
  counted
}

/// The counts of one table's rows as the report holds them.
fn counted(
  inserted inserted: Int,
  retired retired: Int,
  unchanged unchanged: Int,
) -> import_retail_record.Counts {
  import_retail_record.Counts(inserted:, changed: 0, retired:, unchanged:)
}

/// The id of the last run.
fn last_run(database database: String) -> Int {
  content_support.count(
    database:,
    sql: "select max(id) from retail_record_import",
  )
}

/// How many unretired rows of the table hold this source.
fn active(
  database database: String,
  table table: Table,
  source source: String,
) -> Int {
  rows_where(
    database:,
    table:,
    condition: "source = '" <> source <> "' and retired_by_import is null",
  )
}

pub fn a_by_name_row_is_written_with_the_run_and_its_own_source_and_no_source_row_on_each_creature_spell_table_test() -> Nil {
  use <- owned_test.run(10_000)
  let database = database_support.new_database(on: database_support.shared())
  let before =
    write(database:, plans: [by_name_plan(creatures: [by_name_creature])])
  assert before
    == [
      import_retail_record.Counted(
        source: import_retail_record.RetailPageByName,
        autos: counted(inserted: 2, retired: 0, unchanged: 0),
        specials: counted(inserted: 1, retired: 0, unchanged: 0),
      ),
    ]
    as "the plan's source stood empty: its two autos and its special are new"
  let run = int.to_string(last_run(database:))
  on_each_table(fn(table) {
    let written =
      "source = 'retail_page_by_name' and creature_id = "
      <> int.to_string(by_name_creature)
      <> " and source_row is null and retired_by_import is null and import_id = "
      <> run
    let expected = case table {
      Autos -> 2
      Specials -> 1
    }
    assert rows_where(database:, table:, condition: written) == expected
      as {
        table_name(table)
        <> ": each row holds the mark of its rule, the run that wrote it and no source row"
      }
    assert active(database:, table:, source: "retail_page_by_name") == expected
      as { table_name(table) <> ": no other row holds the mark" }
    let held = case table {
      Autos ->
        " and ((spell4_id = 44262 and order_index = 0) or (spell4_id = 44267 and order_index = 1))"
      Specials ->
        " and spell4_id = 54838 and cooldown_ms = 5000 and cooldown_source = 'client'"
    }
    assert rows_where(database:, table:, condition: written <> held) == expected
      as {
        table_name(table)
        <> ": the autos keep the order of the plan and the special its cooldown and the rule that gave it"
      }
  })
  assert content_support.count(
      database:,
      sql: "select count(*) from retail_record_import where id = "
        <> run
        <> " and input_sha256 = repeat('b', 64) and auto_attacks_added = 2 and auto_attacks_retired = 0 and auto_attacks_kept = 0 and specials_added = 1 and specials_retired = 0 and specials_kept = 0",
    )
    == 1
    as "the run records its input and the counts of what it wrote"
}

pub fn a_by_name_row_written_again_is_kept_one_no_longer_produced_is_retired_and_each_source_leaves_the_rows_of_the_other_alone_test() -> Nil {
  use <- owned_test.run(10_000)
  let database = database_support.new_database(on: database_support.shared())
  let both = by_name_plan(creatures: [by_name_creature, by_name_other])
  let spells_of_one_creature = fn(table) {
    case table {
      Autos -> 2
      Specials -> 1
    }
  }
  let creature = fn(creature_id) {
    "creature_id = " <> int.to_string(creature_id)
  }
  let retail_before = #(
    active(database:, table: Autos, source: "retail_record"),
    active(database:, table: Specials, source: "retail_record"),
  )
  let _first_write = write(database:, plans: [both])
  // The same plan again: every row is kept, and the run writes and retires none.
  let again = write(database:, plans: [both])
  assert again
    == [
      import_retail_record.Counted(
        source: import_retail_record.RetailPageByName,
        autos: counted(inserted: 0, retired: 0, unchanged: 4),
        specials: counted(inserted: 0, retired: 0, unchanged: 2),
      ),
    ]
    as "the rows written again are counted unchanged"
  let second = int.to_string(last_run(database:))
  on_each_table(fn(table) {
    assert rows_where(
        database:,
        table:,
        condition: "import_id = "
          <> second
          <> " or retired_by_import = "
          <> second,
      )
      == 0
      as {
        table_name(table) <> ": a second run of the same rows writes nothing"
      }
  })
  // A creature the plan no longer has: its rows are retired, the other creature's are kept.
  let dropped =
    write(database:, plans: [by_name_plan(creatures: [by_name_creature])])
  assert dropped
    == [
      import_retail_record.Counted(
        source: import_retail_record.RetailPageByName,
        autos: counted(inserted: 0, retired: 2, unchanged: 2),
        specials: counted(inserted: 0, retired: 1, unchanged: 1),
      ),
    ]
    as "the dropped creature's rows are counted retired"
  let third = int.to_string(last_run(database:))
  on_each_table(fn(table) {
    let spells = spells_of_one_creature(table)
    assert rows_where(
        database:,
        table:,
        condition: creature(by_name_other)
          <> " and retired_by_import = "
          <> third,
      )
      == spells
      as {
        table_name(table)
        <> ": the creature the plan dropped is retired by the run"
      }
    assert rows_where(
        database:,
        table:,
        condition: creature(by_name_creature)
          <> " and retired_by_import is null",
      )
      == spells
      as { table_name(table) <> ": the creature the plan kept keeps its rows" }
    assert active(database:, table:, source: "retail_record")
      == case table {
        Autos -> retail_before.0
        Specials -> retail_before.1
      }
      as {
        table_name(table)
        <> ": a run of the by-name plan leaves the retail-record rows alone"
      }
  })
  // A run of the name-and-world plan alone retires the retail-record rows it does not write
  // and leaves the by-name rows as they were.
  let by_name_before = #(
    active(database:, table: Autos, source: "retail_page_by_name"),
    active(database:, table: Specials, source: "retail_page_by_name"),
  )
  let _name_and_world_write =
    write(database:, plans: [
      import_retail_record.Plan(
        source: import_retail_record.RetailRecord,
        autos: [
          Auto(creature_id: 51_126, spell4_id: 33_251, order_index: 0),
          Auto(creature_id: 51_126, spell4_id: 33_252, order_index: 1),
        ],
        specials: [],
      ),
    ])
  on_each_table(fn(table) {
    assert active(database:, table:, source: "retail_page_by_name")
      == case table {
        Autos -> by_name_before.0
        Specials -> by_name_before.1
      }
      as {
        table_name(table)
        <> ": a run of the name-and-world plan leaves the by-name rows alone"
      }
    assert active(database:, table:, source: "retail_record")
      == case table {
        Autos -> 2
        Specials -> 0
      }
      as {
        table_name(table)
        <> ": and retires the retail-record rows it does not write"
      }
  })
}

pub fn a_creature_that_gains_a_stored_spawn_gives_up_its_by_name_rows_for_its_name_and_world_rows_in_the_same_run_test() -> Nil {
  use <- owned_test.run(10_000)
  let database = database_support.new_database(on: database_support.shared())
  let migrated_autos = active(database:, table: Autos, source: "retail_record")
  let migrated_specials =
    active(database:, table: Specials, source: "retail_record")
  let _by_name_write =
    write(database:, plans: [by_name_plan(creatures: [by_name_creature])])
  let runs =
    content_support.count(
      database:,
      sql: "select count(*) from retail_record_import",
    )
  // The creature now has a stored spawn: the name-and-world plan writes its two autos and its
  // special at the same places and the by-name plan no longer has it. The plans come in the
  // importer's order, the name-and-world plan first, so a write that retired and inserted
  // plan by plan would meet the live by-name rows on the unique index.
  let counts =
    write(database:, plans: [
      import_retail_record.Plan(
        source: import_retail_record.RetailRecord,
        autos: by_name_autos(creature_id: by_name_creature),
        specials: [by_name_special(creature_id: by_name_creature)],
      ),
      import_retail_record.Plan(
        source: import_retail_record.RetailPageByName,
        autos: [],
        specials: [],
      ),
    ])
  assert counts
    == [
      import_retail_record.Counted(
        source: import_retail_record.RetailRecord,
        autos: counted(inserted: 2, retired: migrated_autos, unchanged: 0),
        specials: counted(inserted: 1, retired: migrated_specials, unchanged: 0),
      ),
      import_retail_record.Counted(
        source: import_retail_record.RetailPageByName,
        autos: counted(inserted: 0, retired: 2, unchanged: 0),
        specials: counted(inserted: 0, retired: 1, unchanged: 0),
      ),
    ]
    as "each source is counted on its own"
  assert content_support.count(
      database:,
      sql: "select count(*) from retail_record_import",
    )
    == runs + 1
    as "the two plans are one run"
  let run = int.to_string(last_run(database:))
  let creature = "creature_id = " <> int.to_string(by_name_creature)
  on_each_table(fn(table) {
    let spells = case table {
      Autos -> 2
      Specials -> 1
    }
    assert rows_where(
        database:,
        table:,
        condition: creature
          <> " and source = 'retail_page_by_name' and retired_by_import = "
          <> run,
      )
      == spells
      as { table_name(table) <> ": the by-name rows are retired by the run" }
    assert rows_where(
        database:,
        table:,
        condition: creature
          <> " and source = 'retail_record' and retired_by_import is null and import_id = "
          <> run,
      )
      == spells
      as {
        table_name(table)
        <> ": the name-and-world rows for the same spells and places are written by it"
      }
  })
  assert content_support.count(
      database:,
      sql: "select count(*) from retail_record_import where id = "
        <> run
        <> " and auto_attacks_added = 2 and auto_attacks_retired = "
        <> int.to_string(2 + migrated_autos)
        <> " and auto_attacks_kept = 0 and specials_added = 1 and specials_retired = "
        <> int.to_string(1 + migrated_specials)
        <> " and specials_kept = 0",
    )
    == 1
    as "the run's counts are the two sources' counts added"
}

/// A page of the retail record of one creature's name, at an address.
fn by_name_page(zone zone: Int, name name: String, url url: String) -> Page {
  Page(zone:, name:, url:, abilities: [Ability(spell4_id: 44_262, tier: 1)])
}

pub fn the_report_lists_each_creature_taken_by_name_with_its_pages_and_each_left_with_its_reason_and_pages_test() -> Nil {
  use <- owned_test.run(10_000)
  let sapper = "https://jabbithole.example/npcs/groundswell-sapper-"
  let dread = "https://jabbithole.example/npcs/dreadwatcher-1"
  let brawler = "https://jabbithole.example/npcs/augmented-brawler-"
  let grond = "https://jabbithole.example/npcs/grond-the-corpsemaker-1"
  let none = import_retail_record.Counts(0, 0, 0, 0)
  let done =
    import_retail_record.Done(
      outcomes: [],
      names: dict.from_list([
        #(17_669, "Groundswell Sapper"),
        #(55_019, "Dreadwatcher"),
        #(33_999, "Augmented Brawler"),
        #(32_534, "Grond the Corpsemaker"),
        #(12_212, "Rootbrute Grimspore"),
      ]),
      autos: none,
      specials: none,
      by_name: [
        Matched(
          creature_id: 17_669,
          spawns: 0,
          name: "Groundswell Sapper",
          pages: [
            by_name_page(
              zone: 16,
              name: "Groundswell Sapper",
              url: sapper <> "1",
            ),
            by_name_page(
              zone: 401,
              name: "Groundswell Sapper",
              url: sapper <> "2",
            ),
          ],
          autos: by_name_autos(creature_id: 17_669),
          specials: [by_name_special(creature_id: 17_669)],
          left_out: [],
        ),
        Matched(
          creature_id: 55_019,
          spawns: 0,
          name: "Dreadwatcher",
          pages: [by_name_page(zone: 3, name: "Dreadwatcher", url: dread)],
          autos: [],
          specials: [by_name_special(creature_id: 55_019)],
          left_out: [],
        ),
        Unmatched(
          creature_id: 33_999,
          spawns: 0,
          why: PagesDisagree(urls: [brawler <> "1", brawler <> "2"]),
        ),
        Unmatched(
          creature_id: 32_534,
          spawns: 0,
          why: ListsNoAutoAttack(urls: [grond]),
        ),
        Unmatched(creature_id: 9939, spawns: 0, why: NoNameInTheClient),
        Unmatched(creature_id: 12_212, spawns: 0, why: NoPageByName),
        Unmatched(
          creature_id: 51_126,
          spawns: 0,
          why: HoldsAutoAttackOfAnotherSource,
        ),
      ],
      by_name_autos: import_retail_record.Counts(
        inserted: 2,
        changed: 0,
        retired: 1,
        unchanged: 5,
      ),
      by_name_specials: import_retail_record.Counts(
        inserted: 1,
        changed: 1,
        retired: 0,
        unchanged: 3,
      ),
      list_all: False,
      dry_run: False,
    )
  // The block of the creatures no stored spawn places: its lines from its first to its last.
  let block = fn(done: import_retail_record.Done) {
    import_retail_record.report(done)
    |> string.split("\n")
    |> list.drop_while(fn(line) {
      !string.starts_with(line, "creatures that no stored spawn places")
    })
  }
  assert block(done)
    == [
      "creatures that no stored spawn places: 7",
      "  taken by the pages of their name: 2",
      "    with an auto-attack written: 1",
      "    with a special written: 2",
      "  left out, by rule:",
      "    no page of the record has the creature's name: 1 creatures",
      "    the client has no text for the creature's name: 1 creatures",
      "    the creature holds an auto-attack row of another source, which it keeps alone: 1 creatures",
      "    the pages of its name list different spells: 1 creatures",
      "    the pages of its name list no auto-attack or special the load takes: 1 creatures",
      "by name, taken:",
      "  creature 17669 Groundswell Sapper, 2 auto-attacks, 1 special: "
        <> sapper
        <> "1 and "
        <> sapper
        <> "2",
      "  creature 55019 Dreadwatcher, 0 auto-attacks, 1 special: " <> dread,
      "by name, left out:",
      "  creature 33999 Augmented Brawler: the pages of its name list different spells: "
        <> brawler
        <> "1 and "
        <> brawler
        <> "2",
      "  creature 32534 Grond the Corpsemaker: the pages of its name list no auto-attack or special the load takes: "
        <> grond,
      "  creature 9939 ?: the client has no text for the creature's name",
      "  creature 12212 Rootbrute Grimspore: no page of the record has the creature's name",
      "  creature 51126 ?: the creature holds an auto-attack row of another source, which it keeps alone",
      "the rows of the retail page by name stood so before the run:",
      "creature_auto_attack: inserted 2, changed 0, retired 1, unchanged 5",
      "creature_special: inserted 1, changed 1, retired 0, unchanged 3",
    ]
    as "each creature taken is listed with its pages, each left out with its reason and its pages, and the rows' counts follow"
  assert list.contains(
    block(import_retail_record.Done(..done, dry_run: True)),
    "dry run, nothing was written; the rows of the retail page by name stood so:",
  )
    as "a dry run says so"
}
