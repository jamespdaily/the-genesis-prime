//// What the channels load tool (`load/load_channels`) makes of its figures, case by case: a run
//// at each limit holds, one over it does not, and a run that measured nothing does not.
//// The figures are planted here.

import gleam/int
import gleam/list
import load/load_channels
import load/load_judged.{type Condition}
import tools/owned_test

/// `count` samples of an empty queue but for `queued` messages in each, one every 100 ms from
/// `from_ms`.
fn samples(
  from_ms from_ms: Int,
  count count: Int,
  queued queued: Int,
) -> List(#(Int, Int)) {
  int.range(from: count - 1, to: -1, with: [], run: list.prepend)
  |> list.map(fn(n) { #(from_ms + n * 100, queued) })
}

fn held(conditions: List(Condition)) -> Bool {
  list.all(conditions, fn(condition) { condition.held })
}

pub fn the_channel_load_judges_its_figures_test() -> Nil {
  use <- owned_test.run(5000)
  let storm = fn(listed_ms, unsettled) {
    held(load_channels.storm_conditions(listed_ms:, unsettled:))
  }
  let restart = fn(listed_ms, unsettled) {
    held(load_channels.restart_conditions(listed_ms:, unsettled:))
  }
  let who = fn(answer_us, rows) {
    held(load_channels.who_conditions(answer_us:, rows:))
  }
  // A hold released at 1000 ms, with a change carried out after `carried_ms`, one refused
  // after `refused_ms`, and the queue of `queued` from 6000 ms on.
  let stalled_with = fn(
    carried_ms,
    refused_ms,
    changed,
    change_refusals,
    ended,
    queued,
  ) {
    held(load_channels.held_conditions(
      carried_ms:,
      refused_ms:,
      changed:,
      change_refusals:,
      ended:,
      series: samples(from_ms: 6000, count: 10, queued:),
      released_ms: 1000,
    ))
  }
  let stalled = fn(carried_ms, refused_ms, ended, queued) {
    stalled_with(carried_ms, refused_ms, 1, 0, ended, queued)
  }
  let room = fn(line_ms, kick_ms, listed) {
    held(load_channels.room_conditions(line_ms:, kick_ms:, listed:))
  }
  // Rows: the case, what the conditions said, what they are to say.
  [
    #("storm: under 1,000 ms", storm([5, 999], 0), True),
    #("storm: 1,000 ms", storm([5, 1000], 0), False),
    #("storm: a settle that failed", storm([5, 999], 1), False),
    #("storm: no list", storm([], 0), False),
    #("restart: at 10,000 ms", restart([5, 10_000], 0), True),
    #("restart: over 10,000 ms", restart([5, 10_001], 0), False),
    #("restart: a settle that failed", restart([5, 10_000], 1), False),
    #("restart: no list", restart([], 0), False),
    #("who: under 50 ms, 50 rows", who([10, 49_999], [1, 50]), True),
    #("who: 50 ms", who([10, 50_000], [50]), False),
    #("who: 51 rows", who([10], [51]), False),
    #("who: no read", who([], []), False),
    #("held: at the limits", stalled([6000], [5001], False, 9), True),
    #(
      "held: an old change carried out",
      stalled([6001], [5001], False, 9),
      False,
    ),
    #("held: none refused for age", stalled([6000], [4999], False, 9), False),
    #(
      "held: a change the rule refused",
      stalled_with([6000], [5001], 1, 1, False, 9),
      False,
    ),
    #(
      "held: no change stored",
      stalled_with([6000], [5001], 0, 0, False, 9),
      False,
    ),
    #("held: the service ended", stalled([6000], [5001], True, 9), False),
    #("held: the queue still full", stalled([6000], [5001], False, 10), False),
    #("held: nothing answered", stalled([], [], False, 9), False),
    #("room: at 1,000 ms, cut at 1,000", room([1000], [1000], [1000]), True),
    #("room: a late line", room([1001], [1000], [1000]), False),
    #("room: a late notice", room([1000], [1001], [1000]), False),
    #("room: a list not cut", room([1000], [1000], [5000]), False),
    #("room: no line", room([], [1000], [1000]), False),
    #("room: no notice", room([1000], [], [1000]), False),
    #("room: no list", room([1000], [1000], []), False),
  ]
  |> list.each(fn(row) {
    let #(case_name, said, expected) = row
    assert #(case_name, said) == #(case_name, expected)
  })
}
