//// Stands the quest givers, receivers and targets the world database and the client's circles do
//// not place at the retail record's position, as
//// rows of the spawn table of source `retail_record` (`tools/retail_giver_spawn` is the rule,
//// `tools/retail_giver_import` the writer).
////
//// `gleam run -m tools/import_retail_giver -- [--list] [--dry-run] [--accept-smaller-read]
//// [--missing-ground FILE]`
////
//// It reads
//// - `npcs.jsonl` in `$GENESIS_JABBITHOLE_DIR` (Jabbithole's local record, never
////   committed; the tool refuses to run with the variable unset);
//// - the client's tables (`$GENESIS_TABLE_DIR`, else `GENESIS_HOME`/tables, else
////   `~/.genesis-prime/tables`), `en-US.bin` (`$GENESIS_CLIENT_FILES_DIR`, else
////   `GENESIS_HOME`/client-files, else `~/.genesis-prime/client-files`) and the ground files
////   (`$GENESIS_TERRAIN_DIR`, else `GENESIS_HOME`/terrain, else `~/.genesis-prime/terrain`);
//// - from the database the server uses (PGHOST, PGPORT, PGUSER, PGPASSWORD and
////   PGDATABASE): the spawn rows the import of the world database wrote (run
////   `tools/import_world_data` first), the rows it owns and the content rows the load's
////   placement takes (the objective, creature faction and creature kind tables).
////
//// What it writes, retires and refuses is `tools/retail_giver_import`'s header. `--list` prints,
//// with the namesake counts, a line for each creature written at a place with another creature
//// of its name, and after the counts each quest's giver, receiver and targets with what became
//// of them; `--dry-run` writes nothing;
//// `--accept-smaller-read` lets a read under half of the active rows through.
//// `--missing-ground FILE` writes to FILE the places that wait for ground, which
//// `python3.13 -I scripts/data/terrain_extract.py --also FILE` takes; run the import again
//// after. It never runs on a database it is not pointed at: point PGDATABASE at the database to
//// change.

import argv
import envoy
import genesis_prime/data/client_folder
import genesis_prime/data/table/loader/store
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/root/table_loader/table
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import pog
import simplifile
import tools/dev_database
import tools/retail_giver_import.{DryRun, Write}
import tools/retail_giver_spawn
import tools/table_folder

/// Why the command did not finish.
pub type Failure {
  /// `GENESIS_JABBITHOLE_DIR` is not set.
  NoRecord
  /// A file could not be read.
  Unreadable(file: String, reason: String)
  /// The client's tables did not load.
  TablesUnreadable(error: store.LoadError)
  /// The client's text or ground could not be read.
  ContextUnreadable(failure: retail_giver_import.ContextFailure)
  /// `--missing-ground` names no file.
  NoMissingGroundFile
  /// The list of places with no ground could not be written; the rows were.
  Unwritable(file: String, reason: String)
  /// The run did not finish.
  Run(failure: retail_giver_import.Failure)
  /// The database could not be reached.
  Database(failure: dev_database.Failure)
  /// The dungeon tables gave no records.
  Dungeons(failure: content_dungeon.LoadFailure)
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
  use missing_ground <- result.try(
    missing_ground_file(arguments:)
    |> result.replace_error(NoMissingGroundFile),
  )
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
  use dungeons <- result.try(
    content_dungeon.load(db:, tables:) |> result.map_error(Dungeons),
  )
  use context <- result.try(
    retail_giver_import.read_context(
      // The tool runs no content load, so the built dungeons are put under a key of this run's own.
      tables: content_dungeon.beside(tables:, selected: dungeons),
      language_file: client_folder.language_path(),
      folder: table_folder.terrain_path(),
    )
    |> result.map_error(ContextUnreadable),
  )
  use done <- result.try(
    retail_giver_import.run(
      db:,
      text:,
      file:,
      file_size: retail_giver_import.size_of,
      context:,
      mode:,
    )
    |> result.map_error(Run),
  )
  use _written <- result.map(case missing_ground {
    None -> Ok(Nil)
    Some(file) ->
      simplifile.write(
        to: file,
        contents: retail_giver_spawn.ground_list(plan: done.plan),
      )
      |> result.map_error(fn(error) {
        Unwritable(file:, reason: simplifile.describe_error(error))
      })
  })
  retail_giver_import.report(done:, list_all:, dry_run:)
}

/// The file `--missing-ground` names, none when the flag is not given. Another flag is no file
/// name.
pub fn missing_ground_file(
  arguments arguments: List(String),
) -> Result(Option(String), Nil) {
  case list.drop_while(arguments, fn(one) { one != "--missing-ground" }) {
    [] -> Ok(None)
    [_] | [_, "--" <> _, ..] -> Error(Nil)
    [_, file, ..] -> Ok(Some(file))
  }
}

/// The failure in words.
pub fn describe(failure failure: Failure) -> String {
  case failure {
    NoRecord ->
      "GENESIS_JABBITHOLE_DIR is not set: it names the folder that holds Jabbithole's npcs.jsonl"
    Unreadable(file:, reason:) ->
      "the file " <> file <> " could not be read: " <> reason
    TablesUnreadable(error:) ->
      "the client's tables did not load from "
      <> table_folder.path()
      <> ": "
      <> store.describe(error)
      <> "; run python3.13 -I scripts/setup/extract_tables.py"
    ContextUnreadable(failure:) ->
      failure.reason
      <> ": nothing was written; the ground files come from python3.13 -I scripts/data/terrain_extract.py"
    NoMissingGroundFile -> "--missing-ground names the file to write"
    Unwritable(file:, reason:) ->
      "the list of places with no ground could not be written to "
      <> file
      <> ": "
      <> reason
    Run(failure:) -> retail_giver_import.describe(failure:)
    Database(failure:) -> dev_database.describe(failure, "read the spawn rows")
    Dungeons(failure:) ->
      "the dungeon rows were not read: " <> content_dungeon.describe(failure:)
  }
}
