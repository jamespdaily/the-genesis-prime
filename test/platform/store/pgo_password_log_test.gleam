//// The database password in the pool pog starts (`vendor/pgo`): the server's log never prints
//// it, and the handshake still answers with it.
////
//// ```text
//// pool ──► pgo_pool_sup ──► connection_sup ──► connection ◄── `boom`: crash, three reports
////                   ├────► connection_starter
////                   └────► type_server
//// ```
////
//// - A crashed connection is logged by the process, its crash report and its supervisor's
////   report, which print the connection's state and start arguments
////   (`test/fixture/otp_log/c5_pgo_crash_prints_the_password.txt`).
//// - A process of the pool printed as `sys:get_status` prints its state and its start
////   arguments (`vendor/pgo/src/pgo_pool_sup.erl`, `pgo_type_server.erl`).
//// - The handshake answers a cleartext, md5 or scram-sha-256 request with the password given,
////   read by a stand-in server (`vendor/pgo/src/pgo_handler.erl`).
////
//// Erlang's own term printing and `sys` have no Gleam library, so the support is
//// `pgo_password_log_ffi.erl`, each external with its exact type here.

import gleam/erlang/process.{type Pid}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import pog
import root/ask_support
import support/database_support
import support/event_wait
import tools/log_capture
import tools/open_wait
import tools/owned_test

/// How a connection of the pool crashes: killed by a message it has no clause for, or by a
/// scram handshake whose password the SASLprep check of RFC 4013 refuses.
type Crash {
  ConnectionKilled
  ScramRefused
}

/// The rows of the crash test: the password each plants, each a form of value that prints
/// differently: a short one, one of 97 characters that prints on a line of its own (capture
/// c5b), one with a quote and a backslash that Erlang escapes, and one with a character outside
/// Latin-1, which prints as numbers. The last two are refused by the scram check, one for a
/// character outside Latin-1 (which the check reads as bytes) and one for a tab.
fn planted_values() -> List(#(String, Crash, String)) {
  [
    #("a short value", ConnectionKilled, "ZZSECRETZZ"),
    #(
      "a value of 97 characters",
      ConnectionKilled,
      "ZZ" <> string.repeat("abcdefghij", 9) <> "abc" <> "ZZ",
    ),
    #(
      "a value with a quote and a backslash",
      ConnectionKilled,
      "ZZ\"SECRET\\ZZ",
    ),
    #(
      "a value with a character outside Latin-1",
      ConnectionKilled,
      "ZZ€SECRETZZ",
    ),
    #(
      "a scram request for a value with a character outside Latin-1",
      ScramRefused,
      "ZZ€SECRETZZ",
    ),
    #("a scram request for a value with a tab", ScramRefused, "ZZ\tSECRETZZ"),
  ]
}

/// The processes of a pool, by role: the pool, its supervisor, the supervisor of the
/// connections, the connection starter, the type server and the connection.
fn roles() -> List(String) {
  [
    "pool",
    "pgo_pool_sup",
    "connection_sup",
    "connection_starter",
    "type_server",
    "connection",
  ]
}

/// The reports one crashed process leaves, by the label each carries: the state machine's
/// terminating report, the crash report of the process and the supervisor's report of the
/// child that ended.
fn crash_labels() -> List(String) {
  [
    "{gen_statem,terminate}",
    "{proc_lib,crash}",
    "{supervisor,child_terminated}",
  ]
}

pub fn a_pool_connection_that_crashes_logs_no_password_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(planted_values(), fn(row) {
    let #(reason, how, password) = row
    let forms = logged_forms_of_a_crash(how, password)
    assert forms == []
      as {
        "the log of a crashed connection holds the password, "
        <> reason
        <> ", "
        <> string.join(forms, ", ")
      }
  })
}

pub fn no_process_of_the_pool_holds_the_password_in_what_it_prints_test() -> Nil {
  use <- owned_test.run(60_000)
  // The pool needs a server that answers: the connection starter and the type server answer
  // `sys` only once the first connection has loaded the types.
  let settings = database_support.settings()
  let password = option.unwrap(settings.password, "ZZSECRETZZ")
  let pool =
    database_support.config(
      for: database_support.Settings(..settings, password: Some(password)),
      database: "postgres",
      pool_name: process.new_name("pgo_password_log_status_pool"),
      pool_size: 1,
    )
    |> started
  event_wait.until("the pool's connection is started", fn() {
    list.length(pool_processes(pool)) == list.length(roles())
  })
  let processes = pool_processes(pool)
  assert list.sort(
      list.map(processes, fn(process) { process.0 }),
      string.compare,
    )
    == list.sort(roles(), string.compare)
    as "the pool, its supervisors, the starter, the type server and a connection"
  list.each(processes, fn(process) {
    let #(role, pid) = process
    let forms = leaked_forms(printed_status(pid), password)
    assert forms == []
      as {
        "the status of the "
        <> role
        <> " holds the password, "
        <> string.join(forms, ", ")
      }
  })
}

