//// The drop import's run over a database (`tools/import_retail_drops` is its command):
//// reads the record's text, plans each creature's list (`tools/retail_creature_drops`) and
//// writes the lists into `creature_drop_list` and `creature_drop` in one transaction.
////
//// ```
//// text ─▶ pages (tools/jabbithole_drops)
//// spawn rows ─▶ the creatures with a spawn of a fighting unit type
//// pages, creatures, spawns ─▶ rule (tools/retail_creature_drops): an outcome per creature
//// outcomes ─▶ writer, one transaction:
////                leave out the creatures that hold an active list of another source
////                read the active retail_record lists and compare them with the incoming ones
////                refuse a read under `read_size.smallest_read_percent` of them
////                record the run in retail_drop_import
////                retire the active lists the import no longer produces or has changed
////                insert the lists the table lacks, then their rows, each of source retail_record
////          ─▶ report: counts, and each creature's outcome with `--list`
//// ```
////
//// - **It owns every `retail_record` list, and deletes none.** A list the rule no longer
////   produces is retired: its `retired_by_import` is the run's id, and the content load
////   reads only lists no run has retired. A list is the same when its creature, page address,
////   capture stamp, version, kills, rank-guess marker and its set of (item, drops) are; a changed list is
////   retired and written again. Lists of any other source are never counted or touched.
//// - **It writes no list for a creature that holds an active list of another source** (a
////   hand-written one): the table holds one active list for each creature. The report names
////   each such creature, and the rest of the run goes on.
//// - **It refuses a read that is empty or much smaller:** no spawn row of a fighting unit
////   type, or fewer lists to write than `read_size.smallest_read_percent` of the active
////   `retail_record` lists. `accept_smaller` lets a smaller one through.
//// - **A dry run** counts and writes nothing, and records no run.
//// - **It is idempotent.** A second run of the same input retires and writes nothing; it
////   still records itself in `retail_drop_import`.
//// - **A refused file writes nothing:** a line that is not JSON, lacks a field or fails the
////   reader's checks.

import genesis_prime/platform/digest
import genesis_prime/shared/creature/creature_unit_type
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string
import pog
import tools/dev_database
import tools/import_retail_record/sql as spawn_sql
import tools/jabbithole_drops
import tools/jabbithole_page
import tools/read_size
import tools/retail_creature_drops.{type Inputs, type Outcome, Gets}
import tools/retail_drop_import/sql

/// What the run does with the lists it counted.
pub type Mode {
  /// Writes, but refuses a read under `read_size.smallest_read_percent` of the active lists unless
  /// `accept_smaller` is true.
  Write(accept_smaller: Bool)
  /// Counts and writes nothing.
  DryRun
}

/// How the active retail-record lists stood against the import's lists.
pub type Counts {
  Counts(inserted: Int, changed: Int, retired: Int, unchanged: Int)
}

/// What a run did: the outcome of each creature, how the lists stood, the creatures whose
/// list it did not write because a list of another source holds them, the variant pages the
/// file held and the run's id (none for a dry run).
pub type Done {
  Done(
    outcomes: List(Outcome),
    counts: Counts,
    held: List(Int),
    variants_skipped: Int,
    run: Option(Int),
  )
}

/// Why a run did not finish; nothing was written.
pub type Failure {
  /// The file was refused.
  RecordRefused(refusal: jabbithole_page.Refusal)
  /// The spawn table gave no row of a unit type the server fights with, so the import would
  /// retire every `retail_record` list; `groups_read` is how many creature, world and area
  /// groups the query returned, of any unit type.
  NoSpawns(groups_read: Int)
  /// The import would write fewer lists than `read_size.smallest_read_percent` of the active
  /// `retail_record` lists.
  ReadTooSmall(writing: Int, active: Int)
  /// The database refused a row, naming the constraint (`dev_database.Refused`), or failed
  /// in another way.
  Database(failure: dev_database.Failure)
}

/// The statements the transaction runs, for its deadline: six, each allowed pog's own
/// query timeout, and the transaction's own begin and commit.
const statements = 8

/// What the transaction did.
type Written {
  Written(counts: Counts, held: List(Int), run: Option(Int))
}

/// A list to write.
type Incoming {
  Incoming(
    creature_id: Int,
    page_url: String,
    captured: String,
    version: String,
    kills: Int,
    rank_guess: Bool,
    rows: List(jabbithole_drops.Row),
  )
}

