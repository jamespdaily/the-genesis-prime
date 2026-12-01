//// The import and build rule: every hand-written module of `src` has one row in the
//// levels table, and a module of an enforced level imports no level its row
//// of the matrix forbids, except the imports the list allows, which can only
//// shrink. The cases are planted; the real-tree tests run the rule over the
//// real `src/`, the real table and the real list.

import code_rule/import_rule.{
  type Level, Allowed, Character, Connection, Data, Link, Map, Platform, Root,
  Row, Shared, Unit,
}
import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/source.{type SourceFile}
import genesis_prime/link/routing
import gleam/int
import gleam/list
import gleam/result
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
  // vocabulary, and the map's message module is map.
  list.each(
    [
      #(Shared, shared_by_the_map_split),
      #(Map, ["genesis_prime/map/message"]),
    ],
    fn(expected) {
      list.each(expected.1, fn(module) {
        assert import_rule.level_of(rows: table, module:) == Ok(expected.0)
          as { module <> " has the level " <> import_rule.name(expected.0) }
      })
    },
  )
}

pub fn a_module_takes_the_level_of_its_first_folder_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  list.each(
    [
      #("genesis_prime/data/world/terrain", Data),
      #("genesis_prime/platform/store/store", Platform),
      #("genesis_prime/shared/spell/activate", Shared),
      #("genesis_prime/link/link", Link),
      #("genesis_prime/character/quest/quest", Character),
      #("genesis_prime/unit/cast/cast", Unit),
      #("genesis_prime/map/registry", Map),
      #("genesis_prime/connection/state", Connection),
      #("genesis_prime/root/server", Root),
      #("genesis_prime", Root),
    ],
    fn(row) {
      assert import_rule.folder_level(module: row.0) == Ok(row.1)
        as { row.0 <> " has the level of its first folder" }
    },
  )
}

pub fn a_hand_written_module_outside_every_level_folder_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  list.each(
    [
      "genesis_prime/loose",
      "genesis_prime/game/rule",
      "genesis_prime/level/rule",
      "genesis_prime/unit",
    ],
    fn(module) {
      let file = module_file(module, ["gleam/list", "genesis_prime/data/gap"])
      assert planted.lines(
          import_rule.breaches(rule: import_rule.LevelFolder, files: [file]),
        )
        == [1]
        as { module <> " is in no level folder, one breach at its first line" }
    },
  )
  assert import_rule.breaches(rule: import_rule.LevelFolder, files: [
      module_file("genesis_prime/unit/rule", []),
      module_file("genesis_prime", []),
    ])
    == []
    as "a module in a level folder and the entry are placed"
}

pub fn a_generated_module_is_read_for_no_level_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let loose = ["genesis_prime/loose", "genesis_prime/game/queries"]
  list.each(loose, fn(module) {
    let hand_written =
      planted.file("src/" <> module <> ".gleam", ["//// A module."])
    assert planted.lines(
        import_rule.breaches(rule: import_rule.LevelFolder, files: [
          hand_written,
        ]),
      )
      == [1]
      as { module <> " written by hand is a breach" }
    list.each(import_rule.generated_markers, fn(marker) {
      let generated = planted.file("src/" <> module <> ".gleam", [marker])
      assert import_rule.breaches(rule: import_rule.LevelFolder, files: [
          generated,
        ])
        == []
        as {
          module <> " with the marker " <> marker <> " is read for no level"
        }
    })
  })
}

pub fn the_unit_modules_sit_at_their_levels_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let table = import_rule.parse_rows(source.read(import_rule.list_path))
  // The levels come from a second source than the table: the imports of the sources. The unit's
  // registry and supervisor are what the server and the map's start reach the unit by; no other
  // module of the unit imports them or the server, since the unit is started and found by them
  // and never the other way (`unit/registry` header).
  let reached_by_the_server = [
    "genesis_prime/unit/registry", "genesis_prime/unit/supervisor",
  ]
  let forbidden = ["genesis_prime/root/server", ..reached_by_the_server]
  let unit_files = repository.sources(under: ["src/genesis_prime/unit"])
  assert unit_files != [] as "the unit's modules are read"
  list.each(unit_files, fn(file) {
    let module =
      file.path
      |> string.remove_prefix("src/")
      |> string.remove_suffix(".gleam")
    assert import_rule.level_of(rows: table, module:) == Ok(Unit)
      as { module <> " has the level unit" }
    case list.contains(reached_by_the_server, module) {
      True -> Nil
      False ->
        list.each(import_rule.imports_of(file:), fn(imported) {
          assert !list.contains(forbidden, imported.1)
            as { module <> " imports " <> imported.1 <> ", which starts it" }
        })
    }
  })
  assert import_rule.level_of(
      rows: table,
      module: "genesis_prime/platform/recording/writer",
    )
    == Ok(Platform)
    as "the writer of a recording is a platform module, which both shells of a player share"
}

