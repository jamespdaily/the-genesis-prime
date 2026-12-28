//// The client's game tables as extracted on this machine, for the tests that
//// read the real files. Where `GENESIS_NO_CLIENT=1` there are none and those
//// tests skip; anywhere else a missing table fails the test with the fix.

import envoy
import genesis_prime/data/client_folder
import genesis_prime/data/table/creature2
import genesis_prime/data/table/loader/store
import genesis_prime/root/content/creature_names
import genesis_prime/root/table_loader/server_table
import genesis_prime/root/table_loader/table
import gleam/bit_array
import gleam/crypto
import gleam/dict.{type Dict}
import gleam/list
import simplifile
import support/database_support
import support/dungeon_content
import support/genesis_home
import support/language_file_support
import support/literal_area
import support/table_cache

/// Whether the client's files are on this machine: false only where
/// `GENESIS_NO_CLIENT=1`, which CI sets. A test whose point is the client's real
/// data begins with `use <- unitest.guard(client_tables.present())`.
pub fn present() -> Bool {
  envoy.get("GENESIS_NO_CLIENT") != Ok("1")
}

/// The folder `scripts/setup/extract_tables.py` fills: `GENESIS_TABLE_DIR`, else
/// `tables` under `GENESIS_HOME`, else under `~/.genesis-prime`.
pub fn folder() -> String {
  case envoy.get("GENESIS_TABLE_DIR") {
    Ok(folder) -> folder
    Error(Nil) -> genesis_home.folder("tables")
  }
}

/// The bytes of one extracted table file, by its file name without `.tbl`.
pub fn read(file: String) -> BitArray {
  let path = folder() <> "/" <> file <> ".tbl"
  let assert Ok(bytes) = simplifile.read_bits(path)
    as {
      "the client's table is missing or unreadable: "
      <> path
      <> "; run python3.13 -I scripts/setup/extract_tables.py"
    }
  bytes
}

/// The names of every extracted table file, without `.tbl`, in order.
pub fn files() -> List(String) {
  let assert Ok(names) = store.table_files(folder())
    as {
      "the tables folder is missing: "
      <> folder()
      <> "; run python3.13 -I scripts/setup/extract_tables.py"
    }
  names
}

/// The server's own tables (`server_table.entries`), read once per test run
/// with the server's requirements and derivations, exactly as the server's start
/// reads them, and stored once for the run: the first caller reads them, every
/// later caller in any test process gets the same `Tables`, which a read or a
/// message does not copy. A failed load stops the caller, naming the table.
/// Never load the tables again for a test that reads the real files; a test of
/// the load itself reads its own on its heap.
pub fn shared() -> store.Tables {
  shared_with_its_room().0
}

/// `shared`, with the bytes its one store of the run took of the VM's room for
/// persistent terms (`literal_area.growth`).
pub fn shared_with_its_room() -> #(store.Tables, Int) {
  database_support.once("client_tables", fn() {
    let tables =
      saved_server_tables(
        in: table_cache.directory(),
        build: parsed_server_tables,
      )
    let #(stored, room) =
      literal_area.growth(fn() { store.store_under(tables) })
    #(dungeon_content.named(stored), room)
  })
}

/// The server's tables parsed from the client's files now, on the caller's heap,
/// whatever is saved: what `shared` would read if nothing were saved, and what the
/// test of the saved form compares the saved tables with.
pub fn parsed_server_tables() -> store.Tables {
  case server_table.read(from: folder()) {
    Ok(tables) -> tables
    Error(error) ->
      panic as {
        "the server's tables did not load from the client's files: "
        <> store.describe(error)
      }
  }
}

/// The server's tables from the file saved in `directory` (`table_cache`) when it
/// was saved for the client's files and the compiled code of the server's load as
/// they are now; otherwise `build` runs and its tables are saved there.
pub fn saved_server_tables(
  in directory: String,
  build build: fn() -> store.Tables,
) -> store.Tables {
  let assert Ok(digest) = store.digest_folder(folder())
    as "the client's table files could not be digested"
  saved_as("server", directory:, digest:, build:)
}

/// The test modules that decide what a load reads, beside the server's own code:
/// this one (which tables, with which requirements) and the cache's.
const reading_modules = ["client_tables", "table_cache"]

