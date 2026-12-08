//// The socket-failure rule over planted files and over the real clients.

import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/socket_panic
import gleam/list
import tools/owned_test
import unitest

pub fn no_bot_path_socket_error_is_turned_into_a_text_panic_or_a_match_error_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  // Planted: the breaches are lines 4, 7, 18, 24, 44, 48 and 56; the others are each a case the rule leaves.
  let lines = [
    "import bots/socket_read",
    "import mug",
    "pub fn sends(socket) {",
    "  let assert Ok(Nil) = mug.send(socket, <<1>>) as \"closed\"",
    "}",
    "pub fn reads_through_the_reader(socket, limit) {",
    "  let assert Ok(frames) =",
    "    frame_reader.read(have: <<>>, count: 1, next: fn() {",
    "      socket_read.receive(socket:, limit:, what: \"a frame\")",
    "    })",
    "    as \"the server wrote the frame\"",
    "  frames",
    "}",
    "pub fn checks(socket) {",
    "  case mug.receive(socket, timeout_milliseconds: 0) {",
    "    Ok(_) -> panic as \"the server wrote a message the test does not read\"",
    "    Error(mug.Timeout) -> Nil",
    "    Error(error) -> panic as mug.describe_error(error)",
    "  }",
    "}",
    "pub fn connects(port) {",
    "  case mug.connect(options(port)) {",
    "    Ok(socket) -> socket",
    "    Error(error) -> panic as { \"no connect: \" <> string.inspect(error) }",
    "  }",
    "}",
    "pub fn typed(socket) {",
    "  case mug.send(socket, <<1>>) {",
    "    Ok(Nil) -> Nil",
    "    Error(error) -> socket_failure.fail(socket_failure.Closed(during: \"x\"))",
    "  }",
    "}",
    "pub fn protocol(frames) {",
    "  let assert [hello] = frames as \"one frame\"",
    "  let assert Ok(decoded) = server_hello.decode(hello.body) as \"decodes\"",
    "  decoded",
    "}",
    "pub fn leaves(socket) {",
    "  mug.shutdown(socket) |> result.unwrap(Nil)",
    "}",
    "pub fn waits(game, have) {",
    "  case poll_open(game:, have:) {",
    "    Ok(found) -> found",
    "    Error(error) -> panic as mug.describe_error(error)",
    "  }",
    "}",
    "pub fn asserts_a_send(socket) {",
    "  assert mug.send(socket, <<1>>) == Ok(Nil)",
    "}",
    "pub fn asserts_a_protocol_value(frames) {",
    "  assert frames == [<<1>>]",
    "}",
    "pub fn catches_all(socket) {",
    "  case mug.receive(socket, timeout_milliseconds: 0) {",
    "    Ok(found) -> found",
    "    other -> panic as string.inspect(other)",
    "  }",
    "}",
  ]
  let clients = ["dev/bots/game_client.gleam", "dev/bots/login_client.gleam"]
  list.each(clients, fn(path) {
    assert planted.lines(socket_panic.breaches(planted.file(path, lines)))
      == [4, 7, 18, 24, 44, 48, 56]
      as {
        "the let asserts and asserts of socket calls and the panics of their errors: "
        <> path
      }
  })
  assert socket_panic.breaches(planted.file("dev/bots/sitting_bot.gleam", lines))
    == []
    as "a file other than the two clients is not read"
  // The real clients.
  rule_report.check_breaches(
    rule: "socket_panic",
    breaches: repository.sources(under: ["dev/bots"])
      |> list.flat_map(socket_panic.breaches),
  )
}