/// The 16 modules the map level's types come from, now under `shared/`.
const shared_by_the_map_split = [
  "genesis_prime/shared/spell/activate",
  "genesis_prime/shared/chat/chat_channel",
  "genesis_prime/shared/chat/chat_tell",
  "genesis_prime/shared/creature/creature_attack",
  "genesis_prime/shared/creature/creature_auto_attack",
  "genesis_prime/shared/creature/creature_guard_spells",
  "genesis_prime/shared/creature/creature_kind",
  "genesis_prime/shared/creature/creature_special",
  "genesis_prime/shared/creature/creature_turn",
  "genesis_prime/shared/creature/creature_unit_type",
  "genesis_prime/shared/quest/objective_link",
  "genesis_prime/shared/unit/player_unit",
  "genesis_prime/shared/combat/strike_tell",
  "genesis_prime/shared/spell/target_info",
  "genesis_prime/shared/unit/unit_casts", "genesis_prime/shared/unit/unit_news",
]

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
  assert import_rule.enforced
    == [Data, Platform, Shared, Link, Character, Unit, Map, Connection]
    as "every level but the root is enforced"
  let table = import_rule.parse_rows(source.read(import_rule.list_path))
  let allowed = import_rule.parse_allowed(source.read(import_rule.allowed_path))
  assert list.all(allowed, fn(each) {
    result.is_ok(import_rule.level_of(rows: table, module: each.importer))
    && result.is_ok(import_rule.level_of(rows: table, module: each.imported))
  })
    as "the list of allowed imports names modules that have a row"
}

/// Temporary: the levels table and the folders agree while the table still exists.
pub fn every_levels_table_row_sits_in_its_levels_folder_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let table = import_rule.parse_rows(source.read(import_rule.list_path))
  let outside =
    list.filter_map(table, fn(row) {
      let folder = "genesis_prime/" <> import_rule.name(row.level) <> "/"
      case
        row.module == "genesis_prime" || string.starts_with(row.module, folder)
      {
        True -> Error(Nil)
        False -> Ok(row.module <> " is " <> import_rule.name(row.level))
      }
    })
  assert outside == [] as "a row sits outside the folder of its level"
}