/// How the stand-in server asks for the password.
type Request {
  Cleartext
  Md5
  ScramSha256
}

/// What the stand-in server made of the client's answer: right for the password it was given,
/// or wrong, with the answer it read.
type Verdict {
  Verified
  Wrong(answer: String)
}

pub fn a_connection_answers_a_password_request_with_the_password_it_was_given_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #("cleartext", Cleartext, Some("ZZSECRETZZ")),
    #("md5", Md5, Some("ZZSECRETZZ")),
    #("scram-sha-256", ScramSha256, Some("ZZSECRETZZ")),
    #("a pool with no password asks cleartext", Cleartext, None),
  ]
  list.each(rows, fn(row) {
    let #(reason, request, password) = row
    let port = start_server(request, "pgo_user", option.unwrap(password, ""))
    let pool =
      pog.default_config(process.new_name("pgo_password_log_handshake_pool"))
      |> pog.host("127.0.0.1")
      |> pog.port(port)
      |> pog.user("pgo_user")
      |> pog.database("d")
      |> pog.pool_size(1)
      |> pog.password(password)
      |> started
    let verdict =
      open_wait.named(
        "the verdict of the stand-in server at port " <> int.to_string(port),
        fn() { first_verdict(port) },
      )
    case verdict {
      Verified -> Nil
      Wrong(answer:) ->
        panic as { "the answer is wrong, " <> reason <> ": " <> answer }
    }
    process.kill(pool)
  })
}

/// The forms of the password the log of a crashed connection holds. For `ConnectionKilled`: a
/// pool on a refused port, and the connection crashed by a message it has no clause for. For
/// `ScramRefused`: a pool on the stand-in server that asks for scram, whose connection crashes
/// by itself. The lines every process logged are read until the three reports of the crash are
/// in.
fn logged_forms_of_a_crash(how: Crash, password: String) -> List(String) {
  let lines = process.new_subject()
  let capture = log_capture.start_all(into: lines)
  let port = case how {
    ConnectionKilled -> 1
    ScramRefused -> start_server(ScramSha256, "u", password)
  }
  let pool =
    pog.default_config(process.new_name("pgo_password_log_crash_pool"))
    |> pog.host("127.0.0.1")
    |> pog.port(port)
    |> pog.user("u")
    |> pog.database("d")
    |> pog.pool_size(1)
    |> pog.password(Some(password))
    |> started
  let crashed = case how {
    ConnectionKilled -> {
      event_wait.until("the pool's connection is started", fn() {
        list.length(pool_processes(pool)) == list.length(roles())
      })
      let assert Ok(connection) =
        list.key_find(pool_processes(pool), "connection")
        as "the pool has a connection"
      crash(connection)
      pid_text(connection)
    }
    ScramRefused -> "non_valid_scram_password"
  }
  let texts = lines_until_crash_reported(lines, crashed, [])
  log_capture.stop(capture)
  process.kill(pool)
  list.flat_map(texts, leaked_forms(_, password)) |> list.unique
}

/// Reads log lines until each report of a crash is among them, each naming `crashed` (the
/// crashed process, or its reason), and returns every line read. A report that does not come
/// ends the test, by its deadline, with what it waited for.
fn lines_until_crash_reported(
  lines: process.Subject(#(String, String, List(#(String, String)))),
  crashed: String,
  read: List(String),
) -> List(String) {
  let reported =
    list.all(crash_labels(), fn(label) {
      list.any(read, fn(text) {
        string.contains(text, label) && string.contains(text, crashed)
      })
    })
  case reported {
    True -> read
    False -> {
      let #(_level, text, _metadata) =
        open_wait.received(lines, "the reports of the crash naming " <> crashed)
      lines_until_crash_reported(lines, crashed, [text, ..read])
    }
  }
}

/// Starts the pool, ended with the test.
fn started(config: pog.Config) -> Pid {
  let assert Ok(started) = pog.start(config) as "the pool started"
  process.unlink(started.pid)
  ask_support.guard_with(started.pid, fn() { process.kill(started.pid) })
  started.pid
}

@external(erlang, "pgo_password_log_ffi", "pool_processes")
fn pool_processes(pool: Pid) -> List(#(String, Pid))

@external(erlang, "pgo_password_log_ffi", "printed_status")
fn printed_status(pid: Pid) -> String

@external(erlang, "pgo_password_log_ffi", "leaked_forms")
fn leaked_forms(text: String, password: String) -> List(String)

@external(erlang, "pgo_password_log_ffi", "pid_text")
fn pid_text(pid: Pid) -> String

@external(erlang, "pgo_password_log_ffi", "crash")
fn crash(connection: Pid) -> Nil

/// Starts a server on a free local port that asks the way `request` says for the password of
/// `user` and checks the answer against `password`, and returns its port.
@external(erlang, "pgo_password_log_ffi", "start_server")
fn start_server(request: Request, user: String, password: String) -> Int

/// The verdict of the first handshake the server at `port` finished.
@external(erlang, "pgo_password_log_ffi", "first_verdict")
fn first_verdict(port: Int) -> Verdict
