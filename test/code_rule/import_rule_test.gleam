//// The import and build rule: every hand-written module of `src` has one row in the
//// levels table, and a module of an enforced level imports no level its row
//// of the matrix forbids, except the imports the list allows, which can only
//// shrink. The cases are planted; the real-tree tests run the rule over the
//// real `src/`, the real table and the real list.

import code_rule/import_rule.{
  type Level, Allowed, Character, Data, Link, Map, Platform, Root, Row, Shared,
  Unit,
}
import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/source.{type SourceFile}
import genesis_prime/game/routing
import gleam/int
import gleam/list
import gleam/string
import owned_test
import simplifile
import unitest

/// A planted module of `src` with the named imports, one to a line from
/// line 1.
fn module_file(name: String, imports: List(String)) -> SourceFile {
  planted.file(
    "src/" <> name <> ".gleam",
    list.map(imports, fn(module) { "import " <> module }),
  )
}

/// The planted rows of the modules, in order, one to a line from line 1.
fn rows(modules: List(#(String, Level))) -> List(import_rule.Row) {
  list.index_map(modules, fn(module, index) {
    Row(module: module.0, level: module.1, line: index + 1)
  })
}

/// Whether the text's first line starts with one of the markers the
/// levels rule names, read here without the rule's own function.
fn marked_generated(text: String) -> Bool {
  let assert [first, ..] = string.split(text, "\n")
  list.any(import_rule.generated_markers, string.starts_with(first, _))
}

pub fn every_hand_written_module_is_in_the_levels_table_once_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let files = repository.sources(under: ["src"])
  let table = import_rule.parse_rows(source.read(import_rule.list_path))
  let breaches = import_rule.table_breaches(files:, rows: table)
  assert breaches == []
    as {
      int.to_string(list.length(breaches))
      <> " breaches, the first: "
      <> string.inspect(list.first(breaches))
    }
  let tree_modules =
    files
    |> list.filter(fn(file) { !marked_generated(file.text) })
    |> list.map(fn(file) {
      file.path
      |> string.remove_prefix("src/")
      |> string.remove_suffix(".gleam")
    })
    |> list.sort(string.compare)
  assert list.map(table, fn(row) { row.module }) == tree_modules
    as "the table's modules differ from the files of src"
  // The modules the map level reads from the unit and character levels are shared
  // vocabulary, and the two table readers only the map and the root read are map.
  list.each(
    [
      #(Shared, shared_by_the_map_split),
      #(Map, [
        "genesis_prime/map/message",
        "genesis_prime/world_map/creature_columns",
        "genesis_prime/world_map/creature_faction",
      ]),
    ],
    fn(expected) {
      list.each(expected.1, fn(module) {
        assert import_rule.level_of(rows: table, module:) == Ok(expected.0)
          as { module <> " has the level " <> import_rule.name(expected.0) }
      })
    },
  )
}

/// The 16 modules the map level's types come from, now under `shared/`.
const shared_by_the_map_split = [
  "genesis_prime/shared/activate", "genesis_prime/shared/chat_channel",
  "genesis_prime/shared/chat_tell", "genesis_prime/shared/creature_attack",
  "genesis_prime/shared/creature_auto_attack",
  "genesis_prime/shared/creature_guard_spells",
  "genesis_prime/shared/creature_kind", "genesis_prime/shared/creature_special",
  "genesis_prime/shared/creature_turn",
  "genesis_prime/shared/creature_unit_type",
  "genesis_prime/shared/objective_link", "genesis_prime/shared/player_unit",
  "genesis_prime/shared/strike_tell", "genesis_prime/shared/target_info",
  "genesis_prime/shared/unit_casts", "genesis_prime/shared/unit_news",
]

pub fn a_levels_table_row_for_a_deleted_module_fails_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let present = module_file("genesis_prime/present", [])
  let breaches =
    import_rule.table_breaches(
      files: [present],
      rows: rows([
        #("genesis_prime/gone", Data),
        #("genesis_prime/present", Data),
      ]),
    )
  assert planted.lines(breaches) == [1]
  assert list.all(breaches, fn(breach) { breach.path == import_rule.list_path })
    as "the breach is at the table"
}