pub fn the_connection_level_is_enforced_with_its_own_row_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  // The real table: the connection's modules (the process of one player's link and
  // character) hold the connection level, and no row names the level that was before it.
  assert list.contains(import_rule.all_levels(), Connection)
    as "the matrix has a row for the connection level"
  assert list.contains(import_rule.enforced, Connection)
    as "the connection level is enforced"
  let text = source.read(import_rule.list_path)
  let table = import_rule.parse_rows(text)
  let in_folder =
    list.filter(table, fn(row) {
      string.starts_with(row.module, "genesis_prime/connection/")
    })
  assert in_folder != [] as "the connection's modules have rows"
  assert list.all(in_folder, fn(row) { row.level == Connection })
    as "a module of the connection's folder is at the connection level"
  assert import_rule.level_of(
      rows: table,
      module: "genesis_prime/connection/connection",
    )
    == Ok(Connection)
  // The matrix: what the connection imports, and that no level imports it.
  assert list.sort(
      list.map(import_rule.imported_levels(Connection), import_rule.name),
      string.compare,
    )
    == ["character", "connection", "data", "link", "platform", "shared"]
    as "the connection imports its own, link, character, shared, platform and data modules"
  assert list.sort(
      list.map(import_rule.message_levels(Connection), import_rule.name),
      string.compare,
    )
    == ["map", "unit"]
    as "and the message modules of the unit and the map"
  list.each(import_rule.all_levels(), fn(each) {
    assert each == Connection
      || each == Root
      || !list.contains(import_rule.imported_levels(each), Connection)
      && !list.contains(import_rule.message_levels(each), Connection)
      as { import_rule.name(each) <> " does not import the connection level" }
  })
  // Planted.
  let planted_table =
    rows([
      #("genesis_prime/connection_rule", Connection),
      #("genesis_prime/unit/message", Unit),
      #("genesis_prime/unit/rule", Unit),
      #("genesis_prime/link/rule", Link),
      #("genesis_prime/character/rule", Character),
      #("genesis_prime/map/rule", Map),
    ])
  let check = fn(importer, imported) {
    planted.lines(
      import_rule.breaches(
        rule: import_rule.LevelImports(
          rows: planted_table,
          enforced: import_rule.enforced,
          allowed: [],
        ),
        files: [module_file(importer, [imported])],
      ),
    )
  }
  assert check("genesis_prime/connection_rule", "genesis_prime/unit/rule")
    == [1]
    as "a connection module importing a unit module that is not a message module breaks"
  assert check("genesis_prime/connection_rule", "genesis_prime/map/rule") == [1]
    as "so does one importing a map module that is not a message module"
  assert check("genesis_prime/connection_rule", "genesis_prime/unit/message")
    == []
    as "a unit's message module is allowed"
  assert check("genesis_prime/connection_rule", "genesis_prime/link/rule") == []
    as "a link module is allowed"
  assert check("genesis_prime/connection_rule", "genesis_prime/character/rule")
    == []
    as "a character module is allowed"
  assert check("genesis_prime/unit/rule", "genesis_prime/connection_rule")
    == [1]
    as "a unit module importing a connection module breaks"
  assert check("genesis_prime/link/rule", "genesis_prime/connection_rule")
    == [1]
    as "a link module importing a connection module breaks"
  assert check("genesis_prime/map/rule", "genesis_prime/connection_rule") == [1]
    as "a map module importing a connection module breaks"
}

pub fn the_three_levels_are_enforced_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let table =
    rows([
      #("genesis_prime/character/rule", Character),
      #("genesis_prime/link/rule", Link),
      #("genesis_prime/map/rule", Map),
      #("genesis_prime/unit/rule", Unit),
    ])
  list.each(
    [
      #("genesis_prime/link/rule", "genesis_prime/unit/rule", "link"),
      #("genesis_prime/character/rule", "genesis_prime/map/rule", "character"),
      #("genesis_prime/unit/rule", "genesis_prime/character/rule", "unit"),
    ],
    fn(row) {
      let #(importer, imported, level) = row
      let found =
        import_rule.breaches(
          rule: import_rule.LevelImports(
            rows: table,
            enforced: import_rule.enforced,
            allowed: [],
          ),
          files: [module_file(importer, [imported])],
        )
      assert planted.lines(found) == [1]
        as {
          "a " <> level <> " module importing another level's module breaks"
        }
    },
  )
}

pub fn the_list_of_allowed_imports_keeps_the_rows_the_matrix_cannot_say_with_a_reason_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let text = source.read(import_rule.allowed_path)
  let rows_in_file =
    string.split(text, "\n")
    |> list.filter(fn(line) { string.trim(line) != "" })
  let allowed = import_rule.parse_allowed(text)
  assert list.length(allowed) == list.length(rows_in_file)
    as "the list's rows are the file's lines"
  assert list.all(allowed, fn(each) { each.reason != "" })
    as "each row of the list says why the matrix cannot"
}

pub fn the_list_of_allowed_imports_reads_its_rows_by_line_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  assert import_rule.parse_allowed("a/x b/y because it\n\nc/z d/w for this\n")
    == [
      Allowed("a/x", "b/y", 1, "because it"),
      Allowed("c/z", "d/w", 3, "for this"),
    ]
}

// ── The rows of the build rule ──────────────────────────────────────────────

