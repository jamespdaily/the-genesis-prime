//// What the load runs' judged counts say, from planted counts: a gate that decides a
//// merge must fail a run that saw none of the events it judges (one run passed with no
//// strike round measured, another with no respawn seen), one that judged nothing, and one
//// whose other condition (the map keeping up, the step's verdict) did not hold. The wording
//// is the shared function's (`load/load_judged`): the event's name, its count, its
//// minimum.

import gleam/list
import gleam/option.{None, Some}
import gleam/string
import load/load_judged.{
  type Verdict, BuysAnswered, BuysHeld, CastEndsRead, CastStartsRead, CastsHeld,
  Condition, Fails, Judged, MovesRead, Passes, PlayersShown, RemovalsRead,
  Respawns, StrikeAnswers, StrikeRounds,
}
import load/load_queue.{Probe}
import tools/owned_test

/// The lines of the verdict, tagged by how it came out.
fn told(verdict verdict: Verdict) -> #(Bool, List(String)) {
  case verdict {
    Passes(lines:, ..) -> #(True, lines)
    Fails(lines:, ..) -> #(False, lines)
  }
}

pub fn a_judged_count_below_its_minimum_fails_the_run_and_names_the_event_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #(
      "no event seen, of a minimum of 1",
      Judged(event: StrikeRounds, count: 0, minimum: 1),
      "strike rounds: 0, below its minimum of 1",
    ),
    #(
      "3 seen, of a minimum of 5",
      Judged(event: StrikeAnswers, count: 3, minimum: 5),
      "strike answers: 3, below its minimum of 5",
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, judged, line) = row
    assert told(verdict: load_judged.judge(judged: [judged], conditions: []))
      == #(False, [line])
      as what
  })
}

pub fn a_judged_count_at_or_above_its_minimum_passes_and_prints_its_count_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #(
      "a count equal to the minimum",
      Judged(event: Respawns, count: 2, minimum: 2),
      "respawns: 2 (minimum 2)",
    ),
    #(
      "a count above it",
      Judged(event: MovesRead, count: 900, minimum: 1),
      "moves read by a probe: 900 (minimum 1)",
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, judged, line) = row
    assert told(verdict: load_judged.judge(judged: [judged], conditions: []))
      == #(True, [line])
      as what
  })
}

pub fn a_run_with_any_judged_count_below_its_minimum_fails_as_a_whole_test() -> Nil {
  use <- owned_test.run(5000)
  let seen = Judged(event: StrikeRounds, count: 4, minimum: 1)
  let none = Judged(event: StrikeAnswers, count: 0, minimum: 1)
  let enough = Judged(event: Respawns, count: 2, minimum: 2)
  case load_judged.judge(judged: [seen, none, enough], conditions: []) {
    Fails(lines:, summary:) -> {
      assert list.length(lines) == 3 as "every event has its line"
      assert string.contains(summary, "strike answers")
        as "the summary names the event below its minimum"
      assert !string.contains(summary, "strike rounds")
        && !string.contains(summary, "respawns")
        as "and no other"
    }
    Passes(..) -> panic as "a run with an event below its minimum passed"
  }
  assert told(
    verdict: load_judged.judge(judged: [seen, enough], conditions: []),
  ).0
    as "with every event at or above its minimum the run passes"
}

pub fn a_run_that_judged_nothing_or_holds_not_a_condition_fails_as_a_whole_test() -> Nil {
  use <- owned_test.run(5000)
  let seen = Judged(event: StrikeRounds, count: 4, minimum: 1)
  let map_behind =
    Condition(held: False, said: "the map falls behind: its queue grew")
  let map_keeps_up = Condition(held: True, said: "the map keeps up")
  let rows = [
    #("no event judged", [], [], False, "nothing was judged"),
    #(
      "no event judged, a condition held",
      [],
      [map_keeps_up],
      False,
      "nothing was judged",
    ),
    #(
      "every count enough, a condition not held",
      [seen],
      [map_keeps_up, map_behind],
      False,
      "the map falls behind: its queue grew",
    ),
    #(
      "every count enough, every condition held",
      [seen],
      [map_keeps_up],
      True,
      "pass: the map keeps up; every judged count is at or above its minimum",
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, judged, conditions, passes, said) = row
    let verdict = load_judged.judge(judged:, conditions:)
    assert string.contains(verdict.summary, said) as what
    assert told(verdict:).0 == passes as what
  })
}

