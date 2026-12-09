//// The collector's rule for one row of the bot (`bots/row_rule`): what the row's worker has
//// told it, the one ending it decides, and the numbers and words of the line that ending is
//// written as. Expected values come from these places.
//// - The decisions are the arbitration table of the "Redesign" comment on issue 2018, part 2.3:
////   the first of a report and the deadline decides, the verdict is published after the
////   worker's end, a worker that ends with no report is no file.
//// - The numbers of a row come from the frames and the public functions of `bots/bot_measure`
////   (`reached`, `level_reached`, `last_quest`, `finished_after_landing`); the frames of B are
////   those of `bot_measure_test`'s the_levels_and_the_last_quest_come_from_the_frames_test.
//// - The words of an ending that name no client text (`describe_failure`, the stop of a plan
////   that ended short) are this step's own wording, written out here so a change of them is
////   seen.

import bots/bot_measure.{type Measured, Finished, Stopped}
import bots/game_client
import bots/row_rule.{
  type Effect, type Event, type State, type Verdict, Failed, Heard, NoFile,
  Publish, Reported, StopWorker, TimeUp, Told, WorkerDown, Write,
}
import bots/socket_failure.{Closed, ConnectFailed, Refused, SendFailed, Silent}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import support/quest_plan_support
import support/row_support
import support/tutorial_bot_support
import tools/owned_test

fn frame(message_id message_id: Int) -> Frame {
  Frame(message_id:, body: <<>>)
}

/// The state after these events and the effects each gave, in order.
fn feed(state: State, events: List(Event)) -> #(State, List(List(Effect))) {
  let #(state, effects) =
    list.fold(events, #(state, []), fn(held, event) {
      let #(state, effects) = held
      let #(next, now) = row_rule.step(state, event)
      #(next, [now, ..effects])
    })
  #(state, list.reverse(effects))
}

/// What the collector publishes for a worker that is told these events and then ends.
fn published(events: List(Event)) -> Verdict {
  let #(state, _) = feed(row_rule.start(limit_ms: 600_000), events)
  let #(_, effects) = row_rule.step(state, WorkerDown("killed"))
  let assert [Publish(verdict)] = effects
    as "the worker's end publishes the verdict"
  verdict
}

fn reads_back(measured: Measured) -> Nil {
  let assert Ok(line) = bot_measure.baseline_line(measured:)
    as "the line of the measure is written"
  assert bot_measure.parse_baseline(line <> "\n") == Ok([measured])
    as "the line reads back as the same measure"
}

fn measured_of(verdict: Verdict) -> Measured {
  let assert Ok(measured) =
    row_rule.measured(
      row: row_support.warrior_exile(),
      stood_in: fn(_) { False },
      verdict:,
    )
    as "a verdict that writes has a measure"
  measured
}

