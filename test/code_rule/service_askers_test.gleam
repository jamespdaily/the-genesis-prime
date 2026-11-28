//// Only the services named as askers have an ask type. Expected value is the rule
//// that no ask cycle may exist among services (genesis_prime/service/shell: a
//// service that waits for its ask takes no call, so two that ask each other block
//// until a deadline): a service rule's request type is `NoAsk`, which has no
//// values, unless its module is on the list of askers, and a module that joins the
//// list is reviewed for a cycle with every service already on it. The list is empty
//// in this part. A rule whose return type is `ServiceRule(..)` rather than
//// `QuietServiceRule(..)` has a request type that may have values; the rule is shown
//// on a planted file, then read over the real ones.

import code_rule/planted
import code_rule/source.{type SourceFile}
import gleam/int
import gleam/list
import gleam/string
import owned_test
import unitest

/// The modules, by path, whose service rule may ask. Empty: no service asks yet.
const askers: List(String) = []

/// The lines of the file's return types that name `ServiceRule(` and not
/// `QuietServiceRule(`, when the file is not an asker.
fn asking_rules(file file: SourceFile) -> List(Int) {
  case list.contains(askers, file.path) {
    True -> []
    False ->
      string.split(file.text, "\n")
      |> list.index_map(fn(line, index) { #(line, index + 1) })
      |> list.filter(fn(entry) {
        string.contains(entry.0, "-> ServiceRule(")
        || string.contains(entry.0, "-> step.ServiceRule(")
      })
      |> list.map(fn(entry) { entry.1 })
  }
}

pub fn only_the_services_named_as_askers_have_an_ask_type_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let planted_file =
    planted.file(path: "src/genesis_prime/planted.gleam", lines: [
      "pub fn quiet() -> QuietServiceRule(Nil, State, Message, Outgoing) {",
      "  rule",
      "}",
      "",
      "pub fn asking() -> ServiceRule(Nil, State, Request, Message, Answer, Outgoing) {",
      "  rule",
      "}",
      "",
      "pub fn qualified() -> step.ServiceRule(Nil, State, Request, Message, Answer, Outgoing) {",
      "  rule",
      "}",
    ])
  assert asking_rules(file: planted_file) == [5, 9]
    as "a rule that is not quiet is found, qualified or not, and a quiet one is not"
  assert list.flat_map(source.files(under: "src"), fn(file) {
      list.map(asking_rules(file:), fn(line) {
        file.path <> ":" <> int.to_string(line)
      })
    })
    == []
    as "each service rule of the real tree has the request type NoAsk, since none is on the list of askers"
}
