//// Imports the retail record's creature spells into the content tables
//// `creature_auto_attack` and `creature_special` (genesis_prime/root/content/content): for each
//// spawned creature the record's page matches, the auto-attacks and specials its
//// Abilities tab lists that the server's own load accepts, and for each creature that an
//// objective names and no stored spawn places, those of its name's pages when every page of
//// the name lists the same spells.
////
//// `gleam run -m tools/import_retail_record [-- --list] [--dry-run] [--accept-smaller-read]`
////
//// It reads
//// - `npcs.jsonl` in `$GENESIS_JABBITHOLE_DIR` (Jabbithole's local record, never
////   committed; the tool refuses to run with the variable unset);
//// - the client's tables (`$GENESIS_TABLE_DIR`, else `GENESIS_HOME`/tables, else
////   `~/.genesis-prime/tables`) and `en-US.bin` (`$GENESIS_CLIENT_FILES_DIR`, else
////   `GENESIS_HOME`/client-files, else `~/.genesis-prime/client-files`);
//// - from the database the server uses (PGHOST, PGPORT, PGUSER, PGPASSWORD and
////   PGDATABASE): the spawn rows the import of the world database wrote (run
////   `tools/import_world_data` first), the `creature_kind` rows, the quest-objective
////   tables (the creatures the objectives name are the load's own, `objective_set.named_creatures`)
////   and the creatures that hold a row of another source.
////
//// ```
//// npcs.jsonl ─▶ pages (tools/jabbithole_page)
//// spawns, names, tables ─▶ rule (tools/retail_creature_spell): an outcome per creature
////     plan:            a creature with a stored spawn, by name and world ─▶ source retail_record
////     plan_by_name:    a creature an objective names and no spawn places ─▶ source retail_page_by_name
//// the two plans ─▶ writer, one transaction:
////                count each plan against the table's active rows of its source
////                print what it would add and retire
////                refuse a read under `read_size.smallest_read_percent` of a source's rows
////                record the run in retail_record_import (the plans' counts added)
////                retire, for each plan, the active rows of its source the plan no longer produces
////                insert, for each plan, the rows the table lacks, each carrying the run's id
////          ─▶ report: counts, creatures and spells left out by rule, each creature taken by name
////             with its pages
//// ```
////
//// - **It owns every `retail_record` and `retail_page_by_name` row of the two tables, and
////   deletes none.** A row the rule no longer produces is retired: its `retired_by_import` is
////   the run's id, and the content load reads only rows no run has retired. A row is the same
////   when its creature, spell, order and (for a special) cooldown and the rule that gave the
////   cooldown are; a changed row is retired and written again. Rows of any other source
////   (`server_choice`, `world_database`) are never touched, and a row of another source that
////   holds the same creature and spell, or the same place in the creature's list, makes the
////   table refuse the write, so nothing is written.
//// - **A creature is in one source at a time.** A creature that gains a stored spawn leaves
////   `retail_page_by_name` for `retail_record`, and one that loses its spawn the other way, in
////   the one run: every plan retires before any writes. A creature that holds a row of
////   another source (not `retail_record`, whose rows the same run retires) keeps it alone: it
////   gets no by-name auto-attack, and no by-name special if it holds a special of another
////   source.
//// - **It refuses a read that is empty or much smaller:** no spawn row of a fighting unit
////   type, or fewer rows to write than `read_size.smallest_read_percent` of a source's active
////   rows of a table. `--accept-smaller-read` lets a smaller one through. It also refuses a
////   quest-objective row the load refuses, since the creatures they name would be unknown.
//// - **`--dry-run`** prints what it would add and retire and writes nothing.
//// - **It writes only what the server's load accepts:** the rule runs the load's own
////   checks of an auto-attack and of a special for the creature's difficulty.
//// - **It is idempotent.** A second run of the same input retires and writes nothing; it still
////   records itself in `retail_record_import`.
//// - **It does not record itself in `content_import`:** that table holds files the setup
////   check re-hashes from `GENESIS_WORLD_DATA`, which Jabbithole's record is not part of.
//// - **A refused file writes nothing:** a line of `npcs.jsonl` that is not JSON or lacks a
////   field, a malformed `en-US.bin`, a table that does not load.
//// - **`--list`** prints, after the counts, each creature left out and each spell left
////   out with its rule.

import argv
import envoy
import genesis_prime/data/client_folder
import genesis_prime/data/content/refusal
import genesis_prime/data/language_file
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/platform/digest
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/content/objective_set
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/table_loader/table
import genesis_prime/shared/creature/creature_unit_type
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/result
import gleam/set
import gleam/string
import pog
import simplifile
import tools/dev_database
import tools/import_retail_record/sql
import tools/jabbithole_page
import tools/read_size
import tools/retail_creature_spell.{
  type Auto, type Outcome, type Special, Matched, Unmatched,
}
import tools/retail_zone_match
import tools/table_folder

/// How a table's rows of one source stood against the import's rows.
pub type Counts {
  Counts(inserted: Int, changed: Int, retired: Int, unchanged: Int)
}