pub fn a_report_while_the_row_runs_stops_the_worker_and_is_published_only_after_the_workers_down_test() -> Nil {
  use <- owned_test.run(5000)
  // The worker told two frames and the first quest set aside; its report may list more quests.
  let heard = [frame(1), frame(2)]
  let heard_aside = list.take(row_support.two_aside(), 1)
  let reported_aside = row_support.two_aside()
  let silent = Silent(waiting_for: "a pong", wait_ms: 20)
  let cases = [
    #(
      row_rule.Played(stopped: None, aside: reported_aside, frames_read: 2),
      Write(stopped: None, frames: heard, aside: reported_aside),
      "a finished play: the report's own aside list is written",
    ),
    #(
      row_rule.Played(
        stopped: Some("press 3 refused with result 1"),
        aside: reported_aside,
        frames_read: 2,
      ),
      Write(
        stopped: Some("press 3 refused with result 1"),
        frames: heard,
        aside: reported_aside,
      ),
      "a play with stop words",
    ),
    #(
      row_rule.Stuck(words: "stuck at the step: why", frames_read: 2),
      Write(
        stopped: Some("stuck at the step: why"),
        frames: heard,
        aside: heard_aside,
      ),
      "a stuck run: the aside list is the last the worker told",
    ),
    #(
      Failed(silent),
      Write(
        stopped: Some(row_rule.describe_failure(silent)),
        frames: heard,
        aside: heard_aside,
      ),
      "a typed failure is the row's ending in words",
    ),
    #(
      row_rule.Played(stopped: None, aside: [], frames_read: 3),
      NoFile(
        words: "frames read by the bot: 3, frames heard by the collector: 2",
      ),
      "a play that read 3 frames of the 2 heard is no file, both counts in the words",
    ),
    #(
      row_rule.Stuck(words: "stuck at the step: why", frames_read: 1),
      NoFile(
        words: "frames read by the bot: 1, frames heard by the collector: 2",
      ),
      "a stuck run that read 1 frame of the 2 heard is no file",
    ),
  ]
  list.each(cases, fn(row) {
    let #(report, verdict, why) = row
    let #(_, effects) =
      feed(row_rule.start(limit_ms: 600_000), [
        Told(Heard(frames: heard, aside: heard_aside)),
        Reported(report),
        WorkerDown("killed"),
      ])
    assert effects == [[], [StopWorker], [Publish(verdict)]] as why
  })
}

pub fn a_passed_deadline_publishes_the_row_time_limit_with_the_numbers_of_the_frames_heard_in_any_batches_test() -> Nil {
  use <- owned_test.run(5000)
  let entry =
    tutorial_bot_support.entry_with(
      quest_id: 10_513,
      bag: tutorial_bot_support.medic_bag,
    )
  let own = game_client.unit_create_player_in(frames: entry).unit_id
  let frames =
    list.flatten([
      [quest_plan_support.entered_world()],
      entry,
      [
        quest_plan_support.level_told(unit: own, level: 1),
        quest_plan_support.told(quest: 10_513, state: 3),
        quest_plan_support.entered_world(),
        quest_plan_support.told(quest: 10_528, state: 3),
        quest_plan_support.level_told(unit: own, level: 2),
        quest_plan_support.level_told(unit: own + 1, level: 9),
        quest_plan_support.told(quest: 3479, state: 3),
        quest_plan_support.told(quest: 3479, state: 3),
        quest_plan_support.told(quest: 3480, state: 1),
      ],
    ])
  // The landing's 0xAD is the second of the frames, after the entry's frames and two more.
  let landing_at = 1 + list.length(entry) + 2
  let asides = row_support.two_aside()
  let limit_words = "row time limit 600000 ms"
  let whole =
    row_support.measured_whole(
      row: row_support.warrior_exile(),
      frames:,
      stopped: Some(limit_words),
      aside: asides,
    )
  assert whole.level == 2 as "the level the bot's own unit was last told"
  assert whole.last_quest == 3479 as "the last quest told Completed"
  assert whole.after_landing == 2 as "10528 and 3479 after the landing"
  assert whole.stood_in == 0 as "no quest of these frames is stood in"
  let cuts = [
    #([], "one batch"),
    #([2], "a cut in the entry's frames"),
    #([landing_at], "a cut just before the landing"),
    #([landing_at + 1], "a cut just after the landing"),
    #([2, 2, landing_at, landing_at + 1], "empty batches and four cuts"),
  ]
  list.each(cuts, fn(row) {
    let #(at, why) = row
    let batches = batched(frames:, cuts: at)
    let last = list.length(batches) - 1
    let told =
      list.index_map(batches, fn(batch, index) {
        let aside = case index == last {
          True -> asides
          False -> list.take(asides, 1)
        }
        Told(Heard(frames: batch, aside:))
      })
    let #(state, _) = feed(row_rule.start(limit_ms: 600_000), told)
    let #(_, effects) = feed(state, [TimeUp, WorkerDown("killed")])
    let verdict = Write(stopped: Some(limit_words), frames:, aside: asides)
    assert effects == [[StopWorker], [Publish(verdict)]]
      as { why <> ": the deadline stops the worker and its end publishes" }
    assert row_rule.measured(
        row: row_support.warrior_exile(),
        stood_in: fn(_) { False },
        verdict:,
      )
      == Ok(whole)
      as { why <> ": the numbers are those of the frames given whole" }
  })
}

