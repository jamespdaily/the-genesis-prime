//// The soak server's password filter (`soak/soak_log_filter`): what it blanks in a log event,
//// and that, once installed, no log handler sees the password. A crash report of the database
//// client's process (pgo's pool) holds the process's state, which holds the connection options,
//// whose `password` is the scratch database's. Layer: the term rule, then the logger. Expected
//// values come from these places.
//// - The blank value is the empty binary, `<<>>`: an event keeps its shape and loses the
////   secret.
//// - The shapes are those of the options pgo takes (`pgo:pool_config()`, a map with a
////   `password` key; `pgo_handler`'s option list with `{password, _}`) and of OTP's reports
////   (a map of a report, the format string and argument list of a plain event).
//// - Terms are compared as terms, not as printed text: the order a map prints its keys in is
////   the VM's, not the test's.

import genesis_prime/platform/step/runtime
import gleam/dynamic.{type Dynamic}
import gleam/erlang/atom
import gleam/erlang/process
import gleam/list
import gleam/string
import soak/soak_log_filter
import support/already_there
import tools/log_capture
import tools/owned_test
import unitest

const secret = "s3cr3t-pa55"

fn atom(name: String) -> Dynamic {
  atom.to_dynamic(atom.create(name))
}

fn text(value: String) -> Dynamic {
  dynamic.string(value)
}

fn map(pairs: List(#(String, Dynamic))) -> Dynamic {
  dynamic.properties(list.map(pairs, fn(pair) { #(atom(pair.0), pair.1) }))
}

fn tuple(items: List(Dynamic)) -> Dynamic {
  dynamic.array(items)
}

pub fn the_password_filter_blanks_a_password_key_wherever_a_log_event_holds_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let options = fn(password) {
    map([#("user", text("postgres")), #("password", password)])
  }
  let kept = options(text(secret))
  let blank = options(text(""))
  let rows = [
    #(kept, blank, "an atom key of a map"),
    #(
      dynamic.properties([#(text("password"), text(secret))]),
      dynamic.properties([#(text("password"), text(""))]),
      "a binary key of a map",
    ),
    #(
      map([#("password", dynamic.list([dynamic.int(115), dynamic.int(51)]))]),
      map([#("password", text(""))]),
      "a password held as a string of characters, which prints as text",
    ),
    #(
      dynamic.list([
        tuple([atom("user"), text("postgres")]),
        tuple([atom("password"), text(secret)]),
      ]),
      dynamic.list([
        tuple([atom("user"), text("postgres")]),
        tuple([atom("password"), text("")]),
      ]),
      "a {password, Value} pair of an option list",
    ),
    #(
      tuple([
        atom("state"),
        dynamic.list([
          tuple([atom("pool"), kept]),
          tuple([atom("tries"), dynamic.int(3)]),
        ]),
        map([#("config", kept)]),
      ]),
      tuple([
        atom("state"),
        dynamic.list([
          tuple([atom("pool"), blank]),
          tuple([atom("tries"), dynamic.int(3)]),
        ]),
        map([#("config", blank)]),
      ]),
      "nested in a list, a tuple and a map inside a record-like state, as in a pool's state",
    ),
    #(
      map([
        #(
          "msg",
          tuple([atom("report"), map([#("state", tuple([atom("s"), kept]))])]),
        ),
        #("meta", map([#("pid", text("x"))])),
      ]),
      map([
        #(
          "msg",
          tuple([atom("report"), map([#("state", tuple([atom("s"), blank]))])]),
        ),
        #("meta", map([#("pid", text("x"))])),
      ]),
      "inside a whole event's report",
    ),
    #(
      tuple([
        dynamic.list([dynamic.int(126), dynamic.int(112)]),
        dynamic.list([kept]),
      ]),
      tuple([
        dynamic.list([dynamic.int(126), dynamic.int(112)]),
        dynamic.list([blank]),
      ]),
      "in the argument list of a format string",
    ),
    #(
      map([
        #("user", text("postgres")),
        #("passwords", text("kept")),
        #("host", atom("password")),
      ]),
      map([
        #("user", text("postgres")),
        #("passwords", text("kept")),
        #("host", atom("password")),
      ]),
      "an event with no password key is unchanged, a key that only starts with the word and a value that is the word too",
    ),
  ]
  list.each(rows, fn(row) {
    let #(event, expected, reason) = row
    let blanked = soak_log_filter.blank(event)
    assert blanked == expected as reason
    assert !string.contains(runtime.term_text(blanked), secret)
      as { reason <> ": the secret is not left" }
  })
}

pub fn an_installed_password_filter_hides_a_password_from_every_log_handler_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("serial")
  let lines = process.new_subject()
  let capture = log_capture.start_all(into: lines)
  soak_log_filter.install()
  log_state(secret)
  soak_log_filter.remove()
  log_state(secret)
  log_capture.stop(capture)
  let seen =
    already_there.drained(
      lines,
      because: "a log call runs the primary filters and the handlers in the calling process, which is the test's own",
    )
    |> list.map(fn(line) { line.1 })
    |> list.filter(string.contains(_, "soak-filter-test"))
  let assert [filtered, unfiltered] = seen
    as "the handler saw the test's two events, one after each log call"
  assert !string.contains(filtered, secret)
    as "with the filter installed no handler sees the password"
  assert string.contains(filtered, "password => <<>>")
    as "the password's value is blank in what the handler saw"
  assert string.contains(unfiltered, secret)
    as "with the filter removed the handler sees the password, so the test could fail"
}

/// Logs a report whose state holds a `password`, as a crashed process's report does.
@external(erlang, "soak_log_filter_test_ffi", "log_state")
fn log_state(password: String) -> Nil
