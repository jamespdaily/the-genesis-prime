//// Imports the retail record's vendor stock into the content tables `vendor` and `vendor_item`
//// (genesis_prime/root/content/vendor): for each spawned creature the record's pages match,
//// the page's sells list, and an empty window for a creature the client marks as a
//// shop that no list covers, but for a bank or a mailbox (`tools/retail_creature_vendor`).
////
//// `gleam run -m tools/import_retail_vendors -- [--list] [--dry-run] [--accept-smaller-read]`
////
//// It reads
//// - `npcs.jsonl` in `$GENESIS_JABBITHOLE_DIR` (Jabbithole's local record, never
////   committed; the tool refuses to run with the variable unset);
//// - the client's tables (`$GENESIS_TABLE_DIR`, else `GENESIS_HOME`/tables, else
////   `~/.genesis-prime/tables`) and `en-US.bin` (`$GENESIS_CLIENT_FILES_DIR`, else
////   `GENESIS_HOME`/client-files, else `~/.genesis-prime/client-files`);
//// - from the database the server uses (PGHOST, PGPORT, PGUSER, PGPASSWORD and
////   PGDATABASE): the spawn rows the import of the world database wrote (run
////   `tools/import_world_data` first) and the vendor rows it owns.
////
//// What it writes and refuses is `tools/retail_vendor_import`'s header. `--list` prints, after
//// the counts, each creature that takes a list or that the client marks as a vendor, with its
//// page and capture stamp or why it takes none; `--dry-run` writes nothing;
//// `--accept-smaller-read` lets a read of no item, or under half of the owned items, through.
//// The server reads the tables once at its start, so restart it after a run. It never runs on
//// a database it is not pointed at: point PGDATABASE at the database to change.

import argv
import envoy
import genesis_prime/data/client_folder
import genesis_prime/data/kind/creation_type
import genesis_prime/data/language_file
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_affiliation
import genesis_prime/data/table/id.{Creature2AffiliationId, MiniMapMarkerId}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/mini_map_marker
import genesis_prime/root/table_loader/table
import gleam/dict
import gleam/list
import gleam/result
import pog
import simplifile
import tools/dev_database
import tools/retail_creature_vendor.{
  type Creature, type Inputs, Creature, Inputs,
}
import tools/retail_drop_import.{DryRun, Write}
import tools/retail_vendor_import
import tools/retail_zone_match
import tools/table_folder

/// Why the command did not finish.
pub type Failure {
  /// `GENESIS_JABBITHOLE_DIR` is not set.
  NoRecord
  /// A file could not be read.
  Unreadable(file: String, reason: String)
  /// `en-US.bin` was not read; nothing was written.
  LanguageUnread(failure: language_file.ReadFailure)
  /// `en-US.bin` holds a text that was refused; nothing was written.
  TextRefused(refusal: language_file.Refusal)
  /// The client's tables did not load.
  TablesUnreadable(error: store.LoadError)
  /// The run did not finish.
  Run(failure: retail_vendor_import.Failure)
  /// The database could not be reached.
  Database(failure: dev_database.Failure)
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
    table.read(from: table_folder.path()) |> result.map_error(TablesUnreadable),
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
  let file = folder <> "/npcs.jsonl"
  use text <- result.try(
    simplifile.read(file)
    |> result.map_error(fn(error) {
      Unreadable(file:, reason: simplifile.describe_error(error))
    }),
  )
  use language <- result.try(
    language_file.read_file(file: client_folder.language_path())
    |> result.map_error(LanguageUnread),
  )
  use context <- result.try(context_of(tables:, language:))
  use done <- result.map(
    retail_vendor_import.run(db:, text:, context:, mode:)
    |> result.map_error(Run),
  )
  retail_vendor_import.report(
    done:,
    names: list.map(context.creatures, fn(creature) {
      #(
        creature.id,
        retail_zone_match.without_plural_marks(text: creature.name),
      )
    })
      |> dict.from_list,
    list_all:,
    dry_run:,
  )
}

/// What the rule reads of the client: every Creature2 row with a name text and its mark, the
/// places and the tables.
fn context_of(
  tables tables: store.Tables,
  language language: language_file.LanguageFile,
) -> Result(Inputs, Failure) {
  let rows = creature2.all(tables)
  use texts <- result.map(
    language_file.texts(
      file: language,
      ids: list.map(rows, fn(row) { row.localized_text_id_name })
        |> list.unique,
    )
    |> result.map_error(TextRefused),
  )
  Inputs(
    pages: [],
    creatures: list.filter_map(rows, fn(row) {
      creature_of(tables:, texts:, row:)
    }),
    geography: retail_zone_match.from_tables(tables:),
    tables:,
  )
}

fn creature_of(
  tables tables: store.Tables,
  texts texts: dict.Dict(Int, String),
  row row: creature2.Creature2,
) -> Result(Creature, Nil) {
  use name <- result.map(dict.get(texts, row.localized_text_id_name))
  let mark =
    creature2_affiliation.get(
      tables:,
      id: Creature2AffiliationId(row.creature2_affiliation_id),
    )
    |> result.try(fn(affiliation) {
      mini_map_marker.get(
        tables:,
        id: MiniMapMarkerId(affiliation.mini_map_marker_id),
      )
    })
    |> result.map(fn(marker) {
      retail_creature_vendor.mark_of(lua_name: marker.lua_name)
    })
    |> result.unwrap(retail_creature_vendor.NotAVendor)
  Creature(
    id: row.id,
    name:,
    mark:,
    activation_flags: row.activation_flags,
    creation_type: creation_type.kind_of(row.creation_type_enum),
  )
}

/// The failure in words.
pub fn describe(failure failure: Failure) -> String {
  case failure {
    NoRecord ->
      "GENESIS_JABBITHOLE_DIR is not set: it names the folder that holds Jabbithole's npcs.jsonl"
    Unreadable(file:, reason:) ->
      "the file " <> file <> " could not be read: " <> reason
    LanguageUnread(failure:) ->
      "en-US.bin: "
      <> language_file.describe_failure(failure:)
      <> ": nothing was written"
    TextRefused(refusal:) ->
      "en-US.bin: "
      <> language_file.describe(refusal:)
      <> ": nothing was written"
    TablesUnreadable(error:) ->
      "the client's tables did not load from "
      <> table_folder.path()
      <> ": "
      <> store.describe(error)
      <> "; run python3.13 -I scripts/setup/extract_tables.py"
    Run(failure:) -> retail_vendor_import.describe(failure:)
    Database(failure:) -> dev_database.describe(failure, "reach the database")
  }
}