/// The frames cut into consecutive batches at these places, which never fall back.
fn batched(
  frames frames: List(Frame),
  cuts cuts: List(Int),
) -> List(List(Frame)) {
  let #(batches, rest, _) =
    list.fold(cuts, #([], frames, 0), fn(held, cut) {
      let #(batches, rest, at) = held
      let #(batch, rest) = list.split(rest, cut - at)
      #([batch, ..batches], rest, cut)
    })
  list.reverse([rest, ..batches])
}

pub fn a_decided_row_ignores_what_the_worker_sends_after_the_decision_in_both_orders_test() -> Nil {
  use <- owned_test.run(5000)
  let first = Told(Heard(frames: [frame(1)], aside: []))
  let later = Told(Heard(frames: [frame(2)], aside: row_support.two_aside()))
  let limit =
    Write(
      stopped: Some("row time limit 1000 ms"),
      frames: [frame(1)],
      aside: [],
    )
  let played = row_rule.Played(stopped: None, aside: [], frames_read: 1)
  let stopped =
    row_rule.Played(stopped: Some("a stop"), aside: [], frames_read: 1)
  let stuck = row_rule.Stuck(words: "stuck at a step: why", frames_read: 1)
  let cases = [
    #(
      [first, TimeUp, Reported(played), WorkerDown("killed")],
      [[], [StopWorker], [], [Publish(limit)]],
      "the deadline first: the report after it is dropped",
    ),
    #(
      [first, Reported(stopped), TimeUp, WorkerDown("killed")],
      [
        [],
        [StopWorker],
        [],
        [
          Publish(Write(stopped: Some("a stop"), frames: [frame(1)], aside: [])),
        ],
      ],
      "the report first: the deadline after it is dropped",
    ),
    #(
      [first, TimeUp, later, WorkerDown("killed")],
      [[], [StopWorker], [], [Publish(limit)]],
      "a batch told while stopping adds no frame and no quest",
    ),
    #(
      [first, Reported(played), Reported(stuck), WorkerDown("killed")],
      [
        [],
        [StopWorker],
        [],
        [Publish(Write(stopped: None, frames: [frame(1)], aside: []))],
      ],
      "a second report is dropped",
    ),
  ]
  list.each(cases, fn(row) {
    let #(events, expected, why) = row
    let #(_, effects) = feed(row_rule.start(limit_ms: 1000), events)
    assert effects == expected as why
  })
  // Once the row is done, nothing moves it.
  let after = [first, later, Reported(played), TimeUp, WorkerDown("killed")]
  let #(done, _) =
    feed(row_rule.start(limit_ms: 1000), [
      first,
      Reported(played),
      WorkerDown("killed"),
    ])
  let #(still_done, effects) = feed(done, after)
  assert effects == list.map(after, fn(_) { [] })
    as "a done row gives no effect for any event"
  assert still_done == done as "a done row stays as it was"
  let #(down, _) = feed(row_rule.start(limit_ms: 1000), [WorkerDown("normal")])
  let #(still_down, effects) = feed(down, after)
  assert effects == list.map(after, fn(_) { [] })
    as "a row done by a worker that ended with no report gives no effect either"
  assert still_down == down
}

pub fn a_worker_that_goes_down_without_a_report_publishes_no_file_with_its_reason_test() -> Nil {
  use <- owned_test.run(5000)
  let told = Told(Heard(frames: [frame(1)], aside: []))
  let cases = [
    #("normal", "a worker that exited normally with no report"),
    #("killed", "a worker killed from outside"),
    #("{badmatch,7}", "a worker that crashed"),
  ]
  list.each(cases, fn(row) {
    let #(reason, why) = row
    let #(_, effects) =
      feed(row_rule.start(limit_ms: 600_000), [told, WorkerDown(reason)])
    assert effects
      == [
        [],
        [
          Publish(NoFile(
            words: "the row worker ended with "
            <> reason
            <> " and sent no report",
          )),
        ],
      ]
      as { why <> ": no file, no StopWorker, the reason in the words" }
  })
}

