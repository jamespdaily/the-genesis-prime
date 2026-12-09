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
//// row whose function is not in the file, and a class B function that calls none of the
//// functions its row names are each a breach, at the function's line. The rule is shown on
//// planted files, then read over the real ones.

import code_rule/planted
import code_rule/rule_report
import code_rule/source.{type Breach, type SourceFile, Breach, SourceFile}
import code_rule/syntax
import glance
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/string
import tools/owned_test
import unitest

const tutorial_path = "dev/bots/tutorial_bot.gleam"

const fight_path = "dev/bots/fight_bot.gleam"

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

/// Every function of `tutorial_bot` that reads the socket or decides from a quiet read.
/// The counts are the totals 15, 2, 6, 12, 2 and 2; the class B rows are decisions 1 to 7,
/// and the shared waits they stand on. The third `settle_answering_controls` of the file's
/// first count, the read of the shared wait, is now handed to `fight_bot.waited` as its
/// `read`, which calls it: `waited_since` holds no call of its own.
fn tutorial_rows() -> List(Row) {
  [
    Row("after_the_choice", ClassA, [0, 1, 0, 0, 0, 0]),
    Row("chosen", ClassA, [0, 1, 0, 0, 0, 0]),
    Row("the_answer", ClassB(["waited_since"]), no_counts),
    Row("without_offer", ClassB(["waited_for"]), no_counts),
    Row("judged_since", ClassB(["awaited"]), [1, 0, 0, 0, 0, 0]),
    Row("awaited", ClassB(["silence.next"]), no_counts),
    Row("waited_since", ClassB(["fight_bot.waited"]), no_counts),
    Row("answer_the_grant", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("settle_answering_controls", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("move", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("visit", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("walk_to_places", ClassB(["waited_for"]), no_counts),
    Row("accept_from", ClassB(["waited_for"]), [0, 0, 0, 3, 0, 0]),
    Row("talk_for_objective", ClassB(["waited_for"]), [0, 0, 0, 1, 0, 0]),
    Row("turn_in", ClassA, [0, 0, 0, 2, 0, 0]),
    Row("use_creature", ClassA, [0, 0, 0, 1, 0, 0]),
    Row("press", ClassA, [0, 0, 0, 1, 1, 0]),
    Row("use_tool", ClassB(["press_answered"]), [0, 0, 0, 2, 1, 0]),
    Row("pressed", ClassB(["press_answered"]), [0, 0, 0, 1, 0, 0]),
    Row("press_answered", ClassB(["waited_for"]), no_counts),
    Row("project", ClassA, [1, 0, 0, 0, 0, 0]),
    Row("depart", ClassA, [1, 0, 0, 1, 0, 0]),
    Row("slay_since", ClassA, [2, 0, 0, 0, 0, 1]),
    Row("destroy_a_turret", Turret, [1, 0, 0, 0, 0, 0]),
    Row("open_and_press", Turret, [5, 0, 6, 0, 0, 1]),
  ]
}

/// The fight bot's two decisions after a press (8 and 9), the wait over the frames they read
/// and the wait that `tutorial_bot` shares with them.
fn fight_rows() -> List(Row) {
  [
    Row("presses_at_most", ClassB(["waited_for_frames"]), no_counts),
    Row("waited_for_frames", ClassB(["waited"]), no_counts),
    Row("waited", ClassB(["silence.next"]), no_counts),
  ]
}

/// What a call names: `f(...)` is `f`, `m.f(...)` is `m.f`, any other call is nothing.
fn named(call: syntax.Call) -> String {
  case call.called {
    syntax.CalledByName(name:) -> name
    syntax.CalledThroughVariable(variable:, label:) -> variable <> "." <> label
    syntax.CalledOtherwise -> ""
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
    "settle" -> [0]
    "settle_answering_controls" -> [1]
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
  let at = fn(function, rule) {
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
  // The real rows hold the totals the issue counted, but for the shared wait's read: 15 settle,
  // 2 settle_answering_controls (3 counted, one of them now handed to `fight_bot.waited`),
  // 6 turret_settled, 12 reads given to the quest bot (2 of them its went calls), and 2 given
  // to the fight bot.
  let totals =
    list.fold(tutorial_rows(), no_counts, fn(total, row) {
      list.map2(total, row.counts, int.add)
    })
  assert totals == [15, 2, 6, 12, 2, 2]
    as "the tutorial bot's rows add up to the calls counted at the start"
  rule_report.check_breaches(
    rule: "silence_sites",
    breaches: list.append(
      breaches(
        file: SourceFile(path: tutorial_path, text: source.read(tutorial_path)),
        rows: tutorial_rows(),
      ),
      breaches(
        file: SourceFile(path: fight_path, text: source.read(fight_path)),
        rows: fight_rows(),
      ),
    ),
  )
}
