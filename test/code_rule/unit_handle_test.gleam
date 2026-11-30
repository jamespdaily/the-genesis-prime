//// The host holds the unit as a handle (the Design of #1483, 4.2 and 4.4; part 10c): a module that
//// holds the connection's session (it imports `genesis_prime/game/connection/state`, or is that
//// module) imports neither the unit's state nor its taker, so it reads no field of the unit and
//// steps none: the unit is a process of its own, and the host holds its address and what the
//// map told when it started it (`genesis_prime/game/connection/unit_handle`), and takes what the
//// unit says as messages. The connection registry holds no group of a unit's address either: the
//// units are found in the unit registry. Expected values: the import lines of the source, read by
//// `import_rule.imports_of`, and the registry's public functions, read by `syntax`; each rule is
//// shown to catch a planted breach.

import code_rule/import_rule
import code_rule/planted
import code_rule/repository
import code_rule/source.{type SourceFile}
import gleam/list
import gleam/string
import owned_test

const session_module = "genesis_prime/game/connection/state"

const unit_modules = ["genesis_prime/unit/state", "genesis_prime/unit/take"]

/// The unit modules each session-holding module imports, at the line of the import.
fn breaches(files files: List(SourceFile)) -> List(#(String, Int, String)) {
  list.flat_map(files, fn(file) {
    let imported = import_rule.imports_of(file:)
    let holds_the_session =
      file.path == "src/" <> session_module <> ".gleam"
      || list.any(imported, fn(found) { found.1 == session_module })
    case holds_the_session {
      False -> []
      True ->
        list.filter_map(imported, fn(found) {
          case list.contains(unit_modules, found.1) {
            True -> Ok(#(file.path, found.0, found.1))
            False -> Error(Nil)
          }
        })
    }
  })
}

pub fn the_host_holds_the_unit_as_a_handle_and_reads_none_of_its_fields_test() -> Nil {
  use <- owned_test.run(20_000)
  // The rule catches a session holder that imports the unit's state or its taker, the session's
  // own module among them, and spares a module that does not hold the session.
  let planted_files = [
    planted.file("src/genesis_prime/game/connection/planted.gleam", [
      "import genesis_prime/game/connection/state",
      "import genesis_prime/unit/state as unit_state",
      "import genesis_prime/unit/take",
    ]),
    planted.file("src/genesis_prime/game/connection/state.gleam", [
      "import genesis_prime/unit/state as unit_state",
    ]),
    planted.file("src/genesis_prime/game/connection/leave.gleam", [
      "import genesis_prime/unit/state as unit_state",
    ]),
  ]
  assert list.map(breaches(files: planted_files), fn(found) { found.2 })
    == [
      "genesis_prime/unit/state",
      "genesis_prime/unit/take",
      "genesis_prime/unit/state",
    ]
    as "the planted holder breaks the rule twice and the session's module once; the unit's own leaf does not"
  // The tree: no session holder imports the unit's state or taker.
  assert breaches(files: repository.sources(under: ["src"])) == []
    as "a module that holds the session reaches the unit by its handle and its messages"
}

/// The names of the public functions of a source file.
fn public_functions(file file: SourceFile) -> List(String) {
  list.filter_map(string.split(file.text, "\n"), fn(line) {
    case string.starts_with(line, "pub fn ") {
      True ->
        string.drop_start(line, 7)
        |> string.split("(")
        |> list.first
      False -> Error(Nil)
    }
  })
}

pub fn the_connection_registry_holds_no_unit_group_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit_group = fn(files) {
    list.flat_map(files, fn(file: SourceFile) {
      case file.path == "src/genesis_prime/connection/registry.gleam" {
        True ->
          list.filter(public_functions(file:), fn(name) {
            string.ends_with(name, "_unit")
          })
        False -> []
      }
    })
  }
  // The rule catches a function of the registry that joins, finds or delivers to a unit.
  let planted_files = [
    planted.file("src/genesis_prime/connection/registry.gleam", [
      "pub fn join_unit(registry registry: Registry(message)) -> Nil {",
      "pub fn find(registry registry: Registry(message)) -> Nil {",
    ]),
  ]
  assert unit_group(planted_files) == ["join_unit"]
    as "the planted registry breaks the rule once"
  assert unit_group(repository.sources(under: ["src"])) == []
    as "the connection registry finds connections, character names and zone channels; the units are found in the unit registry"
}
