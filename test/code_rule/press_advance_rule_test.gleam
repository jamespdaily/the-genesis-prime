//// The press-advance rule. A game connection is written to by a function that ends with
//// an unread send (`mug.send` of the connection's socket, or a function that calls one),
//// and read by one that ends with a read (`mug.receive`, `socket_read.receive`); a test
//// that advances the driven clock while a connection it wrote to is unread lets the
//// server's answer race the clock. Every case but the last two is planted source, never
//// the real tree; the last two read the repository's `test` and `dev` files.

import code_rule/planted
import code_rule/press_advance_rule
import code_rule/repository
import code_rule/rule_report
import code_rule/source.{type Breach, type SourceFile, Breach}
import gleam/list
import gleam/string
import tools/owned_test
import unitest

/// The game client the planted tests write and read through: `send` ends with an unread
/// send, `read` with a read.
fn client() -> SourceFile {
  planted.file("dev/bots/game_client.gleam", [
    "import mug",
    "",
    "pub fn send(game game: Game, body body: BitArray) -> Nil {",
    "  mug.send(game.socket, body)",
    "}",
    "",
    "pub fn read(game game: Game) -> BitArray {",
    "  let assert Ok(bytes) = mug.receive(game.socket, timeout_milliseconds: 0)",
    "  bytes",
    "}",
  ])
}

/// A planted test module `test/a_test.gleam` whose one test runs the body lines: its first
/// body line is line 7.
fn scene(body: List(String)) -> SourceFile {
  planted.file(
    "test/a_test.gleam",
    list.flatten([
      [
        "import bots/game_client",
        "import support/driven_time",
        "import support/wrappers",
        "",
        "pub fn a_test(time, first, second, game) {",
        "  let have = <<>>",
      ],
      list.map(body, fn(line) { "  " <> line }),
      ["}"],
    ]),
  )
}

/// A support module `support/wrappers` of helpers the scenes call.
fn wrappers() -> SourceFile {
  planted.file("test/support/wrappers.gleam", [
    "import bots/game_client",
    "import support/driven_time",
    "",
    "pub fn nudge(client client: Game) -> Nil {",
    "  game_client.send(game: client, body: <<>>)",
    "}",
    "",
    "pub fn nudge_twice(game game: Game) -> Nil {",
    "  nudge(client: game)",
    "  nudge(client: game)",
    "}",
    "",
    "pub fn nudge_and_look(game game: Game) -> Nil {",
    "  game_client.send(game:, body: <<>>)",
    "  game_client.read(game:)",
    "  Nil",
    "}",
    "",
    "pub fn look(game game: Game) -> BitArray {",
    "  game_client.read(game:)",
    "}",
    "",
    "pub fn pass_time(time time: Time) -> Nil {",
    "  driven_time.advance(time:, ms: 1000)",
    "}",
  ])
}

/// What the rule finds in the scene's body and the files it calls.
fn found(body: List(String)) -> List(Breach) {
  press_advance_rule.breaches(files: [client(), wrappers(), scene(body)])
}

/// The breach for a clock advanced at `line` of the scene with the connection written at
/// `written` unread.
fn refused(
  variable variable: String,
  written written: Int,
  line line: Int,
) -> Breach {
  Breach(
    path: "test/a_test.gleam",
    line:,
    rule: "`"
      <> variable
      <> "` was written to at line "
      <> string.inspect(written)
      <> " and the clock advances here with no read of it between: read it first with `game_wire_support.read_settled`",
  )
}

const advance = "driven_time.advance(time:, ms: 1000)"

pub fn an_unread_send_before_an_advance_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  list.each(
    [
      #(
        "a labelled send of a variable",
        [
          "game_client.send(game: first, body: <<>>)",
          advance,
        ],
        [refused(variable: "first", written: 7, line: 8)],
      ),
      #(
        "a send that gives the connection without its label",
        [
          "game_client.send(first, <<>>)",
          advance,
        ],
        [refused(variable: "first", written: 7, line: 8)],
      ),
      #(
        "a send a few lines before the advance",
        [
          "game_client.send(game: first, body: <<>>)",
          "let other = 1",
          "let later = other",
          advance,
        ],
        [refused(variable: "first", written: 7, line: 10)],
      ),
      #(
        "a send in a closure that is made before the advance",
        [
          "let press = fn() { game_client.send(game: first, body: <<>>) }",
          "press()",
          advance,
        ],
        [refused(variable: "first", written: 7, line: 9)],
      ),
      #(
        "a send after the last read",
        [
          "game_client.read(game: first)",
          "game_client.send(game: first, body: <<>>)",
          advance,
        ],
        [refused(variable: "first", written: 8, line: 9)],
      ),
      #(
        "a connection that is a field of a value",
        [
          "game_client.send(game: pair.first, body: <<>>)",
          advance,
        ],
        [refused(variable: "pair.first", written: 7, line: 8)],
      ),
      #(
        "a helper that advances the clock",
        [
          "game_client.send(game: first, body: <<>>)",
          "wrappers.pass_time(time:)",
        ],
        [refused(variable: "first", written: 7, line: 8)],
      ),
      #(
        "each advance with the send still unread",
        [
          "game_client.send(game: first, body: <<>>)",
          advance,
          advance,
        ],
        [
          refused(variable: "first", written: 7, line: 8),
          refused(variable: "first", written: 7, line: 9),
        ],
      ),
      #(
        "two connections written and neither read",
        [
          "game_client.send(game: first, body: <<>>)",
          "game_client.send(game: second, body: <<>>)",
          advance,
        ],
        [
          refused(variable: "first", written: 7, line: 9),
          refused(variable: "second", written: 8, line: 9),
        ],
      ),
    ],
    fn(row) {
      let #(reason, body, expected) = row
      assert found(body) == expected as reason
    },
  )
}