/// The tables `build` parses, or the saved form of them (`table_cache`) when the
/// client's files (the tables, and the text file the derived work-order rows are joined by),
/// the compiled code of the server and of `reading_modules`, and the packages' versions are the
/// ones it was saved for.
fn saved_as(
  name: String,
  directory directory: String,
  digest digest: String,
  build build: fn() -> store.Tables,
) -> store.Tables {
  table_cache.load(
    name:,
    in: directory,
    key: [
      digest,
      language_digest(),
      table_cache.code_digest(extra_modules: reading_modules),
      packages(),
    ],
    build:,
  )
}

/// The SHA-256 of the client's text file `en-US.bin`, as upper-case hex: a derived value is
/// joined by its texts, so a re-extracted text file must not keep a saved value.
fn language_digest() -> String {
  let assert Ok(bytes) = simplifile.read_bits(client_folder.language_path())
    as "the client's en-US.bin is missing or unreadable; run python3.13 -I scripts/setup/extract_tables.py"
  bit_array.base16_encode(crypto.hash(crypto.Sha256, bytes))
}

/// The package versions the code was built with (`manifest.toml`), part of the
/// key: a package's code is outside the digest of the server's own.
fn packages() -> String {
  let assert Ok(manifest) = simplifile.read("manifest.toml")
    as "manifest.toml is read from the project folder"
  manifest
}

/// The server's tables (`shared`) and the content tables the server's start adds to them.
pub fn with_content_tables() -> store.Tables {
  case server_table.load_content_tables(over: shared(), from: folder()) {
    Ok(tables) -> tables
    Error(error) ->
      panic as {
        "the content tables did not load from the client's files: "
        <> store.describe(error)
      }
  }
}

/// Every one of the client's 384 tables, for the tests that read a table no rule
/// of the server reads, such as the measure of the client's tables: the server's
/// own (`shared`) and the other 348 tables beside them. The other tables are
/// stored once, apart from `shared`'s, and each caller joins the two handles
/// (`store.merge`, a list of keys, no table copied), so no table is held twice
/// in the literal area (the server's 36 take 306 MiB, and a second copy of them filled the area).
/// The first caller reads, every later caller in any test process gets the same
/// tables. The digest (`store.digest`) is `shared`'s, which is
/// of every table file of the folder, so it is the same for any read of it.
pub fn every_table() -> store.Tables {
  store.merge(tables: shared(), more: the_other_tables())
}

/// The digest (`store.digest`) of a read of `entries` alone from the client's
/// folder, taken from a read of its own that is dropped at once: the digest is of
/// the folder's files, so it is `shared`'s whatever entries are read.
pub fn digest_of_a_read_of(entries entries: List(store.Entry)) -> String {
  case store.read(from: folder(), entries:, requirements: [], derivations: []) {
    Ok(tables) -> store.digest(tables)
    Error(error) ->
      panic as { "the client's tables did not read: " <> store.describe(error) }
  }
}

fn the_other_tables() -> store.Tables {
  database_support.once("client_other_tables", fn() {
    let server_files = list.map(server_table.entries(), store.file)
    let others =
      list.filter(table.entries(), fn(entry) {
        !list.contains(server_files, store.file(entry))
      })
    let digest = store.digest(shared())
    saved_as("other", directory: table_cache.directory(), digest:, build: fn() {
      case
        store.read(
          from: folder(),
          entries: others,
          requirements: [],
          derivations: [],
        )
      {
        Ok(tables) -> tables
        Error(error) ->
          panic as {
            "the client's 384 tables did not all load: "
            <> store.describe(error)
          }
      }
    })
    |> store.store_under
  })
}

/// The name of every Creature2 row that has one, by its id, as the client's text file
/// `en-US.bin` gives it. A missing or refused file stops the test naming it.
pub fn creature_names(tables tables: store.Tables) -> Dict(Int, String) {
  let assert Ok(names) =
    creature_names.names_in(
      file: client_folder.language_path(),
      ids: creature2.all(tables)
        |> list.map(fn(creature) {
          #(creature.id, creature.localized_text_id_name)
        })
        |> dict.from_list,
    )
    as "the client's en-US.bin is missing or refused; run python3.13 -I scripts/setup/extract_tables.py"
  names.named
}

/// Runs `body` with the path of the client's own text file `en-US.bin`; without the client
/// (`GENESIS_NO_CLIENT=1`) it runs with a file holding no texts, as no creature has a name then.
pub fn with_language_file(body body: fn(String) -> a) -> a {
  case present() {
    True -> body(client_folder.language_path())
    False -> language_file_support.with_no_texts(body)
  }
}