pub fn an_unlisted_module_and_a_repeated_or_disordered_row_fail_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let first = module_file("genesis_prime/a", [])
  let second = module_file("genesis_prime/b", [])
  list.each(
    [
      #(
        [first, second],
        [#("genesis_prime/a", Data)],
        [1],
        "a module with no row",
      ),
      #(
        [first],
        [#("genesis_prime/a", Data), #("genesis_prime/a", Data)],
        [2],
        "a repeated row",
      ),
      #(
        [first, second],
        [#("genesis_prime/b", Data), #("genesis_prime/a", Data)],
        [2],
        "a row out of order",
      ),
      #(
        [first, second],
        [#("genesis_prime/a", Data), #("genesis_prime/b", Data)],
        [],
        "in order, one row each",
      ),
    ],
    fn(row) {
      let #(files, table, expected, reason) = row
      assert planted.lines(import_rule.table_breaches(files:, rows: rows(table)))
        == expected
        as reason
    },
  )
}

pub fn a_module_importing_a_level_the_matrix_forbids_fails_when_that_level_is_enforced_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let table =
    rows([
      #("genesis_prime/reader", Data),
      #("genesis_prime/runner", Platform),
      #("genesis_prime/rules", Shared),
      #("genesis_prime/server", Platform),
      #("genesis_prime/tracker", Character),
    ])
  list.each(
    [
      #(
        module_file("genesis_prime/reader", [
          "gleam/list", "genesis_prime/server",
        ]),
        [2],
        "a data module imports a platform module",
      ),
      #(
        module_file("genesis_prime/runner", [
          "genesis_prime/server", "genesis_prime/rules",
        ]),
        [2],
        "a platform module imports a shared module",
      ),
      #(
        module_file("genesis_prime/runner", [
          "genesis_prime/reader", "genesis_prime/server",
        ]),
        [],
        "a platform module imports data and platform",
      ),
      #(
        module_file("genesis_prime/rules", [
          "genesis_prime/reader", "genesis_prime/tracker",
        ]),
        [2],
        "a shared module imports a character module",
      ),
    ],
    fn(row) {
      let #(file, expected, reason) = row
      let breaches =
        import_rule.import_breaches(
          files: [file],
          rows: table,
          enforced: import_rule.enforced,
          allowed: [],
        )
      assert planted.lines(breaches) == expected as reason
      assert list.all(breaches, fn(breach) { breach.path == file.path })
        as { reason <> ": the breach is at the importing file" }
    },
  )
}

pub fn a_level_that_is_not_enforced_reports_no_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let table =
    rows([
      #("genesis_prime/body", Unit),
      #("genesis_prime/ground", Map),
      #("genesis_prime/reader", Data),
      #("genesis_prime/server", Platform),
    ])
  let reader = module_file("genesis_prime/reader", ["genesis_prime/server"])
  let body = module_file("genesis_prime/body", ["genesis_prime/ground"])
  assert planted.lines(
      import_rule.import_breaches(
        files: [reader],
        rows: table,
        enforced: [Platform],
        allowed: [],
      ),
    )
    == []
    as "data is not enforced"
  assert planted.lines(
      import_rule.import_breaches(
        files: [body],
        rows: table,
        enforced: [Data, Platform],
        allowed: [],
      ),
    )
    == []
    as "unit is not enforced, and a unit module may not import a map module"
  assert planted.lines(
      import_rule.import_breaches(
        files: [body],
        rows: table,
        enforced: [Unit],
        allowed: [],
      ),
    )
    == [1]
    as "the same import breaks once unit is enforced"
}

pub fn a_level_may_import_only_the_message_modules_of_the_levels_it_talks_to_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let table =
    rows([
      #("genesis_prime/link/rule", Link),
      #("genesis_prime/character/rule", Character),
      #("genesis_prime/character/message", Character),
      #("genesis_prime/character/state", Character),
      #("genesis_prime/unit/message", Unit),
      #("genesis_prime/map/rule", Map),
    ])
  list.each(
    [
      #(
        "genesis_prime/link/rule",
        "genesis_prime/character/message",
        [],
        "link to character message",
      ),
      #(
        "genesis_prime/link/rule",
        "genesis_prime/character/state",
        [1],
        "link to character state",
      ),
      #(
        "genesis_prime/character/rule",
        "genesis_prime/unit/message",
        [],
        "character to unit message",
      ),
      #(
        "genesis_prime/character/rule",
        "genesis_prime/character/state",
        [],
        "a level's own module",
      ),
      #(
        "genesis_prime/map/rule",
        "genesis_prime/character/message",
        [1],
        "map to character message",
      ),
    ],
    fn(row) {
      let #(from, to, expected, reason) = row
      assert planted.lines(
          import_rule.import_breaches(
            files: [module_file(from, [to])],
            rows: table,
            enforced: import_rule.all_levels(),
            allowed: [],
          ),
        )
        == expected
        as reason
    },
  )
  assert list.all(import_rule.all_levels(), fn(each) {
    list.all(import_rule.contract(each), string.starts_with(_, "genesis_prime/"))
  })
    as "a contract module is named in full"
}