pub fn a_read_of_the_same_connection_clears_the_pair_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  list.each(
    [
      #("a read of the connection", [
        "game_client.send(game: first, body: <<>>)",
        "game_client.read(game: first)",
        advance,
      ]),
      #("a read that gives the connection without its label", [
        "game_client.send(game: first, body: <<>>)",
        "game_client.read(first)",
        advance,
      ]),
      #("a helper of the support module that reads", [
        "game_client.send(game: first, body: <<>>)",
        "wrappers.look(game: first)",
        advance,
      ]),
      #("a helper that sends and then reads", [
        "wrappers.nudge_and_look(game: first)",
        advance,
      ]),
      #("a send nobody advances after", [
        "game_client.send(game: first, body: <<>>)",
        "game_client.read(game: first)",
      ]),
      #("a send after the advance", [
        advance,
        "game_client.send(game: first, body: <<>>)",
      ]),
      #("an advance with nothing written", [advance]),
    ],
    fn(row) {
      let #(reason, body) = row
      assert found(body) == [] as reason
    },
  )
}

pub fn a_read_of_another_connection_clears_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  assert found([
      "game_client.send(game: first, body: <<>>)",
      "game_client.send(game: second, body: <<>>)",
      "game_client.read(game: second)",
      advance,
    ])
    == [refused(variable: "first", written: 7, line: 10)]
    as "a read of the second connection leaves the first unread"
  assert found([
      "game_client.send(game: first, body: <<>>)",
      "game_client.send(game: second, body: <<>>)",
      "game_client.read(game: first)",
      advance,
    ])
    == [refused(variable: "second", written: 8, line: 10)]
    as "and a read of the first leaves the second unread"
  assert found([
      "game_client.send(game: first, body: <<>>)",
      "game_client.read(game: second)",
      advance,
    ])
    == [refused(variable: "first", written: 7, line: 9)]
    as "a read of a connection never written does not clear the one that was"
}

pub fn a_support_wrapper_that_ends_unread_counts_as_a_send_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  list.each(
    [
      #(
        "a wrapper that ends with a send, its parameter named otherwise",
        ["wrappers.nudge(client: first)", advance],
        [refused(variable: "first", written: 7, line: 8)],
      ),
      #(
        "a wrapper of a wrapper",
        ["wrappers.nudge_twice(game: first)", advance],
        [refused(variable: "first", written: 7, line: 8)],
      ),
      #(
        "the wrapper's own connection is the one the caller gives",
        [
          "wrappers.nudge(client: second)",
          "game_client.read(game: first)",
          advance,
        ],
        [refused(variable: "second", written: 7, line: 9)],
      ),
      #(
        "a wrapper, then a read of the connection by the wrapper's reader",
        [
          "wrappers.nudge(client: first)",
          "wrappers.look(game: first)",
          advance,
        ],
        [],
      ),
    ],
    fn(row) {
      let #(reason, body, expected) = row
      assert found(body) == expected as reason
    },
  )
}

pub fn a_shorthand_label_names_its_variable_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  assert found(["game_client.send(game:, body: <<>>)", advance])
    == [refused(variable: "game", written: 7, line: 8)]
    as "a send by `game:` is a send of the variable `game`"
  assert found([
      "game_client.send(game:, body: <<>>)",
      "game_client.read(game:)",
      advance,
    ])
    == []
    as "and a read by `game:` reads it"
  assert found([
      "game_client.send(game: first, body: <<>>)",
      "game_client.read(game:)",
      advance,
    ])
    == [refused(variable: "first", written: 7, line: 9)]
    as "a read by `game:` is a read of `game` only, not of the connection `first`"
  assert found([
      "game_client.send(game:, body: <<>>)",
      "game_client.read(game: first)",
      advance,
    ])
    == [refused(variable: "game", written: 7, line: 9)]
    as "and the shorthand send is not read by a read of `first`"
}

pub fn the_real_test_tree_has_no_unread_send_before_an_advance_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("code_rule")
  let sites =
    press_advance_rule.breaches(files: repository.sources(["test", "dev"]))
  rule_report.check_breaches(
    rule: "press_advance",
    breaches: list.drop(sites, press_advance_rule.most_rows),
  )
}

pub fn the_ally_and_tag_tests_read_before_they_advance_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("code_rule")
  let paths = [
    "test/root/game_wire_ally_proc_test.gleam",
    "test/root/game_wire_tag_test.gleam",
  ]
  let sites =
    press_advance_rule.breaches(files: repository.sources(["test", "dev"]))
    |> list.filter(fn(breach) { list.contains(paths, breach.path) })
  rule_report.check_breaches(rule: "press_advance", breaches: sites)
}
