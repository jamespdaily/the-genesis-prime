//// The table-load rule: every case of the two rules it merged (a test makes its keys with
//// `owned_key`; a test loads no real table again) is a row of one table, each planted once
//// in made-up files with the expectation its old test held. The last tests run the rule
//// over the repository's tests. Expected values are the rules': a term left in the VM's
//// literal area is room taken from every later test, and a run that holds too many copies
//// of the client's tables crashes the VM.

import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/source.{type SourceFile}
import code_rule/table_load_rule.{OwnedKeys, SharedTables}
import gleam/list
import tools/owned_test
import unitest

const some_path = "test/some_test.gleam"

fn module_at(path: String, lines: List(String)) -> SourceFile {
  planted.file(path:, lines: ["//// A planted test module.", ..lines])
}

fn test_module(lines: List(String)) -> SourceFile {
  module_at(some_path, lines)
}

/// One planted case: the rule's row, the files read, the `#(path, line)` of each breach the
/// rule reports, and why.
type Case {
  Case(
    rule: table_load_rule.Rule,
    files: List(SourceFile),
    expected: List(#(String, Int)),
    reason: String,
  )
}

fn in_file(lines: List(Int)) -> List(#(String, Int)) {
  list.map(lines, fn(line) { #(some_path, line) })
}

const stored_lines = [
  "import genesis_prime/data/table/loader/store as table_store",
  "fn keep(tables) { table_store.store_under(tables:) }",
]

const loading_lines = [
  "import genesis_prime/data/table/loader/store",
  "import gleam/erlang/reference",
  "fn load(folder, entry) {",
  "  store.load(under: reference.new(), from: folder, entries: [entry])",
  "}",
]

fn owned_key_cases() -> List(Case) {
  let exempt = [
    "test/data/table/owned_key_test.gleam",
    "test/root/table_loader/table_load_test.gleam",
    "test/support/owned_key.gleam",
  ]
  let shared = [
    "test/support/client_tables.gleam",
    "test/support/character_tables.gleam",
    "test/support/fixture_tables.gleam",
  ]
  [
    Case(
      OwnedKeys,
      [
        test_module([
          "import genesis_prime/data/table/loader/store",
          "import gleam/erlang/reference",
          "fn load(folder, entry) {",
          "  store.load(under: reference.new(), from: folder, entries: [entry])",
          "}",
        ]),
      ],
      in_file([5]),
      "the reference is made on line 5, for the load beside it",
    ),
    Case(
      OwnedKeys,
      [
        test_module([
          "import genesis_prime/data/table/loader/store as table_store",
          "fn put() {",
          "  let key = table_store.new_key()",
          "  table_store.put_content(key:, table: \"T\", id: 1, value: 1)",
          "}",
        ]),
      ],
      in_file([4]),
      "the key is made on line 4, for the content term written under it",
    ),
    Case(
      OwnedKeys,
      [
        test_module([
          "import genesis_prime/root/content/content",
          "import genesis_prime/data/table/loader/store",
          "fn load(tables, pool) {",
          "  content.load(tables:, pool:, key: store.new_key())",
          "}",
        ]),
      ],
      in_file([5]),
      "the content load writes terms under the key made on line 5",
    ),
    Case(
      OwnedKeys,
      [
        test_module([
          "import genesis_prime/root/content/spawn as content_spawn",
          "import genesis_prime/data/table/loader/store",
          "fn put(spawns) {",
          "  content_spawn.put_each(key: store.new_key(), worlds: [1], start: Nil, judge: spawns)",
          "}",
        ]),
      ],
      in_file([5]),
      "the spawn terms are written under the key made on line 5",
    ),
    Case(
      OwnedKeys,
      [
        test_module([
          "import genesis_prime/data/table/loader/store",
          "fn load(folder, entry) {",
          "  let assert Ok(tables) = store.read(from: folder, entries: [entry], requirements: [], derivations: [])",
          "  store.store_under(tables:)",
          "}",
        ]),
      ],
      in_file([5]),
      "the stored load is made on line 5, with no key a test owns",
    ),
    Case(
      OwnedKeys,
      list.map(exempt, module_at(_, stored_lines)),
      list.map(exempt, fn(path) { #(path, 3) }),
      "the modules exempt from the key rules are not exempt from the stored-load rule",
    ),
    Case(
      OwnedKeys,
      list.map(shared, module_at(_, stored_lines)),
      [],
      "the shared modules store the values every test shares for the run",
    ),
    Case(
      OwnedKeys,
      [
        test_module([
          "import genesis_prime/data/table/loader/store",
          "import support/owned_key",
          "fn put() {",
          "  store.put_content(key: owned_key.new_key(), table: \"T\", id: 1, value: 1)",
          "}",
        ]),
      ],
      [],
      "a key made with owned_key is not a breach",
    ),
    Case(
      OwnedKeys,
      [
        test_module([
          "import gleam/erlang/reference",
          "fn make() { reference.new() }",
        ]),
      ],
      [],
      "a module that loads nothing may make any reference",
    ),
    Case(
      OwnedKeys,
      list.map(shared, module_at(_, loading_lines)),
      [],
      "the modules that make the shared loads are not read for their keys",
    ),
  ]
}

fn shared_table_cases() -> List(Case) {
  [
    Case(
      SharedTables,
      [
        test_module([
          "import support/client_tables",
          "import genesis_prime/data/table/loader/store",
          "fn load(entry) {",
          "  store.load(under: key, from: client_tables.folder(), entries: [entry])",
          "}",
        ]),
      ],
      in_file([5]),
      "the load is on line 5, where the folder is passed to it",
    ),
    Case(
      SharedTables,
      [
        test_module([
          "import support/client_tables as real",
          "import genesis_prime/root/table_loader/table",
          "import genesis_prime/root/table_loader/server_table.{read}",
          "import genesis_prime/data/table/loader/store as table_store",
          "fn through_the_registry() { table.load(from: real.folder()) }",
          "fn through_an_unqualified_load() { read(from: real.folder()) }",
          "fn through_an_alias() { table_store.load_for_server(from: real.folder()) }",
        ]),
      ],
      in_file([6, 7, 8]),
      "a module's last segment, its alias and an unqualified import each name the load",
    ),
    Case(
      SharedTables,
      [
        test_module([
          "import support/client_tables.{folder}",
          "import genesis_prime/data/table/loader/store",
          "fn load() { store.load(from: folder()) }",
        ]),
      ],
      in_file([4]),
      "the unqualified folder is found",
    ),
    Case(
      SharedTables,
      [
        planted.file(path: "test/support/client_tables.gleam", lines: [
          "//// The planted shared load.",
          "import support/client_tables",
          "import genesis_prime/root/table_loader/table",
          "fn every_table() { table.load(from: client_tables.folder()) }",
        ]),
      ],
      [],
      "the one module allowed to load the client's real tables",
    ),
    Case(
      SharedTables,
      [
        test_module([
          "import support/fixture_tables",
          "import genesis_prime/data/table/loader/store",
          "fn load(entry) {",
          "  store.load(under: key, from: fixture_tables.folder, entries: [entry])",
          "}",
        ]),
      ],
      in_file([5]),
      "the fixture's folder is loaded only by test/support/fixture_tables.gleam",
    ),
    Case(
      SharedTables,
      [
        planted.file(path: "test/support/fixture_tables.gleam", lines: [
          "//// The planted fixture load.",
          "import support/fixture_tables",
          "import genesis_prime/root/table_loader/table",
          "fn shared() { table.load(from: fixture_tables.folder) }",
        ]),
      ],
      [],
      "the one module allowed to load the committed fixture",
    ),
    Case(
      SharedTables,
      [
        test_module([
          "import support/client_tables",
          "import genesis_prime/data/table/loader/store",
          "fn run_the_tool() { table_rows.run(folder: client_tables.folder()) }",
          "fn load_planted(folder) { store.load(from: folder) }",
        ]),
      ],
      [],
      "the folder goes to a tool that reads bytes, and a planted folder goes to the load: no real table enters persistent terms",
    ),
    Case(
      SharedTables,
      [
        test_module([
          "import support/client_tables",
          "import genesis_prime/data/table/loader/store",
          "fn folder_of_the_run() { client_tables.folder() }",
          "fn planted_load(folder) { store.load(from: folder) }",
        ]),
      ],
      [],
      "the folder is named in one function and a load is made in another that never receives it",
    ),
    Case(
      SharedTables,
      [
        test_module([
          "import support/client_tables",
          "import genesis_prime/data/table/loader/store",
          "fn real() { client_tables.folder() }",
          "fn load_real(entry) {",
          "  store.load(from: real(), entries: [entry])",
          "}",
        ]),
      ],
      in_file([6]),
      "the folder reaches the load through a helper of the module, on line 6",
    ),
    Case(
      SharedTables,
      [
        test_module([
          "import support/client_tables",
          "import genesis_prime/data/table/loader/store",
          "fn load_from(folder) {",
          "  store.load(from: folder)",
          "}",
          "fn real_tables() {",
          "  load_from(client_tables.folder())",
          "}",
        ]),
      ],
      in_file([8]),
      "the call that gives the helper the client's folder is on line 8",
    ),
    Case(
      SharedTables,
      [
        test_module([
          "import genesis_prime/data/table/loader/store",
          "fn load_from(folder) { store.load(from: folder) }",
          "fn planted(folder) { load_from(folder) }",
        ]),
      ],
      [],
      "a helper that loads from its parameter given a planted folder is not a breach",
    ),
    Case(
      SharedTables,
      [
        test_module([
          "import support/client_tables",
          "import genesis_prime/data/table/loader/store",
          "fn load_real() { store.load(from: client_tables.folder()) }",
          "fn a_test() { load_real() }",
        ]),
      ],
      in_file([4]),
      "the test that calls the breaching helper is not a second breach",
    ),
    Case(
      SharedTables,
      [
        test_module([
          "import genesis_prime",
          "fn tables() { genesis_prime.load_tables() }",
        ]),
      ],
      in_file([3]),
      "genesis_prime.load_tables loads the server's tables from GENESIS_TABLE_DIR, the folder of the client's real tables",
    ),
    Case(
      SharedTables,
      [
        test_module([
          "import support/client_tables",
          "import genesis_prime/root/table_loader/server_table",
          "fn more(tables) {",
          "  server_table.load_content_tables(over: tables, from: client_tables.folder())",
          "}",
        ]),
      ],
      in_file([5]),
      "load_content_tables reads the content-only tables from the folder it is given, the client's real one",
    ),
    Case(
      SharedTables,
      [
        test_module([
          "import genesis_prime",
          "fn content(tables) { genesis_prime.load_content(tables:) }",
        ]),
      ],
      in_file([3]),
      "genesis_prime.load_content loads the content-only tables from GENESIS_TABLE_DIR, the folder of the client's real tables",
    ),
  ]
}

pub fn a_merged_rule_refuses_every_breach_its_old_rules_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  list.each(list.append(owned_key_cases(), shared_table_cases()), fn(row) {
    let found = table_load_rule.breaches(rule: row.rule, files: row.files)
    assert list.map(found, fn(breach) { #(breach.path, breach.line) })
      == row.expected
      as row.reason
  })
}

pub fn no_test_makes_a_key_for_its_loads_without_owned_key_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  rule_report.check_rows(rule: "table_load_rule", rows: [
    #(
      "owned_keys",
      table_load_rule.breaches(
        rule: OwnedKeys,
        files: repository.sources(under: ["test"]),
      ),
    ),
  ])
}

pub fn no_test_loads_the_clients_tables_outside_the_shared_load_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  rule_report.check_rows(rule: "table_load_rule", rows: [
    #(
      "shared_tables",
      table_load_rule.breaches(
        rule: SharedTables,
        files: repository.sources(under: ["test"]),
      ),
    ),
  ])
}