pub fn an_import_is_read_from_a_planted_module_with_aliases_and_a_type_list_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file("src/planted.gleam", [
      "//// A module.", "import a/b.{type C} as d", "import gleam/list",
      "import e/f.{g}",
    ])
  assert import_rule.imports_of(file:)
    == [#(2, "a/b"), #(3, "gleam/list"), #(4, "e/f")]
}

/// The lines of this module's doc comment that start with `prefix`, with the
/// `//// ` and the prefix removed.
fn doc_lines(prefix: String) -> List(String) {
  source.read("test/code_rule/import_rule.gleam")
  |> string.split("\n")
  |> list.filter_map(fn(line) {
    case string.starts_with(line, "//// " <> prefix) {
      True -> Ok(string.remove_prefix(line, "//// " <> prefix))
      False -> Error(Nil)
    }
  })
}

fn words(text: String) -> List(String) {
  text |> string.split(" ") |> list.filter(fn(word) { word != "" })
}

pub fn the_enforced_set_equals_the_levels_the_doc_names_as_enforced_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let assert [named] = doc_lines("Enforced levels:")
    as "the doc names the enforced levels on one line"
  assert list.sort(words(named), string.compare)
    == list.sort(
      list.map(import_rule.enforced, import_rule.name),
      string.compare,
    )
  assert list.contains(words(named), "map") as "the doc names map as enforced"
}

pub fn the_levels_diagram_and_the_matrix_agree_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let diagram = doc_lines("level ")
  assert list.length(diagram) == list.length(import_rule.all_levels())
    as "the diagram has one line for each level"
  list.each(import_rule.all_levels(), fn(each) {
    let assert Ok(line) =
      list.find(diagram, fn(line) {
        string.starts_with(line, import_rule.name(each) <> " ")
      })
      as { "the diagram has no line for " <> import_rule.name(each) }
    let assert [imports, messages] =
      line
      |> string.remove_prefix(import_rule.name(each))
      |> string.split(" messages of")
      as { "the diagram line of " <> import_rule.name(each) <> " is malformed" }
    let names = fn(levels) {
      list.sort(list.map(levels, import_rule.name), string.compare)
    }
    let assert ["imports", ..imported] = words(imports)
      as {
        "the diagram line of "
        <> import_rule.name(each)
        <> " does not say imports"
      }
    assert list.sort(imported, string.compare)
      == names(import_rule.imported_levels(each))
      as { import_rule.name(each) <> " imports" }
    assert list.sort(words(messages), string.compare)
      == names(import_rule.message_levels(each))
      as { import_rule.name(each) <> " messages" }
  })
  // A message module a level's contract names, when the tree has it, has that level's row.
  let table = import_rule.parse_rows(source.read(import_rule.list_path))
  list.each(import_rule.all_levels(), fn(each) {
    list.each(import_rule.contract(each), fn(module) {
      case simplifile.is_file("src/" <> module <> ".gleam") {
        Ok(True) -> {
          assert import_rule.level_of(rows: table, module:) == Ok(each)
            as {
              module <> " is a message module of " <> import_rule.name(each)
            }
          Nil
        }
        _ -> Nil
      }
    })
  })
}

pub fn the_real_tree_imports_no_level_its_matrix_row_forbids_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  assert import_rule.enforced == [Data, Platform, Shared, Map]
    as "data, platform, shared and map are enforced"
  assert list.map(
      import_rule.parse_allowed(source.read(import_rule.allowed_path)),
      fn(allowed) { allowed.importer },
    )
    == [
      "genesis_prime/login/auth_connection",
      "genesis_prime/login/sts_connection",
    ]
    as "the list of allowed imports holds only the two login rows"
  let breaches =
    import_rule.import_breaches(
      files: repository.sources(under: ["src"]),
      rows: import_rule.parse_rows(source.read(import_rule.list_path)),
      enforced: import_rule.enforced,
      allowed: import_rule.parse_allowed(source.read(import_rule.allowed_path)),
    )
  assert breaches == []
    as {
      int.to_string(list.length(breaches))
      <> " breaches, the first: "
      <> string.inspect(list.first(breaches))
    }
}

