//// The silence-sites rule: every call of the row bot that reads the socket is counted by
//// function and classed, so a count that changes fails here and the change is classified
//// before it ships. The columns are the calls of `settle`, `settle_answering_controls` and
//// `turret_settled`, the calls given `read: bot.env.reading` (the quest bot's reads),
//// the calls of `quest_bot.went`, and the calls given `reading: bot.env.reading` (the fight
//// bot's reads).
////
//// ```
//// a function that reads the socket ─▶ class A: waits for a positive frame, bounded only
////                                     turret: the turret flow, which waits on its own clock
////                                     class B: decides from what a read did not hold, so it
////                                              must call a function that asks the silence
//// a class B function ─▶ calls one of the functions its row names, down to `silence.next`
//// ```
////
//// A function with a count that is not in its row, a function with a count and no row, a
//// row whose function is not in the file, a class B function that calls none of the
//// functions its row names, and a class B row that names a function with no class B row or
//// whose chain does not end at `silence.next` are each a breach, at the function's line. The
//// rule is shown on planted files, then read over the real ones.

import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/source.{type Breach, type SourceFile, Breach, SourceFile}
import code_rule/syntax
import filepath
import glance
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import tools/owned_test
import unitest

const tutorial_path = "dev/bots/tutorial_bot.gleam"

const bot_folder = "dev/bots/route_bot"

const fight_path = "dev/bots/fight_bot.gleam"

const quest_path = "dev/bots/quest_bot.gleam"

/// The columns of a row's counts, in order.
const columns = [
  "settle", "settle_answering_controls", "turret_settled",
  "read: bot.env.reading", "went", "reading: bot.env.reading",
]

type Class {
  /// A wait for a positive frame, bounded by its own count or cap, that decides nothing from
  /// an absence.
  ClassA
  /// The turret flow, whose waits are on the server's clock and are not decided here.
  Turret
  /// A decision from what a read did not hold: the function calls one of `asks`, written as
  /// `name` or `module.name`, so that its absence is read through the silence setting.
  ClassB(asks: List(String))
}

/// A function's class and its counts, one for each of `columns`.
type Row {
  Row(function: String, class: Class, counts: List(Int))
}

const no_counts = [0, 0, 0, 0, 0, 0]

/// Every function of the row bot that reads the socket or decides from a quiet read, by the
/// name of its module: `tutorial_bot` and the modules of `bot_folder`. A module that is not
/// here has no such function. The two calls of `quest_bot.went` are one, in `went`, and
/// `press`, `interacted` and `played_press` call it; the class B rows are decisions 1 to 7, a
/// route's two (the answer to a turn's press and to a save of the bar) and the shared waits
/// they stand on. The shared wait's `settle_answering_controls` is handed to
/// `fight_bot.waited_out` as its `read`, which calls it: `waited_out_since` holds no call
/// of its own.
fn bot_rows() -> Modules {
  [
    #("tutorial_bot", tutorial_bot_rows()),
    #("hearing", hearing_rows()),
    #("moving", moving_rows()),
    #("waiting", waiting_rows()),
    #("finding", finding_rows()),
    #("dying", dying_rows()),
    #("entering", entering_rows()),
    #("quests", quests_rows()),
    #("fights", fights_rows()),
    #("presses", presses_rows()),
    #("turrets", turrets_rows()),
    #("holdouts", holdouts_rows()),
    #("door_step", door_step_rows()),
  ]
}

