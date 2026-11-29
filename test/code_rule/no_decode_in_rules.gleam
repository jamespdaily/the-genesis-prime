//// The no-decode rule: the rule module of an owner whose switch is on decodes
//// no client message and names no decode error. The bytes become typed values in
//// the intent modules (`genesis_prime/game/intent/link`, `.../character`), and the
//// rule takes those. A breach is a reference to the `decode` of a message module, or
//// a mention of `DecodeError` or of `describe_decode`, in code and not in a
//// comment. The encoding of the frames the rule sends stays.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import genesis_prime/game/routing.{type Owner}
import gleam/int
import gleam/list
import gleam/string

/// The owners whose rule modules are checked: a part of the split of the
/// connection's rule adds its owner when its modules decode no more.
pub const enforced: List(Owner) = [
  routing.Link,
  routing.Unit,
  routing.Character,
  routing.CharacterAfterUnit,
]

/// The paths of the rule modules of an owner, which the rule reads: the
/// features' rules and the connection's glue that carries them. The unit's and
/// the character's are listed when their switch is turned on.
pub fn modules(owner owner: Owner) -> List(String) {
  case owner {
    routing.Link ->
      list.map(
        [
          "character_select", "dropped", "world_entry", "hello_reply",
          "connection", "link", "connection/link_host", "connection/entry",
          "connection/dropped",
        ],
        fn(name) { "src/genesis_prime/game/" <> name <> ".gleam" },
      )
    routing.Character ->
      list.map(
        [
          "chat", "level_up", "quest", "connection/chat",
          "connection/dev_command", "connection/level_up", "connection/quest",
        ],
        fn(name) { "src/genesis_prime/game/" <> name <> ".gleam" },
      )
    routing.CharacterAfterUnit ->
      list.map(
        [
          "interaction", "quest_turn_in", "vendor_purchase", "vendor_sale",
          "vendor_trade", "inventory", "limited_action_set",
          "connection/interaction", "connection/quest_turn_in",
          "connection/vendor_purchase", "connection/vendor_sale",
          "connection/vendor_trade", "connection/inventory",
          "connection/limited_action_set",
        ],
        fn(name) { "src/genesis_prime/game/" <> name <> ".gleam" },
      )
    routing.Unit ->
      list.map(
        [
          "movement", "camp", "dash", "cast", "cast/state", "cast/frame",
          "player_life", "innate_choice", "connection/movement",
          "connection/casting", "connection/dash", "connection/life",
          "connection/world",
        ],
        fn(name) { "src/genesis_prime/game/" <> name <> ".gleam" },
      )
  }
}

/// A breach for each place the file decodes a client message or names a decode
/// error, when the owner is among the `enforced`, at its line.
pub fn breaches(
  file file: SourceFile,
  owner owner: Owner,
  enforced enforced: List(Owner),
) -> List(Breach) {
  case list.contains(enforced, owner) {
    False -> []
    True ->
      list.append(decode_references(file:), error_mentions(file:))
      |> list.sort(fn(first, second) { int.compare(first.line, second.line) })
  }
}

/// A reference to the `decode` of a message module, however the file imports it.
fn decode_references(file file: SourceFile) -> List(Breach) {
  let messages =
    list.filter(syntax.imported_modules(file), string.starts_with(
      _,
      "genesis_prime/message/",
    ))
  syntax.references_to(syntax.parse(file), from: messages, named: ["decode"])
  |> list.map(fn(reference) {
    Breach(
      path: file.path,
      line: syntax.line_of(
        text: file.text,
        byte_offset: syntax.location_of(reference).start,
      ),
      rule: "a rule module decodes a client message: its intent is read in genesis_prime/game/intent/link",
    )
  })
}

/// A line of code that names `DecodeError` or `describe_decode`.
fn error_mentions(file file: SourceFile) -> List(Breach) {
  file.text
  |> string.split("\n")
  |> list.index_map(fn(line, index) { #(index + 1, line) })
  |> list.filter_map(fn(numbered) {
    let #(number, line) = numbered
    let code = case string.split_once(line, "//") {
      Ok(#(before, _)) -> before
      Error(Nil) -> line
    }
    case
      string.contains(code, "DecodeError")
      || string.contains(code, "describe_decode")
    {
      True ->
        Ok(Breach(
          path: file.path,
          line: number,
          rule: "a rule module names a decode error: the intent module refuses a body the client's reader refuses",
        ))
      False -> Error(Nil)
    }
  })
}