pub fn a_run_that_lost_an_answer_to_the_deadline_fails_as_a_whole_and_one_that_lost_none_holds_its_condition_test() -> Nil {
  use <- owned_test.run(5000)
  let seen = Judged(event: StrikeRounds, count: 4, minimum: 1)
  let none_lost = load_judged.nothing_lost(lost: 0)
  assert none_lost.held as "no answer lost holds the condition"
  assert none_lost.said == "no answer was lost to the deadline" as "and says so"
  let three_lost = load_judged.nothing_lost(lost: 3)
  assert !three_lost.held as "three answers lost do not hold it"
  assert string.contains(three_lost.said, "3")
    as "and the sentence says how many"
  let held = load_judged.judge(judged: [seen], conditions: [none_lost])
  assert told(verdict: held).0 as "every count enough and none lost passes"
  let lost = load_judged.judge(judged: [seen], conditions: [three_lost])
  assert !told(verdict: lost).0 as "three lost fails the run as a whole"
  assert string.contains(lost.summary, three_lost.said)
    as "and the summary names the lost count"
}

pub fn a_run_that_showed_fewer_players_than_pairs_a_map_that_falls_behind_and_a_delay_past_its_guard_each_fail_and_a_run_that_holds_all_three_passes_test() -> Nil {
  use <- owned_test.run(5000)
  // 100 walkers and 4 probes: (100 + 4) x (104 - 1) = 10,712 pairs. The map is sampled
  // 1,000 times; a mean queue of one round of moves is as long as the players are many.
  let pairs = 10_712
  let shown = fn(count) { Judged(event: PlayersShown, count:, minimum: pairs) }
  // The map is sampled 1,000 times in a run with 200 players, so a mean queue of `mean` is
  // `mean` x 1,000 queued in all, and `last` is the longest queue in the probes' last second.
  let map = fn(mean, last) {
    load_judged.map_keeps_up(
      queued: mean * 1000,
      samples: 1000,
      last_second: Ok(last),
      players: 200,
    )
  }
  // The paired main run's 99th percentile, in microseconds.
  let baseline = Some(30_000)
  let guarded = fn(p99_us) {
    load_judged.delay_within_guard(p99_us:, baseline_p99_us: baseline)
  }
  let rows = [
    #(
      "every pair shown, the map keeping up, the delay at the guard, no frame after a removal",
      [shown(pairs)],
      [
        map(30, 20),
        guarded(80_000),
        load_judged.no_frame_after_removal(violations: 0, removals: 400),
      ],
      True,
      "pass: the map keeps up",
    ),
    #(
      "one pair fewer than the players owe",
      [shown(pairs - 1)],
      [],
      False,
      "players shown 10711 of at least 10712",
    ),
    #(
      "a mean queue of 8,213, the first recorded run",
      [shown(pairs)],
      [map(8213, 10)],
      False,
      "the map falls behind",
    ),
    #(
      "a mean queue of 1,808, the second recorded run",
      [shown(pairs)],
      [map(1808, 10)],
      False,
      "the map falls behind",
    ),
    #(
      "a mean queue of 30 held, the third recorded run, found running in 50.7 % of its samples, which was judged a failure before",
      [shown(pairs)],
      [map(30, 20)],
      True,
      "the map keeps up",
    ),
    #(
      "a mean queue of 199 with 200 players is below one round of moves",
      [shown(pairs)],
      [map(199, 20)],
      True,
      "the map keeps up",
    ),
    #(
      "a mean queue of 200 with 200 players is one round of moves",
      [shown(pairs)],
      [map(200, 20)],
      False,
      "the map falls behind",
    ),
    #(
      "a short mean queue and a queue of one round in the last second",
      [shown(pairs)],
      [map(30, 200)],
      True,
      "the map keeps up",
    ),
    #(
      "a short mean queue and a queue of 201 in the last second",
      [shown(pairs)],
      [map(30, 201)],
      False,
      "its queue in the last second",
    ),
    #(
      "a mean queue below a round and no sample in the last second",
      [shown(pairs)],
      [
        load_judged.map_keeps_up(
          queued: 30_000,
          samples: 1000,
          last_second: Error(Nil),
          players: 200,
        ),
      ],
      False,
      "the last second was never sampled",
    ),
    #(
      "a delay the baseline plus 50 ms",
      [shown(pairs)],
      [guarded(80_000)],
      True,
      "within 50 ms of the baseline",
    ),
    #(
      "a delay the baseline plus 51 ms",
      [shown(pairs)],
      [guarded(81_000)],
      False,
      "more than 50 ms above the baseline",
    ),
    #(
      "no baseline given: the delay is printed and not judged, however long",
      [shown(pairs)],
      [load_judged.delay_within_guard(p99_us: 900_000, baseline_p99_us: None)],
      True,
      "the delay is printed and not judged: no baseline was given",
    ),
    #(
      "a frame read after a removal",
      [shown(pairs)],
      [load_judged.no_frame_after_removal(violations: 2, removals: 400)],
      False,
      "frames were read after their unit's removal: 2",
    ),
    #(
      "no frame after a removal, and no removal read, is no order checked",
      [shown(pairs)],
      [load_judged.no_frame_after_removal(violations: 0, removals: 0)],
      False,
      "no removal was read, so no frame was checked against one",
    ),
    #(
      "a map that was never sampled is not known to keep up",
      [shown(pairs)],
      [
        load_judged.map_keeps_up(
          queued: 0,
          samples: 0,
          last_second: Error(Nil),
          players: 104,
        ),
      ],
      False,
      "the map was never sampled",
    ),
    #(
      "cast starts below the probes' casts owed",
      [Judged(event: CastStartsRead, count: 7, minimum: 8)],
      [],
      False,
      "cast starts read by a probe 7 of at least 8",
    ),
    #(
      "cast starts as owed and every cast end lost",
      [
        Judged(event: CastStartsRead, count: 8, minimum: 8),
        Judged(event: CastEndsRead, count: 0, minimum: 8),
      ],
      [],
      False,
      "cast ends read by a probe 0 of at least 8",
    ),
    #(
      "cast starts and ends as owed",
      [
        Judged(event: CastStartsRead, count: 8, minimum: 8),
        Judged(event: CastEndsRead, count: 8, minimum: 8),
      ],
      [],
      True,
      "pass: every judged count is at or above its minimum",
    ),
    #(
      "casts cut short are not held, whatever the frames read",
      [
        Judged(event: CastStartsRead, count: 8, minimum: 8),
        Judged(event: CastsHeld, count: 3, minimum: 8),
      ],
      [],
      False,
      "casts held by a probe's read 3 of at least 8",
    ),
    #(
      "removals below the probes' leaving",
      [Judged(event: RemovalsRead, count: 399, minimum: 400)],
      [],
      False,
      "removals read by a walker 399 of at least 400",
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, judged, conditions, passes, said) = row
    let verdict = load_judged.judge(judged:, conditions:)
    assert string.contains(verdict.summary, said) as what
    assert told(verdict:).0 == passes as what
  })
}