fn tutorial_bot_rows() -> List(Row) {
  [
    Row("play_quest", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("hunt", ClassA, [2, 0, 0, 0, 0, 0]),
    Row("geared", ClassB(["waiting.waited_for"]), [1, 0, 0, 0, 0, 0]),
    Row("cast_ride", ClassA, [2, 0, 0, 0, 0, 0]),
    Row("ride", ClassA, [1, 0, 0, 0, 0, 0]),
  ]
}

fn door_step_rows() -> List(Row) {
  [
    Row("press_through", ClassB(["moved_after_the_timers"]), [0, 0, 0, 1, 0, 0]),
    Row(
      "moved_after_the_timers",
      ClassB(["waiting.waited_out_since"]),
      no_counts,
    ),
  ]
}

fn hearing_rows() -> List(Row) {
  [
    Row("settle_answering_controls", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("echoed_and_settled", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("timers_fired", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("heard_all", ClassA, [1, 0, 0, 0, 0, 0]),
  ]
}

fn moving_rows() -> List(Row) {
  [
    Row("stride", ClassA, [0, 1, 0, 0, 0, 0]),
    Row("released", ClassA, [0, 1, 0, 0, 0, 0]),
    Row("stand", ClassA, [1, 0, 0, 0, 0, 0]),
  ]
}

fn waiting_rows() -> List(Row) {
  [
    Row("judged_since", ClassB(["awaited"]), [1, 0, 0, 0, 0, 0]),
    Row("awaited", ClassB(["silence.next"]), no_counts),
    Row("waited_for", ClassB(["waited_since"]), no_counts),
    Row("waited_since", ClassB(["waited_out_since"]), no_counts),
    Row("waited_out_since", ClassB(["fight_bot.waited_out"]), no_counts),
    Row("gone", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("went", ClassB(["quest_bot.went"]), [0, 0, 0, 1, 1, 0]),
    Row("answered", ClassB(["waited_out_since"]), [2, 0, 0, 0, 0, 0]),
  ]
}

fn finding_rows() -> List(Row) {
  [
    Row("walk_to_places", ClassB(["waiting.waited_out_since"]), no_counts),
    Row("find_calm", ClassA, [1, 0, 0, 0, 0, 0]),
  ]
}

fn dying_rows() -> List(Row) {
  [
    Row("after_the_choice", ClassA, [0, 1, 0, 0, 0, 0]),
    Row("chosen", ClassA, [0, 1, 0, 0, 0, 0]),
    Row("the_answer", ClassB(["waiting.waited_since"]), no_counts),
    Row("without_offer", ClassB(["waiting.waited_for"]), no_counts),
  ]
}

fn entering_rows() -> List(Row) {
  [
    Row("answer_the_grant", ClassA, [1, 0, 0, 0, 0, 0]),
  ]
}

fn quests_rows() -> List(Row) {
  [
    Row("looted", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("mentioned", ClassA, [0, 0, 0, 1, 0, 0]),
    Row("accept_from", ClassA, [0, 0, 0, 1, 0, 0]),
    Row("accepted", ClassB(["waiting.waited_for"]), [0, 0, 0, 1, 0, 0]),
    // The talk's read is `talked_to`'s, which decides nothing; each caller waits for what
    // it needs from it.
    Row("talked_to", ClassA, [0, 0, 0, 1, 0, 0]),
    Row("talk_for_objective", ClassB(["waiting.waited_for"]), [0, 0, 0, 0, 0, 0]),
    Row("turn_in", ClassA, [0, 0, 0, 1, 0, 0]),
    Row("handed_in", ClassA, [0, 0, 0, 1, 0, 0]),
    Row("use_creature", ClassA, [0, 0, 0, 1, 0, 0]),
  ]
}

fn fights_rows() -> List(Row) {
  [
    Row("rested", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("slay_since", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("cleared", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("waited", ClassA, [2, 0, 0, 0, 0, 0]),
    Row("sliced_landing", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("killed_by_the_killer", ClassA, [0, 0, 0, 0, 0, 1]),
    Row("pressed_in_turn", ClassB(["fight_bot.press_through_a_hold"]), [
      0,
      0,
      0,
      0,
      0,
      2,
    ]),
    Row("with_bar", ClassB(["waiting.waited_out_since"]), [1, 0, 0, 0, 0, 0]),
  ]
}

fn presses_rows() -> List(Row) {
  [
    Row("interacted", ClassB(["waiting.went"]), no_counts),
    Row("windowed", ClassA, [0, 0, 0, 1, 0, 0]),
    Row("cooled", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("pressing_again", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("press_button", ClassA, [0, 0, 0, 1, 0, 0]),
    Row("button_answered", ClassB(["press_answered"]), no_counts),
    Row("wounded_target", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("after_the_cast", ClassB(["waiting.waited_for"]), [1, 0, 0, 0, 0, 0]),
    Row("visit_zone", ClassA, [0, 1, 0, 0, 0, 0]),
    Row("pressed_with", ClassB(["press_answered"]), [0, 0, 0, 1, 0, 0]),
    Row("press_answered", ClassB(["waiting.waited_for"]), no_counts),
    Row("project", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("depart", ClassA, [1, 0, 0, 1, 0, 0]),
  ]
}

fn turrets_rows() -> List(Row) {
  [
    Row("destroy_a_turret", Turret, [1, 0, 0, 0, 0, 0]),
    Row("open_and_press", Turret, [6, 0, 7, 0, 0, 1]),
    Row("waited", Turret, [1, 0, 1, 0, 0, 0]),
  ]
}

fn holdouts_rows() -> List(Row) {
  [
    Row("used_starter", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("held", ClassA, [0, 1, 0, 0, 0, 0]),
  ]
}

/// The fight bot's two decisions after a press (8 and 9), the one press a route's turn shares
/// with them and its wait for a held press, the wait over the frames they read and the waits
/// that the row bot shares with them: `waited_out` asks the silence, and `waited` is the one
/// that raises where the wait ran out.
fn fight_rows() -> List(Row) {
  [
    Row("presses_at_most", ClassB(["waited_for_frames"]), no_counts),
    Row("press_once", ClassB(["waited_for_frames"]), no_counts),
    Row("press_through_a_hold", ClassB(["press_once"]), no_counts),
    Row("waited_for_frames", ClassB(["waited"]), no_counts),
    Row("waited", ClassB(["waited_out"]), no_counts),
    Row("waited_out", ClassB(["silence.next"]), no_counts),
  ]
}

/// The quest bot's two functions that decide from an absence for a caller: `went` of a go that
/// wrote no objective progress, through `read_for`, which asks the silence whether the absence
/// is final and ends the wait at the bot's own death.
fn quest_rows() -> List(Row) {
  [
    Row("went", ClassB(["read_for"]), no_counts),
    Row("read_for", ClassB(["silence.next"]), no_counts),
  ]
}

/// What a call names: `f(...)` is `f`, `m.f(...)` is `m.f`, any other call is nothing.
fn named(call: syntax.Call) -> String {
  case call.called {
    syntax.CalledByName(name:) -> name
    syntax.CalledThroughVariable(variable:, label:) -> variable <> "." <> label
    syntax.CalledThroughField(..) | syntax.CalledOtherwise -> ""
  }
}

/// Whether the expression is `bot.env.reading`.
fn is_the_bots_reading(expression: glance.Expression) -> Bool {
  case expression {
    glance.FieldAccess(
      container: glance.FieldAccess(
        container: glance.Variable(name: "bot", ..),
        label: "env",
        ..,
      ),
      label: "reading",
      ..,
    ) -> True
    _ -> False
  }
}

/// Whether the call gives its argument `label` the value `bot.env.reading`.
fn gives_the_bots_reading(call: syntax.Call, label label: String) -> Bool {
  list.any(call.arguments, fn(argument) {
    case argument {
      glance.LabelledField(label: given, item:, ..) ->
        given == label && is_the_bots_reading(item)
      glance.ShorthandField(..) | glance.UnlabelledField(..) -> False
    }
  })
}

/// The column of each count a call adds to, as an index into `columns`.
fn columns_of(call: syntax.Call) -> List(Int) {
  let by_callee = case named(call) {
    "settle" | "hearing.settle" -> [0]
    "settle_answering_controls" | "hearing.settle_answering_controls" -> [1]
    "turret_settled" -> [2]
    "quest_bot.went" -> [4]
    _ -> []
  }
  let by_argument = [
    #(3, "read"),
    #(5, "reading"),
  ]
  list.flatten([
    by_callee,
    list.filter_map(by_argument, fn(argument) {
      case gives_the_bots_reading(call, label: argument.1) {
        True -> Ok(argument.0)
        False -> Error(Nil)
      }
    }),
  ])
}

/// The counts of a function's calls, one for each of `columns`.
fn counts_of(calls: List(syntax.Call)) -> List(Int) {
  let indexes = list.flat_map(calls, columns_of)
  list.index_map(columns, fn(_, index) {
    list.count(indexes, fn(found) { found == index })
  })
}

/// The breach of a rule at the line where the function starts.
fn breach_at(
  file file: SourceFile,
  starts starts: List(#(Int, String)),
  function function: String,
  rule rule: String,
) -> Breach {
  let offset = case list.find(starts, fn(start) { start.1 == function }) {
    Ok(start) -> start.0
    Error(Nil) -> 0
  }
  Breach(
    path: file.path,
    line: syntax.line_of(text: file.text, byte_offset: offset),
    rule: function <> ": " <> rule,
  )
}

/// The rows of each module a chain can run through, by the module's name: where an ask of a
/// class B row is looked up.
type Modules =
  List(#(String, List(Row)))

/// The class B row that an ask of a row of `module` names, with its module: `f` is a row of
/// the same module, `m.f` a row of module `m`.
fn linked(
  ask ask: String,
  module module: String,
  modules modules: Modules,
) -> Result(#(String, Row), Nil) {
  let #(in_module, name) = case string.split_once(ask, ".") {
    Ok(#(named_module, name)) -> #(named_module, name)
    Error(Nil) -> #(module, ask)
  }
  use rows <- result.try(list.key_find(modules, in_module))
  use row <- result.try(list.find(rows, fn(row) { row.function == name }))
  case row.class {
    ClassB(..) -> Ok(#(in_module, row))
    ClassA | Turret -> Error(Nil)
  }
}

/// Whether every ask of a class B row is `silence.next`, or a class B row of `modules` whose
/// own asks end there, `visited` being the rows the chain has passed so that a loop is no end.
fn ends_at_the_silence(
  row row: Row,
  module module: String,
  modules modules: Modules,
  visited visited: List(#(String, String)),
) -> Bool {
  case row.class {
    ClassA | Turret -> False
    ClassB(asks:) ->
      list.all(asks, fn(ask) {
        ask == "silence.next"
        || case linked(ask:, module:, modules:) {
          Ok(#(next_module, next)) -> {
            let here = #(next_module, next.function)
            !list.contains(visited, here)
            && ends_at_the_silence(
              row: next,
              module: next_module,
              modules:,
              visited: [here, ..visited],
            )
          }
          Error(Nil) -> False
        }
      })
  }
}

/// The breaches of the class B rows of a file's `module` against the chain they stand on: a
/// row that names a function with no class B row in `modules`, or whose chain does not end
/// at `silence.next`, so that a function left out of the rows cannot hide a broken link.
fn chain_breaches(
  file file: SourceFile,
  module module: String,
  modules modules: Modules,
) -> List(Breach) {
  let starts = syntax.function_starts(syntax.parse(file))
  let rows = list.key_find(modules, module) |> result.unwrap(or: [])
  list.filter_map(rows, fn(row) {
    case row.class {
      ClassA | Turret -> Error(Nil)
      ClassB(asks:) ->
        case ends_at_the_silence(row:, module:, modules:, visited: []) {
          True -> Error(Nil)
          False ->
            Ok(breach_at(
              file:,
              starts:,
              function: row.function,
              rule: "asks "
                <> string.join(asks, ", ")
                <> ", a link with no class B row or a chain that does not end at silence.next",
            ))
        }
    }
  })
}

/// The breaches of a file against its rows: the functions the file's calls are counted in,
/// each against its row, and each class B function against the calls it must make.
fn breaches(file file: SourceFile, rows rows: List(Row)) -> List(Breach) {
  let module = syntax.parse(file)
  let starts = syntax.function_starts(module)
  let by_function =
    list.group(syntax.calls(module), fn(call) {
      syntax.enclosing(functions: starts, offset: call.function.start)
    })
  let calls_in = fn(function) {
    dict.get(by_function, function) |> option.from_result |> option.unwrap([])
  }
  let at = fn(function, rule) { breach_at(file:, starts:, function:, rule:) }
  let listed = list.map(rows, fn(row) { row.function })
  let unlisted =
    dict.keys(by_function)
    |> list.sort(string.compare)
    |> list.filter(fn(function) {
      !list.contains(listed, function)
      && counts_of(calls_in(function)) != no_counts
    })
    |> list.map(fn(function) {
      at(
        function,
        "reads the socket and has no row: "
          <> describe(counts_of(calls_in(function))),
      )
    })
  let from_rows =
    list.flat_map(rows, fn(row) {
      let present = list.any(starts, fn(start) { start.1 == row.function })
      use <- bool.guard(when: !present, return: [
        at(row.function, "is not in the file"),
      ])
      let counted = counts_of(calls_in(row.function))
      let counts = case counted == row.counts {
        True -> []
        False -> [
          at(
            row.function,
            "counts "
              <> describe(counted)
              <> " but its row has "
              <> describe(row.counts),
          ),
        ]
      }
      let asks = case row.class {
        ClassA | Turret -> []
        ClassB(asks:) ->
          case
            list.any(calls_in(row.function), fn(call) {
              list.contains(asks, named(call))
            })
          {
            True -> []
            False -> [
              at(
                row.function,
                "decides from a quiet read and calls none of "
                  <> string.join(asks, ", "),
              ),
            ]
          }
      }
      list.append(counts, asks)
    })
  list.append(unlisted, from_rows)
}

/// The counts with the name of each column.
fn describe(counts: List(Int)) -> String {
  list.zip(columns, counts)
  |> list.filter(fn(pair) { pair.1 != 0 })
  |> list.map(fn(pair) { pair.0 <> " " <> int.to_string(pair.1) })
  |> string.join(", ")
}

/// The functions of the breaches, in the order reported.
fn functions_of(breaches: List(Breach)) -> List(String) {
  list.map(breaches, fn(breach) {
    case string.split_once(breach.rule, ": ") {
      Ok(#(function, _)) -> function
      Error(Nil) -> breach.rule
    }
  })
}

/// A planted `tutorial_bot` of three functions: a class A one that reads once, a class B
/// one that waits, and a class B one that reads and waits. Lines 1 to 3, 4 to 6, 7 to 10.
fn planted_bot(extra extra: List(String)) -> SourceFile {
  planted.file(
    path: tutorial_path,
    lines: list.flatten([
      [
        "fn move(bot) {",
        "  settle(bot)",
        "}",
        "fn accept_from(bot) {",
        "  waited_for(bot)",
        "}",
        "fn pressed(bot) {",
        "  let read = quest_bot.press(read: bot.env.reading)",
        "  press_answered(bot, read)",
        "}",
      ],
      extra,
    ]),
  )
}

fn planted_rows() -> List(Row) {
  [
    Row("move", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("accept_from", ClassB(["waited_for"]), no_counts),
    Row("pressed", ClassB(["press_answered"]), [0, 0, 0, 1, 0, 0]),
  ]
}

pub fn the_calls_that_read_the_socket_in_the_row_bot_are_counted_by_function_and_each_decision_function_asks_the_silence_setting_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #(
      "a file whose counts and waits are its rows' has no breach",
      planted_bot(extra: []),
      planted_rows(),
      [],
    ),
    #(
      "a planted extra settle in a class A function is a breach, named by its function",
      planted.file(path: tutorial_path, lines: [
        "fn move(bot) {",
        "  let bot = settle(bot)",
        "  settle(bot)",
        "}",
        "fn accept_from(bot) {",
        "  waited_for(bot)",
        "}",
        "fn pressed(bot) {",
        "  let read = quest_bot.press(read: bot.env.reading)",
        "  press_answered(bot, read)",
        "}",
      ]),
      planted_rows(),
      ["move"],
    ),
    #(
      "a read given to a class B function that its row does not count is a breach",
      planted.file(path: tutorial_path, lines: [
        "fn move(bot) {",
        "  settle(bot)",
        "}",
        "fn accept_from(bot) {",
        "  let read = quest_bot.accept(read: bot.env.reading)",
        "  waited_for(bot)",
        "}",
        "fn pressed(bot) {",
        "  let read = quest_bot.press(read: bot.env.reading)",
        "  press_answered(bot, read)",
        "}",
      ]),
      planted_rows(),
      ["accept_from"],
    ),
    #(
      "a class B function that decides from a quiet read and asks nothing is a breach",
      planted.file(path: tutorial_path, lines: [
        "fn move(bot) {",
        "  settle(bot)",
        "}",
        "fn accept_from(bot) {",
        "  bot",
        "}",
        "fn pressed(bot) {",
        "  let read = quest_bot.press(read: bot.env.reading)",
        "  press_answered(bot, read)",
        "}",
      ]),
      planted_rows(),
      ["accept_from"],
    ),
    #(
      "a settle called through its module is counted as a settle",
      planted.file(path: tutorial_path, lines: [
        "fn move(bot) {",
        "  hearing.settle(bot)",
        "  hearing.settle_answering_controls(bot)",
        "}",
      ]),
      [Row("move", ClassA, [1, 1, 0, 0, 0, 0])],
      [],
    ),
    #(
      "a function that reads the socket and has no row is a breach",
      planted_bot(extra: ["fn walk(bot) {", "  settle(bot)", "}"]),
      planted_rows(),
      ["walk"],
    ),
    #(
      "a function that makes no read and has no row is no breach",
      planted_bot(extra: ["fn spend(bot) {", "  bot", "}"]),
      planted_rows(),
      [],
    ),
    #(
      "a row whose function is not in the file is a breach",
      planted_bot(extra: []),
      list.append(planted_rows(), [
        Row("walk_to_places", ClassB(["waited_for"]), no_counts),
      ]),
      ["walk_to_places"],
    ),
    #(
      "a read that is a went call is counted as a went call and as a read",
      planted.file(path: tutorial_path, lines: [
        "fn press(bot) {",
        "  quest_bot.went(game: bot.game, read: bot.env.reading)",
        "}",
      ]),
      [Row("press", ClassA, [0, 0, 0, 1, 1, 0])],
      [],
    ),
    #(
      "a fight bot read is counted by its own column",
      planted.file(path: tutorial_path, lines: [
        "fn slay_since(bot) {",
        "  fight_bot.presses_at_most(reading: bot.env.reading)",
        "}",
      ]),
      [Row("slay_since", ClassA, [0, 0, 0, 0, 0, 1])],
      [],
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, file, expected, functions) = row
    assert functions_of(breaches(file:, rows: expected)) == functions as reason
  })
  // The chain from a decision to `silence.next` is followed row by row, across modules.
  let waited = Row("waited", ClassB(["silence.next"]), no_counts)
  let chain = fn(links: List(Row), beyond: List(Row)) -> Modules {
    [
      #("tutorial_bot", [
        Row("accept_from", ClassB(["waited_for"]), no_counts),
        ..links
      ]),
      #("fight_bot", beyond),
    ]
  }
  let waited_for = Row("waited_for", ClassB(["waited_since"]), no_counts)
  let waited_since =
    Row("waited_since", ClassB(["fight_bot.waited"]), no_counts)
  list.each(
    [
      #(
        "a chain whose every link has a class B row ends at silence.next and has no breach",
        chain([waited_for, waited_since], [waited]),
        [],
      ),
      #(
        "a class B row that names a function with no row is a breach, and so is each row above it",
        chain([waited_since], [waited]),
        ["accept_from"],
      ),
      #(
        "a link that is a class A row is no end of the chain",
        chain([Row("waited_for", ClassA, no_counts)], []),
        ["accept_from"],
      ),
      #(
        "a link into a module with no such row is a breach all the way up",
        chain([waited_for, waited_since], []),
        ["accept_from", "waited_for", "waited_since"],
      ),
      #(
        "a chain that loops and never reaches silence.next is a breach",
        chain(
          [
            Row("waited_for", ClassB(["waited_since"]), no_counts),
            Row("waited_since", ClassB(["waited_for"]), no_counts),
          ],
          [],
        ),
        ["accept_from", "waited_for", "waited_since"],
      ),
    ],
    fn(row) {
      let #(reason, modules, functions) = row
      assert functions_of(chain_breaches(
          file: planted_bot(extra: []),
          module: "tutorial_bot",
          modules:,
        ))
        == functions
        as reason
    },
  )
  // The row bot's modules are read from the folder, so that a new one is counted too.
  let bot_files = [
    SourceFile(path: tutorial_path, text: source.read(tutorial_path)),
    ..repository.sources([bot_folder])
  ]
  let fight = SourceFile(path: fight_path, text: source.read(fight_path))
  let quest = SourceFile(path: quest_path, text: source.read(quest_path))
  let modules =
    list.append(bot_rows(), [
      #("fight_bot", fight_rows()),
      #("quest_bot", quest_rows()),
    ])
  let read = list.map(bot_files, fn(file) { syntax.module_name(file.path) })
  assert list.all(bot_rows(), fn(entry) {
    list.any(read, string.ends_with(_, "/" <> entry.0))
  })
    as "each module with rows is read"
  let of_the_bot =
    list.flat_map(bot_files, fn(file) {
      let module = filepath.base_name(file.path) |> filepath.strip_extension
      let rows = list.key_find(bot_rows(), module) |> result.unwrap(or: [])
      list.append(
        breaches(file:, rows:),
        chain_breaches(file:, module:, modules:),
      )
    })
  rule_report.check_breaches(
    rule: "silence_sites",
    breaches: list.flatten([
      of_the_bot,
      breaches(file: fight, rows: fight_rows()),
      breaches(file: quest, rows: quest_rows()),
      chain_breaches(file: fight, module: "fight_bot", modules:),
      chain_breaches(file: quest, module: "quest_bot", modules:),
    ]),
  )
}
