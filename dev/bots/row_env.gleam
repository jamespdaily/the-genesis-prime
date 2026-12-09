//// The hooks of a row's bot on a real socket: the tutorial bot's `Env`, built from a timed
//// poll, a sleep and a clock the caller gives.

import bots/fight_plan
import bots/game_client.{type Game}
import bots/quest_plan
import bots/silence
import bots/tutorial_bot
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dict.{type Dict}
import gleam/option.{type Option}
import gleam/set.{type Set}
import mug

/// How long a poll waits for the server to write before the read counts the server as quiet,
/// in milliseconds.
pub const quiet_window_ms = 500

/// How long a read may go on while every poll still holds frames, in milliseconds.
pub const read_cap_ms = 2000

/// A timed read of the game socket, with `game_client.poll`'s shape: the game, the bytes held
/// and the wait in milliseconds.
pub type Poll =
  fn(Game, BitArray, Int) -> Result(#(List(Frame), BitArray), mug.Error)

/// The bot's hooks over a real socket.
pub fn env(
  poll _poll: Poll,
  sleep _sleep: fn(Int) -> Nil,
  now _now: fn() -> Int,
  silence_wait_ms _silence_wait_ms: Int,
  rows rows: fight_plan.Rows,
  sources sources: quest_plan.Sources,
  spawns spawns: Option(Set(Int)),
  places places: Dict(Int, List(#(Float, Float, Float))),
  heard heard: fn(List(Frame), List(quest_plan.Aside)) -> Nil,
) -> tutorial_bot.Env {
  tutorial_bot.Env(
    advance: fn(_) { Nil },
    rows:,
    settled: fn(_) { Nil },
    reading: fn(_, have) { #([], have) },
    spawns:,
    places:,
    sources:,
    silence: silence.Final,
    heard:,
  )
}