/// Runs the import of the file's text over the client's `context` (its `pages` are replaced
/// by the file's).
pub fn run(
  db db: pog.Connection,
  text text: String,
  context context: Inputs,
  mode mode: Mode,
) -> Result(Done, Failure) {
  use reading <- result.try(
    jabbithole_drops.read(text:) |> result.map_error(RecordRefused),
  )
  use spawned <- result.try(read_spawned(db:))
  let outcomes =
    retail_creature_drops.plan(
      inputs: retail_creature_drops.Inputs(..context, pages: reading.pages),
      spawned:,
    )
  let incoming = list.filter_map(outcomes, incoming_of)
  use Written(counts:, held:, run:) <- result.map(write(
    db:,
    incoming:,
    input_sha256: digest.sha256(bit_array.from_string(text)),
    mode:,
  ))
  Done(
    outcomes:,
    counts:,
    held:,
    variants_skipped: reading.variants_skipped,
    run:,
  )
}

/// The spawn rows of the unit types the server fights with, or `NoSpawns`.
fn read_spawned(
  db db: pog.Connection,
) -> Result(List(retail_creature_drops.Spawned), Failure) {
  use spawned <- result.try(spawned_rows(db:) |> result.map_error(stopped))
  case
    list.any(spawned, fn(row) {
      creature_unit_type.is_fighting(entity_type: row.entity_type)
    })
  {
    True -> Ok(spawned)
    False -> Error(NoSpawns(groups_read: list.length(spawned)))
  }
}

/// Where the creatures of every unit type have their active spawns.
pub fn spawned_rows(
  db db: pog.Connection,
) -> Result(List(retail_creature_drops.Spawned), pog.QueryError) {
  use returned <- result.map(spawn_sql.spawned_creatures(db))
  list.map(returned.rows, fn(row) {
    retail_creature_drops.Spawned(
      entity_type: row.entity_type,
      creature_id: row.creature_id,
      world_id: row.world_id,
      area_id: row.area_id,
      spawns: row.spawns,
    )
  })
}

fn incoming_of(outcome: Outcome) -> Result(Incoming, Nil) {
  case outcome {
    Gets(creature_id:, page:, chosen:, kind:, ..) ->
      Ok(Incoming(
        creature_id:,
        page_url: page.url,
        captured: page.captured,
        version: option.unwrap(chosen.version, ""),
        kills: chosen.kills,
        rank_guess: kind == retail_creature_drops.RankGuess,
        rows: chosen.rows,
      ))
    retail_creature_drops.LeftOut(..) -> Error(Nil)
  }
}

/// The signature of a list's rows as the query `active_lists` writes it.
fn signature(rows: List(jabbithole_drops.Row)) -> String {
  list.sort(rows, fn(first, second) {
    int.compare(first.item2_id, second.item2_id)
  })
  |> list.map(fn(row) {
    int.to_string(row.item2_id) <> ":" <> int.to_string(row.drops)
  })
  |> string.join(",")
}

/// The incoming lists to compare and write, and the creatures of the rest: those whose
/// creature holds a list of another source.
fn without_held(
  incoming incoming: List(Incoming),
  held held: Set(Int),
) -> #(List(Incoming), List(Int)) {
  let #(left_out, writable) =
    list.partition(incoming, fn(item) { set.contains(held, item.creature_id) })
  #(writable, list.map(left_out, fn(item) { item.creature_id }))
}

/// Compares the active lists with the incoming ones: the lists to retire, the incoming lists
/// to write and the counts.
fn compare(
  active active: List(sql.ActiveListsRow),
  incoming incoming: List(Incoming),
) -> #(List(Int), List(Incoming), Counts) {
  let by_creature =
    list.map(active, fn(row) { #(row.creature_id, row) }) |> dict.from_list
  let wanted = set.from_list(list.map(incoming, fn(item) { item.creature_id }))
  let is_same = fn(row: sql.ActiveListsRow, item: Incoming) {
    row.page_url == item.page_url
    && row.captured == item.captured
    && row.version == item.version
    && row.kills == item.kills
    && row.rank_guess == item.rank_guess
    && row.rows_signature == signature(item.rows)
  }
  let #(kept, changed, new) =
    list.fold(incoming, #(0, [], []), fn(state, item) {
      case dict.get(by_creature, item.creature_id) {
        Ok(row) ->
          case is_same(row, item) {
            True -> #(state.0 + 1, state.1, state.2)
            False -> #(state.0, [#(row.id, item), ..state.1], state.2)
          }
        Error(Nil) -> #(state.0, state.1, [item, ..state.2])
      }
    })
  let gone =
    list.filter(active, fn(row) { !set.contains(wanted, row.creature_id) })
  let to_write =
    list.append(
      list.reverse(list.map(changed, fn(entry) { entry.1 })),
      list.reverse(new),
    )
  #(
    list.append(
      list.map(gone, fn(row) { row.id }),
      list.map(list.reverse(changed), fn(entry) { entry.0 }),
    ),
    to_write,
    Counts(
      inserted: list.length(new),
      changed: list.length(changed),
      retired: list.length(gone),
      unchanged: kept,
    ),
  )
}