/// Why an import did not finish.
pub type Failure {
  /// `GENESIS_JABBITHOLE_DIR` is not set.
  NoRecord
  /// A file could not be read.
  Unreadable(file: String, reason: String)
  /// The record's file was refused; nothing was written.
  RecordRefused(refusal: jabbithole_page.Refusal)
  /// `en-US.bin` was refused; nothing was written.
  LanguageRefused(refusal: language_file.Refusal)
  /// The client's tables did not load.
  TablesUnreadable(error: store.LoadError)
  /// The spawn table gave no row of a unit type the server fights with, so the import
  /// would retire every `retail_record` row; `groups_read` is how many creature, world
  /// and area groups the query returned, of any unit type.
  NoSpawns(groups_read: Int)
  /// The import would write fewer rows of a table for a source than
  /// `read_size.smallest_read_percent` of the table's active rows of that source.
  ReadTooSmall(table: String, source: String, writing: Int, active: Int)
  /// The creature_kind table holds rows the load refuses; nothing was written.
  KindRowsRefused(refusals: List(refusal.Refusal))
  /// A table of quest objectives holds a row the load refuses, so the creatures the objectives
  /// name are not known; nothing was written.
  ObjectiveRowsRefused(refusals: List(refusal.Refusal))
  /// The database refused a row, naming the constraint; nothing was written.
  RowRefused(constraint: String)
  /// The database failed in another way.
  Database(failure: dev_database.Failure)
}

/// What a run did, for the report: the creatures with a stored spawn (`outcomes`, written
/// as `retail_record` rows) and the creatures no stored spawn places (`by_name`, written as
/// `retail_page_by_name` rows), each with how its rows stood.
pub type Done {
  Done(
    outcomes: List(Outcome),
    names: Dict(Int, String),
    autos: Counts,
    specials: Counts,
    by_name: List(Outcome),
    by_name_autos: Counts,
    by_name_specials: Counts,
    list_all: Bool,
    dry_run: Bool,
  )
}

/// Where a row of the two tables comes from: the `content_source` its `source` holds.
pub type Source {
  /// A creature with a stored spawn, matched to a page by name and world.
  RetailRecord
  /// A creature no stored spawn places, matched to the pages of its name in any zone.
  RetailPageByName
}

/// The rows of one source the import writes.
pub type Plan {
  Plan(source: Source, autos: List(Auto), specials: List(Special))
}

/// How the rows of one source stood before the run.
pub type Counted {
  Counted(source: Source, autos: Counts, specials: Counts)
}

/// What the run does with the rows it counted.
pub type Mode {
  /// Writes, but refuses a read under `read_size.smallest_read_percent` of the active rows unless
  /// `accept_smaller` is true.
  Write(accept_smaller: Bool)
  /// Prints what it would add and retire and writes nothing.
  DryRun
}

pub fn main() -> Nil {
  dev_database.finish(result: run(), describe:)
}

fn run() -> Result(String, Failure) {
  use folder <- result.try(
    envoy.get("GENESIS_JABBITHOLE_DIR") |> result.replace_error(NoRecord),
  )
  use db <- result.try(dev_database.connect() |> result.map_error(Database))
  use tables <- result.try(
    table.read(from: table_folder.path())
    |> result.map_error(TablesUnreadable),
  )
  import_over(db:, folder:, tables:, arguments: argv.load().arguments)
}

