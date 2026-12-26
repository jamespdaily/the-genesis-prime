//// The rate bucket every client connection rule keeps
//// (`genesis_prime/platform/client_connection.bucket`) and the buckets the server
//// starts with. Expected values come from these places.
//// - The bucket's rule: a bucket holds at least one request or frame and
////   fills by at least one a second, and frames that wait for an ask are
////   counted only when the ask is answered, so a client that sends at the
////   rate through the rule's longest wait sends `per_second` times that wait
////   in seconds, rounded up, and the burst must hold it.
//// - The client's own sending: one 0x637 per rendered frame while a dash lasts
////   (UpdatePlayerMovement 0x1403a25c0, GameFormula 268 and 283), capped by
////   video.framerateMax, default 120 and clamp 180 (0x140c3fea0), and not
////   capped with vertical sync on (RunFramePass 0x1400094f0).
//// - The rules' longest waits, in their doc comments: STS one ask; auth two
////   asks in a row; game two asks in a row and five claim retries of 100 ms.

import envoy
import genesis_prime
import genesis_prime/platform/client_connection.{
  BurstBelowOne, BurstBelowWait, PerSecondBelowOne,
}
import genesis_prime/platform/socket/exchange.{AskStore, Continue, Done} as connection_exchange
import genesis_prime/platform/step/step.{
  type ConnectionEffect, type Effect, Ask, AskId, Effects, EffectsThenAsk, Log,
  LogInfo, LogLine, Stop,
}
import genesis_prime/platform/store/store
import genesis_prime/root/server
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import shared/creature/spawn_support
import simplifile
import support/character_tables
import tools/owned_test

pub fn a_bucket_that_holds_less_than_one_or_never_fills_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  assert client_connection.bucket(burst: 0, per_second: 5, longest_wait_ms: 0)
    == Error(BurstBelowOne(0))
    as "a bucket of 0 refuses every client"
  assert client_connection.bucket(burst: -3, per_second: 5, longest_wait_ms: 0)
    == Error(BurstBelowOne(-3))
  assert client_connection.bucket(burst: 5, per_second: 0, longest_wait_ms: 0)
    == Error(PerSecondBelowOne(0))
    as "a bucket that fills by 0 a second refuses every client once its burst is spent"
  assert client_connection.bucket(burst: 5, per_second: -1, longest_wait_ms: 0)
    == Error(PerSecondBelowOne(-1))
  let assert Ok(bucket) =
    client_connection.bucket(burst: 1, per_second: 1, longest_wait_ms: 0)
    as "one and one a second are the least a bucket may be"
  assert client_connection.burst(bucket) == 1
  assert client_connection.per_second(bucket) == 1
}

pub fn a_burst_below_what_a_client_sends_at_the_rate_through_the_longest_wait_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  // 4 a second through 5 s is 20 frames.
  assert client_connection.bucket(
      burst: 19,
      per_second: 4,
      longest_wait_ms: 5000,
    )
    == Error(BurstBelowWait(burst: 19, needed: 20))
  let assert Ok(_) =
    client_connection.bucket(burst: 20, per_second: 4, longest_wait_ms: 5000)
    as "20 holds what a client sending at the rate sends in 5 s"
  // 3 a second through 5.001 s is 15.003 frames, so 16 are sent.
  assert client_connection.bucket(
      burst: 15,
      per_second: 3,
      longest_wait_ms: 5001,
    )
    == Error(BurstBelowWait(burst: 15, needed: 16))
    as "a part of a frame is a frame the client may send"
}

