//// The text of the generated `genesis_prime/root/table_loader/table` module: one entry per
//// generated table module, in file-name order, and the read of all of them
//// (the coverage tool's and the tests'; the server loads its own list).

import gleam/list
import gleam/string
import tools/table_generator/difference

/// The module `genesis_prime/root/table_loader/table` for the table modules named, each by its
/// module name (`creature2`), in the order given.
pub fn render(modules modules: List(String)) -> String {
  let imports =
    modules
    |> list.map(fn(module) { "import genesis_prime/data/table/" <> module })
    |> list.append([
      "import genesis_prime/root/table_loader/derivation",
      "import genesis_prime/root/table_loader/requirement",
      "import genesis_prime/data/table/loader/store",
    ])
    |> list.sort(string.compare)
  let entries =
    list.map(modules, fn(module) { "    " <> module <> ".entry()," })
  string.join(
    [
      difference.generated_marker <> ".",
      "//// Every game table of the client, loaded together: one entry per table file",
      "//// and the load that reads them all.",
      "",
      string.join(imports, "\n"),
      "",
      "/// The entry of every table in the client, in file-name order.",
      "pub fn entries() -> List(store.Entry) {",
      "  [",
      string.join(entries, "\n"),
      "  ]",
      "}",
      "",
      "/// Reads every table from the folder that holds the client's extracted `.tbl`",
      "/// files on the caller's heap, checking each against its generated schema and",
      "/// the rows the server requires, and builds the values the server derives from",
      "/// them. The server itself loads only the tables its rules read",
      "/// (`genesis_prime/root/table_loader/server_table`).",
      "pub fn read(",
      "  from folder: String,",
      ") -> Result(store.Tables, store.LoadError) {",
      "  store.read(",
      "    from: folder,",
      "    entries: entries(),",
      "    requirements: requirement.all(),",
      "    derivations: derivation.all(),",
      "  )",
      "}",
      "",
    ],
    "\n",
  )
}
