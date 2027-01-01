//// Where the map's time goes, as `load_moves -- 200 meter` prints it: for each kind of
//// message the map handles, how many times its handler ran and for how long, and the
//// reductions a frame sent that each class of process spends.
////
//// The map's handlers are counted by `load_work_ffi` with `erlang:trace_pattern`'s
//// `call_time`, a count of calls and the time the function was running in them, which
//// is exclusive of the traced functions it called. A row names the handlers of one kind of
//// message, and the parts of the work that only that kind calls, so a row's time is its
//// handlers' and its parts'. The steps several kinds call (what a player sees of the world)
//// are rows of their own: counted once, in the total.
////
//// A run without the word `meter` sets no pattern and calls nothing here.

import gleam/dict.{type Dict}
import gleam/erlang/process.{type Pid}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import load/load_queue

/// A function of the map module with its arity.
pub type Handler {
  Handler(function: String, arity: Int)
}

/// One printed row: the handlers of a kind of message (`variant` is its name in the map's
/// `Message`, none for an event the map's shell gives it or a step several kinds share), and
/// the functions only those handlers call, which print beneath the row.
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

/// What the meter read of one function: its calls and its running time in microseconds, in
/// the processes it traced, since it started.
pub type Counted {
  Counted(function: String, arity: Int, calls: Int, us: Int)
}

/// A row's calls and time, with its parts.
pub type Timed {
  Timed(kind: String, calls: Int, us: Int, parts: List(Timed))
}

/// The processes the meter reads now: the maps it traces, and the units, creatures and
/// connection shells whose reductions it reads.
pub type Pids {
  Pids(
    maps: List(Pid),
    units: List(Pid),
    creatures: List(Pid),
    shells: List(Pid),
  )
}

/// One reading: the milliseconds since the meter started, what it counted, the reductions of
/// each process of each class by the text of its pid, and the packets each shell has sent.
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

/// What a meter gave when it stopped: its readings oldest first, the trace messages its
/// tracer was sent (none, when the counting works as it is read), and how many traced
/// processes were found gone.
pub type Metered {
  Metered(readings: List(Reading), trace_messages: Int, ended: Int)
}

pub type Meter

/// The compiled module of the map.
pub fn map_module() -> String {
  "genesis_prime@map@map"
}

fn handler(function function: String, arity arity: Int) -> Handler {
  Handler(function:, arity:)
}

fn message(variant variant: String, handlers handlers: List(Handler)) -> Row {
  Row(kind: variant, variant: Some(variant), handlers:, parts: [])
}

fn event(kind kind: String, handlers handlers: List(Handler)) -> Row {
  Row(kind:, variant: None, handlers:, parts: [])
}

/// The rows: a handler for each kind of the map's `Message`, of its `Told` and of its
/// `CharacterTold` (the map's `step` dispatches each: a `Tells` through `told_by`, a
/// `FromCharacter` through `character_told`), the handlers of the events its shell gives it, the steps the handlers share, and the
/// work of `step` itself. Pair decisions are called by `moved` only, so they print under it.
pub fn rows() -> List(Row) {
  [
    message("Join", [handler("joined", 13)]),
    message("Leave", [handler("left", 4)]),
    Row(
      kind: "Moved",
      variant: Some("Moved"),
      handlers: [handler("moved", 5)],
      parts: [handler("pair_decided", 4)],
    ),
    message("Ready", [handler("ready", 4)]),
    message("StealthChanged", [handler("stealth_changed", 3)]),
    message("LifeChanged", [handler("life_changed", 4)]),
    message("GroupChanged", [handler("group_changed", 3)]),
    message("DuelAsked", [handler("duel_asked", 6)]),
    message("DuelDeclined", [handler("duel_answered", 3)]),
    message("DuelAccepted", [handler("duel_answered", 3)]),
    message("DuelForfeited", [handler("duel_answered", 3)]),
    message("DuelYielded", [handler("duel_answered", 3)]),
    message("DuelTermsSet", [handler("duel_terms_set", 3)]),
    message("VisibilityChanged", [handler("visibility_changed", 4)]),
    message("Released", [handler("released", 3)]),
    message("Summon", [handler("summoned", 5)]),
    message("Snapshot", [handler("snapshot_taken", 6)]),
    message("Broadcast", [handler("broadcast", 4)]),
    message("Relay", [handler("relayed", 5)]),
    message("Expired", [handler("expired", 3)]),
    message("Slain", [handler("killed", 5)]),
    message("AnswerCreature", [handler("blow_answered", 7)]),
    message("KillShared", [handler("kill_shared", 6)]),
    message("TellCreature", [handler("told_creature", 6)]),
    message("PlayerSnapshot", [handler("player_snapshot_taken", 5)]),
    message("PlayerBroadcast", [handler("player_broadcast", 3)]),
    message("OwnedNews", [handler("owned_news", 3)]),
    message("TellLanding", [handler("landing_told", 4)]),
    message("Say", [handler("line_said", 3)]),
    message("Look", [handler("looked", 2)]),
    message("InUse", [handler("use_asked", 4)]),
    message("ResetCopy", [handler("reset_asked", 4)]),
    message("UsedInCopy", [handler("used_in_copy", 4)]),
    message("SoldierPressed", [handler("soldier_pressed", 5)]),
    message("TalkedInCopy", [handler("talked_in_copy", 4)]),
    message("ClaimChair", [handler("chair_claimed", 3)]),
    message("ReleaseChair", [handler("chair_released", 3)]),
    message("StandProp", [handler("prop_stood", 4)]),
    message("RemoveProp", [handler("prop_removed", 4)]),
    message("StandPlugs", [handler("plugs_stood", 4)]),
    message("PlotChanged", [handler("plot_changed", 4)]),
    message("CallCreature", [handler("creature_called", 4)]),
    event("Started", [handler("started", 1)]),
    event("Unit started", [handler("unit_started", 3)]),
    event("Unit not started", [handler("unit_not_started", 3)]),
    event("Creature not started", [handler("creature_not_started", 4)]),
    event("Timer fired", [handler("timer_fired", 3)]),
    event("Creature watch ended", [handler("creature_ended", 4)]),
    event("Watch ended", [handler("ended", 3)]),
    event("Shared: world in sight", [handler("world_in_sight", 3)]),
    event("Shared: objects decided", [handler("objects_decided", 5)]),
    event("Shared: props removed", [handler("props_removed", 3)]),
    event("Shared: spawns decided", [handler("spawns_decided", 5)]),
    event("Shared: rings decided", [handler("rings_decided", 2)]),
    event("Shared: duels stepped", [handler("duel_step", 3)]),
    event("The step's own dispatch", [
      handler("step", 2),
      handler("told_by", 3),
    ]),
  ]
}

