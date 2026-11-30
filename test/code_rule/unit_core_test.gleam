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

/// Every constructor of the unit's inputs has one arm in the function that takes it, and none of
/// those functions has a catch-all arm: a kind added to a type is a compile error until the taker
/// (genesis_prime/unit/take) takes it, and the arm is the one place that says who takes it. The
/// nine kinds of a send keep their rows in `unit_sent.taken`.
pub fn each_unit_input_has_one_row_test() -> Nil {
  use <- owned_test.run(20_000)
  let read = fn(path) { source.SourceFile(path:, text: source.read(path)) }
  let variants = fn(path, type_names) {
    let found = syntax.variants_of(file: read(path), type_names:)
    assert found != [] as { "the types of " <> path <> " have variants" }
    found
  }
  let message = "src/genesis_prime/unit/message.gleam"
  let take = "src/genesis_prime/unit/take.gleam"
  let rows = [
    // #(file, function, prefix, the variants it takes); `take` hands an input to `decided` and
    // turns what a leaf ends into the unit's last message
    #(
      take,
      "decided",
      "unit_message.",
      variants(message, ["Input", "LinkMessage"]),
    ),
    #(
      take,
      "from_character",
      "unit_message.",
      variants(message, ["CharacterMessage"]),
    ),
    #(
      take,
      "intended",
      "intent_unit.",
      variants("src/genesis_prime/game/intent/unit.gleam", ["Intent"]),
    ),
    #(
      "src/genesis_prime/game/connection/unit_timer.gleam",
      "fired",
      "message.",
      variants(message, ["Timer"]),
    ),
    #(
      "src/genesis_prime/game/connection/unit_sent.gleam",
      "taken",
      "exchange.",
      variants("src/genesis_prime/unit/exchange.gleam", ["StaySent"]),
    ),
    // the process: an input of the service shell, then the mail the shell took
    #(
      "src/genesis_prime/unit/process.gleam",
      "step",
      "step.",
      list.filter(
        variants("src/genesis_prime/step.gleam", ["Event", "ServiceEvent"]),
        fn(variant) { variant != "OwnEvent" },
      ),
    ),
    #(
      "src/genesis_prime/unit/process.gleam",
      "input_of",
      "mail.",
      variants("src/genesis_prime/unit/mail.gleam", ["Mail"]),
    ),
  ]
  let breaches =
    list.flat_map(rows, fn(row) {
      let #(path, function, prefix, variants) = row
      let body = body_of(text: source.read(path), function:)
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

/// What a unit module may not say: an ask of another process, the character's host (which asks
/// for it), or a wait.
const asks = [
  "exchange.Asking", "step.Ask(", "AskStore", "AskMap",
  "game/connection/character", "Waiting(holder", "Asked(character",
]

/// The unit never asks (the Design of #1483, 4.1): its messages and outs have no ask or wait
/// variant, and no module of the unit level names an ask, the character's host or a wait. The
/// unit tells the map and the character and goes on.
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
  assert unit_modules != [] as "the levels table has unit modules"
  let breaches =
    list.flat_map(unit_modules, fn(module) {
      let text = source.read("src/" <> module <> ".gleam")
      list.filter_map(asks, fn(ask) {
        // The unit's exchange defines the connection's asks of the map, `AskMap` and
        // `AskMapRun`; it holds no other ask.
        let defined = module == "genesis_prime/unit/exchange" && ask == "AskMap"
        case string.contains(text, ask) && !defined {
          True -> Ok(module <> " says " <> ask)
          False -> Error(Nil)
        }
      })
    })
  assert breaches == []
}
