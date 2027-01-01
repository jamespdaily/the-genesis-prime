//// The hooks of a row's bot on a real socket: the tutorial bot's `Env`, built from a timed
//// poll, a sleep and a clock the caller gives, so no real time is named here and a test
//// moves all three.
////
//// Over a real socket nothing says the server has written all it will, so a read stops when
//// the server has been quiet for a window (`quiet_window_ms`), not when its processes have
//// taken all they were sent, and a wait is a sleep, not a move of a clock the server's timers
//// run on. Both numbers are this tool's own guesses: the client's code names neither.

import bots/fight_plan
import bots/game_client.{type Game}
import bots/quest_plan
import bots/route_bot/bot_state
import bots/silence
import bots/socket_failure
import bots/socket_read
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option}
import gleam/set.{type Set}
import mug

/// How long a poll waits for the server to write before the read counts the server as quiet,
/// in milliseconds. A guess, marked: the client's code has no such window. Its one support is
/// this server's soak runs, where writes in zone 1001 came every 170 to 276 ms (p99.9 of the
/// gaps 276 and 407 ms in the two runs) and gaps of 500 ms or more were 0.01% to 0.05% of all
/// gaps; zone 1001 is not the tutorial world, so it may not hold there.
pub const quiet_window_ms = 500

/// How long a read may go on while every poll still brings bytes, in milliseconds, so a server
/// that never stops writing (a creature's repeating cast) ends the read. A guess, marked.
pub const read_cap_ms = 2000

/// A timed read of the game socket, with `game_client.poll`'s shape: the game, the bytes held
/// and the wait in milliseconds.
pub type Poll =
  fn(Game, BitArray, Int) -> Result(#(List(Frame), BitArray), mug.Error)

/// What the failure of a read that gave no frame says the client awaited.
const awaiting = "the game server's messages, read until a quiet window"

/// The bot's hooks over a real socket: `poll` reads, `sleep` waits that many milliseconds, `now`
/// gives milliseconds and must not run backwards, and `silence_wait_ms` is how long an absence
/// stays pending (`silence.Open`). The rest is the row's own (`row_data.setup`).
pub fn env(
  poll poll: Poll,
  sleep sleep: fn(Int) -> Nil,
  now now: fn() -> Int,
  silence_wait_ms silence_wait_ms: Int,
  rows rows: fight_plan.Rows,
  sources sources: quest_plan.Sources,
  spawns spawns: Option(Set(Int)),
  places places: Dict(Int, List(#(Float, Float, Float))),
  heard heard: fn(List(Frame), List(quest_plan.Aside)) -> Nil,
) -> bot_state.Env {
  bot_state.Env(
    advance: fn(ms) {
      case ms > 0 {
        True -> sleep(ms)
        False -> Nil
      }
    },
    now:,
    rows:,
    settled: fn(_) {
      panic as "settled was called on a real clock: the turret flow, which waits on the server's processes, is never played over a real socket (silence.Open)"
    },
    reading: fn(game, have) { read(poll:, now:, game:, have:) },
    spawns:,
    places:,
    sources:,
    silence: silence.Open(wait_ms: silence_wait_ms, now:),
    heard:,
    respawn_waited: fn(_, _) { Nil },
    told: fn(_) { Nil },
  )
}

/// Every frame the server writes until it has been quiet for the window (a poll that brings no
/// byte) or the read has gone on for the cap, in the order the polls gave them, with the bytes
/// beyond the last whole frame. The first poll's own time counts toward the cap.
fn read(
  poll poll: Poll,
  now now: fn() -> Int,
  game game: Game,
  have have: BitArray,
) -> #(List(Frame), BitArray) {
  let #(polls, kept) =
    read_polls(poll:, now:, game:, have:, started: now(), had: [])
  #(list.flatten(list.reverse(polls)), kept)
}

/// The frames of each poll made so far, the newest first, and the bytes the last one kept.
/// A poll that brings bytes but no whole frame is not quiet (`game_client.poll_open` reads on
/// from it too), so the read goes on from the bytes it kept, under the same cap. Only a close
/// after frames gives those frames and the bytes held, and the next read finds the socket
/// closed again and raises; a close before any frame, and any other error, raise at once with
/// their own reason, which a later read may not give again.
fn read_polls(
  poll poll: Poll,
  now now: fn() -> Int,
  game game: Game,
  have have: BitArray,
  started started: Int,
  had had: List(List(Frame)),
) -> #(List(List(Frame)), BitArray) {
  case poll(game, have, quiet_window_ms) {
    Ok(#([], kept)) if kept == have -> #(had, kept)
    Ok(#(frames, kept)) -> {
      let had = case frames {
        [] -> had
        [_, ..] -> [frames, ..had]
      }
      case now() - started >= read_cap_ms {
        True -> #(had, kept)
        False -> read_polls(poll:, now:, game:, have: kept, started:, had:)
      }
    }
    Error(mug.Closed) if had != [] -> #(had, have)
    Error(error) ->
      socket_failure.read_failed(
        error:,
        waiting_for: awaiting,
        limit: socket_read.Open,
      )
  }
}
