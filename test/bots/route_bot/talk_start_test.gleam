//// How the bot starts a Soldier holdout: by a talk where the starter has no activate spell,
//// and what it does when a start brings nothing. Expected values come from these rows.
//// - Quest2 5029, 6441 and 8029 each hold one type 25 goal: QuestObjective 7354 (event
////   226), 9921 (449) and 14521 (448). Their starters are the server's rows (a guess):
////   Creature2 20078, 27364 and 40734, which have no activate spell and give their own
////   quest (20078 receives 5029 as well).
//// - The scripted holdouts are PathSoldierEvent 99, the goal of slot 1 of Quest2 4978, with
////   20078 in place of its starter 20727.
//// - A talk is the 0x7EA of a right-click; 0x67b and 0x67c are `opcode.0x67b.fields` and
////   `opcode.0x67c`.

import bots/aside_kind
import bots/quest_plan.{ByTalk, Hold, Stop, UnhandledObjective}
import bots/tutorial_bot_test
import genesis_prime/data/message/soldier_event_result
import genesis_prime/data/world/soldier_event
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/string
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_plan_support
import support/soldier_event_support
import support/tutorial_bot_support
import tools/owned_test

/// Commander Raxen, a starter with no activate spell.
const raxen = 20_078

/// The plan's next action for the quest held, over an event with this starter.
fn planned(
  tables tables,
  quest quest: Int,
  event event: Int,
  starter starter: Int,
) -> #(quest_plan.Action, soldier_event.Event) {
  let held =
    soldier_event_support.event(tables:, id: event, starter:, waves: [])
  let sources =
    quest_plan.Sources(..quest_plan_support.sources_over(tables:), holdouts: [
      held,
    ])
  let log =
    quest_plan_support.heard(
      quest_plan_support.holding(quest:, credits: [#(0, 0)]),
    )
  #(quest_plan.next(sources:, log:), held)
}

pub fn a_holdout_whose_starter_has_no_spell_is_started_by_a_talk_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #(5029, 226, raxen),
    #(6441, 449, 27_364),
    #(8029, 448, 40_734),
  ]
  use #(quest, event, starter) <- list.each(rows)
  let #(action, held) =
    planned(tables: fixture_tables.shared(), quest:, event:, starter:)
  assert action == Hold(quest_id: quest, slot: 0, event: held, start: ByTalk)
    as string.inspect(action)
}

pub fn a_starter_with_no_spell_and_no_quest_is_not_planned_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(action, held) =
    planned(
      tables: fixture_tables.shared(),
      quest: 5029,
      event: 226,
      starter: raxen,
    )
  assert action == Hold(quest_id: 5029, slot: 0, event: held, start: ByTalk)
    as "with its quests Raxen is talked to"
  // The client sends 0xB3, not a talk, for a creature with no spell and no quest.
  use tables <- fixture_tables.changed(table: "Creature2", id: raxen, with: [
    #("questIdGiven00", Integer(0)),
    #("questIdGiven01", Integer(0)),
    #("questIdReceive00", Integer(0)),
  ])
  let #(action, _) = planned(tables:, quest: 5029, event: 226, starter: raxen)
  assert action
    == Stop(UnhandledObjective(quest_id: 5029, slot: 0, type_number: 25))
}

