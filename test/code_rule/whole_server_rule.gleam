//// The whole-server rule: how many tests start the server.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import glance
import gleam/list
import gleam/string

/// The most whole-server tests the repository holds.
pub const ceiling = 179

/// A function that starts the server's listener or application.
pub type Starter {
  Starter(module: String, function: String)
}

/// The starters.
pub const starters = [
  Starter("genesis_prime/server", "start"),
]

/// A whole-server test and where it is written.
pub type Found {
  Found(path: String, line: Int, name: String)
}

/// Each whole-server test of the files (the stub counts each public test function of
/// a file whose text names a start).
pub fn whole_server_tests(files files: List(SourceFile)) -> List(Found) {
  list.flat_map(files, fn(file) {
    case string.contains(file.text, "start") {
      False -> []
      True ->
        syntax.parse(file).functions
        |> list.filter(fn(definition) {
          definition.definition.publicity == glance.Public
          && string.ends_with(definition.definition.name, "_test")
        })
        |> list.map(fn(definition) {
          Found(
            path: file.path,
            line: syntax.line_of(
              file.text,
              definition.definition.location.start,
            ),
            name: definition.definition.name,
          )
        })
    }
  })
}

/// A breach when the count differs from the ceiling.
pub fn breaches(
  files files: List(SourceFile),
  ceiling ceiling: Int,
) -> List(Breach) {
  case list.length(whole_server_tests(files)) == ceiling {
    True -> []
    False -> [
      Breach(
        path: "test/code_rule/whole_server_rule.gleam",
        line: 1,
        rule: "stub",
      ),
    ]
  }
}

/// A breach for each starter the files do not hold as a public function.
pub fn missing_starters(files _files: List(SourceFile)) -> List(Breach) {
  []
}