/// Compares and writes in one transaction. Gives how the lists stood, the creatures left
/// out and the run's id (none for a dry run).
fn write(
  db db: pog.Connection,
  incoming incoming: List(Incoming),
  input_sha256 input_sha256: String,
  mode mode: Mode,
) -> Result(Written, Failure) {
  dev_database.transaction(
    db:,
    deadline_ms: statements * dev_database.default_timeout_ms,
    work: fn(tx) { in_transaction(tx:, incoming:, input_sha256:, mode:) },
  )
  |> result.map_error(dev_database.error_of(_, wrap: Database))
}

/// The transaction's work: leaves out the creatures another source holds, compares, checks
/// the size of the read and, unless it is a dry
/// run, records the run, retires the lists to retire and writes the lists and their rows.
fn in_transaction(
  tx tx: pog.Connection,
  incoming incoming: List(Incoming),
  input_sha256 input_sha256: String,
  mode mode: Mode,
) -> Result(Written, Failure) {
  use others <- result.try(
    sql.held_by_another_source(tx) |> result.map_error(stopped),
  )
  let #(incoming, held) =
    without_held(
      incoming:,
      held: set.from_list(list.map(others.rows, fn(row) { row.creature_id })),
    )
  use returned <- result.try(sql.active_lists(tx) |> result.map_error(stopped))
  let #(retire_ids, to_write, counts) =
    compare(active: returned.rows, incoming:)
  use _checked <- result.try(case mode {
    Write(accept_smaller: False) -> read_is_large_enough(counts:)
    Write(accept_smaller: True) | DryRun -> Ok(Nil)
  })
  case mode {
    DryRun -> Ok(Written(counts:, held:, run: None))
    Write(..) -> {
      use run <- result.try(start_run(tx:, input_sha256:, counts:))
      use _retired <- result.try(
        sql.retire_lists(tx, run, retire_ids) |> result.map_error(stopped),
      )
      use _written <- result.map(write_lists(tx:, run:, to_write:))
      Written(counts:, held:, run: Some(run))
    }
  }
}

/// Records the run with its counts and gives its id.
fn start_run(
  tx tx: pog.Connection,
  input_sha256 input_sha256: String,
  counts counts: Counts,
) -> Result(Int, Failure) {
  use started <- result.try(
    sql.start_import(
      tx,
      input_sha256,
      counts.inserted + counts.changed,
      counts.retired + counts.changed,
      counts.unchanged,
    )
    |> result.map_error(stopped),
  )
  case started.rows {
    [sql.StartImportRow(id:)] -> Ok(id)
    _ ->
      Error(
        Database(dev_database.NotChanged("the insert of the run gave no id")),
      )
  }
}