/// A run of the goal of Quest2 4978 over a holdout Raxen starts (`holdout_run`): `talked`
/// is what the server writes after the nth talk, `struck` what it writes to a strike after
/// it.
fn talk_run(
  talked talked: fn(Int) -> List(Frame),
  struck struck: fn(Int, Int) -> List(Frame),
) -> tutorial_bot_test.PeerRun {
  tutorial_bot_test.holdout_run(
    event: tutorial_bot_test.holdout(
      event: 99,
      starter: raxen,
      attacker: 20_971,
    ),
    starter: raxen,
    held: quest_plan_support.holding(quest: 4978, credits: [#(0, 1)]),
    turns: 1,
    pressed: talked,
    succeeded: [],
    struck:,
    chosen: [],
  )
}

/// The kill of the wave of the nth talk, the event won and the goal counted.
fn won(talk: Int) -> List(Frame) {
  list.append(tutorial_bot_test.holdout_kill(0x2400 + talk), [
    tutorial_bot_test.holdout_ended(
      event: 99,
      result: soldier_event_result.Success,
    ),
    quest_plan_support.credited(quest: 4978, slot: 1, progress: 1),
  ])
}

/// The event running with one attacker beside its starter.
fn running(talk: Int) -> List(Frame) {
  [
    tutorial_bot_test.holdout_running(event: 99),
    ..tutorial_bot_test.holdout_wave(0x2400 + talk, 5.0)
  ]
}

pub fn a_soldier_goal_talks_to_its_starter_and_fights_test() -> Nil {
  use <- owned_test.run(60_000)
  let run = talk_run(talked: running, struck: fn(talk, _) { won(talk) })
  assert tutorial_bot_test.asides_of(run:) == [] as "the goal counts"
  assert tutorial_bot_support.talked_units(sent: run.sent)
    == [tutorial_bot_test.holdout_starter]
    as "one talk"
  assert tutorial_bot_test.pressed_units(sent: run.sent) == []
    as "no use of the starter"
  assert list.any(run.sent, fn(frame) { frame.message_id == 0x009A })
    as "the attacker is struck"
}

pub fn a_press_that_starts_nothing_is_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let run =
    tutorial_bot_test.holdout_run(
      event: tutorial_bot_test.holdout(
        event: 99,
        starter: 20_727,
        attacker: 20_971,
      ),
      starter: 20_727,
      held: quest_plan_support.holding(quest: 4978, credits: [#(0, 1)]),
      turns: 1,
      pressed: fn(_) { [] },
      succeeded: [],
      struck: fn(_, _) { [] },
      chosen: [],
    )
  assert tutorial_bot_test.pressed_units(sent: run.sent)
    == [tutorial_bot_test.holdout_starter, tutorial_bot_test.holdout_starter]
    as "the starter is used once more, and no third time"
  assert int.sum(run.advances) >= 20_000
    as "each use is waited 10 s for its 0x67b"
  let assert [#(4978, Some(1), aside_kind.EventNotStarted, reason)] =
    tutorial_bot_test.asides_of(run:)
    as "the goal is set aside as not started"
  assert string.contains(reason, "20727") as reason
}

pub fn a_talk_that_starts_nothing_is_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let run = talk_run(talked: fn(_) { [] }, struck: fn(_, _) { [] })
  assert tutorial_bot_support.talked_units(sent: run.sent)
    == [
      tutorial_bot_test.holdout_starter,
      tutorial_bot_test.holdout_starter,
    ]
    as "a second talk, and no third"
  assert list.count(run.advances, fn(ms) { ms == 10_000 }) == 2
    as "each talk is waited 10 s for its 0x67b"
  let assert [#(4978, Some(1), aside_kind.EventNotStarted, reason)] =
    tutorial_bot_test.asides_of(run:)
    as "the goal is set aside as not started"
  assert string.contains(reason, "talk with Creature2 20078") as reason
}

pub fn a_lost_event_is_talked_to_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let lost = [
    tutorial_bot_test.go_of(cast_id: 90, units: [0x2401]),
    tutorial_bot_test.holdout_ended(
      event: 99,
      result: soldier_event_result.FailTimeOut,
    ),
    tutorial_bot_support.destroyed(unit_id: 0x2401),
  ]
  let run =
    talk_run(talked: running, struck: fn(talk, _) {
      case talk {
        1 -> lost
        _ -> won(talk)
      }
    })
  assert tutorial_bot_test.asides_of(run:) == [] as "the goal counts"
  assert tutorial_bot_support.talked_units(sent: run.sent)
    == [
      tutorial_bot_test.holdout_starter,
      tutorial_bot_test.holdout_starter,
    ]
    as "the starter is talked to again after the loss"
  assert tutorial_bot_test.pressed_units(sent: run.sent) == []
}