pub fn the_mailbox_age_condition_holds_within_the_guard_of_the_baseline_fails_above_it_and_is_unjudged_with_no_baseline_test() -> Nil {
  use <- owned_test.run(5000)
  // The guard is 50 ms, as the delay's is (`delay_within_guard`); the baseline is the paired
  // main run's 99th percentile of the age, in milliseconds.
  let rows = [
    #("at the guard", 70, Some(20), True, "within 50 ms of the baseline's"),
    #(
      "a millisecond past the guard",
      71,
      Some(20),
      False,
      "more than 50 ms above the baseline's: 71 ms against 20 ms",
    ),
    #("below the baseline", 5, Some(20), True, "within 50 ms of the baseline's"),
    #(
      "no baseline given: printed and not judged, however old",
      2000,
      None,
      True,
      "the age is printed and not judged: no baseline was given",
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, p99_ms, baseline_p99_ms, held, said) = row
    let condition = load_judged.mailbox_within_guard(p99_ms:, baseline_p99_ms:)
    assert condition.held == held as what
    assert string.contains(condition.said, said) as what
  })
}

pub fn a_run_whose_age_was_not_read_in_every_sample_with_a_queue_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let read = load_judged.age_read_in_every_sample(unread: 0)
  assert read.held as "no unread sample holds the condition"
  let unread = load_judged.age_read_in_every_sample(unread: 3)
  assert !unread.held as "an unread sample fails it"
  assert string.contains(unread.said, "3")
    as "and the sentence says how many were not read"
  let verdict =
    load_judged.judge(
      judged: [Judged(event: MovesRead, count: 1, minimum: 1)],
      conditions: [unread],
    )
  assert !told(verdict:).0 as "so the run fails as a whole"
}