/// The command over a connection: the import of the record in `folder` into `db`'s database,
/// with the client's `tables` and the command's `arguments`. Gives the command's report.
pub fn import_over(
  db db: pog.Connection,
  folder folder: String,
  tables tables: store.Tables,
  arguments arguments: List(String),
) -> Result(String, Failure) {
  let list_all = list.contains(arguments, "--list")
  let dry_run = list.contains(arguments, "--dry-run")
  let mode = case dry_run {
    True -> DryRun
    False ->
      Write(accept_smaller: list.contains(arguments, "--accept-smaller-read"))
  }
  use #(pages, input_sha256) <- result.try(read_pages(folder:))
  use language <- result.try(read_language())
  use spawned <- result.try(read_spawned(db:))
  use kind_rows <- result.try(
    content_creature_kind.rows(db)
    |> result.map_error(fn(error) {
      case error {
        content_creature_kind.QueryFailed(reason:) ->
          Database(dev_database.failure_of(error: reason))
        content_creature_kind.RowsRefused(refusals:) ->
          KindRowsRefused(refusals:)
      }
    }),
  )
  use objective_rows <- result.try(
    objective_set.rows(db) |> result.map_error(failure_of),
  )
  let objectives = objective_set.check(rows: objective_rows, tables:)
  use _accepted <- result.try(case objective_set.refusals(checked: objectives) {
    [] -> Ok(Nil)
    refusals -> Error(ObjectiveRowsRefused(refusals:))
  })
  use stored <- result.try(
    content_spawn.rows(db)
    |> result.map_error(fn(failure) {
      Database(dev_database.failure_of(error: failure.error))
    }),
  )
  let named =
    objective_set.named_creatures(checked: objectives, tables:, stored:)
  use held <- result.try(read_held(db:))
  use texts <- result.try(texts_of(
    language:,
    tables:,
    creature_ids: list.append(
      list.map(spawned, fn(row) { row.creature_id }),
      set.to_list(named),
    ),
  ))
  let inputs =
    retail_creature_spell.Inputs(
      tables:,
      texts:,
      pages:,
      kind_creature_ids: set.from_list(
        list.map(kind_rows, fn(row) { row.creature_id }),
      ),
    )
  let outcomes = retail_creature_spell.plan(inputs:, spawned:)
  let by_name =
    retail_creature_spell.plan_by_name(inputs:, named:, spawned:, held:)
  let plan_of = fn(source: Source, outcomes: List(Outcome)) {
    Plan(
      source:,
      autos: list.flat_map(outcomes, autos_of),
      specials: list.flat_map(outcomes, specials_of),
    )
  }
  use counted <- result.map(write_plans(
    db:,
    plans: [plan_of(RetailRecord, outcomes), plan_of(RetailPageByName, by_name)],
    input_sha256:,
    mode:,
  ))
  let retail = counted_of(counted:, source: RetailRecord)
  let named_counts = counted_of(counted:, source: RetailPageByName)
  report(Done(
    outcomes:,
    names: names_of(texts:, tables:, outcomes: list.append(outcomes, by_name)),
    autos: retail.autos,
    specials: retail.specials,
    by_name:,
    by_name_autos: named_counts.autos,
    by_name_specials: named_counts.specials,
    list_all:,
    dry_run:,
  ))
}

/// The creatures that hold a row of another source in each table, which a plan by name leaves alone.
fn read_held(
  db db: pog.Connection,
) -> Result(retail_creature_spell.Held, Failure) {
  use autos <- result.try(
    sql.held_auto_attacks(db) |> result.map_error(failure_of),
  )
  use specials <- result.map(
    sql.held_specials(db) |> result.map_error(failure_of),
  )
  retail_creature_spell.Held(
    autos: set.from_list(list.map(autos.rows, fn(row) { row.creature_id })),
    specials: set.from_list(
      list.map(specials.rows, fn(row) { row.creature_id }),
    ),
  )
}

/// How the rows of a source stood before the run: the plan's count, or none for a source with no plan.
fn counted_of(
  counted counted: List(Counted),
  source source: Source,
) -> Counted {
  case list.find(counted, fn(each) { each.source == source }) {
    Ok(found) -> found
    Error(Nil) -> Counted(source:, autos: no_counts, specials: no_counts)
  }
}

/// The pages of the record's file, with the SHA-256 of the file's bytes.
fn read_pages(
  folder folder: String,
) -> Result(#(List(jabbithole_page.Page), String), Failure) {
  let file = folder <> "/npcs.jsonl"
  use text <- result.try(
    simplifile.read(file)
    |> result.map_error(fn(error) {
      Unreadable(file:, reason: simplifile.describe_error(error))
    }),
  )
  jabbithole_page.read(text:)
  |> result.map(fn(pages) {
    #(pages, digest.sha256(bit_array.from_string(text)))
  })
  |> result.map_error(RecordRefused)
}

fn read_language() -> Result(language_file.LanguageFile, Failure) {
  language_file.read_file(file: client_folder.language_path())
  |> result.map_error(fn(failure) {
    case failure {
      language_file.Unreadable(file:, reason:) -> Unreadable(file:, reason:)
      language_file.Refused(refusal:) -> LanguageRefused(refusal:)
    }
  })
}

/// The spawn rows of the unit types the server fights with.
fn read_spawned(
  db db: pog.Connection,
) -> Result(List(retail_creature_spell.Spawned), Failure) {
  use returned <- result.try(
    sql.spawned_creatures(db)
    |> result.map_error(fn(error) { Database(dev_database.failure_of(error:)) }),
  )
  let spawned =
    returned.rows
    |> list.filter(fn(row) {
      creature_unit_type.is_fighting(entity_type: row.entity_type)
    })
    |> list.map(fn(row) {
      retail_creature_spell.Spawned(
        creature_id: row.creature_id,
        world_id: row.world_id,
        area_id: row.area_id,
        spawns: row.spawns,
      )
    })
  case spawned {
    [] -> Error(NoSpawns(groups_read: list.length(returned.rows)))
    _ -> Ok(spawned)
  }
}

/// The name texts of the creatures that the client's Creature2 table holds, by text id.
fn texts_of(
  language language: language_file.LanguageFile,
  tables tables: store.Tables,
  creature_ids creature_ids: List(Int),
) -> Result(Dict(Int, String), Failure) {
  let text_ids =
    list.unique(creature_ids)
    |> list.filter_map(fn(creature_id) {
      creature2.get(tables:, id: Creature2Id(creature_id))
      |> result.map(fn(creature) { creature.localized_text_id_name })
    })
    |> list.unique
  language_file.texts(file: language, ids: text_ids)
  |> result.map_error(LanguageRefused)
}