pub fn each_rules_bucket_in_the_servers_settings_holds_what_a_client_sends_at_the_rate_through_its_longest_wait_test() -> Nil {
  use <- owned_test.run(10_000)
  let settings = the_servers_settings()
  let sts = settings.login.sts.settings
  let auth = settings.login.auth.settings
  let game = settings.game.settings()
  // The waits are the rules' own: see their doc comments.
  let sent_through = fn(rate, wait_ms) {
    { client_connection.per_second(rate) * wait_ms + 999 } / 1000
  }
  assert client_connection.burst(sts.rate)
    >= sent_through(sts.rate, sts.ask_deadline_ms)
    as "STS makes one ask at a time"
  assert client_connection.burst(auth.rate)
    >= sent_through(auth.rate, 2 * auth.ask_deadline_ms)
    as "auth asks the hand-off twice in a row"
  assert client_connection.burst(game.rate)
    >= sent_through(game.rate, 2 * game.ask_deadline_ms + 5 * 100)
    as "game asks twice in a row, and a Sessions that is not running is claimed from five times, 100 ms apart"
  assert client_connection.per_second(game.rate)
    >= vertical_sync_frames_a_second + other_frames_a_second
    as "the game bucket fills by what a client with vertical sync sends in a second, and the 20 a second every other frame together peaked at in the recording (its world-entry burst)"
  assert client_connection.per_second(sts.rate) >= pings_a_second
    as "STS fills by the ping's one each 500 ms (opcode.0x0)"
  assert client_connection.per_second(auth.rate) >= pings_a_second
    as "auth fills by the ping's one each 500 ms (opcode.0x0)"
}

/// A client with vertical sync on has no frame cap (RunFramePass 0x1400094f0),
/// so the display sets the rate. 540 Hz is the highest display the server
/// allows for: a server guess.
const vertical_sync_frames_a_second = 540

/// Every frame that is not a 0x637, together, at most in any second of the
/// recording of a dashing client (its world-entry burst).
const other_frames_a_second = 20

/// The ping: at most one each 500 ms on a connection (opcode.0x0).
const pings_a_second = 2

fn the_servers_settings() -> server.Settings {
  // The settings read these two variables; a started server sets them for real.
  envoy.set("GENESIS_GAME_ADDRESS", "127.0.0.1")
  envoy.set("GENESIS_REALM_NAME", "Test")
  genesis_prime.settings(
    tables: character_tables.shared(),
    spawns: spawn_support.key_without_spawns(),
  )
}

/// The index of the first of `frames` frames that the bucket refuses, when a
/// client sends frame `i` at `frame_at(i)` ms after it connected, from a full
/// bucket, or from one `emptied` by `burst` frames at the time it connected,
/// the first frame sent 5 ms later: the clock counts whole milliseconds, which
/// put two frames 1 ms apart at the highest rows, so the bucket needs a few
/// frames' worth before the client's gaps even out.
fn first_refused(
  rate rate: client_connection.Bucket,
  emptied emptied: Bool,
  frames frames: Int,
  frame_at frame_at: fn(Int) -> Int,
) -> Result(Int, Nil) {
  let link =
    client_connection.link(
      connection: step.ConnectionId(1),
      peer: step.Peer(address: "127.0.0.1", port: 1),
      seed: <<0>>,
      ordinal: 1,
      bucket: rate,
      now: step.Now(monotonic_ms: 0, filetime: 0),
    )
  let link = case emptied {
    False -> Ok(link)
    True ->
      int.range(
        from: 0,
        to: client_connection.burst(rate),
        with: Ok(link),
        run: fn(link, _) { result.try(link, charged_at(_, 0)) },
      )
  }
  case link {
    Error(_) -> Error(Nil)
    Ok(link) -> {
      let start = case emptied {
        False -> 0
        True -> 5
      }
      refused_from(link, 0, frames, fn(index) { start + frame_at(index) })
    }
  }
}

fn refused_from(
  link: client_connection.Link,
  index: Int,
  frames: Int,
  frame_at: fn(Int) -> Int,
) -> Result(Int, Nil) {
  use <- bool.guard(when: index >= frames, return: Error(Nil))
  case charged_at(link, frame_at(index)) {
    Ok(link) -> refused_from(link, index + 1, frames, frame_at)
    Error(Nil) -> Ok(index)
  }
}

