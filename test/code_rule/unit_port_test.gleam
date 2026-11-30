//// The host's port to the unit (the Design of #1483, 3.1; part 10a): a module that holds the
//// connection's session (it imports `genesis_prime/game/connection/state`, or is that module)
//// reaches the unit only through the port module, `genesis_prime/game/connection/unit_port`,
//// which alone imports the unit's state and its taker. The unit then leaves the host as a value
//// the host cannot step, so the unit can become a process of its own without a decision of the
//// host changing. The session's own module is held to it as any other: it names the unit's type
//// through the port and takes the unit's report by a message, as the save's pull does. Expected
//// values: the import lines of the source, read by `import_rule.imports_of`; the rule is shown
//// to catch a planted breach.

import code_rule/import_rule
import code_rule/planted
import code_rule/repository
import code_rule/source.{type SourceFile}
import gleam/list
import owned_test

const session_module = "genesis_prime/game/connection/state"

const port_module = "genesis_prime/game/connection/unit_port"

const unit_modules = ["genesis_prime/unit/state", "genesis_prime/unit/take"]

/// The unit modules each session-holding module other than the port imports, at the line of the
/// import.
fn breaches(files files: List(SourceFile)) -> List(#(String, Int, String)) {
  list.flat_map(files, fn(file) {
    let imported = import_rule.imports_of(file:)
    let holds_the_session =
      file.path == "src/" <> session_module <> ".gleam"
      || list.any(imported, fn(found) { found.1 == session_module })
    let is_the_port = file.path == "src/" <> port_module <> ".gleam"
    case holds_the_session && !is_the_port {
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

pub fn the_host_reaches_the_unit_only_through_its_port_test() -> Nil {
  use <- owned_test.run(20_000)
  // The rule catches a session holder that imports the unit's state or its taker, and spares
  // the port and a module that does not hold the session.
  let planted_files = [
    planted.file("src/genesis_prime/game/connection/planted.gleam", [
      "import genesis_prime/game/connection/state",
      "import genesis_prime/unit/state as unit_state",
      "import genesis_prime/unit/take",
    ]),
    planted.file("src/genesis_prime/game/connection/unit_port.gleam", [
      "import genesis_prime/game/connection/state",
      "import genesis_prime/unit/state as unit_state",
    ]),
    // The session's own module steps the unit as the save's pull did: it breaks the rule too.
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
    as "the planted holder breaks the rule twice and the session's module once; the port and the unit's own leaf do not"
  // The tree: no session holder but the port imports the unit's state or taker.
  assert breaches(files: repository.sources(under: ["src"])) == []
    as "a module that holds the session reaches the unit through the port"
}