/// The names of the creatures in the outcomes, for the report.
fn names_of(
  texts texts: Dict(Int, String),
  tables tables: store.Tables,
  outcomes outcomes: List(Outcome),
) -> Dict(Int, String) {
  list.filter_map(outcomes, fn(outcome) {
    let creature_id = outcome.creature_id
    use creature <- result.try(creature2.get(
      tables:,
      id: Creature2Id(creature_id),
    ))
    use text <- result.map(dict.get(texts, creature.localized_text_id_name))
    #(creature_id, retail_zone_match.without_plural_marks(text))
  })
  |> dict.from_list
}

fn autos_of(outcome: Outcome) -> List(Auto) {
  case outcome {
    Matched(autos:, ..) -> autos
    Unmatched(..) -> []
  }
}

fn specials_of(outcome: Outcome) -> List(Special) {
  case outcome {
    Matched(specials:, ..) -> specials
    Unmatched(..) -> []
  }
}

/// The `content_source` name a source's rows hold in their `source` column.
pub fn source_name(source source: Source) -> String {
  case source {
    RetailRecord -> "retail_record"
    RetailPageByName -> "retail_page_by_name"
  }
}

/// Counts each plan's rows against the table's rows of its source in one transaction,
/// refuses a read that is empty or much smaller, and, unless it is a dry run, records the
/// run, retires the rows of every plan's source that the plans no longer produce, then
/// writes the rest. Gives how each plan's source stood before, in the plans' order.
pub fn write_plans(
  db db: pog.Connection,
  plans plans: List(Plan),
  input_sha256 input_sha256: String,
  mode mode: Mode,
) -> Result(List(Counted), Failure) {
  dev_database.transaction(
    db:,
    deadline_ms: statements_of(plans:) * dev_database.default_timeout_ms,
    work: fn(tx) {
      use counted <- result.try(list.try_map(plans, count_plan(tx, _)))
      list.each(counted, print_counted)
      use _checked <- result.try(case mode {
        Write(accept_smaller: False) ->
          list.try_each(counted, read_is_large_enough)
          |> result.map_error(Stopped)
        Write(accept_smaller: True) | DryRun -> Ok(Nil)
      })
      case mode {
        DryRun -> Error(Planned(counted:))
        Write(..) -> {
          use import_id <- result.try(start_run(tx, input_sha256, counted))
          // Every plan retires before any writes: a creature that moves from one source to
          // the other in one run frees its places in the table before the other source takes them.
          use _retired <- result.try(
            list.try_each(plans, retire_plan(tx, import_id, _)),
          )
          use _inserted <- result.try(
            list.try_each(plans, insert_plan(tx, import_id, _)),
          )
          Ok(counted)
        }
      }
    },
  )
  |> fn(done) {
    case done {
      Ok(counted) -> Ok(counted)
      Error(dev_database.Undone(Planned(counted:))) -> Ok(counted)
      Error(dev_database.Undone(Stopped(failure))) -> Error(failure)
      Error(dev_database.NoConnection) ->
        Error(Database(dev_database.DatabaseDown))
      Error(dev_database.Failed(error)) -> Error(failure_of(error))
      Error(dev_database.NotAPool) ->
        Error(
          Database(dev_database.NotChanged(
            "the import needs a pool of connections, not one connection",
          )),
        )
    }
  }
}

/// Why the transaction's work stopped before its commit.
type Stop {
  /// A failure; nothing was written.
  Stopped(failure: Failure)
  /// A dry run, rolled back, with what the run counted for each plan.
  Planned(counted: List(Counted))
}

/// The columns of a plan's auto-attacks, as the statements take them: creature, spell and place.
fn auto_columns(autos: List(Auto)) -> #(List(Int), List(Int), List(Int)) {
  #(
    list.map(autos, fn(row) { row.creature_id }),
    list.map(autos, fn(row) { row.spell4_id }),
    list.map(autos, fn(row) { row.order_index }),
  )
}

/// The columns of a plan's specials, as the statements take them: creature, spell, place,
/// cooldown and the rule that gave the cooldown.
fn special_columns(
  specials: List(Special),
) -> #(List(Int), List(Int), List(Int), List(Int), List(String)) {
  #(
    list.map(specials, fn(row) { row.creature_id }),
    list.map(specials, fn(row) { row.spell4_id }),
    list.map(specials, fn(row) { row.order_index }),
    list.map(specials, fn(row) { row.cooldown_ms }),
    list.map(specials, fn(row) {
      retail_creature_spell.source_name(source: row.cooldown_source)
    }),
  )
}

