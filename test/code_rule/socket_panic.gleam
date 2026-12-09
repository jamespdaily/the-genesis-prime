//// The socket-failure rule: in the bot's two socket clients, `dev/bots/game_client.gleam`
//// and `dev/bots/login_client.gleam`, the error of a socket call is never turned into a text
//// panic or a `let assert` mismatch. It is raised as a `socket_failure.Failure`, which a tool
//// tells from a bug in the bot.
////
//// ```
//// a file of the two ─▶ each `let assert` or `assert` holding a socket call ─▶ a breach at it
////                  └─▶ each `panic` in an `Error` or catch-all clause of a ─▶ a breach at the
////                      `case` on a socket call                                 `panic`
//// ```
////
//// A socket call is `mug.connect`, `send`, `receive` or `receive_exact`, `socket_read`'s
//// `receive`, `looking`, `looking_told` or `receive_exactly`, and the game client's own
//// `poll` and `poll_open`; a call inside a closure given to one (`frame_reader.read`'s `next`)
//// is held by the statement that holds the closure.
//// What the rule does not read: a `panic` in an `Ok` clause (a message the test does not
//// read is data, not a socket failure), a `let assert` or `assert` of a protocol value, a socket result
//// bound to a name before it is matched or asserted, a local helper other than `poll` and
//// `poll_open` that returns a socket error, and any other file.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import glance
import gleam/bool
import gleam/int
import gleam/list

const clients = ["dev/bots/game_client.gleam", "dev/bots/login_client.gleam"]

/// Each `let assert` and `assert` that holds a socket call, and each `panic` in an `Error` or
/// catch-all clause of a `case` on a socket call, in one of the two clients; a file elsewhere
/// has none.
pub fn breaches(file: SourceFile) -> List(Breach) {
  use <- bool.guard(when: !list.contains(clients, file.path), return: [])
  let module = syntax.parse(file)
  let calls =
    list.append(
      syntax.references_to(module:, from: ["mug"], named: [
        "connect", "send", "receive", "receive_exact",
      ]),
      syntax.references_to(module:, from: ["bots/socket_read"], named: [
        "receive", "looking", "looking_told", "receive_exactly",
      ]),
    )
    |> list.map(fn(call) { syntax.location_of(call).start })
    |> list.append(local_calls(module))
  let holds = fn(span: glance.Span) {
    list.any(calls, fn(at) { at >= span.start && at <= span.end })
  }
  let expressions = syntax.expressions(module)
  let panics =
    list.filter_map(expressions, fn(expression) {
      case expression {
        glance.Panic(location:, ..) -> Ok(location)
        _ -> Error(Nil)
      }
    })
  let error_bodies =
    list.flat_map(expressions, fn(expression) {
      case expression {
        glance.Case(subjects:, clauses:, ..) ->
          case
            list.any(subjects, fn(subject) { holds(syntax.span_of(subject)) })
          {
            True ->
              clauses
              |> list.filter(fn(clause) { reads_error(clause) })
              |> list.map(fn(clause) { syntax.span_of(clause.body) })
            False -> []
          }
        _ -> []
      }
    })
  let in_error = fn(panic_at: glance.Span) {
    list.any(error_bodies, fn(body) {
      panic_at.start >= body.start && panic_at.end <= body.end
    })
  }
  let asserts =
    syntax.let_asserts(module)
    |> list.filter(fn(statement) {
      holds(glance.Span(statement.start, statement.end))
    })
    |> list.map(fn(statement) { statement.start })
  let bare_asserts =
    syntax.asserts(module)
    |> list.filter(holds)
    |> list.map(fn(span) { span.start })
  [
    asserts,
    bare_asserts,
    list.filter(panics, in_error) |> list.map(fn(span) { span.start }),
  ]
  |> list.flatten
  |> fn(offsets) { syntax.lines_of(text: file.text, byte_offsets: offsets) }
  |> list.sort(int.compare)
  |> list.map(fn(line) { Breach(path: file.path, line:, rule: "socket_panic") })
}

/// Where the module calls `poll` or `poll_open`, the game client's own reads of its socket.
fn local_calls(module: glance.Module) -> List(Int) {
  list.filter_map(syntax.references(module), fn(reference) {
    case reference {
      syntax.Unqualified(location:, name: "poll")
      | syntax.Unqualified(location:, name: "poll_open") -> Ok(location.start)
      _ -> Error(Nil)
    }
  })
}

fn reads_error(clause: glance.Clause) -> Bool {
  list.any(list.flatten(clause.patterns), fn(pattern) {
    case pattern {
      glance.PatternVariant(constructor: "Error", ..)
      | glance.PatternDiscard(..)
      | glance.PatternVariable(..) -> True
      _ -> False
    }
  })
}