/// What a row is expected to report: the lines, the lines with the breach's text, or the
/// path and line of each breach.
type Expected {
  Lines(List(Int))
  Texts(List(#(Int, String)))
  Placed(List(#(String, Int)))
}

/// One planted case: the rule's row, the files read, what it reports and why.
type Case {
  Case(
    rule: import_rule.Rule,
    files: List(SourceFile),
    expected: Expected,
    reason: String,
  )
}

/// A case that reads one file.
fn file_case(
  rule: import_rule.Rule,
  file: SourceFile,
  expected: Expected,
  reason: String,
) -> Case {
  Case(rule, [file], expected, reason)
}

fn game_file(lines: List(String)) -> SourceFile {
  planted.file("src/genesis_prime/unit/planted.gleam", lines)
}

fn importing_the_log(module: String) -> SourceFile {
  planted.file("src/" <> module <> ".gleam", [
    "//// A planted module.", "import genesis_prime/character/quest/quest_log",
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
  file_case(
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
  file_case(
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
  file_case(
    import_rule.MessageModule(path: "src/planted/message.gleam", types:),
    planted.file("src/planted/message.gleam", lines),
    Texts(expected),
    reason,
  )
}

fn sender_case(
  lines: List(String),
  expected: List(#(Int, String)),
  reason: String,
) -> Case {
  file_case(
    import_rule.SenderNamed(
      type_name: "CharacterMessage",
      field: "from",
      field_type: "CharacterAddress",
    ),
    planted.file("src/planted/message.gleam", lines),
    Texts(expected),
    reason,
  )
}

/// The levels rows' cases: the files with their rows of the levels table.
fn level_cases() -> List(Case) {
  let first = module_file("genesis_prime/a", [])
  let second = module_file("genesis_prime/b", [])
  let present = module_file("genesis_prime/present", [])
  let import_table =
    rows([
      #("genesis_prime/reader", Data),
      #("genesis_prime/runner", Platform),
      #("genesis_prime/rules", Shared),
      #("genesis_prime/root/server", Platform),
      #("genesis_prime/tracker", Character),
    ])
  let imports_case = fn(file, expected_line, reason) {
    Case(
      import_rule.LevelImports(
        rows: import_table,
        enforced: import_rule.enforced,
        allowed: [],
      ),
      [file],
      Placed(list.map(expected_line, fn(line) { #(file.path, line) })),
      reason,
    )
  }
  let unenforced_table =
    rows([
      #("genesis_prime/body", Unit),
      #("genesis_prime/ground", Map),
      #("genesis_prime/reader", Data),
      #("genesis_prime/root/server", Platform),
    ])
  let unenforced_case = fn(file, enforced, expected, reason) {
    Case(
      import_rule.LevelImports(rows: unenforced_table, enforced:, allowed: []),
      [file],
      Lines(expected),
      reason,
    )
  }
  let contract_table =
    rows([
      #("genesis_prime/link/rule", Link),
      #("genesis_prime/character/rule", Character),
      #("genesis_prime/character/message", Character),
      #("genesis_prime/character/state", Character),
      #("genesis_prime/unit/message", Unit),
      #("genesis_prime/map/rule", Map),
    ])
  let contract_case = fn(from, to, expected, reason) {
    Case(
      import_rule.LevelImports(
        rows: contract_table,
        enforced: import_rule.all_levels(),
        allowed: [],
      ),
      [module_file(from, [to])],
      Lines(expected),
      reason,
    )
  }
  let listed_table =
    rows([
      #("genesis_prime/reader", Data),
      #("genesis_prime/rules", Shared),
      #("genesis_prime/vocabulary", Shared),
    ])
  let reader =
    module_file("genesis_prime/reader", [
      "genesis_prime/rules", "genesis_prime/vocabulary",
    ])
  let listed_case = fn(allowed, expected, reason) {
    Case(
      import_rule.LevelImports(rows: listed_table, enforced: [Data], allowed:),
      [reader],
      Lines(expected),
      reason,
    )
  }
  let gone_table =
    rows([
      #("genesis_prime/reader", Data),
      #("genesis_prime/rules", Shared),
      #("genesis_prime/tables", Data),
    ])
  let gone_case = fn(file, allowed, reason) {
    Case(
      import_rule.LevelImports(rows: gone_table, enforced: [Data], allowed: [
        allowed,
      ]),
      [file],
      Placed([#(import_rule.allowed_path, 7)]),
      reason,
    )
  }
  let root_table =
    rows([
      #("genesis_prime/body", Unit),
      #("genesis_prime/composer", Root),
      #("genesis_prime/loader", Root),
    ])
  let table_case = fn(files, table, expected, reason) {
    Case(import_rule.LevelTable(rows: rows(table)), files, expected, reason)
  }
  let unrowed = fn(file, expected, reason) {
    Case(import_rule.LevelTable(rows: []), [file], Lines(expected), reason)
  }
  let shared_case = fn(module, module_level, expected, reason) {
    Case(
      import_rule.SharedFolder(rows: rows([#(module, module_level)])),
      [module_file(module, [])],
      Placed(expected),
      reason,
    )
  }
  let hand_written =
    planted.file("src/genesis_prime/data/message/bit_stream.gleam", [
      "//// How a message body is written.",
    ])
  let generated =
    planted.file("src/genesis_prime/data/message/ping.gleam", [
      "//// Generated by gleam run -m tools/message_generator.",
    ])
  let queries =
    planted.file("src/genesis_prime/root/content/sql.gleam", [
      "//// This module contains the code to run the sql queries defined in",
    ])
  let loader =
    planted.file("src/genesis_prime/data/table/loader/store.gleam", [
      "//// A loader.",
    ])
  let ordered_table =
    rows([
      #("genesis_prime/a", Data),
      #("genesis_prime/b", Shared),
      #("genesis_prime/c", Shared),
    ])
  [
    table_case(
      [present],
      [#("genesis_prime/gone", Data), #("genesis_prime/present", Data)],
      Placed([#(import_rule.list_path, 1)]),
      "a levels table row for a deleted module fails at the table",
    ),
    table_case(
      [first, second],
      [#("genesis_prime/a", Data)],
      Lines([1]),
      "a module with no row",
    ),
    table_case(
      [first],
      [#("genesis_prime/a", Data), #("genesis_prime/a", Data)],
      Lines([2]),
      "a repeated row",
    ),
    table_case(
      [first, second],
      [#("genesis_prime/b", Data), #("genesis_prime/a", Data)],
      Lines([2]),
      "a row out of order",
    ),
    table_case(
      [first, second],
      [#("genesis_prime/a", Data), #("genesis_prime/b", Data)],
      Lines([]),
      "in order, one row each",
    ),
    unrowed(hand_written, [1], "a hand-written module under message"),
    unrowed(loader, [1], "a hand-written module under table"),
    unrowed(generated, [], "a generated message module"),
    unrowed(queries, [], "a squirrel query module"),
    imports_case(
      module_file("genesis_prime/reader", [
        "gleam/list",
        "genesis_prime/root/server",
      ]),
      [2],
      "a data module imports a platform module",
    ),
    imports_case(
      module_file("genesis_prime/runner", [
        "genesis_prime/root/server", "genesis_prime/rules",
      ]),
      [2],
      "a platform module imports a shared module",
    ),
    imports_case(
      module_file("genesis_prime/runner", [
        "genesis_prime/reader", "genesis_prime/root/server",
      ]),
      [],
      "a platform module imports data and platform",
    ),
    imports_case(
      module_file("genesis_prime/rules", [
        "genesis_prime/reader", "genesis_prime/tracker",
      ]),
      [2],
      "a shared module imports a character module",
    ),
    unenforced_case(
      module_file("genesis_prime/reader", ["genesis_prime/root/server"]),
      [Platform],
      [],
      "data is not enforced",
    ),
    unenforced_case(
      module_file("genesis_prime/body", ["genesis_prime/ground"]),
      [Data, Platform],
      [],
      "unit is not enforced, and a unit module may not import a map module",
    ),
    unenforced_case(
      module_file("genesis_prime/body", ["genesis_prime/ground"]),
      [Unit],
      [1],
      "the same import breaks once unit is enforced",
    ),
    contract_case(
      "genesis_prime/link/rule",
      "genesis_prime/character/message",
      [],
      "link to character message",
    ),
    contract_case(
      "genesis_prime/link/rule",
      "genesis_prime/character/state",
      [1],
      "link to character state",
    ),
    contract_case(
      "genesis_prime/character/rule",
      "genesis_prime/unit/message",
      [],
      "character to unit message",
    ),
    contract_case(
      "genesis_prime/character/rule",
      "genesis_prime/character/state",
      [],
      "a level's own module",
    ),
    contract_case(
      "genesis_prime/map/rule",
      "genesis_prime/character/message",
      [1],
      "map to character message",
    ),
    listed_case([], [1, 2], "nothing is listed, so both imports fail"),
    listed_case(
      [Allowed("genesis_prime/reader", "genesis_prime/rules", 1, "its reason")],
      [2],
      "the listed import passes and the other fails",
    ),
    listed_case(
      [
        Allowed("genesis_prime/reader", "genesis_prime/rules", 1, "its reason"),
        Allowed(
          "genesis_prime/reader",
          "genesis_prime/vocabulary",
          2,
          "its reason",
        ),
      ],
      [],
      "both imports are listed",
    ),
    gone_case(
      module_file("genesis_prime/reader", []),
      Allowed("genesis_prime/reader", "genesis_prime/rules", 7, "its reason"),
      "a listed import that is gone fails at its row",
    ),
    gone_case(
      module_file("genesis_prime/reader", ["genesis_prime/tables"]),
      Allowed("genesis_prime/reader", "genesis_prime/tables", 7, "its reason"),
      "a listed import the matrix allows fails at its row",
    ),
    Case(
      import_rule.LevelImports(rows: ordered_table, enforced: [Data], allowed: [
        Allowed("genesis_prime/a", "genesis_prime/c", 1, "its reason"),
        Allowed("genesis_prime/a", "genesis_prime/b", 2, "its reason"),
      ]),
      [module_file("genesis_prime/a", ["genesis_prime/b", "genesis_prime/c"])],
      Lines([2]),
      "a list row out of order",
    ),
    Case(
      import_rule.RootImports(rows: root_table),
      [
        module_file("genesis_prime/body", [
          "gleam/list",
          "genesis_prime/composer",
        ]),
      ],
      Placed([#("src/genesis_prime/body.gleam", 2)]),
      "a unit module, a level that is not enforced, imports a root module",
    ),
    Case(
      import_rule.RootImports(rows: root_table),
      [module_file("genesis_prime/composer", ["genesis_prime/loader"])],
      Placed([]),
      "a root module imports a root module",
    ),
    shared_case(
      "genesis_prime/unit/misplaced",
      Shared,
      [#(import_rule.list_path, 1)],
      "a shared row for a module outside shared/ fails at the row",
    ),
    shared_case(
      "genesis_prime/unit/unit_rule",
      Unit,
      [],
      "a unit module outside shared/ passes",
    ),
    shared_case(
      "genesis_prime/shared/other_level",
      Unit,
      [#("src/genesis_prime/shared/other_level.gleam", 1)],
      "a module under shared/ with another level's row fails at its file",
    ),
    shared_case(
      "genesis_prime/shared/vocabulary",
      Shared,
      [],
      "a module under shared/ with a shared row passes",
    ),
  ]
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
    sender_case(
      [
        "pub type CharacterMessage {", "  Leave(from: CharacterAddress)",
        "  Say(from: CharacterAddress, said: Said)", "}",
      ],
      [],
      "every constructor names its sender",
    ),
    sender_case(
      [
        "pub type CharacterMessage {", "  Leave(from: CharacterAddress)",
        "  ReportNow(request: Int)", "  Release(unit_id: Int, from: Int)", "}",
      ],
      [
        #(
          3,
          "ReportNow names no sender: a message of the character has `from: CharacterAddress`",
        ),
        #(
          4,
          "Release names no sender: a message of the character has `from: CharacterAddress`",
        ),
      ],
      "a constructor with no from, or a from of another type, fails at its line",
    ),
    sender_case(
      ["pub type Other {", "  Leave", "}"],
      [#(1, "the message module defines no type CharacterMessage")],
      "a module with no such type fails at line 1",
    ),
    file_case(
      import_rule.UnitRef,
      planted.file("src/genesis_prime/planted.gleam", [
        "pub type Naming {", "  Naming(unit: UnitRef)", "}",
      ]),
      Lines([2]),
      "a file that names UnitRef is found at its line",
    ),
    file_case(
      import_rule.QuestLogImport(rows: quest_log_rows()),
      importing_the_log("planted/unit"),
      Lines([2]),
      "a unit module imports the quest log",
    ),
    file_case(
      import_rule.QuestLogImport(rows: quest_log_rows()),
      importing_the_log("planted/map"),
      Lines([2]),
      "a map module imports the quest log",
    ),
    file_case(
      import_rule.QuestLogImport(rows: quest_log_rows()),
      importing_the_log("planted/shared"),
      Lines([2]),
      "a shared module imports the quest log",
    ),
    file_case(
      import_rule.QuestLogImport(rows: quest_log_rows()),
      importing_the_log("planted/character"),
      Lines([]),
      "a character module may import it",
    ),
    file_case(
      import_rule.QuestLogImport(rows: quest_log_rows()),
      importing_the_log("planted/link"),
      Lines([]),
      "a link module, which holds the log, may import it",
    ),
    file_case(
      import_rule.QuestViewBuilder,
      calling_the_view(
        "planted/character",
        "import genesis_prime/shared/quest/quest_view",
        "quest_view.of(entries: dict.new())",
      ),
      Lines([4]),
      "a call through the module's name",
    ),
    file_case(
      import_rule.QuestViewBuilder,
      calling_the_view(
        "planted/aliased",
        "import genesis_prime/shared/quest/quest_view as snapshot",
        "snapshot.of(entries: dict.new())",
      ),
      Lines([4]),
      "a call through an alias",
    ),
    file_case(
      import_rule.QuestViewBuilder,
      calling_the_view(
        "planted/unqualified",
        "import genesis_prime/shared/quest/quest_view.{of}",
        "of(entries: dict.new())",
      ),
      Lines([4]),
      "a call of an unqualified import",
    ),
    file_case(
      import_rule.QuestViewBuilder,
      calling_the_view(
        "genesis_prime/character/quest/quest_log",
        "import genesis_prime/shared/quest/quest_view",
        "quest_view.of(entries: dict.new())",
      ),
      Lines([]),
      "the quest log builds its view",
    ),
    file_case(
      import_rule.QuestViewBuilder,
      calling_the_view(
        "planted/reader",
        "import genesis_prime/shared/quest/quest_view",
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
        "import genesis_prime/data/message/play_character",
        "  play_character.decode(body)",
      ),
      [routing.Link],
      routing.Link,
      [4],
      "a call of a message module's decode is a breach",
    ),
    decode_case(
      decoding(
        "import genesis_prime/data/message/play_character as play",
        "  list.map([body], play.decode)",
      ),
      [routing.Link],
      routing.Link,
      [4],
      "a decode of a message module under an alias, given as a value, is a breach",
    ),
    decode_case(
      [
        "import genesis_prime/data/message/bit_stream", "", "pub type Refusal {",
        "  NotRead(error: bit_stream.DecodeError)", "}",
      ],
      [routing.Link],
      routing.Link,
      [4],
      "the name of a decode error is a breach",
    ),
    decode_case(
      [
        "import genesis_prime/data/message/bit_stream.{type DecodeError}", "",
        "pub type Refusal {", "  NotRead(error: DecodeError)", "}",
      ],
      [routing.Link],
      routing.Link,
      [1, 4],
      "the name of a decode error imported bare is a breach at the import and the use",
    ),
    decode_case(
      [
        "import genesis_prime/data/message/bit_stream", "",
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
        "import genesis_prime/link/intent/link",
        "import genesis_prime/data/message/bit_stream",
        "import genesis_prime/data/message/play_character", "",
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
        "import genesis_prime/data/message/quest_accept",
        "  quest_accept.decode(body)",
      ),
      [routing.Character, routing.CharacterAfterUnit],
      routing.Character,
      [4],
      "a call of a message module's decode in a rule of the character is a breach",
    ),
    decode_case(
      decoding(
        "import genesis_prime/data/message/vendor_sale as sale",
        "  sale.decode(body)",
      ),
      [routing.Character, routing.CharacterAfterUnit],
      routing.CharacterAfterUnit,
      [4],
      "a call of a message module's decode in a rule of the character after the unit is a breach",
    ),
    decode_case(
      decoding(
        "import genesis_prime/data/message/camp_request",
        "  camp_request.decode(body)",
      ),
      [routing.Link, routing.Unit],
      routing.Unit,
      [4],
      "a decode in the rule of the unit is a breach when the unit's switch is on",
    ),
    decode_case(
      decoding(
        "import genesis_prime/data/message/play_character",
        "  play_character.decode(body)",
      ),
      [routing.Link],
      routing.Unit,
      [],
      "the rule of an owner that is not on decodes as it did",
    ),
    decode_case(
      decoding(
        "import genesis_prime/data/message/play_character",
        "  play_character.decode(body)",
      ),
      [],
      routing.Link,
      [],
      "with the link's switch off, nothing is a breach",
    ),
    file_case(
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
    file_case(
      import_rule.CharacterIdMakers,
      planted.file("src/genesis_prime/unit/movement/movement.gleam", [
        "import genesis_prime/platform/store/store",
        "import genesis_prime/platform/store/store as account_store",
        "import genesis_prime/platform/store/store.{character_id as make_id}",
        "", "fn qualified() {", "  store.character_id(1)", "}", "",
        "fn aliased() {", "  account_store.character_id(2)", "}", "",
        "fn unqualified() {", "  make_id(3)", "}", "", "fn reading(id) {",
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
  list.each(list.append(level_cases(), build_cases()), fn(row) {
    let found = import_rule.breaches(rule: row.rule, files: row.files)
    let paths = list.map(row.files, fn(file) { file.path })
    assert list.all(found, fn(breach) {
      list.contains(paths, breach.path)
      || breach.path == import_rule.list_path
      || breach.path == import_rule.allowed_path
    })
      as { row.reason <> ": the breach is at a file read or at a list" }
    case row.expected {
      Placed(places) -> {
        assert list.map(found, fn(breach) { #(breach.path, breach.line) })
          == places
          as row.reason
      }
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
      import_rule.real_files(
        rule: import_rule.MessageModule(
          path: "src/genesis_prime/map/message.gleam",
          types: [],
        ),
      ),
    )
    == 1
    as "the module of the row is read"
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

pub fn every_contract_module_is_types_only_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  let message_rows =
    list.filter(import_rule.rules(), fn(rule) {
      case rule {
        import_rule.MessageModule(..) -> True
        _ -> False
      }
    })
  let contract_paths =
    list.flat_map(import_rule.all_levels(), import_rule.contract)
    |> list.map(fn(module) { "src/" <> module <> ".gleam" })
  assert contract_paths != [] as "the levels have contract modules"
  list.each(contract_paths, fn(path) {
    let reading =
      list.filter(message_rows, fn(rule) {
        list.any(import_rule.real_files(rule:), fn(file) { file.path == path })
      })
    assert list.length(reading) == 1
      as { path <> " is read by exactly one row of the message module rule" }
    let planted_file =
      planted.file(
        path,
        list.append(string.split(source.read(path), "\n"), [
          "",
          "pub fn planted() {",
          "  1",
          "}",
        ]),
      )
    let found =
      list.flat_map(reading, fn(rule) {
        import_rule.breaches(rule:, files: [planted_file])
      })
      |> list.map(fn(breach) { breach.rule })
    assert found == ["a message module holds no function, and planted is one"]
      as { path <> ": a function planted in it is found" }
    let with_constant =
      planted.file(
        path,
        list.append(string.split(source.read(path), "\n"), [
          "",
          "pub const planted_constant = 1",
        ]),
      )
    let found_constant =
      list.flat_map(reading, fn(rule) {
        import_rule.breaches(rule:, files: [with_constant])
      })
      |> list.map(fn(breach) { breach.rule })
    assert found_constant
      == ["a message module holds no constant, and planted_constant is one"]
      as { path <> ": a constant planted in it is found" }
  })
}

pub fn a_contract_module_is_named_in_full_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  assert list.all(import_rule.all_levels(), fn(each) {
    list.all(import_rule.contract(each), string.starts_with(_, "genesis_prime/"))
  })
}

pub fn the_shared_folder_and_the_tables_shared_rows_agree_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let files = repository.sources(under: ["src"])
  let real = import_rule.parse_rows(source.read(import_rule.list_path))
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

pub fn every_message_to_the_unit_names_the_character_that_sent_it_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  let rule =
    import_rule.SenderNamed(
      type_name: "CharacterMessage",
      field: "from",
      field_type: "CharacterAddress",
    )
  assert import_rule.real_breaches(rule:) == []
    as "each constructor of the unit's message from the character has `from`"
}