/// The functions to count: each row's handlers and parts.
pub fn targets() -> List(Target) {
  list.flat_map(rows(), fn(row) { list.append(row.handlers, row.parts) })
  |> list.unique
  |> list.map(fn(found) {
    Target(module: map_module(), function: found.function, arity: found.arity)
  })
}

fn counted_of(counted counted: List(Counted), found found: Handler) -> Counted {
  case
    list.find(counted, fn(one) {
      one.function == found.function && one.arity == found.arity
    })
  {
    Ok(one) -> one
    Error(Nil) ->
      Counted(function: found.function, arity: found.arity, calls: 0, us: 0)
  }
}

/// Each row's calls and time from what was counted: its handlers' calls, and its handlers'
/// and parts' time. A function never counted has no calls and no time.
pub fn timed(counted counted: List(Counted)) -> List(Timed) {
  list.map(rows(), fn(row) {
    let own = list.map(row.handlers, fn(found) { counted_of(counted:, found:) })
    let parts =
      list.map(row.parts, fn(found) {
        let one = counted_of(counted:, found:)
        Timed(
          kind: string.replace(one.function, "_", " "),
          calls: one.calls,
          us: one.us,
          parts: [],
        )
      })
    Timed(
      kind: row.kind,
      calls: int.sum(list.map(own, fn(one) { one.calls })),
      us: int.sum(list.map(own, fn(one) { one.us }))
        + int.sum(list.map(parts, fn(part) { part.us })),
      parts:,
    )
  })
}

/// The time of all the rows in microseconds: a part is in its row's time, so it is counted
/// once.
pub fn total_us(timed timed: List(Timed)) -> Int {
  int.sum(list.map(timed, fn(row) { row.us }))
}

/// One row as a line: its calls, its time, and its time a call and a move sent.
pub fn row_text(timed timed: Timed, moves_sent moves_sent: Int) -> String {
  timed.kind
  <> ": "
  <> int.to_string(timed.calls)
  <> " calls, "
  <> int.to_string(timed.us)
  <> " us, "
  <> load_queue.per(total: timed.us, count: timed.calls)
  <> " us a call, "
  <> load_queue.per(total: timed.us, count: moves_sent)
  <> " us a move sent"
}

/// The rows as lines, the longest time first with each row's parts beneath it indented, then
/// the total.
pub fn lines(
  timed timed: List(Timed),
  moves_sent moves_sent: Int,
) -> List(String) {
  let longest_first = list.sort(timed, fn(a, b) { int.compare(b.us, a.us) })
  list.append(
    list.flat_map(longest_first, fn(row) {
      [
        row_text(timed: row, moves_sent:),
        ..list.map(row.parts, fn(part) {
          "  " <> row_text(timed: part, moves_sent:)
        })
      ]
    }),
    ["total of the rows: " <> int.to_string(total_us(timed)) <> " us"],
  )
}

