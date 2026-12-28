//// The judged-count rule. Expected values are the gates of the two load runs that decide
//// a merge: the fight run's strike rounds, strike answers, strikes answered and respawns,
//// its conditions that no answer was lost and that the map keeps up, and the movement
//// run's moves read by a probe, players shown, removals read by a walker and the cast starts, cast ends and casts held at a probe, with its
//// conditions that the map keeps up, that the delay is within its guard and that no frame
//// was read after its unit's removal, and the store-wait run's moves read by a probe, buys answered
//// and buys held, with its conditions that the delay and the mailbox age are within their guards,
//// that the age was read in every sample, and that the store was slow in every hold (locked) or never
//// (nowait), and the friendship run's adds answered, with its condition that the longest answer was
//// read within the limit, and the groups run's groups formed, with its condition that the
//// service was found in every sample, and the guilds run's standings held after a restart and
//// its requests answered, with its condition that the service was found in every sample, and
//// the channels run's lists sent, requests answered, deliveries to the full channel and who
//// answers, with the same condition.
//// Each must be judged through `load/load_judged` (a `Judged(event: ...)` naming
//// it, inside the `judged:` of a `load_judged.judge` whose verdict is given to
//// `load_judged.require`), a condition inside its `conditions:`, and no string of the tools
//// may print a verdict: a word `pass`, `fail` or `gate` in any form, or an event's name and
//// a colon. The rule is shown on planted files, then read over the real ones.

import code_rule/judged_count
import code_rule/planted
import code_rule/repository
import code_rule/rule_report
import code_rule/source.{type SourceFile}
import code_rule/syntax
import gleam/list
import gleam/string
import load/load_judged
import tools/owned_test
import unitest

const fight_path = "dev/load/load_fight.gleam"

const moves_path = "dev/load/load_moves.gleam"

const wait_path = "dev/load/load_wait.gleam"

const friendship_path = "dev/load/load_friendship.gleam"

const groups_path = "dev/load/load_groups.gleam"

const guilds_path = "dev/load/load_guilds.gleam"

const guild_kills_path = "dev/load/load_guild_kills.gleam"

const channels_path = "dev/load/load_channels.gleam"

/// Where each gate event is judged, by the variant's name, and which of `load_judged`'s
/// conditions the file passes to the judge: the fight run's events and its conditions that no
/// answer was lost and that the map keeps up, and the movement run's events and its
/// conditions that the map keeps up, that the delay is within its guard and that no frame
/// was read after its unit's removal, the store-wait run's events and its conditions, the
/// friendship run's adds answered and its answers within the limit, the groups run's groups
/// formed and its service found, the guilds run's standings and requests and its service
/// found, and the guild kills run's bank asks and its service found.
const gates = [
  #(
    fight_path,
    ["StrikeRounds", "StrikeAnswers", "StrikesAnswered", "Respawns"],
    ["nothing_lost", "map_keeps_up"],
  ),
  #(
    moves_path,
    [
      "MovesRead",
      "PlayersShown",
      "RemovalsRead",
      "CastStartsRead",
      "CastEndsRead",
      "CastsHeld",
    ],
    [
      "map_keeps_up",
      "delay_within_guard",
      "no_frame_after_removal",
    ],
  ),
  #(wait_path, ["MovesRead", "BuysAnswered", "BuysHeld"], [
    "delay_within_guard",
    "mailbox_within_guard",
    "age_read_in_every_sample",
    "store_slow_in_every_hold",
    "store_not_slow",
  ]),
  #(friendship_path, ["AddsAnswered"], ["answers_within_limit"]),
  #(groups_path, ["GroupsFormed"], ["processes_found_in_every_sample"]),
  #(guilds_path, ["GuildStandingsHeld", "GuildRequestsAnswered"], [
    "processes_found_in_every_sample",
  ]),
  #(guild_kills_path, ["GuildBankAsksAnswered"], [
    "processes_found_in_every_sample",
  ]),
  #(
    channels_path,
    [
      "ChannelListsSent",
      "ChannelRequestsAnswered",
      "RoomDeliveries",
      "WhoAnswers",
    ],
    ["processes_found_in_every_sample"],
  ),
]