/// Writes the lists, then their rows, each of the run.
fn write_lists(
  tx tx: pog.Connection,
  run run: Int,
  to_write to_write: List(Incoming),
) -> Result(Nil, Failure) {
  let column = fn(read: fn(Incoming) -> a) { list.map(to_write, read) }
  use _lists <- result.try(
    sql.insert_lists(
      tx,
      run,
      column(fn(item) { item.creature_id }),
      column(fn(item) { item.page_url }),
      column(fn(item) { item.captured }),
      column(fn(item) { item.version }),
      column(fn(item) { item.kills }),
      column(fn(item) { item.rank_guess }),
    )
    |> result.map_error(stopped),
  )
  let rows =
    list.flat_map(to_write, fn(item) {
      list.map(item.rows, fn(row) { #(item.creature_id, row) })
    })
  sql.insert_list_rows(
    tx,
    run,
    list.map(rows, fn(entry) { entry.0 }),
    list.map(rows, fn(entry) { { entry.1 }.item2_id }),
    list.map(rows, fn(entry) { { entry.1 }.drops }),
  )
  |> result.map(fn(_) { Nil })
  |> result.map_error(stopped)
}

fn stopped(error: pog.QueryError) -> Failure {
  Database(dev_database.failure_of(error:))
}

/// Refuses a read that writes fewer lists than `read_size.smallest_read_percent` of the active
/// lists; a table with no active list passes.
fn read_is_large_enough(counts counts: Counts) -> Result(Nil, Failure) {
  read_size.check_comparison(
    inserted: counts.inserted,
    changed: counts.changed,
    retired: counts.retired,
    unchanged: counts.unchanged,
  )
  |> result.map_error(fn(sizes) {
    ReadTooSmall(writing: sizes.0, active: sizes.1)
  })
}

/// The sentence for a failure.
pub fn describe(failure failure: Failure) -> String {
  case failure {
    RecordRefused(refusal:) ->
      jabbithole_page.describe(refusal:) <> ": nothing was written"
    NoSpawns(groups_read: 0) ->
      "the spawn table holds no rows, so every retail_record list would be retired: run tools/import_world_data first; nothing was written"
    NoSpawns(groups_read:) ->
      "none of the "
      <> int.to_string(groups_read)
      <> " creature, world and area groups in the spawn table is of a unit type the server fights with, so every retail_record list would be retired: nothing was written"
    ReadTooSmall(writing:, active:) ->
      "the import would write "
      <> int.to_string(writing)
      <> " lists, under "
      <> int.to_string(read_size.smallest_read_percent)
      <> "% of the "
      <> int.to_string(active)
      <> " active retail_record lists: nothing was written; pass --accept-smaller-read if the smaller read is right"
    Database(failure:) ->
      dev_database.describe(failure, "import the retail record's drops")
  }
}

/// What a run printed: the outcomes by class, the creatures another source holds, the lists'
/// counts and, with `list_all`, each creature's line.
pub fn report(
  done done: Done,
  names names: Dict(Int, String),
  list_all list_all: Bool,
  dry_run dry_run: Bool,
) -> String {
  let counts = retail_creature_drops.counts(outcomes: done.outcomes)
  let line = fn(label: String, count: Int) {
    "  " <> label <> ": " <> int.to_string(count)
  }
  string.join(
    list.flatten([
      [
        "creatures with a spawn of a fighting unit type: "
          <> int.to_string(list.length(done.outcomes)),
        "  variant pages the file held and skipped: "
          <> int.to_string(done.variants_skipped),
        "gets a list:",
        line("the page agrees", counts.page_agrees),
        line(
          "the rank differs and no creature of the name fits (a guess)",
          counts.rank_guess,
        ),
        "left out, by class:",
        line(
          "1 no plain page has the creature's name",
          counts.no_page_of_the_name,
        ),
        line(
          "2 no page of the name has a spawn in its zone",
          counts.no_page_in_the_zones,
        ),
        line("3 the matching page has no Drops tab", counts.no_drops_tab),
        line(
          "4a two or more matching pages have a Drops tab",
          counts.several_pages_with_drops,
        ),
        line(
          "4b one matching page has a Drops tab and another has none",
          counts.drops_and_no_drops,
        ),
        line("5 the page's list has no usable row", counts.no_usable_list),
        line(
          "6 a spawn stands outside the page's zone",
          counts.spawn_outside_the_zone,
        ),
        line(
          "7a a creature of the same name fits the page better",
          counts.sibling_fits,
        ),
        line(
          "7b the page's Eliteness differs and no creature of the name fits",
          counts.group_differs,
        ),
        "held by a list of another source, not written: "
          <> int.to_string(list.length(done.held)),
      ],
      list.map(done.held, fn(creature_id) {
        "  "
        <> int.to_string(creature_id)
        <> " "
        <> result.unwrap(dict.get(names, creature_id), "")
      }),
      [
        case dry_run {
          True -> "dry run, nothing was written; the lists stood so:"
          False -> "the lists stood so before the run:"
        },
        "creature_drop_list: "
          <> "inserted "
          <> int.to_string(done.counts.inserted)
          <> ", changed "
          <> int.to_string(done.counts.changed)
          <> ", retired "
          <> int.to_string(done.counts.retired)
          <> ", unchanged "
          <> int.to_string(done.counts.unchanged),
      ],
      case list_all {
        True -> retail_creature_drops.lines(outcomes: done.outcomes, names:)
        False -> []
      },
    ]),
    "\n",
  )
}
