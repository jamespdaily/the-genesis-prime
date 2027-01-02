//// The route bot's press of a terminal whose spell changes with the count (the four stands
//// of Freedom of Information). Expected values come from these rows.
//// - Quest2 8585 (Dominion) and 8988 (Exile), "Freedom of Information": one slot each, the
////   checklist QuestObjective 15321 and 16191 (type 14, count 4) of TargetGroup 7738, both
////   after Quest2 8598. Creature2 43095 gives 8585 and 52250 gives 8988.
//// - Creature2 43128 of that group has the activate columns 52999 (Prerequisite 22958),
////   52998 (22957: two or more done), 52997 (22956: one done) and 43123 (none). Their
////   Spell4Base rows are 34776, 34775, 34774 and 27302; the last three are castMethod 5
////   with a client interaction, so the client answers them with 0x805.
//// - A 0x361 tells the slot's progress as a mask, one bit a stand.

import bots/bot_frames
import bots/quest_plan.{Accept, PressOneOf}
import bots/route_bot/bot_state
import bots/socket_read
import bots/tutorial_bot_test.{Played}
import genesis_prime/data/message/cast_activate
import genesis_prime/data/message/client_side_interaction_result
import genesis_prime/data/message/interaction_result
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Spell4Id}
import genesis_prime/data/table/spell4
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/activate
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/set
import gleam/string
import support/fixture_tables
import support/planted_table
import support/quest_plan_support
import support/tutorial_bot_support
import tools/owned_test

const terminal = 43_128

/// A slot's progress mask with this many of the four stands counted, the first stands first.
fn counted(done done: Int) -> Int {
  int.bitwise_shift_left(1, done) - 1
}

/// The log of the quest held with this many stands counted.
fn holding(quest quest: Int, done done: Int) -> quest_plan.Log {
  quest_plan_support.heard(
    quest_plan_support.holding(quest:, credits: [#(0, counted(done:))]),
  )
}

/// Whether the plan's next action for the log is a press that names the terminal.
fn presses_the_terminal(log log: quest_plan.Log) -> Bool {
  case quest_plan.next(sources: quest_plan_support.sources(), log:) {
    PressOneOf(ways:, ..) ->
      list.any(ways, fn(way) { way.creature == terminal })
    _ -> False
  }
}

pub fn a_terminal_is_a_way_at_each_count_of_its_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  use quest <- list.each([8585, 8988])
  use done <- list.each([0, 1, 2, 3])
  assert presses_the_terminal(log: holding(quest:, done:))
    as {
      "quest "
      <> int.to_string(quest)
      <> " presses the terminal with "
      <> int.to_string(done)
      <> " stands counted"
    }
}

pub fn the_bots_terminal_spell_is_the_servers_pick_at_each_count_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let sources = quest_plan_support.sources()
  let activations = activate.activations(tables:)
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(terminal))
    as "the tables hold the terminal"
  let rows = [#(0, 43_123), #(1, 52_997), #(2, 52_998), #(3, 52_998)]
  use #(done, spell4_id) <- list.each(rows)
  let log = holding(quest: 8585, done:)
  // The server checks the column for the stand pressed, here the first one not counted.
  let subject =
    prerequisite.counting(
      subject: quest_plan.pressing_subject(sources:, log:),
      checklist_index: done,
    )
  assert activate.pick(
      creature: activate.creature_of(row:),
      default_spell: activations.default_spell,
      check: activate.checker(activations:, subject:),
    )
    == activate.Picked(spell4_id:)
    as { "the server's pick with " <> int.to_string(done) <> " done" }
  let assert Ok(spell) = spell4.get(tables:, id: Spell4Id(spell4_id))
    as "the tables hold the spell"
  assert presses_the_terminal(log:)
    as {
      "the plan presses the terminal with " <> int.to_string(done) <> " done"
    }
  assert quest_plan.cast_interaction_base(sources:, log:, creature: terminal)
    == Ok(spell.spell4_base_id_base_spell)
    as { "the bot's spell with " <> int.to_string(done) <> " done" }
}