/// The printed name of each event, read from the shared function.
fn printed() -> List(String) {
  list.map(load_judged.all(), load_judged.name)
}

fn lines_of(
  file file: SourceFile,
  expected expected: List(String),
  conditions conditions: List(String),
) -> List(Int) {
  judged_count.breaches(file:, expected:, conditions:, printed: printed())
  |> planted.lines
}

/// A planted run: the events it judges inside a `load_judged.judge`, the line that gives
/// the verdict to `require`, then the extra lines. With one event, the lines are numbered:
/// 1 the function, 2 to 8 the judge call, 5 the event, 9 the require, 10 the first extra.
fn run(
  events events: List(String),
  require require: String,
  extra extra: List(String),
) -> SourceFile {
  planted.file(
    path: fight_path,
    lines: list.flatten([
      [
        "pub fn report() {",
        "  let judged =",
        "    load_judged.judge(",
        "      judged: [",
      ],
      list.map(events, fn(event) {
        "        load_judged.Judged(event: load_judged."
        <> event
        <> ", count: 1, minimum: 1),"
      }),
      ["      ],", "      conditions: [],", "    )", require],
      extra,
      ["}"],
    ]),
  )
}

const required = "  load_judged.require(verdict: judged)"

pub fn every_gate_line_of_the_load_runs_calls_the_judged_count_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows = [
    #(
      "every expected event is judged and its verdict required",
      run(
        events: ["StrikeRounds", "StrikeAnswers"],
        require: required,
        extra: [],
      ),
      ["StrikeRounds", "StrikeAnswers"],
      [],
    ),
    #(
      "an expected event that no Judged names is a breach, at the file's start",
      run(events: ["StrikeRounds"], require: required, extra: []),
      ["StrikeRounds", "StrikeAnswers"],
      [1],
    ),
    #(
      "a gate line printed by hand is a breach, at its line",
      run(events: ["StrikeRounds"], require: required, extra: [
        "  io.println(\"strike rounds: \" <> int.to_string(rounds))",
      ]),
      ["StrikeRounds"],
      [10],
    ),
    #(
      "a line that only starts with the event's words is not a gate line",
      run(events: ["StrikeRounds"], require: required, extra: [
        "  io.println(\"strike rounds closed: \" <> int.to_string(rounds))",
      ]),
      ["StrikeRounds"],
      [],
    ),
    #(
      "a gate verdict printed by hand, as a run once printed its respawn gate",
      run(events: ["Respawns"], require: required, extra: [
        "  io.println(\"respawn gate: passes\")",
      ]),
      ["Respawns"],
      [10],
    ),
    #(
      "a failure line printed by hand",
      run(events: ["Respawns"], require: required, extra: [
        "  io.println(\"fail: the map falls behind\")",
      ]),
      ["Respawns"],
      [10],
    ),
    #(
      "a pass line printed by hand",
      run(events: ["Respawns"], require: required, extra: [
        "  io.println(\"pass: the map keeps up\")",
      ]),
      ["Respawns"],
      [10],
    ),
    #(
      "a word that only contains a verdict word is no verdict",
      run(events: ["Respawns"], require: required, extra: [
        "  io.println(\"navigate the passage\")",
      ]),
      ["Respawns"],
      [],
    ),
    #(
      "a verdict that is never given to require is a breach, at the first count",
      run(events: ["Respawns"], require: "  let _ = judged", extra: []),
      ["Respawns"],
      [5],
    ),
    #(
      "a require of another value than the judged verdict is a breach",
      run(
        events: ["Respawns"],
        require: "  load_judged.require(verdict: other)",
        extra: [],
      ),
      ["Respawns"],
      [5],
    ),
    #(
      "a count outside the judged of a judge call is a breach, at the count",
      planted.file(path: fight_path, lines: [
        "pub fn report() {",
        "  let _ = load_judged.Judged(event: load_judged.Respawns, count: 1, minimum: 1)",
        "  let judged = load_judged.judge(judged: [], conditions: [])",
        required,
        "}",
      ]),
      ["Respawns"],
      [2],
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, file, expected, lines) = row
    assert lines_of(file:, expected:, conditions: []) == lines as reason
  })
  // The events the rule expects are the events the shared module has.
  let variants =
    syntax.variants_of(
      file: source.SourceFile(
        path: "src/load_judged.gleam",
        text: source.read("dev/load/load_judged.gleam"),
      ),
      type_names: ["Event"],
    )
  assert list.sort(variants, by: string.compare)
    == list.sort(
      list.unique(list.flat_map(gates, fn(gate) { gate.1 })),
      by: string.compare,
    )
    as "every event of the shared module is a gate of one of the runs"
  assert list.length(load_judged.all()) == list.length(variants)
    as "the shared module's list of events holds each variant, so each has its printed name checked"
  let planted_condition =
    planted.file(path: fight_path, lines: [
      "pub fn report() {",
      "  let judged = load_judged.judge(judged: [], conditions: [load_judged.nothing_lost(lost: 0)])",
      required,
      "}",
    ])
  assert lines_of(file: planted_condition, expected: [], conditions: [
      "nothing_lost",
    ])
    == []
    as "a condition of the file that is called through load_judged is held"
  assert lines_of(
      file: run(events: ["Respawns"], require: required, extra: []),
      expected: ["Respawns"],
      conditions: ["nothing_lost"],
    )
    == [1]
    as "a condition the file never calls is a breach, at the file's start"
  let computed_not_judged =
    planted.file(path: fight_path, lines: [
      "pub fn report() {",
      "  let _ignored = load_judged.nothing_lost(lost: 0)",
      "  let judged = load_judged.judge(judged: [], conditions: [])",
      required,
      "}",
    ])
  assert lines_of(file: computed_not_judged, expected: [], conditions: [
      "nothing_lost",
    ])
    == [2]
    as "a condition computed but not passed to the judge's conditions is a breach, at the call"
  let planted_conditions =
    planted.file(path: moves_path, lines: [
      "pub fn report() {",
      "  let judged = load_judged.judge(judged: [], conditions: [",
      "    load_judged.map_keeps_up(queued: 0, samples: 1, last_second: Ok(0), players: 1),",
      "    load_judged.delay_within_guard(p99_us: 0, baseline_p99_us: None),",
      "    load_judged.no_frame_after_removal(violations: 0, removals: 1),",
      "  ])",
      required,
      "}",
    ])
  let three = ["map_keeps_up", "delay_within_guard", "no_frame_after_removal"]
  assert lines_of(file: planted_conditions, expected: [], conditions: three)
    == []
    as "the movement run's three conditions called inside the conditions of the judge are held"
  let delay_computed_not_judged =
    planted.file(path: moves_path, lines: [
      "pub fn report() {",
      "  let _ignored = load_judged.delay_within_guard(p99_us: 0, baseline_p99_us: None)",
      "  let judged = load_judged.judge(judged: [], conditions: [])",
      required,
      "}",
    ])
  assert lines_of(file: delay_computed_not_judged, expected: [], conditions: [
      "delay_within_guard",
    ])
    == [2]
    as "a delay guard computed but not passed to the judge's conditions is a breach, at the call"
  rule_report.check_breaches(
    rule: "judged_count",
    breaches: list.flat_map(gates, fn(gate) {
      let assert [file] =
        repository.sources(["dev"])
        |> list.filter(fn(file) { file.path == gate.0 })
      judged_count.breaches(
        file:,
        expected: gate.1,
        conditions: gate.2,
        printed: printed(),
      )
    }),
  )
}