pub fn a_listed_forbidden_import_passes_and_an_unlisted_one_fails_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let table =
    rows([
      #("genesis_prime/reader", Data),
      #("genesis_prime/rules", Shared),
      #("genesis_prime/vocabulary", Shared),
    ])
  let reader =
    module_file("genesis_prime/reader", [
      "genesis_prime/rules", "genesis_prime/vocabulary",
    ])
  list.each(
    [
      #([], [1, 2], "nothing is listed, so both imports fail"),
      #(
        [Allowed("genesis_prime/reader", "genesis_prime/rules", 1)],
        [2],
        "the listed import passes and the other fails",
      ),
      #(
        [
          Allowed("genesis_prime/reader", "genesis_prime/rules", 1),
          Allowed("genesis_prime/reader", "genesis_prime/vocabulary", 2),
        ],
        [],
        "both imports are listed",
      ),
    ],
    fn(row) {
      let #(allowed, expected, reason) = row
      assert planted.lines(import_rule.import_breaches(
          files: [reader],
          rows: table,
          enforced: [Data],
          allowed:,
        ))
        == expected
        as reason
    },
  )
}

pub fn a_listed_import_that_is_gone_or_allowed_by_the_matrix_fails_at_its_row_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let table =
    rows([
      #("genesis_prime/reader", Data),
      #("genesis_prime/rules", Shared),
      #("genesis_prime/tables", Data),
    ])
  list.each(
    [
      #(
        module_file("genesis_prime/reader", []),
        Allowed("genesis_prime/reader", "genesis_prime/rules", 7),
        "the import is gone",
      ),
      #(
        module_file("genesis_prime/reader", ["genesis_prime/tables"]),
        Allowed("genesis_prime/reader", "genesis_prime/tables", 7),
        "the matrix allows the import",
      ),
    ],
    fn(row) {
      let #(file, allowed, reason) = row
      let breaches =
        import_rule.import_breaches(
          files: [file],
          rows: table,
          enforced: [Data],
          allowed: [allowed],
        )
      assert planted.lines(breaches) == [7] as reason
      assert list.all(breaches, fn(breach) {
        breach.path == import_rule.allowed_path
      })
        as { reason <> ": the breach is at the list" }
    },
  )
}

pub fn a_list_row_out_of_order_or_repeated_fails_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let table =
    rows([
      #("genesis_prime/a", Data),
      #("genesis_prime/b", Shared),
      #("genesis_prime/c", Shared),
    ])
  let file =
    module_file("genesis_prime/a", ["genesis_prime/b", "genesis_prime/c"])
  assert planted.lines(
      import_rule.import_breaches(
        files: [file],
        rows: table,
        enforced: [Data],
        allowed: [
          Allowed("genesis_prime/a", "genesis_prime/c", 1),
          Allowed("genesis_prime/a", "genesis_prime/b", 2),
        ],
      ),
    )
    == [2]
    as "a row out of order"
}

pub fn a_module_of_another_level_importing_a_root_module_fails_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let table =
    rows([
      #("genesis_prime/body", Unit),
      #("genesis_prime/composer", Root),
      #("genesis_prime/loader", Root),
    ])
  list.each(
    [
      #(
        module_file("genesis_prime/body", [
          "gleam/list",
          "genesis_prime/composer",
        ]),
        [2],
        "a unit module, a level that is not enforced, imports a root module",
      ),
      #(
        module_file("genesis_prime/composer", ["genesis_prime/loader"]),
        [],
        "a root module imports a root module",
      ),
    ],
    fn(row) {
      let #(file, expected, reason) = row
      let breaches = import_rule.root_breaches(files: [file], rows: table)
      assert planted.lines(breaches) == expected as reason
      assert list.all(breaches, fn(breach) { breach.path == file.path })
        as { reason <> ": the breach is at the importing file" }
    },
  )
}

pub fn no_module_of_the_real_tree_outside_root_imports_a_root_module_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let breaches =
    import_rule.root_breaches(
      files: repository.sources(under: ["src"]),
      rows: import_rule.parse_rows(source.read(import_rule.list_path)),
    )
  assert breaches == []
    as {
      int.to_string(list.length(breaches))
      <> " breaches, the first: "
      <> string.inspect(list.first(breaches))
    }
}

pub fn a_hand_written_module_under_message_or_table_needs_a_row_and_a_generated_one_does_not_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let hand_written =
    planted.file("src/genesis_prime/message/bit_stream.gleam", [
      "//// How a message body is written.",
    ])
  let generated =
    planted.file("src/genesis_prime/message/ping.gleam", [
      "//// Generated by gleam run -m genesis_prime/message_generator.",
    ])
  let queries =
    planted.file("src/genesis_prime/content/sql.gleam", [
      "//// This module contains the code to run the sql queries defined in",
    ])
  let loader =
    planted.file("src/genesis_prime/table/loader/store.gleam", [
      "//// A loader.",
    ])
  list.each(
    [
      #(hand_written, [1], "a hand-written module under message"),
      #(loader, [1], "a hand-written module under table"),
      #(generated, [], "a generated message module"),
      #(queries, [], "a squirrel query module"),
    ],
    fn(row) {
      let #(file, expected, reason) = row
      assert planted.lines(import_rule.table_breaches(files: [file], rows: []))
        == expected
        as reason
    },
  )
}

