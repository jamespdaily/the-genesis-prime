//// The unit's core, read as code (the Design of #1483, 4.1 and 4.2): each input the unit takes has
//// one row where it is taken, and the unit never asks. Expected values: the variants of the
//// unit's own types (`unit/message`, `game/intent/unit`) and the levels table
//// (`test/code_rule/levels.txt`) are the second source; the source of the unit's modules is read
//// as text.

import code_rule/source
import code_rule/syntax
import gleam/int
import gleam/list
import gleam/string
import owned_test

/// The text of a function of a source file: from its `fn name(` to the first closing brace that
/// starts a line.
fn body_of(text text: String, function name: String) -> String {
  let assert Ok(#(_, from)) = string.split_once(text, "fn " <> name <> "(")
    as { "the function " <> name <> " is in the file" }
  let assert Ok(#(body, _)) = string.split_once(from, "\n}\n")
    as { "the function " <> name <> " ends at a closing brace" }
  body
}

/// How many times `needle` is written in `text` at the start of a name: not as a prefix of a
/// longer name.
fn written(text text: String, needle needle: String) -> Int {
  string.split(text, needle)
  |> list.drop(1)
  |> list.filter(fn(rest) {
    case string.first(rest) {
      Ok(letter) ->
        !string.contains(
          "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_",
          letter,
        )
      Error(Nil) -> True
    }
  })
  |> list.length
}

/// Every constructor of the unit's `Timer` and every client intent of the unit has one arm in the
/// function that takes it, and neither function has a catch-all arm: a timer family or an
/// intent added to its type is a compile error until the host takes it, and the arm is the one
/// place that says who takes it.
pub fn each_unit_input_has_one_row_test() -> Nil {
  use <- owned_test.run(20_000)
  let host = source.read("src/genesis_prime/game/connection.gleam")
  let timers =
    syntax.variants_of(
      file: source.SourceFile(
        path: "src/genesis_prime/unit/message.gleam",
        text: source.read("src/genesis_prime/unit/message.gleam"),
      ),
      type_names: ["Timer"],
    )
  let intents =
    syntax.variants_of(
      file: source.SourceFile(
        path: "src/genesis_prime/game/intent/unit.gleam",
        text: source.read("src/genesis_prime/game/intent/unit.gleam"),
      ),
      type_names: ["Intent"],
    )
  assert timers != [] as "the Timer type has variants"
  assert intents != [] as "the Intent type has variants"
  let rows = [
    #("other_timer_fired", "unit_message.", timers),
    #("world_unit_intent", "intent_unit.", intents),
  ]
  let breaches =
    list.flat_map(rows, fn(row) {
      let #(function, prefix, variants) = row
      let body = body_of(text: host, function:)
      let counted =
        list.filter_map(variants, fn(variant) {
          case written(text: body, needle: prefix <> variant) {
            1 -> Error(Nil)
            count ->
              Ok(
                function
                <> ": "
                <> variant
                <> " has "
                <> int.to_string(count)
                <> " arms, not one",
              )
          }
        })
      case
        string.contains(body, "\n    _ ->") || string.contains(body, "_ if ")
      {
        True -> [function <> " has a catch-all arm", ..counted]
        False -> counted
      }
    })
  assert breaches == []
}

/// The unit-level modules whose rule already takes the unit's state and returns its outs, and
/// the ones that still take the connection's session (the picture, the life and the
/// departures, whose conversion is the next build): the second list is the only exception.
const session_bound = [
  "genesis_prime/game/connection/viewers",
  "genesis_prime/game/connection/life",
  "genesis_prime/game/connection/departures",
]

/// What a unit module may not say: an ask of another process, the character's host (which asks
/// for it), or a wait.
const asks = [
  "exchange.Asking", "step.Ask(", "AskStore", "AskMap",
  "game/connection/character", "Waiting(holder", "Asked(character",
]

/// The unit never asks (the Design of #1483, 4.1): its messages and outs have no ask or wait
/// variant, and no module of the unit level, but the three that still take the session, names an
/// ask, the character's host or a wait. The unit tells the map and the character and goes on.
pub fn the_unit_never_asks_test() -> Nil {
  use <- owned_test.run(20_000)
  let kinds =
    list.append(
      syntax.variants_of(
        file: source.SourceFile(
          path: "src/genesis_prime/unit/out.gleam",
          text: source.read("src/genesis_prime/unit/out.gleam"),
        ),
        type_names: ["Out"],
      ),
      syntax.variants_of(
        file: source.SourceFile(
          path: "src/genesis_prime/unit/message.gleam",
          text: source.read("src/genesis_prime/unit/message.gleam"),
        ),
        type_names: ["LinkMessage", "CharacterMessage", "Input", "Timer"],
      ),
    )
  assert kinds != [] as "the unit's types have variants"
  let asking_kinds =
    list.filter(kinds, fn(kind) {
      string.contains(kind, "Ask") || string.contains(kind, "Wait")
    })
  assert asking_kinds == []
    as "no variant of the unit's messages or outs asks or waits"
  let unit_modules =
    string.split(source.read("test/code_rule/levels.txt"), "\n")
    |> list.filter_map(fn(row) {
      case string.split(row, " ") {
        [module, "unit"] -> Ok(module)
        _ -> Error(Nil)
      }
    })
    |> list.filter(fn(module) { !list.contains(session_bound, module) })
  assert unit_modules != [] as "the levels table has unit modules"
  let breaches =
    list.flat_map(unit_modules, fn(module) {
      let text = source.read("src/" <> module <> ".gleam")
      list.filter_map(asks, fn(ask) {
        case string.contains(text, ask) {
          True -> Ok(module <> " says " <> ask)
          False -> Error(Nil)
        }
      })
    })
  assert breaches == []
}