/// How the table's rows of the plan's source stood against the plan's rows.
fn count_plan(tx: pog.Connection, plan: Plan) -> Result(Counted, Stop) {
  let source = source_name(source: plan.source)
  let #(auto_creatures, auto_spells, auto_places) = auto_columns(plan.autos)
  let #(creatures, spells, places, cooldowns, cooldown_sources) =
    special_columns(plan.specials)
  use counted_autos <- result.try(
    sql.count_auto_attacks(tx, source, auto_creatures, auto_spells, auto_places)
    |> result.map_error(stopped),
  )
  use counted_specials <- result.map(
    sql.count_specials(
      tx,
      source,
      creatures,
      spells,
      places,
      cooldowns,
      cooldown_sources,
    )
    |> result.map_error(stopped),
  )
  Counted(
    source: plan.source,
    autos: first_row(counted_autos.rows, fn(row) {
      Counts(
        inserted: row.inserted,
        changed: row.changed,
        retired: row.retired,
        unchanged: row.unchanged,
      )
    }),
    specials: first_row(counted_specials.rows, fn(row) {
      Counts(
        inserted: row.inserted,
        changed: row.changed,
        retired: row.retired,
        unchanged: row.unchanged,
      )
    }),
  )
}

/// Prints what the run would add and retire of a source's rows.
fn print_counted(counted: Counted) -> Nil {
  let source = source_name(source: counted.source)
  let line = fn(table: String, counts: Counts) {
    table
    <> ", "
    <> source
    <> ": would add "
    <> int.to_string(added(counts))
    <> ", retire "
    <> int.to_string(retired(counts))
    <> ", keep "
    <> int.to_string(counts.unchanged)
  }
  io.println(line("creature_auto_attack", counted.autos))
  io.println(line("creature_special", counted.specials))
}

/// Records the run in `retail_record_import` with the counts of every plan added, and gives its id.
fn start_run(
  tx: pog.Connection,
  input_sha256: String,
  counted: List(Counted),
) -> Result(Int, Stop) {
  let total = fn(counts_of: fn(Counted) -> Counts, read: fn(Counts) -> Int) {
    list.fold(counted, 0, fn(sum, each) { sum + read(counts_of(each)) })
  }
  let autos = fn(each: Counted) { each.autos }
  let specials = fn(each: Counted) { each.specials }
  use started <- result.map(
    sql.start_import(
      tx,
      input_sha256,
      total(autos, added),
      total(autos, retired),
      total(autos, fn(counts) { counts.unchanged }),
      total(specials, added),
      total(specials, retired),
      total(specials, fn(counts) { counts.unchanged }),
    )
    |> result.map_error(stopped),
  )
  let assert [sql.StartImportRow(id: import_id)] = started.rows
    as "an insert that returns its id gives one row"
  import_id
}

/// Retires the table's unretired rows of the plan's source that the plan no longer produces.
fn retire_plan(
  tx: pog.Connection,
  import_id: Int,
  plan: Plan,
) -> Result(Nil, Stop) {
  let source = source_name(source: plan.source)
  let #(auto_creatures, auto_spells, auto_places) = auto_columns(plan.autos)
  let #(creatures, spells, places, cooldowns, cooldown_sources) =
    special_columns(plan.specials)
  use _retired <- result.try(
    sql.retire_stale_auto_attacks(
      tx,
      import_id,
      source,
      auto_creatures,
      auto_spells,
      auto_places,
    )
    |> result.map_error(stopped),
  )
  sql.retire_stale_specials(
    tx,
    import_id,
    source,
    creatures,
    spells,
    places,
    cooldowns,
    cooldown_sources,
  )
  |> result.map_error(stopped)
  |> result.replace(Nil)
}

/// Writes the plan's rows the table holds no unretired row of its source for.
fn insert_plan(
  tx: pog.Connection,
  import_id: Int,
  plan: Plan,
) -> Result(Nil, Stop) {
  let source = source_name(source: plan.source)
  let #(auto_creatures, auto_spells, auto_places) = auto_columns(plan.autos)
  let #(creatures, spells, places, cooldowns, cooldown_sources) =
    special_columns(plan.specials)
  use _inserted <- result.try(
    sql.insert_new_auto_attacks(
      tx,
      import_id,
      source,
      auto_creatures,
      auto_spells,
      auto_places,
    )
    |> result.map_error(stopped),
  )
  sql.insert_new_specials(
    tx,
    import_id,
    source,
    creatures,
    spells,
    places,
    cooldowns,
    cooldown_sources,
  )
  |> result.map_error(stopped)
  |> result.replace(Nil)
}

fn stopped(error: pog.QueryError) -> Stop {
  Stopped(failure_of(error))
}

/// The rows a run adds: the new ones and the changed ones, written again.
fn added(counts: Counts) -> Int {
  counts.inserted + counts.changed
}

/// The rows a run retires: the ones it no longer produces and the changed ones.
fn retired(counts: Counts) -> Int {
  counts.retired + counts.changed
}

/// Refuses a source's rows of a table that the import would write under
/// `read_size.smallest_read_percent` of its active rows; a source with no active row passes.
fn read_is_large_enough(counted: Counted) -> Result(Nil, Failure) {
  let source = source_name(source: counted.source)
  let check = fn(table: String, counts: Counts) {
    read_size.check(
      active: counts.changed + counts.retired + counts.unchanged,
      writing: counts.inserted + counts.changed + counts.unchanged,
    )
    |> result.map_error(fn(sizes) {
      ReadTooSmall(table:, source:, writing: sizes.0, active: sizes.1)
    })
  }
  use _autos <- result.try(check("creature_auto_attack", counted.autos))
  check("creature_special", counted.specials)
}