pub fn a_run_whose_sampler_found_fewer_processes_than_the_run_has_in_some_sample_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #(
      "every sample found them all",
      104,
      True,
      "every sample found at least 104 connections",
    ),
    #(
      "a sample found one fewer",
      103,
      False,
      "103 connections in its poorest sample, 104 needed",
    ),
    #(
      "a sample found none, as a finder naming nothing does",
      0,
      False,
      "0 connections in its poorest sample, 104 needed",
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, fewest, held, said) = row
    let condition =
      load_judged.processes_found_in_every_sample(
        kind: "connection",
        fewest:,
        needed: 104,
      )
    assert condition.held == held as what
    assert string.contains(condition.said, said) as what
  })
}

pub fn a_locked_run_where_a_hold_saw_no_waiting_statement_fails_and_a_nowait_run_that_saw_one_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #(
      "every hold saw a statement wait",
      load_judged.store_slow_in_every_hold(holds: 3, slow: 3),
      True,
      "the store was slow in every hold",
    ),
    #(
      "one hold saw none",
      load_judged.store_slow_in_every_hold(holds: 3, slow: 2),
      False,
      "the store was slow in 2 of 3 holds",
    ),
    #(
      "no hold was made, which shows nothing",
      load_judged.store_slow_in_every_hold(holds: 0, slow: 0),
      False,
      "no hold was made",
    ),
    #(
      "a run with no lock that saw no statement wait",
      load_judged.store_not_slow(slow: 0),
      True,
      "the store was never slow",
    ),
    #(
      "a run with no lock that saw one",
      load_judged.store_not_slow(slow: 1),
      False,
      "the store was slow in 1 holds",
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, condition, held, said) = row
    assert condition.held == held as what
    assert string.contains(condition.said, said) as what
  })
}

pub fn a_locked_run_with_fewer_buys_held_than_buyers_times_holds_fails_and_one_with_enough_passes_test() -> Nil {
  use <- owned_test.run(5000)
  // 2 buyers and 3 holds: each buyer buys once in each hold, so 6 buys are answered, and
  // in a locked run each is held.
  let rows = [
    #(
      "every buy answered and held",
      [
        Judged(event: BuysAnswered, count: 6, minimum: 6),
        Judged(event: BuysHeld, count: 6, minimum: 6),
      ],
      True,
      "buys held by the store: 6 (minimum 6)",
    ),
    #(
      "one buy not held",
      [Judged(event: BuysHeld, count: 5, minimum: 6)],
      False,
      "buys held by the store 5 of at least 6",
    ),
    #(
      "one buy not answered",
      [Judged(event: BuysAnswered, count: 5, minimum: 6)],
      False,
      "buys answered 5 of at least 6",
    ),
    #(
      "none held, which a minimum of 1 refuses as it does any event",
      [Judged(event: BuysHeld, count: 0, minimum: 1)],
      False,
      "buys held by the store: 0, below its minimum of 1",
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, judged, passes, said) = row
    let verdict = load_judged.judge(judged:, conditions: [])
    assert told(verdict:).0 == passes as what
    assert string.contains(
      string.join(verdict.lines, "\n") <> verdict.summary,
      said,
    )
      as what
  })
}

pub fn the_answers_within_limit_condition_holds_at_the_limit_fails_one_millisecond_over_and_is_not_known_with_no_answer_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #("the longest answer read at the limit", Some(2000), True, [
      "at 2000 ms",
      "limit of 2000 ms",
    ]),
    #("the longest answer read one millisecond over it", Some(2001), False, [
      "at 2001 ms",
      "limit of 2000 ms",
    ]),
    #("no answer read", None, False, ["not known"]),
  ]
  list.each(rows, fn(row) {
    let #(what, longest_ms, held, said) = row
    let condition =
      load_judged.answers_within_limit(longest_ms:, limit_ms: 2000)
    assert condition.held == held as what
    list.each(said, fn(part) {
      assert string.contains(condition.said, part) as what
    })
  })
}

pub fn the_longest_queue_in_a_window_is_read_from_the_samples_inside_it_test() -> Nil {
  use <- owned_test.run(5000)
  let probe =
    Probe(
      longest: 90,
      sum: 0,
      samples: 5,
      running: 0,
      series: [#(0, 90), #(9000, 30), #(9500, 50), #(10_000, 20), #(10_500, 70)],
      taken: [],
      peak_memory_bytes: 0,
      reductions_series: [],
    )
  assert load_queue.longest_between(probe:, from_ms: 9000, to_ms: 10_000)
    == Ok(50)
    as "the samples at both ends of the window count, the ones outside do not"
  assert load_queue.longest_between(probe:, from_ms: 1000, to_ms: 8000)
    == Error(Nil)
    as "a window with no sample has no longest queue"
}