pub fn every_failure_a_stuck_run_and_a_plan_that_ended_short_become_a_line_that_parses_back_test() -> Nil {
  use <- owned_test.run(5000)
  let route = bot_measure.exile_faction
  let whole = row_support.route_frames(faction_id: route)
  let last = list.length(bot_measure.route(faction_id: route))
  let short = list.take(whole, list.length(whole) - 1)
  let failures = [
    #(
      ConnectFailed(port: 6600, reason: "the connection was refused"),
      "connect to port 6600 failed: the connection was refused",
    ),
    #(
      Closed(
        during: "a message from the game server",
        reason: "the connection was closed",
      ),
      "connection closed while waiting for a message from the game server: the connection was closed",
    ),
    #(
      SendFailed(
        during: "a ping to the game server",
        reason: "the connection was closed",
      ),
      "send failed during a ping to the game server: the connection was closed",
    ),
    #(
      Silent(waiting_for: "a pong", wait_ms: 20),
      "no word from the server in 20 ms while waiting for a pong",
    ),
    #(
      Refused(during: "the login", frames_seen: 4),
      "refused by the server during the login after 4 frames",
    ),
  ]
  list.each(failures, fn(row) {
    let #(failure, words) = row
    assert row_rule.describe_failure(failure) == words
    let measured =
      measured_of(
        published([
          Told(Heard(frames: whole, aside: [])),
          Reported(Failed(failure)),
        ]),
      )
    assert measured.ended == Stopped(reason: words)
      as { "the ending of " <> string.inspect(failure) }
    reads_back(measured)
  })
  let reports = [
    #(
      whole,
      row_rule.Stuck(
        words: "stuck at the next quest: no creature gives it",
        frames_read: list.length(whole),
      ),
      Stopped(reason: "stuck at the next quest: no creature gives it"),
      last,
      "a stuck run is a stop with the step's words",
    ),
    #(
      whole,
      row_rule.Played(
        stopped: Some("slot 2 holds nothing"),
        aside: [],
        frames_read: list.length(whole),
      ),
      Stopped(reason: "slot 2 holds nothing"),
      last,
      "a plan stop keeps its words whatever it reached",
    ),
    #(
      whole,
      row_rule.Played(stopped: None, aside: [], frames_read: list.length(whole)),
      Finished,
      last,
      "a plan that played to the route's last checkpoint finished",
    ),
    #(
      short,
      row_rule.Played(stopped: None, aside: [], frames_read: list.length(short)),
      Stopped(
        reason: "the plan ended after "
        <> int.to_string(last - 1)
        <> " of "
        <> int.to_string(last)
        <> " checkpoints",
      ),
      last - 1,
      "a plan that ended short of the last checkpoint is a stop that names the count and the route's length",
    ),
  ]
  list.each(reports, fn(row) {
    let #(frames, report, ended, reached, why) = row
    let measured =
      measured_of(
        published([
          Told(Heard(frames:, aside: [])),
          Reported(report),
        ]),
      )
    assert measured.ended == ended as why
    assert measured.reached == reached as { why <> ": checkpoints reached" }
    reads_back(measured)
  })
}

