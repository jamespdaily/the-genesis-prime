//// The pong-barrier rule: a test module that reads to a pong with `game_client.read_until_pong`
//// or `read_through_pong` is a breach unless the function that reads is on the list, and the
//// list can only shrink: a row count other than its most, a repeated row, a row out of order
//// and a row for a function that reads no pong are breaches. Every case is planted in a made-up
//// file; the last test runs the rule over the real tree and its real list.

import code_rule/planted
import code_rule/pong_barrier.{Listed}
import code_rule/repository
import code_rule/source.{type SourceFile}
import gleam/int
import gleam/list
import owned_test
import unitest

/// A planted test module `test/planted_test.gleam` whose one function `a_test` runs `body`
/// (its first line is line 5), after the imports given.
fn module_reading(
  imports imports: List(String),
  body body: List(String),
) -> SourceFile {
  planted.file(
    "test/planted_test.gleam",
    list.flatten([imports, [""], ["pub fn a_test() {"], body, ["}"]]),
  )
}

const read = "  game_client.read_until_pong(game:, have:, number: 1)"

pub fn a_pong_read_in_a_test_module_is_a_breach_unless_its_function_is_listed_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let whole_server = ["import game_client", "import login_support"]
  let listed = [Listed(module: "planted_test", function: "a_test", line: 1)]
  list.each(
    [
      #(
        module_reading(imports: whole_server, body: [read]),
        [],
        [5],
        "the qualified `game_client.read_until_pong` is a breach at its line",
      ),
      #(
        module_reading(imports: whole_server, body: [
          "  game_client.read_through_pong(game:, have:, number: 1)",
        ]),
        [],
        [5],
        "`read_through_pong` is a breach as well",
      ),
      #(
        module_reading(
          imports: [
            "import game_client.{read_until_pong}",
            "import login_support",
          ],
          body: ["  read_until_pong(game:, have:, number: 1)"],
        ),
        [],
        [5],
        "the unqualified imported form is a breach",
      ),
      #(
        module_reading(
          imports: ["import game_client", "import game_wire_support"],
          body: [read],
        ),
        [],
        [5],
        "a module that imports `game_wire_support` is a whole-server module too",
      ),
      #(
        module_reading(imports: ["import game_client"], body: [read]),
        [],
        [4],
        "a module that imports neither `login_support` nor `game_wire_support` is read too",
      ),
      #(
        planted.file("test/x_support.gleam", [
          "import game_client",
          "",
          "pub fn read_after(game game, have have) {",
          read,
          "}",
        ]),
        [],
        [4],
        "a support module's helper that reads a pong is a breach as well",
      ),
      #(
        planted.file("test/game_wire_support.gleam", [
          "import game_client",
          "",
          "pub fn read_settled() {",
          read,
          "}",
          "",
          "pub fn press_and_fire() {",
          read,
          "}",
        ]),
        [],
        [8],
        "`game_wire_support`'s `read_settled` is made of pongs, but its other functions are not exempt",
      ),
      #(
        planted.file("test/game_wire_settled_test.gleam", [
          "import game_client",
          "import login_support",
          "",
          "pub fn a_test() {",
          read,
          "}",
        ]),
        [],
        [],
        "the primitive's own tests read a pong, to show what it misses",
      ),
      #(
        module_reading(imports: whole_server, body: [read]),
        listed,
        [],
        "a function on the list may read a pong",
      ),
      #(
        module_reading(imports: whole_server, body: [
          "  game_client.read_until(game:, have:, found: fn(_) { True })",
        ]),
        [],
        [],
        "a read to a named frame is no pong read",
      ),
    ],
    fn(row) {
      let #(file, listed, expected, reason) = row
      assert planted.lines(pong_barrier.breaches(
          files: [file],
          listed:,
          most_rows: 1,
        ))
        == expected
        as reason
    },
  )
}

pub fn the_pong_barrier_list_is_exactly_its_most_and_a_row_for_a_function_with_no_pong_read_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let reading =
    module_reading(
      imports: ["import game_client", "import login_support"],
      body: [
        read,
      ],
    )
  let both =
    planted.file("test/planted_test.gleam", [
      "import game_client",
      "import login_support",
      "",
      "pub fn a_test() {",
      read,
      "}",
      "",
      "pub fn b_test() {",
      read,
      "}",
    ])
  let silent =
    module_reading(
      imports: ["import game_client", "import login_support"],
      body: [
        "  Nil",
      ],
    )
  let row = fn(function, line) {
    Listed(module: "planted_test", function:, line:)
  }
  list.each(
    [
      #(
        both,
        [row("a_test", 1), row("b_test", 2)],
        1,
        [2],
        "a second row past the most of 1 is a breach at that row",
      ),
      #(
        both,
        [row("a_test", 1), row("b_test", 2)],
        3,
        [2],
        "fewer rows than the most is a breach at the last row, so a gone row is no slack",
      ),
      #(
        reading,
        [row("a_test", 1), row("a_test", 2)],
        2,
        [2],
        "a repeated row is a breach at the repeat",
      ),
      #(
        both,
        [row("b_test", 1), row("a_test", 2)],
        2,
        [2],
        "a row out of order is a breach at it",
      ),
      #(
        silent,
        [row("a_test", 1)],
        1,
        [1],
        "a row for a function that reads no pong is a stale row, a breach at its line",
      ),
      #(
        reading,
        [Listed(module: "gone_test", function: "a_test", line: 1)],
        1,
        [1, 5],
        "a row for a module that is gone is stale, and the read it never covered is a breach",
      ),
    ],
    fn(row) {
      let #(file, listed, most_rows, expected, reason) = row
      let breaches = pong_barrier.breaches(files: [file], listed:, most_rows:)
      assert list.sort(
          list.map(breaches, fn(breach) { breach.line }),
          int.compare,
        )
        == expected
        as reason
      assert list.all(breaches, fn(breach) {
        breach.path == pong_barrier.list_path || breach.path == file.path
      })
        as "a breach of the list is at the list's path and the rest at the file's"
    },
  )
}

pub fn the_real_tests_read_no_pong_outside_the_list_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let listed =
    pong_barrier.parse_list(text: source.read(pong_barrier.list_path))
  let breaches =
    pong_barrier.breaches(
      files: repository.sources(["test"]),
      listed:,
      most_rows: pong_barrier.most_rows,
    )
  assert breaches == []
    as { int.to_string(list.length(breaches)) <> " breaches" }
}