/// The time of all the rows against the window and against the map's reductions in it:
/// the share of one core the map's handlers ran for, and the nanoseconds each reduction took.
pub fn share_line(
  timed timed: List(Timed),
  window_ms window_ms: Int,
  reductions reductions: Int,
) -> String {
  let total = total_us(timed)
  "the handlers ran "
  <> int.to_string(total)
  <> " us in a window of "
  <> int.to_string(window_ms)
  <> " ms, "
  <> load_queue.percent(part: total, whole: window_ms * 1000)
  <> " of one core, and "
  <> load_queue.per(total: total * 1000, count: reductions)
  <> " ns a reduction over the "
  <> int.to_string(reductions)
  <> " reductions the map spent"
}

/// What two reads of a class of processes say: the reductions the processes in both spent
/// between them, how many were in both, how many were only in the first (ended before the
/// second) and how many only in the second (started after the first).
pub type Between {
  Between(reductions: Int, both: Int, ended: Int, started: Int)
}

pub fn between(
  first first: Dict(String, Int),
  last last: Dict(String, Int),
) -> Between {
  let both =
    dict.fold(last, [], fn(kept, process, now) {
      case dict.get(first, process) {
        Ok(before) -> [now - before, ..kept]
        Error(Nil) -> kept
      }
    })
  Between(
    reductions: int.sum(both),
    both: list.length(both),
    ended: dict.size(first) - list.length(both),
    started: dict.size(last) - list.length(both),
  )
}

/// A figure of `reductions` over `frames`: three decimals under 10, one from 10, and no figure
/// for no frames.
fn figure(reductions reductions: Int, frames frames: Int) -> String {
  case frames {
    0 -> "no figure"
    _ -> {
      let value = int.to_float(reductions) /. int.to_float(frames)
      case value <. 10.0 {
        True -> float.to_string(float.to_precision(value, 3))
        False -> float.to_string(float.to_precision(value, 1))
      }
    }
  }
}

/// The reductions a frame of a class of processes: those it spent between the two reads over
/// the frames the shells sent between them, counting only the processes in both reads; the
/// processes in only one are counted and printed and left out of the figure.
pub fn frame_line(
  class class: String,
  first first: Dict(String, Int),
  last last: Dict(String, Int),
  frames frames: Int,
) -> String {
  let between = between(first:, last:)
  class
  <> ": "
  <> figure(reductions: between.reductions, frames:)
  <> case frames {
    0 -> " (no frame was sent in the window)"
    _ -> " reductions a frame"
  }
  <> ", "
  <> int.to_string(between.both)
  <> " processes read twice, "
  <> int.to_string(between.ended)
  <> " ended before the second read, "
  <> int.to_string(between.started)
  <> " started after the first read"
}

/// The reading of the first sample at or after `from_ms`.
pub fn first_from(
  readings readings: List(Reading),
  from_ms from_ms: Int,
) -> Result(Reading, Nil) {
  list.find(readings, fn(reading) { reading.at_ms >= from_ms })
}

/// The reading of the last sample at or before `to_ms`.
pub fn last_until(
  readings readings: List(Reading),
  to_ms to_ms: Int,
) -> Result(Reading, Nil) {
  list.reverse(readings)
  |> list.find(fn(reading) { reading.at_ms <= to_ms })
}

/// What was counted between two readings, function by function.
pub fn counted_between(
  first first: Reading,
  last last: Reading,
) -> List(Counted) {
  list.map(last.counted, fn(now) {
    let before =
      counted_of(
        counted: first.counted,
        found: Handler(function: now.function, arity: now.arity),
      )
    Counted(
      function: now.function,
      arity: now.arity,
      calls: now.calls - before.calls,
      us: now.us - before.us,
    )
  })
}

/// The calls of one function in a list of counts, none for a function not in it.
pub fn calls_of(
  counted counted: List(Counted),
  function function: String,
) -> Int {
  list.filter(counted, fn(one) { one.function == function })
  |> list.map(fn(one) { one.calls })
  |> int.sum
}

/// The packets the shells sent between two readings, counting the shells in both.
pub fn frames_between(first first: Reading, last last: Reading) -> Int {
  between(first: first.sends, last: last.sends).reductions
}

/// Whether the order of two readings is a window: the first is before the second.
pub fn is_window(first first: Reading, last last: Reading) -> Bool {
  first.at_ms < last.at_ms
}

@external(erlang, "load_work_ffi", "start")
pub fn start(targets targets: List(Target), find find: fn() -> Pids) -> Meter

@external(erlang, "load_work_ffi", "stop")
pub fn stop(meter meter: Meter) -> Metered

@external(erlang, "load_work_ffi", "counting")
pub fn counting(target target: Target) -> Bool
