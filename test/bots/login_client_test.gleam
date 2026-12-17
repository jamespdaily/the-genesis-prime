//// How the scripted client takes a refusal of its STS login (`bots/login_client`): a reply
//// of status 400 or more raises `socket_failure.Refused` and no other reply does. Expected
//// values come from these places.
//// - The client reads a reply of status 400 or more as an error reply, and the Error element's
////   `code` attribute as its code (StsConnLib64.MT.dll!0x18002de60, `client-facts.toml`).
//// - The server refuses an unknown name at LoginStart and a wrong password at KeyData with
////   Error 3002 (StsConnLib64.MT.dll!0x180003d30, 0x1400b2f20; `sts_connection`'s own
////   tests), and answers Error 42 for its own timeouts (0x1400b2f20, 0x1400b3070).
//// - The replies of the pure test are written out here in the library's own text, and the
////   whole-server test reads the replies the real login server writes after a failed step.

import bots/login_client.{type Ports}
import bots/row_rule
import bots/scripted_client.{type Reply}
import bots/socket_failure.{type Failure}
import bots/socket_read
import exception.{type Exception}
import gleam/bit_array
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/string
import root/ask_support
import support/driven_time
import support/login_support
import support/login_vectors as vector
import tools/open_wait
import tools/owned_test

/// What a login ends with: the login, or the failure its socket raised, or the exception of
/// a bug in the bot.
type Ended =
  Result(scripted_client.StsLogin, Result(Failure, Exception))

/// What the reader does with a reply.
type Reading {
  /// It gives the reply back.
  Given
  /// It raises a refusal whose `during` holds every one of these words, after `frames_seen`
  /// replies.
  Raised(words: List(String), frames_seen: Int)
}

/// How a piece of work ended, when it did not end as the test expected.
fn ending_words(ended: Result(a, Result(Failure, Exception))) -> String {
  case ended {
    Ok(_) -> "it gave a value"
    Error(Ok(failure)) -> row_rule.describe_failure(failure)
    Error(Error(exception.Errored(raised))) ->
      "a bug of the bot: " <> ask_support.panic_message(raised)
    Error(Error(exception.Thrown(_))) -> "a throw"
    Error(Error(exception.Exited(_))) -> "an exit"
  }
}

/// A reply in the library's text: `STS/1.0 <status>`, the `s` header with R, the `l` header,
/// a blank line and the body.
fn reply_in(
  status status: String,
  sequence sequence: Int,
  body body: String,
) -> Reply {
  let text =
    "STS/1.0 "
    <> status
    <> "\r\ns:"
    <> int.to_string(sequence)
    <> "R\r\nl:"
    <> int.to_string(bit_array.byte_size(<<body:utf8>>))
    <> "\r\n\r\n"
    <> body
  let assert Ok(reply) = scripted_client.read_reply(<<text:utf8>>)
    as "the text is one whole reply"
  reply
}

/// The body of an error reply with the attributes the library writes.
fn error_body(code code: String) -> String {
  "<Error code=\""
  <> code
  <> "\" server=\"0\" module=\"0\" line=\"0\" text=\"\"/>\n"
}

pub fn a_reply_of_status_400_or_more_is_a_refusal_whatever_it_holds_and_a_good_reply_is_not_test() -> Nil {
  use <- owned_test.run(10_000)
  let key_data = "<Reply>\n<KeyData>AAAA</KeyData>\n</Reply>\n"
  let cases = [
    #(
      reply_in(status: "200 OK", sequence: 2, body: key_data),
      "KeyData",
      1,
      Given,
      "a success is no refusal",
    ),
    #(
      reply_in(status: "399 Odd", sequence: 2, body: key_data),
      "KeyData",
      1,
      Given,
      "399 is below the 400 the client reads as an error",
    ),
    #(
      reply_in(status: "400 Error", sequence: 1, body: error_body(code: "3002")),
      "LoginStart",
      0,
      Raised(words: ["LoginStart", "3002"], frames_seen: 0),
      "status 400 with Error 3002 is a refusal that names the request and the code",
    ),
    #(
      reply_in(status: "500 Error", sequence: 3, body: error_body(code: "42")),
      "LoginFinish",
      2,
      Raised(words: ["LoginFinish", "42"], frames_seen: 2),
      "status 500 with Error 42 is a refusal at LoginFinish",
    ),
    #(
      reply_in(status: "400 Error", sequence: 2, body: key_data),
      "KeyData",
      1,
      Raised(words: ["KeyData", "unknown"], frames_seen: 1),
      "status 400 with no Error element is a refusal whose code is unknown",
    ),
  ]
  list.each(cases, fn(row) {
    let #(reply, request, replies_read, expected, why) = row
    let ended =
      socket_failure.rescued(fn() {
        login_client.accepted(reply:, request:, replies_read:)
      })
    case expected, ended {
      Given, Ok(given) -> {
        assert given == reply as why
      }
      Raised(words:, frames_seen:),
        Error(Ok(socket_failure.Refused(during:, frames_seen: seen)))
      -> {
        assert list.all(words, string.contains(during, _))
          as { why <> ": " <> during }
        assert seen == frames_seen as { why <> ": the replies already read" }
      }
      _, _ -> panic as { why <> ": " <> ending_words(ended) }
    }
  })
}

/// The STS login of `name` in a process of its own, which ends when it has ended, as the real
/// client's STS connection does: a connection the test kept open would end by the tree's stop,
/// as a shutdown.
fn login_ended(
  ports ports: Ports,
  name name: String,
  password password: String,
) -> Ended {
  let ended = process.new_subject()
  let _login =
    process.spawn(fn() {
      process.send(
        ended,
        socket_failure.rescued(fn() {
          login_client.sts_login(
            ports:,
            name:,
            password:,
            seed: 7,
            limit: socket_read.Open,
          )
        }),
      )
    })
  open_wait.received(from: ended, what: "the login to end")
}

// Whole server: the scripted client's STS login runs against the real server, which no layer below holds, so none shows the refusal raised at the request the server refused
pub fn a_login_the_server_refuses_raises_refused_naming_the_request_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, ports, _account) = login_support.start_with_jim(time:)
  let cases = [
    #("nobody", vector.password, "LoginStart", 0, "an unknown name"),
    #(vector.name, "not the password", "KeyData", 1, "a wrong password"),
  ]
  list.each(cases, fn(row) {
    let #(name, password, request, replies_read, why) = row
    case login_ended(ports:, name:, password:) {
      Error(Ok(socket_failure.Refused(during:, frames_seen:))) -> {
        assert string.contains(during, request)
          && string.contains(during, "3002")
          as { why <> ": " <> during }
        assert frames_seen == replies_read
          as { why <> ": the replies read before the refusal" }
      }
      other -> panic as { why <> ": " <> ending_words(other) }
    }
  })
  login_support.stop(started)
}