/// The statements the transaction runs, for its deadline: a count, a retire and an insert on
/// each of the two tables for every plan, the run's own insert, and the transaction's begin and
/// commit.
fn statements_of(plans plans: List(Plan)) -> Int {
  6 * list.length(plans) + 3
}

const no_counts = Counts(inserted: 0, changed: 0, retired: 0, unchanged: 0)

fn first_row(rows: List(row), counts: fn(row) -> Counts) -> Counts {
  case rows {
    [row, ..] -> counts(row)
    [] -> no_counts
  }
}

fn failure_of(error: pog.QueryError) -> Failure {
  case error {
    pog.ConstraintViolated(constraint:, ..) -> RowRefused(constraint:)
    pog.PostgresqlError(..)
    | pog.UnexpectedArgumentCount(..)
    | pog.UnexpectedArgumentType(..)
    | pog.UnexpectedResultType(..)
    | pog.QueryTimeout
    | pog.ConnectionUnavailable -> Database(dev_database.failure_of(error:))
  }
}

/// The failure in words.
pub fn describe(failure failure: Failure) -> String {
  case failure {
    NoRecord ->
      "GENESIS_JABBITHOLE_DIR is not set: it names the folder that holds Jabbithole's npcs.jsonl"
    Unreadable(file:, reason:) ->
      "the file " <> file <> " could not be read: " <> reason
    RecordRefused(refusal:) ->
      jabbithole_page.describe(refusal:) <> ": nothing was written"
    LanguageRefused(refusal:) ->
      "en-US.bin: "
      <> language_file.describe(refusal:)
      <> ": nothing was written"
    TablesUnreadable(error:) ->
      "the client's tables did not load from "
      <> table_folder.path()
      <> ": "
      <> store.describe(error)
      <> "; run python3.13 -I scripts/setup/extract_tables.py"
    NoSpawns(groups_read: 0) ->
      "the spawn table holds no rows, so every retail_record row would be retired: run tools/import_world_data first; nothing was written"
    NoSpawns(groups_read:) ->
      "none of the "
      <> int.to_string(groups_read)
      <> " creature, world and area groups in the spawn table is of a unit type the server fights with, so every retail_record row would be retired: nothing was written"
    ReadTooSmall(table:, source:, writing:, active:) ->
      "the import would write "
      <> int.to_string(writing)
      <> " rows of "
      <> table
      <> " for "
      <> source
      <> ", under "
      <> int.to_string(read_size.smallest_read_percent)
      <> "% of its "
      <> int.to_string(active)
      <> " active "
      <> source
      <> " rows: nothing was written; pass --accept-smaller-read if the smaller read is right"
    KindRowsRefused(refusals:) | ObjectiveRowsRefused(refusals:) ->
      string.join(list.map(refusals, refusal.describe), "; ")
      <> ": nothing was written"
    RowRefused(constraint:) ->
      "the database refused a row under the constraint "
      <> constraint
      <> ": nothing was written"
    Database(failure:) ->
      dev_database.describe(failure, "import the retail record")
  }
}

// ---------------------------------------------------------------- the report