fn charged_at(
  link: client_connection.Link,
  monotonic_ms: Int,
) -> Result(client_connection.Link, Nil) {
  client_connection.charge(
    link:,
    now: step.Now(monotonic_ms:, filetime: 0),
    relinked: fn(link) { link },
    ended: client_connection.ended_at_once(session: link, about: step.no_one),
  )
  |> result.replace_error(Nil)
}

/// The game bucket of the server's settings.
fn game_bucket() -> client_connection.Bucket {
  the_servers_settings().game.settings().rate
}

pub fn the_game_bucket_takes_every_frame_the_recorded_dashing_client_sent_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(text) =
    simplifile.read("test/wire_recording/2026-11-28-dash-frame-times.txt")
  let times =
    string.split(text, "\n")
    |> list.filter(fn(line) { line != "" && !string.starts_with(line, "#") })
    |> list.map(fn(line) {
      let assert Ok(ms) = int.parse(line)
      ms
    })
  assert list.length(times) == 632
    as "the extract holds the 632 outer frames the client sent"
  let at = fn(index) {
    let assert Ok(ms) = list.drop(times, index) |> list.first
    ms
  }
  assert first_refused(
      rate: game_bucket(),
      emptied: False,
      frames: 632,
      frame_at: at,
    )
    == Error(Nil)
    as "the client sent them all, so none may be refused (the 632nd, at 31754 ms, found a bucket of 210 empty)"
}

pub fn a_client_sending_at_the_most_the_clients_code_allows_is_never_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let rate = game_bucket()
  // Each row is held for 60 s at exactly that many frames a second.
  let rows = [
    // One 0x637 per rendered frame at the default video.framerateMax 120, a
    // dash (UpdatePlayerMovement 0x1403a25c0 flushes every frame).
    #("120 a second: the default frame cap", 120),
    // The setting's clamp (0x140c3fea0).
    #("180 a second: the frame cap's clamp", 180),
    // 180 frames, the timer's own 0x637 on top, at most one each 125 ms
    // (FlushPlayerMovementCommands 0x14057a2c0 re-arms at 0x140c3a004), and
    // the 2 pings, one each 500 ms (opcode.0x0).
    #("190 a second: the clamp, the movement timer and the pings", 190),
    // A server guess, not a client fact: see vertical_sync_frames_a_second.
    #(
      "540 a second: vertical sync, no frame cap (a server guess)",
      vertical_sync_frames_a_second,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, per_second) = row
    let frame_at = fn(index) { index * 1000 / per_second }
    assert first_refused(
        rate:,
        emptied: False,
        frames: per_second * 60,
        frame_at:,
      )
      == Error(Nil)
      as { name <> ", from a full bucket" }
    assert first_refused(
        rate:,
        emptied: True,
        frames: per_second * 60,
        frame_at:,
      )
      == Error(Nil)
      as { name <> ", from an empty bucket" }
  })
}

pub fn a_client_sending_past_the_most_any_client_does_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let rate = game_bucket()
  let burst = client_connection.burst(rate)
  let per_second = client_connection.per_second(rate)
  assert first_refused(
      rate:,
      emptied: False,
      frames: burst + 5,
      frame_at: fn(_) { 0 },
    )
    == Ok(burst)
    as "the burst plus one frames in one instant: the one past the burst is refused"
  // Twice the rate drains the bucket by `per_second` a second, so it runs out
  // after burst / per_second seconds (less the one the first frame spends), and not before.
  let twice = fn(index) { index * 1000 / { 2 * per_second } }
  let assert Ok(index) =
    first_refused(
      rate:,
      emptied: False,
      frames: 2 * burst + 10,
      frame_at: twice,
    )
    as "twice the rate from a full bucket is refused when the bucket runs out"
  let runs_out_ms = { burst - 1 } * 1000 / per_second
  assert twice(index) >= runs_out_ms
    && twice(index) <= runs_out_ms + 1000 / per_second
    as "twice the rate is refused after burst / per_second seconds, not before"
  // One frame a second over the rate drains it by one a second: the burst's
  // seconds, less the one the first frame spends.
  let over = fn(index) { index * 1000 / { per_second + 1 } }
  let assert Ok(index) =
    first_refused(
      rate:,
      emptied: False,
      frames: { per_second + 1 } * { burst + 10 },
      frame_at: over,
    )
    as "one frame a second over the rate from a full bucket is refused after the burst"
  assert over(index) >= { burst - 2 } * 1000 && over(index) <= burst * 1000
    as "one frame a second over the rate is refused after about burst seconds (the whole milliseconds of the frame times give a second's margin), never before"
}

