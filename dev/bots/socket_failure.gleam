//// The one failure a bot's socket raises: a connect to a closed port, a close, a failed
//// send, a wait that runs out or a login the server refuses. A tool that runs a bot reads it back by its shape
//// (`caught`), and a bug in the bot, which is a panic or a `let assert` that did not match,
//// is not one.
////
//// ```
//// a site that meets a socket error ─▶ `fail` ─▶ `erlang:error({socket_failure, Failure})`
//// a tool that caught the exception ─▶ `caught` ─▶ the Failure, or Error(Nil) for a bug
//// ```
////
//// The sites of the two socket clients call `connect_failed`, `sent`, `received` and
//// `read_failed`, which word the failure, or `fail` for a wait they time themselves or a
//// refusal they read (`login_client.accepted`); a test or a tool calls `caught` or `decode`.

import bots/socket_read.{type Limit}
import exception.{type Exception}
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode.{type Decoder}
import gleam/erlang/atom
import gleam/result
import mug

/// What the socket did, in the words a result file can write as the row's ending.
pub type Failure {
  /// The connect to `port` on this machine failed for `reason`.
  ConnectFailed(port: Int, reason: String)
  /// A read ended while the client was `during` something, for `reason`: the connection
  /// closed, was reset, or the read itself failed.
  Closed(during: String, reason: String)
  /// A send failed for `reason` while the client was `during` it.
  SendFailed(during: String, reason: String)
  /// The server wrote nothing within `wait_ms` while the client waited for `waiting_for`; the
  /// wait for one answer while other frames arrive is this too, when the answer is not among
  /// them.
  Silent(waiting_for: String, wait_ms: Int)
  /// The server refused the client while it was `during` something, after `frames_seen`
  /// frames. The STS login raises it for a reply of status 400 or more at LoginStart, KeyData
  /// and LoginFinish (`login_client.accepted`), naming the request and the Error code; for an
  /// STS refusal `frames_seen` counts the replies already read, 0, 1 or 2.
  Refused(during: String, frames_seen: Int)
}

/// Raises the failure as an error whose term is `{socket_failure, Failure}`, which no panic
/// and no `let assert` that did not match is.
pub fn fail(failure: Failure) -> a {
  raise(failure)
}

@external(erlang, "socket_failure_ffi", "raise")
fn raise(failure: Failure) -> a

/// Raises the failure of a connect to `port` that gave `error`, with the reason of the
/// first address tried.
pub fn connect_failed(port port: Int, error error: mug.ConnectError) -> a {
  let reason = case error {
    mug.ConnectFailedIpv4(ipv4:) -> ipv4
    mug.ConnectFailedIpv6(ipv6:) -> ipv6
    mug.ConnectFailedBoth(ipv4:, ..) -> ipv4
  }
  fail(ConnectFailed(port:, reason: mug.describe_error(reason)))
}

/// Nothing when a send worked, and else raises the failure of a send that gave an error
/// while the client was `during` it.
pub fn sent(result: Result(Nil, mug.Error), during during: String) -> Nil {
  case result {
    Ok(Nil) -> Nil
    Error(error) -> fail(SendFailed(during:, reason: mug.describe_error(error)))
  }
}

/// What a read gave, or else raises the failure of its error (`read_failed`).
pub fn received(
  result: Result(a, mug.Error),
  waiting_for waiting_for: String,
  limit limit: Limit,
) -> a {
  case result {
    Ok(value) -> value
    Error(error) -> read_failed(error:, waiting_for:, limit:)
  }
}

/// Raises the failure of a read that gave `error` while the client was waiting for
/// `waiting_for`: `Silent` for a wait that ran out within a `Within` bound, and `Closed`, with
/// the error's own words, for any other error.
pub fn read_failed(
  error error: mug.Error,
  waiting_for waiting_for: String,
  limit limit: Limit,
) -> a {
  case limit {
    socket_read.Within(wait_ms:) if error == mug.Timeout ->
      fail(Silent(waiting_for:, wait_ms:))
    socket_read.Within(_) | socket_read.Open ->
      fail(Closed(during: waiting_for, reason: mug.describe_error(error)))
  }
}

/// The failure a caught exception holds, or nothing when it is any other exception.
pub fn caught(exception: Exception) -> Result(Failure, Nil) {
  case exception {
    exception.Errored(raised) -> decode(raised)
    exception.Thrown(_) | exception.Exited(_) -> Error(Nil)
  }
}

/// What `work` gave, or, when it raised, the failure of the socket the exception holds
/// (`caught`) as `Error(Ok(failure))`, and any other exception, a bug in the bot, as
/// `Error(Error(exception))`, left to the caller to treat as its own. `work` runs in the
/// caller's process, so what it shares with the caller (a test peer's subjects) stays in reach.
pub fn rescued(work work: fn() -> a) -> Result(a, Result(Failure, Exception)) {
  result.map_error(exception.rescue(work), fn(raised) {
    result.replace_error(caught(raised), raised)
  })
}

/// The failure an error term holds, as the exit of a process that crashed in `fail` gives it
/// first, or nothing when the term is any other error.
pub fn decode(raised: Dynamic) -> Result(Failure, Nil) {
  decode.run(raised, tagged())
  |> result.replace_error(Nil)
}

/// `{socket_failure, Failure}`, the term `fail` raises.
fn tagged() -> Decoder(Failure) {
  use tag <- decode.field(0, atom.decoder())
  case atom.to_string(tag) {
    "socket_failure" -> decode.field(1, failure(), decode.success)
    _ ->
      decode.failure(Closed(during: "", reason: ""), "a socket_failure tuple")
  }
}

/// A `Failure` as a Gleam value of the custom type is: a tuple of the variant's name as an
/// atom and its fields in order.
fn failure() -> Decoder(Failure) {
  use variant <- decode.field(0, atom.decoder())
  case atom.to_string(variant) {
    "connect_failed" -> {
      use port <- decode.field(1, decode.int)
      use reason <- decode.field(2, decode.string)
      decode.success(ConnectFailed(port:, reason:))
    }
    "closed" -> {
      use during <- decode.field(1, decode.string)
      use reason <- decode.field(2, decode.string)
      decode.success(Closed(during:, reason:))
    }
    "send_failed" -> {
      use during <- decode.field(1, decode.string)
      use reason <- decode.field(2, decode.string)
      decode.success(SendFailed(during:, reason:))
    }
    "silent" -> {
      use waiting_for <- decode.field(1, decode.string)
      use wait_ms <- decode.field(2, decode.int)
      decode.success(Silent(waiting_for:, wait_ms:))
    }
    "refused" -> {
      use during <- decode.field(1, decode.string)
      use frames_seen <- decode.field(2, decode.int)
      decode.success(Refused(during:, frames_seen:))
    }
    _ ->
      decode.failure(Closed(during: "", reason: ""), "a socket failure variant")
  }
}