pub fn a_terminal_is_a_way_before_its_quest_is_held_test() -> Nil {
  use <- owned_test.run(60_000)
  // The group is cut to the terminal: 43129 to 43131 ask nothing, so each would give the
  // quest a way of its own, and the client's rows place none of them (the world database).
  use tables <- fixture_tables.changed(table: "TargetGroup", id: 7738, with: [
    #("data1", planted_table.Integer(0)),
    #("data2", planted_table.Integer(0)),
    #("data3", planted_table.Integer(0)),
  ])
  // Quest2 3480 is an Exile quest and comes first, so the candidates are the Exile
  // successors of the completed quests, of which the run takes up 8988 alone.
  let sources =
    quest_plan.Sources(
      ..quest_plan_support.sources_over(tables:),
      only: Some(set.from_list([8988])),
    )
  let log =
    quest_plan_support.heard_one_by_one([
      quest_plan_support.told(quest: 3480, state: 3),
      quest_plan_support.told(quest: 8598, state: 3),
    ])
  // The wait for the next grant runs out, as it does before a candidate is taken.
  let waited =
    list.repeat(Nil, quest_plan.awaiting_reads + 1)
    |> list.fold(
      quest_plan.sent(log:, action: quest_plan.AwaitUpdate(quest_plan.Grant)),
      fn(log, _) { quest_plan.hear(log:, frames: []) },
    )
  let action = quest_plan.next(sources:, log: waited)
  let assert Accept(quest_id: 8988, givers: [52_250], ..) = action
    as { "the quest is taken: " <> string.inspect(action) }
  Nil
}

pub fn a_terminal_judged_with_no_log_is_no_way_test() -> Nil {
  use <- owned_test.run(60_000)
  // Conditions 22956 and 22957 read the quest's progress (type 22), which a check with no
  // quest log cannot judge.
  assert quest_plan.way_of(
      tables: fixture_tables.shared(),
      creature: terminal,
      subject: quest_plan.holding_no_effect(),
    )
    == Error(Nil)
  assert presses_the_terminal(log: holding(quest: 8585, done: 1))
    as "with the log it is a way"
}

/// The units of the terminal's four stands.
const stands = [0x2001, 0x2002, 0x2003, 0x2004]

/// The scripted server of the four presses: the nth press (0x97) is confirmed with the spell
/// it picks for the count, and the window's Succeeded (0x805) is answered with the count.
fn counting_server() -> fn(List(Frame)) -> List(Frame) {
  let pressed = process.new_subject()
  fn(sent: List(Frame)) {
    let presses =
      bot_frames.decoded(sent, cast_activate.message_id, cast_activate.decode)
    let confirmed =
      list.map(presses, fn(press) {
        process.send(pressed, Nil)
        let spell4_id = case tutorial_bot_support.count(of: pressed) {
          1 -> 43_123
          2 -> 52_997
          _ -> 52_998
        }
        tutorial_bot_support.confirmed_press(
          client_cast_id: press.client_cast_id,
          spell4_id:,
        )
      })
    let done =
      answers(sent:)
      |> list.any(fn(answer) { answer.result == interaction_result.Succeeded })
    case done {
      False -> confirmed
      True -> {
        let count = list.length(tutorial_bot_support.recorded(in: pressed))
        [
          quest_plan_support.credited(
            quest: 8585,
            slot: 0,
            progress: counted(done: count),
          ),
          ..confirmed
        ]
      }
    }
  }
}

/// The 0x805 answers among the messages.
fn answers(sent sent: List(Frame)) {
  bot_frames.decoded(
    sent,
    client_side_interaction_result.message_id,
    client_side_interaction_result.decode,
  )
}

pub fn the_bot_presses_four_terminals_and_answers_each_window_test() -> Nil {
  use <- owned_test.run(60_000)
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let turns = process.new_subject()
  let #(run, _) =
    tutorial_bot_test.route_run(
      peer:,
      entry: tutorial_bot_test.ready_entry(list.append(
        quest_plan_support.holding(quest: 8585, credits: [#(0, 0)]),
        // Each stand 10 metres from the next, from the player's place: stands on one spot
        // are one place to the bot, which counts a place once.
        list.flatten(
          list.index_map(stands, fn(unit_id, index) {
            tutorial_bot_support.standing_at(
              unit_id:,
              creature_id: terminal,
              x: 4600.65 +. 10.0 *. int.to_float(index),
            )
          }),
        ),
      )),
      sources: quest_plan_support.zone_sources_over(
        tables: fixture_tables.shared(),
        spawned: set.new(),
      ),
      turn: fn(_) {
        process.send(turns, Nil)
        case tutorial_bot_support.count(of: turns) <= 4 {
          True -> bot_state.PlayQuest
          False -> bot_state.EndRoute
        }
      },
      watching: tutorial_bot_test.raw_socket(),
      answer: counting_server(),
    )
  let assert Played(played) = run.ended
    as { "the route goes on: " <> string.inspect(run.ended) }
  assert played.aside == [] as string.inspect(played.aside)
  assert list.sort(tutorial_bot_test.pressed_units(sent: run.sent), int.compare)
    == stands
    as "each stand is pressed once"
  // The base of each press plus one, Started and Succeeded for each.
  assert list.map(answers(sent: run.sent), fn(answer) {
      answer.spell4_base_id_plus_one
    })
    == [27_303, 27_303, 34_775, 34_775, 34_776, 34_776, 34_776, 34_776]
}
