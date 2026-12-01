//// The unit's core, read as code (the Design of #1483, 4.1 and 4.2): each input the unit takes has
//// one row where it is taken, and the unit never asks. Expected values: the variants of the
//// unit's own types (`unit/message`, `unit/intent/unit`) and the levels table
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
  let input = "src/genesis_prime/unit/input.gleam"
  let take = "src/genesis_prime/unit/take.gleam"
  let rows = [
    // #(file, function, prefix, the variants it takes); `take` hands an input to `decided` and
    // turns what a leaf ends into the unit's last message
    #(take, "decided", "unit_input.", variants(input, ["Input"])),
    #(take, "decided", "unit_message.", variants(message, ["LinkMessage"])),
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
      variants("src/genesis_prime/unit/intent/unit.gleam", ["Intent"]),
    ),
    #(
      "src/genesis_prime/unit/unit_timer.gleam",
      "fired",
      "input.",
      variants(input, ["Timer"]),
    ),
    #(
      "src/genesis_prime/unit/sight/unit_sent.gleam",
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
        variants("src/genesis_prime/platform/step/step.gleam", [
          "Event",
          "ServiceEvent",
        ]),
        fn(variant) { variant != "OwnEvent" },
      ),
    ),
    // a mail from the host is taken by the kind of what it carries (`HostTold`)
    #(
      "src/genesis_prime/unit/process.gleam",
      "input_of",
      "mail.",
      list.filter(
        variants("src/genesis_prime/unit/mail.gleam", ["Mail"]),
        fn(variant) { variant != "FromHost" },
      ),
    ),
    #(
      "src/genesis_prime/unit/process.gleam",
      "input_of",
      "unit_message.",
      variants(message, ["HostTold"]),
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
  "genesis_prime/connection/character", "Waiting(holder", "Asked(character",
]

/// The unit never asks (the Design of #1483, 4.1): its messages and outs have no ask or wait
/// variant, and no module of the unit level names an ask, the character's host or a wait. The
/// unit tells the map and the character and goes on.
pub fn the_unit_never_asks_test() -> Nil {
  use <- owned_test.run(20_000)
  let kinds =
    list.flatten([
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
        type_names: ["LinkMessage", "CharacterMessage"],
      ),
      syntax.variants_of(
        file: source.SourceFile(
          path: "src/genesis_prime/unit/input.gleam",
          text: source.read("src/genesis_prime/unit/input.gleam"),
        ),
        type_names: ["Input", "Timer"],
      ),
    ])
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
        // `unit/tell` names the asks of the requests it turns away from the map's messages
        // (`told_to_the_map`): it asks nothing.
        let refused =
          module == "genesis_prime/unit/tell"
          && { ask == "AskStore" || ask == "AskMap" }
        case string.contains(text, ask) && !defined && !refused {
          True -> Ok(module <> " says " <> ask)
          False -> Error(Nil)
        }
      })
    })
  assert breaches == []
}

/// Whether the code of a module (its comment lines left out) says anything about a seed: the
/// unit's draws come from its start's seed (`UnitStart.seed`), never from the seed of the
/// script its shell takes, so the shell and the rule of the unit hold no seed at all.
fn names_a_seed(text text: String) -> Bool {
  string.split(text, "\n")
  |> list.any(fn(line) {
    !string.starts_with(string.trim(line), "//")
    && string.contains(line, "seed")
  })
}

pub fn the_unit_shell_and_rule_read_no_script_seed_test() -> Nil {
  use <- owned_test.run(20_000)
  // The rule sees a seed where the code says one, and not in a comment.
  assert names_a_seed(text: "let draws = random.new(seed: script.seed)")
  assert !names_a_seed(text: "//// the seed comes from the start")
  // The shell every service runs, the unit's rule and the supervisor that gives the unit its
  // script (`script_time` takes the clock, the timers and the hooks of a script, no seed).
  let breaches =
    list.filter(
      [
        "src/genesis_prime/platform/service/shell.gleam",
        "src/genesis_prime/unit/process.gleam",
        "src/genesis_prime/unit/supervisor.gleam",
      ],
      fn(path) { names_a_seed(text: source.read(path)) },
    )
  assert breaches == []
    as "a draw of the unit comes from the seed of its start whichever script its shell takes"
}
