//// The soak bot's tool: plays class-and-faction rows on a running server, one at a time.

import bots/bot_measure.{type Row}
import bots/fight_plan
import bots/game_client.{type Game}
import bots/login_client.{type Ports}
import bots/row_data
import bots/row_env
import bots/row_run
import genesis_prime/platform/socket/frame.{type Frame}

/// What the arguments ask for.
pub type Mode {
  Mode(dir: String, ports: Ports, limit_ms: Int, keys: List(String))
}

/// Why the tool does not run, in words.
pub type Refused {
  Refused(words: String)
}

pub fn parse(arguments _arguments: List(String)) -> Result(Mode, Refused) {
  panic as "not built"
}

pub fn rows_for(
  rows _rows: List(Row),
  keys _keys: List(String),
) -> Result(List(Row), Refused) {
  panic as "not built"
}

/// What the tool's loop needs from outside.
pub type Shell {
  Shell(
    setup: fn(Row) -> Result(row_data.Setup, row_data.Missing),
    run_row: fn(Row, row_data.Setup) -> row_run.Outcome,
    say: fn(String) -> Nil,
  )
}

pub fn play_rows(
  rows _rows: List(Row),
  shell _shell: Shell,
) -> Result(Int, Refused) {
  panic as "not built"
}

/// The real clock's hooks of a row.
pub type Live {
  Live(
    poll: row_env.Poll,
    sleep: fn(Int) -> Nil,
    now: fn() -> Int,
    silence_wait_ms: Int,
  )
}

pub fn work(
  row _row: Row,
  setup _setup: row_data.Setup,
  fight_rows _fight_rows: fight_plan.Rows,
  enter _enter: fn() -> #(Game, List(Frame), BitArray),
  live _live: Live,
) -> row_run.Work {
  panic as "not built"
}

pub fn enter(
  row _row: Row,
  ports _ports: Ports,
) -> #(Game, List(Frame), BitArray) {
  panic as "not built"
}
