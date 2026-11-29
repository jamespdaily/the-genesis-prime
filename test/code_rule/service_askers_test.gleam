//// Only the services named as askers have an ask type. Expected value is the rule
//// that no ask cycle may exist among services (genesis_prime/service/shell: a
//// service that waits for its ask takes no call, so two that ask each other block
//// until a deadline): a service is started with `directory: service.no_asks`, whose
//// type has a request type with no values, unless its module is on the list of
//// askers, and a module that joins the list is reviewed for a cycle with every
//// service already on it. The list is empty in this part. `service_shell.Settings`
//// is the only way to run a service rule, so the check reads each place it is
//// built, however the rule is spelled; it is shown on a planted file, then read
//// over the real ones.

import code_rule/planted
import code_rule/source.{type SourceFile}
import gleam/int
import gleam/list
import gleam/string
import owned_test
import unitest

/// The modules, by path, whose service rule may ask. Empty: no service asks yet.
const askers: List(String) = []

/// The text of the call that opens at the start of `rest`, up to its closing
/// parenthesis.
fn call_text(rest rest: String) -> String {
  call_text_loop(graphemes: string.to_graphemes(rest), depth: 1, text: "")
}

fn call_text_loop(
  graphemes graphemes: List(String),
  depth depth: Int,
  text text: String,
) -> String {
  case graphemes {
    [] -> text
    ["(", ..rest] ->
      call_text_loop(graphemes: rest, depth: depth + 1, text: text <> "(")
    [")", ..rest] ->
      case depth {
        1 -> text
        _ ->
          call_text_loop(graphemes: rest, depth: depth - 1, text: text <> ")")
      }
    [grapheme, ..rest] ->
      call_text_loop(graphemes: rest, depth:, text: text <> grapheme)
  }
}

/// The lines where the file builds `service_shell.Settings(` without
/// `directory: service.no_asks,`, when the file is not an asker.
fn asking_settings(file file: SourceFile) -> List(Int) {
  case list.contains(askers, file.path) {
    True -> []
    False -> {
      let marker = "service_shell.Settings("
      case string.split(file.text, marker) {
        [] -> []
        [first, ..calls] ->
          list.fold(
            calls,
            #(string.split(first, "\n") |> list.length, []),
            fn(seen, call) {
              let #(line, found) = seen
              let found = case
                string.contains(
                  call_text(rest: call),
                  "directory: service.no_asks,",
                )
              {
                True -> found
                False -> [line, ..found]
              }
              #(line + list.length(string.split(call, "\n")) - 1, found)
            },
          )
          |> fn(seen) { list.reverse(seen.1) }
      }
    }
  }
}

pub fn only_the_services_named_as_askers_have_an_ask_type_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let planted_file =
    planted.file(path: "src/genesis_prime/planted.gleam", lines: [
      "pub fn quiet() {",
      "  service_shell.Settings(",
      "    rule: rule(),",
      "    directory: service.no_asks,",
      "  )",
      "}",
      "",
      "pub fn asking() {",
      "  service_shell.Settings(",
      "    rule: asking_rule(),",
      "    directory: connection_directory(settings),",
      "  )",
      "}",
      "",
      "pub fn unannotated() {",
      "  service_shell.start_unnamed(service_shell.Settings(rule: Rule(..)))",
      "}",
    ])
  assert asking_settings(file: planted_file) == [9, 16]
    as "a service started without no_asks is found, however its rule is spelled, and one with it is not"
  assert list.flat_map(source.files(under: "src"), fn(file) {
      list.map(asking_settings(file:), fn(line) {
        file.path <> ":" <> int.to_string(line)
      })
    })
    == []
    as "each service of the real tree is started with no_asks, since none is on the list of askers"
}
