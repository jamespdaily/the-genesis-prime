//// Imports the retail record's drops into the content tables `creature_drop_list` and
//// `creature_drop` (genesis_prime/root/content/creature_drop): for each spawned creature
//// the record's page matches, the list of the page's Drops tab (`tools/retail_creature_drops`).
////
//// `gleam run -m tools/import_retail_drops -- [--list] [--dry-run] [--accept-smaller-read]`
////
//// It reads
//// - `npcs.jsonl` in `$GENESIS_JABBITHOLE_DIR` (Jabbithole's local record, never
////   committed; the tool refuses to run with the variable unset);
//// - the client's tables (`$GENESIS_TABLE_DIR`, else `GENESIS_HOME`/tables, else
////   `~/.genesis-prime/tables`) and `en-US.bin` (`$GENESIS_CLIENT_FILES_DIR`, else
////   `GENESIS_HOME`/client-files, else `~/.genesis-prime/client-files`);
//// - from the database the server uses (PGHOST, PGPORT, PGUSER, PGPASSWORD and
////   PGDATABASE): the spawn rows the import of the world database wrote (run
////   `tools/import_world_data` first) and the lists it owns.
////
//// What it writes, retires and refuses is `tools/retail_drop_import`'s header. `--list`
//// prints, after the counts, each creature with what it got or the rule that left it out;
//// `--dry-run` writes nothing; `--accept-smaller-read` lets a read under half of the active
//// lists through. It never runs on a database it is not pointed at: point PGDATABASE at
//// the database to change.

import argv
import envoy
import genesis_prime/data/client_folder
import genesis_prime/data/language_file
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_difficulty
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/map_zone
import genesis_prime/data/table/map_zone_world_join
import genesis_prime/data/table/world_zone
import genesis_prime/root/table_loader/table
import gleam/dict.{type Dict}
import gleam/list
import gleam/option
import gleam/result
import gleam/set
import simplifile
import tools/dev_database
import tools/import_retail_record/sql as spawn_sql
import tools/retail_creature_drops
import tools/retail_creature_spell
import tools/retail_drop_import.{DryRun, Write}
import tools/table_folder

/// Why the command did not finish.
type Failure {
  /// `GENESIS_JABBITHOLE_DIR` is not set.
  NoRecord
  /// A file could not be read.
  Unreadable(file: String, reason: String)
  /// `en-US.bin` was refused; nothing was written.
  LanguageRefused(refusal: language_file.Refusal)
  /// The client's tables did not load.
  TablesUnreadable(error: store.LoadError)
  /// The run did not finish.
  Run(failure: retail_drop_import.Failure)
  /// The spawn rows could not be read.
  Database(failure: dev_database.Failure)
}

pub fn main() -> Nil {
  dev_database.finish(result: run(), describe:)
}

fn run() -> Result(String, Failure) {
  let arguments = argv.load().arguments
  let list_all = list.contains(arguments, "--list")
  let dry_run = list.contains(arguments, "--dry-run")
  let mode = case dry_run {
    True -> DryRun
    False ->
      Write(accept_smaller: list.contains(arguments, "--accept-smaller-read"))
  }
  use folder <- result.try(
    envoy.get("GENESIS_JABBITHOLE_DIR") |> result.replace_error(NoRecord),
  )
  let file = folder <> "/npcs.jsonl"
  use text <- result.try(
    simplifile.read(file)
    |> result.map_error(fn(error) {
      Unreadable(file:, reason: simplifile.describe_error(error))
    }),
  )
  use db <- result.try(dev_database.connect() |> result.map_error(Database))
  use language <- result.try(read_language())
  use tables <- result.try(
    table.read(from: table_folder.path()) |> result.map_error(TablesUnreadable),
  )
  use spawned <- result.try(
    spawn_sql.spawned_creatures(db)
    |> result.map_error(fn(error) { Database(dev_database.failure_of(error:)) }),
  )
  use names <- result.try(names_of(
    language:,
    tables:,
    creature_ids: list.map(spawned.rows, fn(row) { row.creature_id }),
  ))
  let context = context_of(tables:, names:)
  use done <- result.map(
    retail_drop_import.run(db:, text:, context:, mode:)
    |> result.map_error(Run),
  )
  retail_drop_import.report(
    done:,
    names: dict.map_values(names, fn(_, text) {
      retail_creature_spell.without_plural_marks(text:)
    }),
    list_all:,
    dry_run:,
  )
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

/// The name text of each creature the client's Creature2 table holds, by creature id: empty
/// for a creature the language file has no text for, which no page's name matches.
fn names_of(
  language language: language_file.LanguageFile,
  tables tables: store.Tables,
  creature_ids creature_ids: List(Int),
) -> Result(Dict(Int, String), Failure) {
  list.unique(creature_ids)
  |> list.try_fold(dict.new(), fn(names, creature_id) {
    case creature2.get(tables:, id: Creature2Id(creature_id)) {
      Error(Nil) -> Ok(names)
      Ok(creature) -> {
        use found <- result.map(
          language_file.text(
            file: language,
            text_id: creature.localized_text_id_name,
          )
          |> result.map_error(LanguageRefused),
        )
        dict.insert(names, creature_id, option.unwrap(found, ""))
      }
    }
  })
}

/// What the rule reads of the client: the creatures with a name text, the difficulty rows,
/// the places and the Item2 ids.
fn context_of(
  tables tables: store.Tables,
  names names: Dict(Int, String),
) -> retail_creature_drops.Inputs {
  retail_creature_drops.Inputs(
    pages: [],
    creatures: list.filter_map(dict.to_list(names), fn(entry) {
      creature2.get(tables:, id: Creature2Id(entry.0))
      |> result.map(fn(creature) {
        retail_creature_drops.Creature(
          id: entry.0,
          name: entry.1,
          difficulty_id: creature.creature2_difficulty_id,
        )
      })
    }),
    difficulties: list.map(creature2_difficulty.all(tables), fn(row) {
      retail_creature_drops.Difficulty(
        id: row.id,
        rank_value: row.rank_value,
        group_value: row.group_value,
      )
    }),
    geography: retail_creature_drops.geography(
      zone_worlds: list.map(map_zone_world_join.all(tables), fn(row) {
        #(row.map_zone_id, row.world_id)
      }),
      zone_world_zone: list.map(map_zone.all(tables), fn(row) {
        #(row.id, row.world_zone_id)
      }),
      parents: list.map(world_zone.all(tables), fn(row) {
        #(row.id, row.parent_zone_id)
      }),
    ),
    item2_ids: set.from_list(list.map(item2.all(tables), fn(row) { row.id })),
  )
}

fn describe(failure failure: Failure) -> String {
  case failure {
    NoRecord ->
      "GENESIS_JABBITHOLE_DIR is not set: it names the folder that holds Jabbithole's npcs.jsonl"
    Unreadable(file:, reason:) ->
      "the file " <> file <> " could not be read: " <> reason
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
    Run(failure:) -> retail_drop_import.describe(failure:)
    Database(failure:) -> dev_database.describe(failure, "read the spawn rows")
  }
}