pub fn the_list_of_allowed_imports_reads_its_rows_by_line_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  assert import_rule.parse_allowed("a/x b/y\n\nc/z d/w\n")
    == [Allowed("a/x", "b/y", 1), Allowed("c/z", "d/w", 3)]
}

pub fn a_module_is_under_shared_exactly_when_its_row_says_shared_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  list.each(
    [
      #(
        "genesis_prime/game/misplaced",
        Shared,
        [#(import_rule.list_path, 1)],
        "a shared row for a module outside shared/ fails at the row",
      ),
      #(
        "genesis_prime/game/unit_rule",
        Unit,
        [],
        "a unit module outside shared/ passes",
      ),
      #(
        "genesis_prime/shared/other_level",
        Unit,
        [#("src/genesis_prime/shared/other_level.gleam", 1)],
        "a module under shared/ with another level's row fails at its file",
      ),
      #(
        "genesis_prime/shared/vocabulary",
        Shared,
        [],
        "a module under shared/ with a shared row passes",
      ),
    ],
    fn(row) {
      let #(module, module_level, expected, reason) = row
      assert import_rule.shared_folder_breaches(
          files: [module_file(module, [])],
          rows: rows([#(module, module_level)]),
        )
        |> list.map(fn(breach) { #(breach.path, breach.line) })
        == expected
        as reason
    },
  )
  let files = repository.sources(under: ["src"])
  let real = import_rule.parse_rows(source.read(import_rule.list_path))
  let breaches = import_rule.shared_folder_breaches(files:, rows: real)
  assert breaches == []
    as {
      int.to_string(list.length(breaches))
      <> " breaches, the first: "
      <> string.inspect(list.first(breaches))
    }
  let under_folder =
    files
    |> list.map(fn(file) {
      string.remove_prefix(file.path, "src/")
      |> string.remove_suffix(".gleam")
    })
    |> list.filter(string.starts_with(_, "genesis_prime/shared/"))
    |> list.sort(string.compare)
  let shared_rows =
    real
    |> list.filter(fn(row) { row.level == Shared })
    |> list.map(fn(row) { row.module })
    |> list.sort(string.compare)
  assert shared_rows == under_folder
    as "the tree's shared/ folder and the table's shared rows differ"
}

// ── The rows of the build rule ──────────────────────────────────────────────

/// What a row is expected to report: the lines, or the lines with the breach's text.
type Expected {
  Lines(List(Int))
  Texts(List(#(Int, String)))
}

/// One planted case: the rule's row, the file read, what it reports and why.
type Case {
  Case(
    rule: import_rule.Rule,
    file: SourceFile,
    expected: Expected,
    reason: String,
  )
}

fn game_file(lines: List(String)) -> SourceFile {
  planted.file("src/genesis_prime/game/planted.gleam", lines)
}

fn importing_the_log(module: String) -> SourceFile {
  planted.file("src/" <> module <> ".gleam", [
    "//// A planted module.", "import genesis_prime/game/quest_log",
    "import gleam/list",
  ])
}

fn quest_log_rows() -> List(import_rule.Row) {
  rows([
    #("planted/character", Character),
    #("planted/link", Link),
    #("planted/map", Map),
    #("planted/shared", Shared),
    #("planted/unit", Unit),
  ])
}

fn calling_the_view(
  path: String,
  import_line: String,
  call: String,
) -> SourceFile {
  planted.file("src/" <> path <> ".gleam", [
    "//// A planted module.",
    import_line,
    "pub fn view() {",
    "  " <> call,
    "}",
  ])
}

fn unit_facts_case(
  lines: List(String),
  rows: List(#(routing.Owner, List(routing.Fact))),
  expected: List(#(Int, String)),
  reason: String,
) -> Case {
  Case(
    import_rule.UnitFacts(feature: "planted", rows:),
    game_file(lines),
    Texts(expected),
    reason,
  )
}

fn decode_case(
  lines: List(String),
  enforced: List(routing.Owner),
  owner: routing.Owner,
  expected: List(Int),
  reason: String,
) -> Case {
  Case(
    import_rule.NoDecode(owner:, enforced:),
    game_file(lines),
    Lines(expected),
    reason,
  )
}

fn message_module_case(
  lines: List(String),
  types: List(String),
  expected: List(#(Int, String)),
  reason: String,
) -> Case {
  Case(
    import_rule.MessageModule(types:),
    planted.file("src/planted/message.gleam", lines),
    Texts(expected),
    reason,
  )
}

fn build_cases() -> List(Case) {
  let a_take = [
    "pub fn take(body body: BitArray, life life: Life) -> Int {", "  1", "}",
  ]
  let facts_take = fn(body) {
    ["pub fn take(facts facts: Facts) -> Int {", body, "}"]
  }
  let decoding = fn(import_line, call) {
    [import_line, "", "pub fn take(body: BitArray) {", call, "}"]
  }
  [
    message_module_case(
      ["type Inbox {", "  Ping", "}"],
      ["Inbox"],
      [],
      "a module of types passes",
    ),
    message_module_case(
      [
        "type Inbox {", "  Ping", "}", "", "fn count(state: Int) -> Int {",
        "  state", "}",
      ],
      ["Inbox"],
      [#(5, "a message module holds no function, and count is one")],
      "a private function that reads a state fails at its line",
    ),
    message_module_case(
      [
        "pub type Inbox {", "  Ping", "}", "",
        "pub fn peek(state: Inbox) -> Inbox {", "  state", "}",
      ],
      ["Inbox"],
      [#(5, "a message module holds no function, and peek is one")],
      "a public function fails at its line",
    ),
    message_module_case(
      ["type Inbox {", "  Ping", "}"],
      ["Inbox", "Outbox"],
      [#(1, "the message module defines no type Outbox")],
      "a type the module is meant to hold and lacks fails at line 1",
    ),
    Case(
      import_rule.UnitRef,
      planted.file("src/genesis_prime/planted.gleam", [
        "pub type Naming {", "  Naming(unit: UnitRef)", "}",
      ]),
      Lines([2]),
      "a file that names UnitRef is found at its line",
    ),
    Case(
      import_rule.QuestLogImport(rows: quest_log_rows()),
      importing_the_log("planted/unit"),
      Lines([2]),
      "a unit module imports the quest log",
    ),
    Case(
      import_rule.QuestLogImport(rows: quest_log_rows()),
      importing_the_log("planted/map"),
      Lines([2]),
      "a map module imports the quest log",
    ),
    Case(
      import_rule.QuestLogImport(rows: quest_log_rows()),
      importing_the_log("planted/shared"),
      Lines([2]),
      "a shared module imports the quest log",
    ),
    Case(
      import_rule.QuestLogImport(rows: quest_log_rows()),
      importing_the_log("planted/character"),
      Lines([]),
      "a character module may import it",
    ),
    Case(
      import_rule.QuestLogImport(rows: quest_log_rows()),
      importing_the_log("planted/link"),
      Lines([]),
      "a link module, which holds the log, may import it",
    ),
    Case(
      import_rule.QuestViewBuilder,
      calling_the_view(
        "planted/character",
        "import genesis_prime/shared/quest_view",
        "quest_view.of(entries: dict.new())",
      ),
      Lines([4]),
      "a call through the module's name",
    ),
    Case(
      import_rule.QuestViewBuilder,
      calling_the_view(
        "planted/aliased",
        "import genesis_prime/shared/quest_view as snapshot",
        "snapshot.of(entries: dict.new())",
      ),
      Lines([4]),
      "a call through an alias",
    ),
    Case(
      import_rule.QuestViewBuilder,
      calling_the_view(
        "planted/unqualified",
        "import genesis_prime/shared/quest_view.{of}",
        "of(entries: dict.new())",
      ),
      Lines([4]),
      "a call of an unqualified import",
    ),
    Case(
      import_rule.QuestViewBuilder,
      calling_the_view(
        "genesis_prime/game/quest_log",
        "import genesis_prime/shared/quest_view",
        "quest_view.of(entries: dict.new())",
      ),
      Lines([]),
      "the quest log builds its view",
    ),
    Case(
      import_rule.QuestViewBuilder,
      calling_the_view(
        "planted/reader",
        "import genesis_prime/shared/quest_view",
        "quest_view.state(view:, quest:)",
      ),
      Lines([]),
      "a read of a view builds none",
    ),
    unit_facts_case(
      a_take,
      [#(routing.Character, [])],
      [#(1, "take reads the life, and no row taken after the unit names it")],
      "a take with a life and a row that reads nothing is found",
    ),
    unit_facts_case(
      a_take,
      [#(routing.CharacterAfterUnit, [routing.LifeFact])],
      [],
      "a take with a life and a row after the unit that reads it passes",
    ),
    unit_facts_case(
      [
        "pub fn take(", "  picture picture: Picture,", "  place place: Place,",
        ") -> Int {", "  1", "}",
      ],
      [#(routing.CharacterAfterUnit, [routing.PictureFact])],
      [#(1, "take reads the place, and no row taken after the unit names it")],
      "a fact that no row names is found though another is named",
    ),
    unit_facts_case(
      facts_take("  facts.life"),
      [#(routing.CharacterAfterUnit, [routing.PictureFact])],
      [
        #(
          1,
          "take reads the life of the facts, and no row taken after the unit names it",
        ),
      ],
      "a take that reads the life of the facts, and a row that names only the picture, is found (review of 7a0: the label `facts` named the picture only)",
    ),
    unit_facts_case(
      facts_take("  facts.place"),
      [#(routing.CharacterAfterUnit, [routing.PictureFact, routing.PlaceFact])],
      [],
      "a take that reads the place of the facts and a row that names it passes",
    ),
    unit_facts_case(
      facts_take("  1"),
      [#(routing.Character, [routing.LifeFact])],
      [#(1, "take reads the facts, and no row taken after the unit names it")],
      "a take of the facts of the units and a row that reads only the life is found",
    ),
    unit_facts_case(
      facts_take("  1"),
      [#(routing.CharacterAfterUnit, [routing.PictureFact])],
      [],
      "a take of the facts of the units and a row after the unit that reads the picture passes",
    ),
    unit_facts_case(
      ["pub fn take_back(picture picture: Picture) -> Int {", "  1", "}"],
      [#(routing.CharacterAfterUnit, [routing.LifeFact])],
      [
        #(
          1,
          "take_back reads the picture, and no row taken after the unit names it",
        ),
      ],
      "a take_ function is a take",
    ),
    unit_facts_case(
      [
        "pub fn take(life life: Life) -> Int {", "  1", "}", "",
        "pub fn other(life life: Life) -> Int {", "  1", "}", "",
        "fn take_inner(life life: Life) -> Int {", "  1", "}",
      ],
      [#(routing.Unit, [])],
      [],
      "a feature none of whose rows is the character's reads the unit's own state",
    ),
    unit_facts_case(
      [
        "pub fn take(life life: Life) -> Int {", "  1", "}", "",
        "pub fn other(life life: Life) -> Int {", "  1", "}",
      ],
      [#(routing.Link, []), #(routing.CharacterAfterUnit, [])],
      [#(1, "take reads the life, and no row taken after the unit names it")],
      "only a take is read, and a row of the link beside the character's exempts nothing",
    ),
    decode_case(
      decoding(
        "import genesis_prime/message/play_character",
        "  play_character.decode(body)",
      ),
      [routing.Link],
      routing.Link,
      [4],
      "a call of a message module's decode is a breach",
    ),
    decode_case(
      decoding(
        "import genesis_prime/message/play_character as play",
        "  list.map([body], play.decode)",
      ),
      [routing.Link],
      routing.Link,
      [4],
      "a decode of a message module under an alias, given as a value, is a breach",
    ),
    decode_case(
      [
        "import genesis_prime/message/bit_stream", "", "pub type Refusal {",
        "  NotRead(error: bit_stream.DecodeError)", "}",
      ],
      [routing.Link],
      routing.Link,
      [4],
      "the name of a decode error is a breach",
    ),
    decode_case(
      [
        "import genesis_prime/message/bit_stream.{type DecodeError}", "",
        "pub type Refusal {", "  NotRead(error: DecodeError)", "}",
      ],
      [routing.Link],
      routing.Link,
      [1, 4],
      "the name of a decode error imported bare is a breach at the import and the use",
    ),
    decode_case(
      [
        "import genesis_prime/message/bit_stream", "",
        "pub fn describe(error: Error) {",
        "  bit_stream.describe_decode(error:)", "}",
      ],
      [routing.Link],
      routing.Link,
      [4],
      "the sentence of a decode error is a breach",
    ),
    decode_case(
      [
        "import genesis_prime/game/intent/link",
        "import genesis_prime/message/bit_stream",
        "import genesis_prime/message/play_character", "",
        "// play_character.decode(body) and bit_stream.DecodeError are read in the link.",
        "pub fn frame(request: PlayCharacter) {",
        "  link.decode(message_id: 1, body: <<>>)",
        "  bit_stream.must(request, play_character.encode)", "}",
      ],
      [routing.Link],
      routing.Link,
      [],
      "the intent module's decode, an encode and a comment are no breach",
    ),
    decode_case(
      decoding(
        "import genesis_prime/message/quest_accept",
        "  quest_accept.decode(body)",
      ),
      [routing.Character, routing.CharacterAfterUnit],
      routing.Character,
      [4],
      "a call of a message module's decode in a rule of the character is a breach",
    ),
    decode_case(
      decoding(
        "import genesis_prime/message/vendor_sale as sale",
        "  sale.decode(body)",
      ),
      [routing.Character, routing.CharacterAfterUnit],
      routing.CharacterAfterUnit,
      [4],
      "a call of a message module's decode in a rule of the character after the unit is a breach",
    ),
    decode_case(
      decoding(
        "import genesis_prime/message/camp_request",
        "  camp_request.decode(body)",
      ),
      [routing.Link, routing.Unit],
      routing.Unit,
      [4],
      "a decode in the rule of the unit is a breach when the unit's switch is on",
    ),
    decode_case(
      decoding(
        "import genesis_prime/message/play_character",
        "  play_character.decode(body)",
      ),
      [routing.Link],
      routing.Unit,
      [],
      "the rule of an owner that is not on decodes as it did",
    ),
    decode_case(
      decoding(
        "import genesis_prime/message/play_character",
        "  play_character.decode(body)",
      ),
      [],
      routing.Link,
      [],
      "with the link's switch off, nothing is a breach",
    ),
    Case(
      import_rule.ServiceAskers,
      planted.file("src/genesis_prime/planted.gleam", [
        "pub fn quiet() {", "  service_shell.Settings(", "    rule: rule(),",
        "    directory: service.no_asks,", "  )", "}", "", "pub fn asking() {",
        "  service_shell.Settings(", "    rule: asking_rule(),",
        "    directory: connection_directory(settings),", "  )", "}", "",
        "pub fn unannotated() {",
        "  service_shell.start_unnamed(service_shell.Settings(rule: Rule(..)))",
        "}",
      ]),
      Lines([9, 16]),
      "a service started without no_asks is found, however its rule is spelled, and one with it is not",
    ),
    Case(
      import_rule.CharacterIdMakers,
      planted.file("src/genesis_prime/game/movement.gleam", [
        "import genesis_prime/store",
        "import genesis_prime/store as account_store",
        "import genesis_prime/store.{character_id as make_id}", "",
        "fn qualified() {", "  store.character_id(1)", "}", "", "fn aliased() {",
        "  account_store.character_id(2)", "}", "", "fn unqualified() {",
        "  make_id(3)", "}", "", "fn reading(id) {",
        "  store.character_id_number(id)", "}",
      ]),
      Lines([6, 10, 14]),
      "a call through the module, through its alias and through an unqualified import is found, and a read is not",
    ),
  ]
}

pub fn a_merged_rule_refuses_every_breach_its_old_rules_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  list.each(build_cases(), fn(row) {
    let found = import_rule.breaches(rule: row.rule, file: row.file)
    assert list.all(found, fn(breach) { breach.path == row.file.path })
      as { row.reason <> ": the breach is at the file read" }
    case row.expected {
      Lines(lines) -> {
        assert planted.lines(found) == lines as row.reason
      }
      Texts(texts) -> {
        assert list.map(found, fn(breach) { #(breach.line, breach.rule) })
          == texts
          as row.reason
      }
    }
  })
}

pub fn no_file_breaks_a_row_of_the_build_rule_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  rule_report.check_rows(
    rule: "import_rule",
    rows: list.map(import_rule.rules(), fn(rule) {
      #(import_rule.rule_name(rule:), import_rule.real_breaches(rule:))
    }),
  )
}

pub fn the_rows_of_the_build_rule_read_what_they_name_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  assert list.length(
      import_rule.real_files(rule: import_rule.MessageModule(types: [])),
    )
    == 1
    as "the map's message module is read"
  assert list.all(import_rule.rules(), fn(rule) {
    case rule {
      import_rule.NoDecode(owner:, ..) ->
        import_rule.no_decode_modules(owner:) != []
      _ -> True
    }
  })
    as "an enforced owner has rule modules to read"
  assert list.length(
      list.filter(import_rule.rules(), fn(rule) {
        case rule {
          import_rule.NoDecode(..) -> True
          _ -> False
        }
      }),
    )
    == list.length(import_rule.no_decode_enforced)
    as "each owner whose switch is on is read"
  list.each(
    [routing.Link, routing.Character, routing.CharacterAfterUnit, routing.Unit],
    fn(owner) {
      assert list.contains(import_rule.no_decode_enforced, owner)
        as "the owner's switch is on"
    },
  )
  // The feature modules cover the table's rows that are not the link's.
  let listed =
    list.flat_map(import_rule.unit_fact_features, fn(feature) { feature.1 })
    |> list.sort(int.compare)
  assert listed == import_rule.messages_of_the_unit_and_the_character()
    as "the feature modules take every message of the unit and the character, and only those"
}
