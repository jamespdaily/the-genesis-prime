//// Where the map's time goes, as `load_moves -- 200 meter` prints it (stub: not built).

import gleam/dict.{type Dict}
import gleam/erlang/process.{type Pid}
import gleam/option.{type Option}

/// A function of the map module with its arity.
pub type Handler {
  Handler(function: String, arity: Int)
}

/// One printed row.
pub type Row {
  Row(
    kind: String,
    variant: Option(String),
    handlers: List(Handler),
    parts: List(Handler),
  )
}

/// A function the meter counts calls and time of.
pub type Target {
  Target(module: String, function: String, arity: Int)
}

/// What the meter read of one function.
pub type Counted {
  Counted(function: String, arity: Int, calls: Int, us: Int)
}

/// A row's calls and time, with its parts.
pub type Timed {
  Timed(kind: String, calls: Int, us: Int, parts: List(Timed))
}

pub type Pids {
  Pids(
    maps: List(Pid),
    units: List(Pid),
    creatures: List(Pid),
    shells: List(Pid),
  )
}

pub type Reading {
  Reading(
    at_ms: Int,
    counted: List(Counted),
    maps: Dict(String, Int),
    units: Dict(String, Int),
    creatures: Dict(String, Int),
    shells: Dict(String, Int),
    sends: Dict(String, Int),
  )
}

pub type Metered {
  Metered(readings: List(Reading), trace_messages: Int, ended: Int)
}

pub type Meter

pub fn rows() -> List(Row) {
  []
}

pub fn map_module() -> String {
  "genesis_prime@map@map"
}

pub fn targets() -> List(Target) {
  []
}

pub fn timed(counted _counted: List(Counted)) -> List(Timed) {
  []
}

pub fn total_us(timed _timed: List(Timed)) -> Int {
  0
}

pub fn row_text(timed _timed: Timed, moves_sent _moves_sent: Int) -> String {
  ""
}

pub fn lines(
  timed _timed: List(Timed),
  moves_sent _moves_sent: Int,
) -> List(String) {
  []
}

pub fn share_line(
  timed _timed: List(Timed),
  window_ms _window_ms: Int,
  reductions _reductions: Int,
) -> String {
  ""
}

pub fn frame_line(
  class _class: String,
  first _first: Dict(String, Int),
  last _last: Dict(String, Int),
  frames _frames: Int,
) -> String {
  ""
}

@external(erlang, "load_work_ffi", "start")
pub fn start(targets targets: List(Target), find find: fn() -> Pids) -> Meter

@external(erlang, "load_work_ffi", "stop")
pub fn stop(meter meter: Meter) -> Metered

@external(erlang, "load_work_ffi", "counting")
pub fn counting(target target: Target) -> Bool