/// A flow over a session that is its unread bytes, each byte one item. A 1
/// goes on after the log lines "first" and "second"; a 2 asks after its own
/// line "own"; a 3 ends the connection after "own".
pub fn byte_flow() -> client_connection.Flow(BitArray, Int, Nil, Nil, Nil) {
  client_connection.Flow(
    pending: fn(bytes) { bytes },
    take: fn(bytes) {
      case bytes {
        <<>> -> Ok(None)
        <<byte, rest:bytes>> -> Ok(Some(#(byte, rest)))
        _ -> Error(Nil)
      }
    },
    taking: fn(_bytes, byte, rest) {
      case byte {
        1 -> Continue(rest, [a_line("first"), a_line("second")])
        2 -> connection_exchange.Asking(rest, [a_line("own")], an_ask())
        _ -> Done(rest, [a_line("own"), Stop])
      }
    },
    refused: fn(bytes, _error) { Done(bytes, [Stop]) },
    charged: fn(bytes) { Ok(bytes) },
    asking: fn(_bytes) { False },
    connected: fn(_bytes) { Nil },
  )
}

pub fn a_line(
  text: String,
) -> Effect(ConnectionEffect(connection_exchange.Request(Nil))) {
  Log(LogLine(level: LogInfo, text:, about: step.no_one))
}

pub fn an_ask() -> step.Ask(connection_exchange.Request(Nil)) {
  Ask(
    ask: AskId(1),
    request: AskStore(store.Login(store.FindAccount("an-account"))),
    deadline_ms: 100,
  )
}

pub fn the_effects_of_items_before_an_item_that_asks_leave_before_its_own_and_in_the_order_taken_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, taken) =
    client_connection.drive(
      session: <<1, 1, 2, 1>>,
      flow: byte_flow(),
      carried: [],
    )
  assert taken
    == EffectsThenAsk(
      [
        a_line("first"),
        a_line("second"),
        a_line("first"),
        a_line("second"),
        a_line("own"),
      ],
      an_ask(),
    )
    as "drive's contract: each item's effects leave in the order the items came, the asking item's own last, and the item after the ask waits"
}

pub fn the_effects_of_items_before_an_item_that_ends_the_connection_leave_before_its_own_and_in_the_order_taken_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, taken) =
    client_connection.drive(
      session: <<1, 3, 1>>,
      flow: byte_flow(),
      carried: [],
    )
  assert taken
    == Effects([a_line("first"), a_line("second"), a_line("own"), Stop])
    as "drive's contract: the effects of the items before the ending item, then its own, with Stop last"
}

/// `drive` takes no item while the session is asking, whatever the bytes hold: the bytes stay
/// as they are for `settle` to take when the answer comes (the frame loop reads `asking`, as the
/// link's `asking` says for an ask out, an unsettled intent or a claim waiting).
pub fn a_session_that_is_asking_takes_no_item_and_a_session_that_is_not_takes_them_all_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    // #(asking, expected, reason)
    #(True, Effects([]), "asking: the two items wait"),
    #(
      False,
      Effects([
        a_line("first"),
        a_line("second"),
        a_line("first"),
        a_line("second"),
      ]),
      "not asking: each item is taken in order",
    ),
  ]
  list.each(rows, fn(row) {
    let #(asking, expected, reason) = row
    let #(_, taken) =
      client_connection.drive(
        session: <<1, 1>>,
        flow: client_connection.Flow(..byte_flow(), asking: fn(_bytes) {
          asking
        }),
        carried: [],
      )
    assert taken == expected as reason
  })
}
