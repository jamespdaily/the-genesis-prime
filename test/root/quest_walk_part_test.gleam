//// The check part of the quest walker: the part walks every quest the client's tables let a
//// player start on the fixture world's server, holds the run to the committed baseline, and
//// prints the table of the lines, the notes and the wall time, each line after `quest_walk `
//// for the check's summary to show.

import bots/quest_walk/expect
import bots/quest_walk/gate.{type Line}
import genesis_prime/data/table/id.{QuestObjectiveId}
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/shared/quest/quest_row
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import simplifile
import support/client_tables
import support/quest_walk_support
import support/sweep_part_support
import tools/owned_test
import unitest

/// The committed baseline the run is held to. It records this server's own answers at the
/// commit that wrote it: nothing traces it to the client, so it holds the server to what it
/// answered then and does not say an answer is right.
const baseline_file = "test/fixture/quest_walk/baseline.tsv"

// Whole server: the walk of every quest against its baseline is the walker's bots on real connections of a started server, which no layer below holds
/// The run lists one line for each Quest2 row of the client's tables and equals the committed
/// baseline: a changed line fails, and the counts of the words, each note and the wall time are
/// printed.
pub fn quest_walk_part_equals_baseline_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("quest_walk")
  use <- unitest.guard(client_tables.present())
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the baseline file is committed"
  let assert Ok(baseline) = gate.parse(text:) as "the baseline file parses"
  let #(lines, took_ms) = quest_walk_support.fixture_run()
  assert list.length(lines) == list.length(quest2.all(client_tables.shared()))
    as "one line for each quest of the client's table"
  let verdict = gate.compare(baseline:, run: lines)
  list.group(lines, fn(line) { line.word })
  |> dict.to_list
  |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
  |> list.each(fn(group) {
    sweep_part_support.print_line(
      sweep: "quest_walk",
      kind: "table",
      text: group.0 <> " " <> int.to_string(list.length(group.1)),
    )
  })
  list.each(verdict.notes, fn(note) {
    sweep_part_support.print_line(sweep: "quest_walk", kind: "note", text: note)
  })
  sweep_part_support.print_line(
    sweep: "quest_walk",
    kind: "time",
    text: int.to_string(took_ms) <> " ms",
  )
  assert verdict.failures == []
    as {
      "the walk did worse than the baseline:\n"
      <> string.join(verdict.failures, "\n")
    }
}

/// The objective kinds of the quest's slots, the client's QuestObjective type of each.
fn kinds_of(line line: Line) -> List(Int) {
  let tables = client_tables.shared()
  let assert Ok(row) = expect.row_of(tables:, quest_id: line.quest_id)
  list.filter_map(quest_row.objective_ids(quest: row), fn(objective_id) {
    quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
    |> result.map(fn(objective) { objective.type_ })
  })
}

/// For each objective kind of the walkable quests, the lowest-numbered quest of that kind that
/// completed, if any.
fn completed_by_kind(
  lines lines: List(Line),
) -> List(#(Int, Result(Int, Nil))) {
  let walked =
    lines
    |> list.filter(fn(line) { line.word != "unwalkable" })
    |> list.map(fn(line) { #(line, kinds_of(line:)) })
  let kinds =
    list.flat_map(walked, fn(held) { held.1 })
    |> list.unique
    |> list.sort(int.compare)
  list.map(kinds, fn(kind) {
    #(
      kind,
      list.find_map(walked, fn(held) {
        case held.0.word == "completed" && list.contains(held.1, kind) {
          True -> Ok({ held.0 }.quest_id)
          False -> Error(Nil)
        }
      }),
    )
  })
}

/// The objective kinds (the client's QuestObjective type) the walker completes a quest of on
/// the fixture world: every kind the fixture's walkable quests hold and a walk got through. The
/// other kinds the fixture holds are 2 and 10, whose quest stops at a giver or a unit with no
/// spawn in the fixture, and 33, which the bots have no step for.
const completed_kinds = [3, 5, 8, 12, 14, 17, 18, 22, 32]

// Whole server: the walk of a quest for each objective kind is the walker's bots on real connections of a started server, which no layer below holds
/// Each kind of `completed_kinds` has a quest of that kind among the lines that completed, and
/// each kind the walkable quests hold that has none is printed as a note.
pub fn walk_one_quest_per_objective_kind_completes_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("quest_walk")
  use <- unitest.guard(client_tables.present())
  let by_kind = completed_by_kind(lines: quest_walk_support.fixture_run().0)
  list.each(by_kind, fn(found) {
    case found {
      #(kind, Ok(quest_id)) ->
        sweep_part_support.print_line(
          sweep: "quest_walk",
          kind: "table",
          text: "objective kind "
            <> int.to_string(kind)
            <> " completes in quest "
            <> int.to_string(quest_id),
        )
      #(kind, Error(Nil)) ->
        sweep_part_support.print_line(
          sweep: "quest_walk",
          kind: "note",
          text: "objective kind "
            <> int.to_string(kind)
            <> " completes in no quest of the fixture",
        )
    }
  })
  let missing =
    list.filter(completed_kinds, fn(kind) {
      case list.key_find(by_kind, kind) {
        Ok(Ok(_)) -> False
        _ -> True
      }
    })
  assert missing == []
    as {
      "no quest of these objective kinds completed: " <> string.inspect(missing)
    }
}
