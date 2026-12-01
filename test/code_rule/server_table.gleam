//// The server's table list: the tables the server loads are the tables its
//// rules read. The list is the generated table modules whose `entry()`
//// `genesis_prime/root/table_loader/server_table` calls; a table is read by a
//// module of `src/` outside `genesis_prime/data/table/` that imports its module,
//// and a type-only import counts as a read, so it only loads an extra table.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import gleam/list
import gleam/option
import gleam/set
import gleam/string

/// The path of the module that lists the server's tables.
pub const list_path = "src/genesis_prime/root/table_loader/server_table.gleam"

/// The path of the generated module that imports every table module of the
/// client.
pub const registry_path = "src/genesis_prime/root/table_loader/table.gleam"

const table_folder = "genesis_prime/data/table/"

/// The folders of the table loader's modules, which hold the list and the readers of the tables.
const loader_folders = [
  "src/genesis_prime/data/table/loader/",
  "src/genesis_prime/root/table_loader/",
]

/// Each import of a table module in `src/` outside `genesis_prime/data/table/`
/// whose table the list does not hold, and each table the list holds that no
/// such module imports. A table module is one the registry imports, outside
/// the loader's folder. The registry and the list are among `files`; when
/// either is missing, the breach says so.
pub fn breaches(files files: List(SourceFile)) -> List(Breach) {
  case find(files, registry_path), find(files, list_path) {
    Ok(registry), Ok(listing) -> {
      let tables = set.from_list(table_modules(registry))
      let listed = set.from_list(called_entries(listing))
      let reads = reads(files:, tables:)
      let unlisted =
        list.filter_map(reads, fn(read) {
          case set.contains(listed, read.module) {
            True -> Error(Nil)
            False ->
              Ok(Breach(
                path: read.path,
                line: read.line,
                rule: "a module reads the table "
                  <> read.module
                  <> ", which the server's table list does not hold",
              ))
          }
        })
      let read_modules =
        set.from_list(list.map(reads, fn(read) { read.module }))
      let unread =
        set.to_list(listed)
        |> list.sort(string.compare)
        |> list.filter(fn(module) { !set.contains(read_modules, module) })
        |> list.map(fn(module) {
          Breach(
            path: list_path,
            line: 1,
            rule: "the server's table list holds the table "
              <> module
              <> ", which no module outside the table folder reads",
          )
        })
      list.append(unlisted, unread)
    }
    Error(Nil), _ -> [not_found(registry_path)]
    Ok(_), Error(Nil) -> [not_found(list_path)]
  }
}

fn find(files: List(SourceFile), path: String) -> Result(SourceFile, Nil) {
  list.find(files, fn(file) { file.path == path })
}

fn not_found(path: String) -> Breach {
  Breach(path:, line: 1, rule: "the file is not among the sources")
}

/// The table modules a file imports, as written in its imports: everything
/// under `genesis_prime/data/table/` outside the loader's folder.
fn table_modules(file: SourceFile) -> List(String) {
  list.filter(syntax.imported_modules(file), is_table_module)
}

fn is_table_module(module: String) -> Bool {
  string.starts_with(module, table_folder)
  && !string.starts_with(module, table_folder <> "loader/")
}

/// The table modules whose `entry()` the file calls, each through the name its
/// import gives the module (`syntax.import_name`).
fn called_entries(file: SourceFile) -> List(String) {
  let parsed = syntax.parse(file)
  let called =
    list.filter_map(syntax.references(parsed), fn(reference) {
      case reference {
        syntax.Qualified(qualifier:, name: "entry", ..) -> Ok(qualifier)
        syntax.Qualified(..) | syntax.Unqualified(..) -> Error(Nil)
      }
    })
  list.filter_map(parsed.imports, fn(definition) {
    let import_ = definition.definition
    let name = syntax.import_name(import_)
    case
      is_table_module(import_.module)
      && option.map(name, list.contains(called, _)) == option.Some(True)
    {
      True -> Ok(import_.module)
      False -> Error(Nil)
    }
  })
}

type Read {
  Read(path: String, line: Int, module: String)
}

/// Every import of a table module by a file of `src/` outside the table
/// folder and the registry.
fn reads(
  files files: List(SourceFile),
  tables tables: set.Set(String),
) -> List(Read) {
  files
  |> list.filter(fn(file) {
    string.starts_with(file.path, "src/")
    && !string.starts_with(file.path, "src/" <> table_folder)
    && !list.any(loader_folders, string.starts_with(file.path, _))
    && file.path != registry_path
  })
  |> list.flat_map(fn(file) {
    list.filter_map(syntax.parse(file).imports, fn(definition) {
      let import_ = definition.definition
      case set.contains(tables, import_.module) {
        False -> Error(Nil)
        True ->
          Ok(Read(
            path: file.path,
            line: syntax.line_of(file.text, import_.location.start),
            module: import_.module,
          ))
      }
    })
  })
}
