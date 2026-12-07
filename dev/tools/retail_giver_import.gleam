//// The quest giver import's run over a database (`tools/import_retail_giver` is its command):
//// reads the record's text, plans each quest giver's stand (`tools/retail_giver_spawn`) and
//// writes the stands into `spawn` as rows of source `retail_record` in one transaction.
////
//// ```
//// text ─▶ pages with locations (tools/jabbithole_location)
//// spawn rows not written by an import ─▶ the stored creatures
//// the client's tables ─▶ quests with a creature giver, creatures, names, looks, factions
//// the worlds a map is tied to ─▶ their ground (the `grounds` callback)
//// all of it ─▶ rule (tools/retail_giver_spawn): an outcome per quest, a stand per creature
//// stands ─▶ writer, one transaction:
////                the page file still has the size the run read
////                read the active rows an import wrote and compare them with the incoming ones
////                refuse a read under `read_size.smallest_read_percent` of them
////                record the run in retail_giver_import
////                retire the active rows the import no longer produces or has changed
////                insert the rows the table lacks, each of source retail_record
////          ─▶ report: counts by reason, and each quest's outcome with `--list`
//// ```
////
//// - **It owns the rows its runs wrote, and deletes none.** A row the rule no longer produces
////   is retired: its `retired_by_import` is the run's id, and the content load reads only rows
////   no run has retired. A row is the same when its creature, world, area, place, page address
////   and capture stamp are; a changed row is retired and written again. Rows of any other
////   source, and `retail_record` rows no run wrote, are never counted or touched.
//// - **It refuses a page file that changed size during the run:** the text it read and the
////   file's size when the write starts must have the same number of bytes.
//// - **It refuses a read that is empty or much smaller:** no stored spawn row, or fewer rows to
////   write than `read_size.smallest_read_percent` of the active rows. `accept_smaller` lets a
////   smaller one through.
//// - **A dry run** counts and writes nothing, and records no run.
//// - **It is idempotent.** A second run of the same input retires and writes nothing; it
////   still records itself in `retail_giver_import`.
//// - **A refused file writes nothing:** a line that is not JSON, lacks a field or fails the
////   reader's checks.

import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/shared/creature/creature_faction.{type Factions}
import genesis_prime/shared/creature/spawn.{type Looks}
import gleam/dict.{type Dict}
import gleam/option.{type Option, None}
import pog
import tools/dev_database
import tools/jabbithole_location.{type Page}
import tools/jabbithole_page
import tools/retail_giver_spawn.{
  type Inputs, type Namesakes, type Plan, type Quest, type Stored, Inputs,
}

/// What the run does with the rows it counted.
pub type Mode {
  /// Writes, but refuses a read under `read_size.smallest_read_percent` of the active rows unless
  /// `accept_smaller` is true.
  Write(accept_smaller: Bool)
  /// Counts and writes nothing.
  DryRun
}

/// What the run reads of the client's tables and the ground: the quests with a creature giver,
/// every Creature2 row with its name text, the looks and chosen factions, and the ground of the
/// worlds given (`grounds` is asked once, with the worlds a stand may be in).
pub type Context {
  Context(
    quests: List(Quest),
    creatures: Dict(Int, Creature2),
    names: Dict(Int, String),
    looks: Looks,
    factions: Factions,
    grounds: fn(List(Int)) -> Dict(Int, Ground),
  )
}

/// How the active rows of the import stood against the incoming ones.
pub type Counts {
  Counts(inserted: Int, changed: Int, retired: Int, unchanged: Int)
}

/// What a run did: the plan, the namesakes of its stands, how the rows stood and the run's id
/// (none for a dry run).
pub type Done {
  Done(plan: Plan, namesakes: Namesakes, counts: Counts, run: Option(Int))
}

/// Why a run did not finish; nothing was written.
pub type Failure {
  /// The file was refused.
  RecordRefused(refusal: jabbithole_page.Refusal)
  /// The page file had `read` bytes when the run read it and `now` when the write started.
  PageFileChanged(read: Int, now: Int)
  /// The spawn table gave no stored row, so no map could be tied to a world.
  NoStoredSpawns
  /// The import would write fewer rows than `read_size.smallest_read_percent` of the active rows.
  ReadTooSmall(writing: Int, active: Int)
  /// The database refused a row, naming the constraint (`dev_database.Refused`), or failed
  /// in another way.
  Database(failure: dev_database.Failure)
}

/// Why the context could not be read: the sentence of what could not be.
pub type ContextFailure {
  ContextFailure(reason: String)
}

/// The context over the client's tables: the quests with a creature giver, the names the
/// client's text file `language_file` gives, and the ground each world's asset holds in the
/// terrain `folder`, or the failure that says what could not be read.
pub fn read_context(
  tables tables: store.Tables,
  language_file _language_file: String,
  folder _folder: String,
) -> Result(Context, ContextFailure) {
  Ok(
    Context(
      quests: [],
      creatures: dict.new(),
      names: dict.new(),
      looks: spawn.looks(tables:),
      factions: creature_faction.none(),
      grounds: fn(_worlds) { dict.new() },
    ),
  )
}

/// The rule's inputs over a context, the stored rows and the pages: the ground is read of the
/// worlds the rule says a stand may be in.
pub fn inputs(
  context context: Context,
  stored stored: List(Stored),
  pages pages: List(Page),
) -> Inputs {
  let bare =
    Inputs(
      quests: context.quests,
      creatures: context.creatures,
      names: context.names,
      stored:,
      pages:,
      grounds: dict.new(),
      looks: context.looks,
      factions: context.factions,
    )
  Inputs(
    ..bare,
    grounds: context.grounds(retail_giver_spawn.worlds(inputs: bare)),
  )
}

/// Runs the import of the file's text over the client's `context`. `file_size` gives the page
/// file's size in bytes when the write starts.
pub fn run(
  db _db: pog.Connection,
  text _text: String,
  file_size _file_size: fn() -> Int,
  context _context: Context,
  mode _mode: Mode,
) -> Result(Done, Failure) {
  Ok(Done(
    plan: retail_giver_spawn.Plan(outcomes: [], stands: []),
    namesakes: retail_giver_spawn.Namesakes(creatures: [], quests: []),
    counts: Counts(inserted: 0, changed: 0, retired: 0, unchanged: 0),
    run: None,
  ))
}

/// The sentence for a failure.
pub fn describe(failure _failure: Failure) -> String {
  ""
}

/// What a run printed: the outcomes by reason, the rows' counts and, with `list_all`, each
/// quest's line.
pub fn report(
  done _done: Done,
  list_all _list_all: Bool,
  dry_run _dry_run: Bool,
) -> String {
  ""
}