pub fn server_words_with_a_tab_a_newline_or_a_separator_are_cleaned_and_the_line_parses_test() -> Nil {
  use <- owned_test.run(5000)
  // A stop's words may not hold a tab or a newline, an aside's reason also not ` | ` and not a
  // trailing ` |` (`bot_measure.holds_a_separator`). The verdict keeps the words as the worker
  // said them; the measure holds them cleaned.
  let stops = [
    #("the stop\twith a tab", "the stop with a tab"),
    #("the stop\nwith a newline", "the stop with a newline"),
  ]
  list.each(stops, fn(row) {
    let #(raw, cleaned) = row
    let verdict = Write(stopped: Some(raw), frames: [], aside: [])
    let measured = measured_of(verdict)
    assert measured.ended == Stopped(reason: cleaned)
      as { "the stop " <> string.inspect(raw) }
    reads_back(measured)
  })
  let reasons = [
    #("a | b", "a b", "a separator inside"),
    #("a\tb", "a b", "a tab"),
    #("a |", "a", "a trailing separator's bar"),
    #("a |\tb", "a b", "a tab after a bar"),
    #("a\t| b", "a b", "a tab before a bar"),
    #("a | | b", "a b", "two bars apart: one pass leaves a separator"),
    #("|", "|", "only a bar is safe"),
  ]
  let asides = fn(words) {
    list.map(words, fn(reason) {
      row_support.aside(quest_id: 3667, slot: Some(0), reason:)
    })
  }
  list.each(reasons, fn(row) {
    let #(raw, cleaned, why) = row
    let verdict = Write(stopped: None, frames: [], aside: asides([raw, "x"]))
    let measured = measured_of(verdict)
    assert list.map(measured.set_aside, fn(aside) { aside.reason })
      == [cleaned, "x"]
      as { why <> ": the reason is cleaned and the entry after it is kept" }
    reads_back(measured)
  })
  let all = list.map(reasons, fn(row) { row.0 })
  let measured =
    measured_of(Write(stopped: None, frames: [], aside: asides(all)))
  reads_back(measured)
  let failure = Closed(during: "a pong", reason: "the line\nbroke")
  let measured =
    measured_of(
      published([
        Told(Heard(frames: [], aside: [])),
        Reported(Failed(failure)),
      ]),
    )
  assert measured.ended
    == Stopped(
      reason: "connection closed while waiting for a pong: the line broke",
    )
    as "a failure's reason with a newline"
  reads_back(measured)
  // Whatever order the replacements run in, the words that `cleaned` gives hold no tab, no
  // newline, no separator and do not end in the separator's bar: every string of up to six
  // characters over these five.
  let strings =
    int.range(from: 0, to: 7, with: [], run: list.prepend)
    |> list.flat_map(strings_of)
  list.each(strings, fn(words) {
    let cleaned = row_rule.cleaned(words)
    let named = shown(words)
    assert !string.contains(cleaned, "\t") as { "a tab in " <> named }
    assert !string.contains(cleaned, "\n") as { "a newline in " <> named }
    assert !string.contains(cleaned, " | ") as { "a separator in " <> named }
    assert !string.ends_with(cleaned, " |")
      as { "a trailing bar after " <> named }
    let verdict =
      Write(stopped: None, frames: [], aside: [
        row_support.aside(quest_id: 3667, slot: Some(0), reason: words),
      ])
    let assert Ok(measured) =
      row_rule.measured(
        row: row_support.warrior_exile(),
        stood_in: fn(_) { False },
        verdict:,
      )
      as "a verdict that writes has a measure"
    assert result.is_ok(bot_measure.baseline_line(measured:))
      as { "the line of " <> named <> " is written" }
  })
}

/// The words in quotes with each tab and newline written out, for the text of a failure.
fn shown(words: String) -> String {
  let visible =
    words
    |> string.replace(each: "\t", with: "<tab>")
    |> string.replace(each: "\n", with: "<newline>")
  "\"" <> visible <> "\""
}

/// Every string of exactly this many characters over the five that matter to the line: a
/// letter, a space, a bar, a tab and a newline.
fn strings_of(length: Int) -> List(String) {
  case length <= 0 {
    True -> [""]
    False ->
      list.flat_map(strings_of(length - 1), fn(words) {
        list.map(["a", " ", "|", "\t", "\n"], fn(character) {
          words <> character
        })
      })
  }
}