/// The report's text of a finished run.
pub fn report(done: Done) -> String {
  let matched =
    list.filter_map(done.outcomes, fn(outcome) {
      case outcome {
        Matched(..) -> Ok(outcome)
        Unmatched(..) -> Error(Nil)
      }
    })
  let unmatched =
    list.filter_map(done.outcomes, fn(outcome) {
      case outcome {
        Unmatched(creature_id:, spawns:, why:) ->
          Ok(#(creature_id, spawns, why))
        Matched(..) -> Error(Nil)
      }
    })
  let spawns_of = fn(outcomes: List(Outcome)) {
    list.fold(outcomes, 0, fn(total, outcome) { total + outcome.spawns })
  }
  let with_autos =
    list.filter(matched, fn(outcome) {
      case outcome {
        Matched(autos: [_, ..], ..) -> True
        _ -> False
      }
    })
  let with_specials =
    list.filter(matched, fn(outcome) {
      case outcome {
        Matched(specials: [_, ..], ..) -> True
        _ -> False
      }
    })
  let spell_rules = spell_rules_of(matched)
  let lines =
    list.flatten([
      [
        "creatures with a spawn of a fighting unit type: "
          <> count(done.outcomes)
          <> " ("
          <> int.to_string(spawns_of(done.outcomes))
          <> " spawns)",
        "  matched to a page: "
          <> count(matched)
          <> " ("
          <> int.to_string(spawns_of(matched))
          <> " spawns)",
        "    with an auto-attack written: "
          <> count(with_autos)
          <> " ("
          <> int.to_string(spawns_of(with_autos))
          <> " spawns)",
        "    with a special written: "
          <> count(with_specials)
          <> " ("
          <> int.to_string(spawns_of(with_specials))
          <> " spawns)",
        "  left out, by rule:",
      ],
      list.map(creature_rules_of(unmatched), fn(rule) {
        "    " <> rule.0 <> ": " <> int.to_string(rule.1) <> " creatures"
      }),
      ["spells left out, by rule (creature and spell pairs):"],
      list.map(spell_rules, fn(rule) {
        "  "
        <> int.to_string(rule.1)
        <> " x "
        <> rule.0
        <> " (for example Spell4 "
        <> int.to_string(rule.2)
        <> ")"
      }),
      [
        case done.dry_run {
          True -> "dry run, nothing was written; the rows stood so:"
          False -> "the rows stood so before the run:"
        },
        "creature_auto_attack: " <> describe_counts(done.autos),
        "creature_special: " <> describe_counts(done.specials),
      ],
      case done.list_all {
        True -> listing(done:)
        False -> []
      },
      by_name_lines(done:),
    ])
  string.join(lines, "\n")
}

/// The report's block of the creatures no stored spawn places: how many the pages of their
/// name gave rows to and how many were left out by which rule, each creature taken with its
/// pages, each left out with its reason and its pages, and how the rows of the source stood.
fn by_name_lines(done done: Done) -> List(String) {
  let taken =
    list.filter_map(done.by_name, fn(outcome) {
      case outcome {
        Matched(pages:, ..) -> Ok(#(outcome, pages))
        Unmatched(..) -> Error(Nil)
      }
    })
  let left_out =
    list.filter_map(done.by_name, fn(outcome) {
      case outcome {
        Unmatched(creature_id:, why:, ..) -> Ok(#(creature_id, why))
        Matched(..) -> Error(Nil)
      }
    })
  let name = fn(creature_id) {
    result.unwrap(dict.get(done.names, creature_id), or: "?")
  }
  let written = fn(has: fn(Outcome) -> Bool) {
    count(list.filter(list.map(taken, fn(entry) { entry.0 }), has))
  }
  list.flatten([
    [
      "creatures that no stored spawn places: " <> count(done.by_name),
      "  taken by the pages of their name: "
        <> int.to_string(list.length(taken)),
      "    with an auto-attack written: "
        <> written(fn(outcome) { autos_of(outcome) != [] }),
      "    with a special written: "
        <> written(fn(outcome) { specials_of(outcome) != [] }),
      "  left out, by rule:",
    ],
    list.map(
      tally(list.map(left_out, fn(entry) { by_name_rule(entry.1) })),
      fn(rule) {
        "    " <> rule.0 <> ": " <> int.to_string(rule.1) <> " creatures"
      },
    ),
    ["by name, taken:"],
    list.map(taken, fn(entry) {
      let #(outcome, pages) = entry
      "  creature "
      <> int.to_string(outcome.creature_id)
      <> " "
      <> name(outcome.creature_id)
      <> ", "
      <> plural(list.length(autos_of(outcome)), "auto-attack")
      <> ", "
      <> plural(list.length(specials_of(outcome)), "special")
      <> ": "
      <> string.join(list.map(pages, fn(page) { page.url }), " and ")
    }),
    ["by name, left out:"],
    list.map(left_out, fn(entry) {
      "  creature "
      <> int.to_string(entry.0)
      <> " "
      <> name(entry.0)
      <> ": "
      <> by_name_reason(entry.1)
    }),
    [
      case done.dry_run {
        True ->
          "dry run, nothing was written; the rows of the retail page by name stood so:"
        False -> "the rows of the retail page by name stood so before the run:"
      },
      "creature_auto_attack: " <> describe_counts(done.by_name_autos),
      "creature_special: " <> describe_counts(done.by_name_specials),
    ],
  ])
}

/// A count and its noun, in the plural unless the count is one.
fn plural(count: Int, noun: String) -> String {
  int.to_string(count)
  <> " "
  <> noun
  <> case count {
    1 -> ""
    _ -> "s"
  }
}

/// The rule that left a creature no stored spawn places out, without its pages.
fn by_name_rule(why: retail_creature_spell.Why) -> String {
  case why {
    retail_creature_spell.PagesDisagree(..) ->
      "the pages of its name list different spells"
    retail_creature_spell.ListsNoAutoAttack(..) ->
      "the pages of its name list no auto-attack or special the load takes"
    retail_creature_spell.NotInTheClientTable
    | retail_creature_spell.NoNameInTheClient
    | retail_creature_spell.NoPageByName
    | retail_creature_spell.NoPageInTheCreatureWorlds
    | retail_creature_spell.HoldsAutoAttackOfAnotherSource -> why_of(why)
  }
}

/// A creature left out, with the addresses of the pages that decided it.
fn by_name_reason(why: retail_creature_spell.Why) -> String {
  case why {
    retail_creature_spell.PagesDisagree(urls:)
    | retail_creature_spell.ListsNoAutoAttack(urls:) ->
      by_name_rule(why) <> ": " <> string.join(urls, " and ")
    retail_creature_spell.NotInTheClientTable
    | retail_creature_spell.NoNameInTheClient
    | retail_creature_spell.NoPageByName
    | retail_creature_spell.NoPageInTheCreatureWorlds
    | retail_creature_spell.HoldsAutoAttackOfAnotherSource -> by_name_rule(why)
  }
}

fn count(items: List(a)) -> String {
  int.to_string(list.length(items))
}

fn describe_counts(counts: Counts) -> String {
  "inserted "
  <> int.to_string(counts.inserted)
  <> ", changed "
  <> int.to_string(counts.changed)
  <> ", retired "
  <> int.to_string(counts.retired)
  <> ", unchanged "
  <> int.to_string(counts.unchanged)
}

fn why_of(why: retail_creature_spell.Why) -> String {
  case why {
    retail_creature_spell.NotInTheClientTable ->
      "the client's Creature2 table has no such creature"
    retail_creature_spell.NoNameInTheClient ->
      "the client has no text for the creature's name"
    retail_creature_spell.NoPageByName ->
      "no page of the record has the creature's name"
    retail_creature_spell.NoPageInTheCreatureWorlds ->
      "no page of that name is in a world the creature spawns in"
    retail_creature_spell.PagesDisagree(urls:) ->
      "pages that list different spells, even by the zone of a spawn's area: "
      <> string.join(urls, " and ")
    retail_creature_spell.ListsNoAutoAttack(urls:) ->
      "the pages of its name list no auto-attack or special the load takes: "
      <> string.join(urls, " and ")
    retail_creature_spell.HoldsAutoAttackOfAnotherSource ->
      "the creature holds an auto-attack row of another source, which it keeps alone"
  }
}

/// The rule that left creatures out and how many, most first; the pages that disagree
/// are one rule, their addresses in the listing.
fn creature_rules_of(
  unmatched: List(#(Int, Int, retail_creature_spell.Why)),
) -> List(#(String, Int)) {
  let rule = fn(why: retail_creature_spell.Why) {
    case why {
      retail_creature_spell.PagesDisagree(..) ->
        "pages that list different spells, even by the zone of a spawn's area"
      _ -> why_of(why)
    }
  }
  tally(list.map(unmatched, fn(entry) { rule(entry.2) }))
}

fn tally(rules: List(String)) -> List(#(String, Int)) {
  list.fold(rules, dict.new(), fn(counts, rule) {
    dict.upsert(counts, rule, fn(found) { option.unwrap(found, 0) + 1 })
  })
  |> dict.to_list
  |> list.sort(fn(first, second) {
    case int.compare(second.1, first.1) {
      order.Eq -> string.compare(first.0, second.0)
      other -> other
    }
  })
}

/// Each rule that left a spell out, how many pairs and one Spell4 as an example.
fn spell_rules_of(matched: List(Outcome)) -> List(#(String, Int, Int)) {
  let left_out =
    list.flat_map(matched, fn(outcome) {
      case outcome {
        Matched(left_out:, ..) ->
          list.map(left_out, fn(spell) {
            #(
              retail_creature_spell.rule_of(refusal: spell.why),
              spell.spell4_id,
            )
          })
        Unmatched(..) -> []
      }
    })
  let examples =
    list.fold(left_out, dict.new(), fn(examples, entry) {
      dict.upsert(examples, entry.0, fn(found) {
        case found {
          Some(first) -> int.min(first, entry.1)
          None -> entry.1
        }
      })
    })
  tally(list.map(left_out, fn(entry) { entry.0 }))
  |> list.map(fn(rule) {
    #(rule.0, rule.1, result.unwrap(dict.get(examples, rule.0), 0))
  })
}

/// The `--list` lines: each creature left out and each spell left out, of the creatures with
/// a spawn and, for the creatures no stored spawn places, the spells (their creatures left out
/// are in the report's block).
fn listing(done done: Done) -> List(String) {
  let name = fn(creature_id) {
    case dict.get(done.names, creature_id) {
      Ok(name) -> name
      Error(Nil) -> "?"
    }
  }
  let left_out_spells = fn(outcome: Outcome) {
    case outcome {
      Unmatched(..) -> []
      Matched(creature_id:, left_out:, ..) ->
        list.map(left_out, fn(spell) {
          "left out Spell4 "
          <> int.to_string(spell.spell4_id)
          <> " of creature "
          <> int.to_string(creature_id)
          <> " "
          <> name(creature_id)
          <> ": "
          <> retail_creature_spell.describe(refusal: spell.why)
        })
    }
  }
  list.append(
    list.flat_map(done.outcomes, fn(outcome) {
      case outcome {
        Unmatched(creature_id:, why:, spawns:) -> [
          "left out creature "
          <> int.to_string(creature_id)
          <> " "
          <> name(creature_id)
          <> " ("
          <> int.to_string(spawns)
          <> " spawns): "
          <> why_of(why),
        ]
        Matched(..) -> left_out_spells(outcome)
      }
    }),
    list.flat_map(done.by_name, left_out_spells),
  )
}
