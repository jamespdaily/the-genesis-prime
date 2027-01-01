//// What the tutorial bot's planner (`bots/quest_plan`) does with a type 5 or 32 slot: the
//// action its script class has on the server (`objective.script_of`), and the order of a
//// stand-in among the slots the bot plays. Expected values are rows of the client's tables as
//// the fixture holds them (`table_rows`), read for the class each quest has there:
////
//// - Quest 3781 slot 0 (QuestObjective 4880) and quest 7025 slot 3 (12833) are stand-ins
////   that wait for the quest; 7025 slots 1 and 2 stand in on accept.
//// - Quest 3667 slot 0 (4770, marker WorldLocation2 7778) and quest 4526 slot 0 (6164, marker
////   9706) are place scripts; 4526 slot 1 (6165) stands in on accept.
//// - Quest 3170 slot 1 (15996, reward pane TargetGroup 6336: Creature2 9635) and quest 5895
////   slot 0 (8866, pane 5256: Creature2 26037) are kill scripts.
//// - Quest 5263 slot 0 (7652, pane 7587: Creature2 21688) is a click script. Quest 5918
////   slot 1 (9002, pane 7874: Creature2 26436) stands in on accept: that creature's own
////   link names the quest's slot 0, so it has no click row.
//// - Quests 6803 slot 0, 6837 slot 0, 10127 slot 0 and 10130 slots 0 and 1 are held
////   (`held_objective`): no player action completes them.
//// - Quest 1805 slot 1 (6807) is of type 32, no creature links it and its reward pane is 0
////   (`table_rows -- QuestObjective 6807`). Quest 3486 slot 1 (4485) is of type 32 with the
////   reward pane 4985 of Creature2 11924 and 11925, which the server counts by a kill.
//// - Quest 6142 has no objective; quest 10518 slots 1 to 3 are linked by a creature.
//// - Quest 3769 slot 0 (4849, marker WorldLocation2 48831) is a named action: Spell4Effects
////   89873 (effectType 42) names the quest and the index.
////
//// The kill, click and place classes with nothing to play are edits of rows: a pane that
//// lists no creature, and a marker the server cannot place a unit at.

import bots/quest_plan.{
  type Action, type Sources, AwaitUpdate, HeldObjective, NoVirtualWay,
  PressOneOf, Scripts, Slay, Sources, StandIn, Stop, TurnIn, UnhandledObjective,
  Visit, Way,
}
import genesis_prime/character/quest/virtual_pane
import gleam/int
import gleam/list
import gleam/set
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_plan_support
import tools/owned_test

/// The action for a quest whose slots before `slot` are done and whose `slot` is open.
fn plan_at(
  sources sources: Sources,
  quest quest: Int,
  slot slot: Int,
) -> Action {
  quest_plan.next(
    sources:,
    log: quest_plan_support.heard(frames: quest_plan_support.holding_at(
      quest:,
      slot:,
      progress: 0,
    )),
  )
}

pub fn a_type_5_or_32_slot_gets_the_action_its_script_class_has_on_the_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let sources = quest_plan_support.sources()
  let at = fn(quest, slot) { plan_at(sources:, quest:, slot:) }
  assert at(3781, 0) == AwaitUpdate(StandIn(quest_id: 3781, slot: 0))
    as "a stand-in is credited by the server whatever the player does: the bot waits for it"
  assert at(7025, 3) == AwaitUpdate(StandIn(quest_id: 7025, slot: 3))
    as "a stand-in that waits for its quest is waited for the same way"
  assert at(3667, 0)
    == Visit(3667, 0, quest_plan_support.place_of(location_id: 7778))
    as "a place script is done where the player stands at its first marker"
  assert at(4526, 0)
    == Visit(4526, 0, quest_plan_support.place_of(location_id: 9706))
  assert at(3170, 1) == Slay(quest_id: 3170, slot: 1, creatures: [9635])
    as "a kill script is done by killing a creature of its reward pane"
  assert at(5895, 0) == Slay(quest_id: 5895, slot: 0, creatures: [26_037])
  assert quest_plan_support.used_creature(at(5263, 0)) == Ok(#(5263, 0, 21_688))
    as "a click script is done by activating a creature of its reward pane"
  assert at(5918, 1) == AwaitUpdate(StandIn(quest_id: 5918, slot: 1))
    as "a slot whose pane creature links another slot has no click row: it stands in on accept"
  assert at(1805, 1)
    == Stop(NoVirtualWay(quest_id: 1805, slot: 1, class: virtual_pane.NoPane))
    as "a type 32 slot no creature links and no pane lists is a stop naming its virtual-pane reason: it has no reward pane"
  assert plan_at(
      sources: quest_plan_support.counting(sources:, panes: [4485]),
      quest: 3486,
      slot: 1,
    )
    == Slay(quest_id: 3486, slot: 1, creatures: [11_924, 11_925])
    as "a type 32 slot the server counts by its pane is a kill of a creature of the pane"

  // A held slot is a stop naming it, never a wait.
  list_held(sources:)

  assert at(3769, 0)
    == Stop(UnhandledObjective(quest_id: 3769, slot: 0, type_number: 5))
    as "a named action is done by a cast the bot has no action for: a stop naming type 5"

  // Rows no client row has, as edits.
  a_kill_script_with_no_creature_in_its_pane_is_a_stop()
  a_place_script_with_no_marker_is_a_stop()
}

/// The held slots: each class that is held, whatever its class would be when it is not.
fn list_held(sources sources: Sources) -> Nil {
  assert at_held(sources, 6803, 0) == Stop(HeldObjective(6803, 0))
    as "a held stand-in on accept"
  assert at_held(sources, 6837, 0) == Stop(HeldObjective(6837, 0))
    as "a held stand-in with its quest"
  assert at_held(sources, 10_127, 0) == Stop(HeldObjective(10_127, 0))
    as "a held place script"
  assert at_held(sources, 10_130, 0) == Stop(HeldObjective(10_130, 0))
    as "a held named action"
  assert at_held(sources, 10_130, 1) == Stop(HeldObjective(10_130, 1))
    as "the stop names the slot that is held, not the first slot"
  Nil
}

fn at_held(sources: Sources, quest: Int, slot: Int) -> Action {
  plan_at(sources:, quest:, slot:)
}

fn a_kill_script_with_no_creature_in_its_pane_is_a_stop() -> Nil {
  // Quest 3170 slot 1 with no reward pane: the kill script has no creature to kill.
  fixture_tables.changed(
    table: "QuestObjective",
    id: 15_996,
    with: [#("targetGroupIdRewardPane", Integer(0))],
    body: fn(tables) {
      assert plan_at(
          sources: quest_plan_support.sources_over(tables:),
          quest: 3170,
          slot: 1,
        )
        == Stop(UnhandledObjective(quest_id: 3170, slot: 1, type_number: 5))
        as "a kill script whose pane lists no creature: a stop naming type 5"
      Nil
    },
  )
}

fn a_place_script_with_no_marker_is_a_stop() -> Nil {
  // WorldLocation2 7778, quest 3667's marker, in world 0: no unit can be placed there
  // (`start_place.of_row` refuses it), so the place script has no place to visit.
  fixture_tables.changed(
    table: "WorldLocation2",
    id: 7778,
    with: [#("worldId", Integer(0))],
    body: fn(tables) {
      assert plan_at(
          sources: quest_plan_support.sources_over(tables:),
          quest: 3667,
          slot: 0,
        )
        == Stop(UnhandledObjective(quest_id: 3667, slot: 0, type_number: 5))
        as "a place script with no marker the server can place a unit at: a stop naming type 5"
      Nil
    },
  )
}

pub fn a_goal_a_spell_advances_is_pressed_at_the_creature_that_casts_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 5593 slot 0 (QuestObjective 8247) and quest 5595 slot 0 (8250) are of type 5 with
  // the reward pane 4508 of Creature2 24251, the mine. Its activate spell 42303
  // (activateSpellCastTime 2000) holds the Spell4Effects rows 95973 and 95974 (effectType
  // 42), which add one to slot 0 of each quest.
  let sources = quest_plan_support.sources()
  list.each([5593, 5595], fn(quest) {
    assert plan_at(sources:, quest:, slot: 0)
      == PressOneOf(quest, 0, [Way(creature: 24_251, cast_ms: 2000)])
      as { "the mine is pressed for quest " <> int.to_string(quest) }
  })
}

pub fn a_stand_in_slot_never_comes_before_a_slot_the_bot_can_play_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 5895 with its slot 0 (8866) hidden, a stand-in with its quest, and its slot 1
  // (8936) with no flag 1 or 2, so it is open from the start (`quest_row.reachable_when`):
  // the bot kills first, then waits for the stand-in, then turns the quest in.
  fixture_tables.changes(
    edits: [
      #("QuestObjective", 8866, [#("flags", Integer(8))]),
      #("QuestObjective", 8936, [#("flags", Integer(4))]),
    ],
    body: fn(tables) {
      let sources = quest_plan_support.sources_over(tables:)
      let plan = fn(frames) {
        quest_plan.next(sources:, log: quest_plan_support.heard(frames:))
      }
      let killed = quest_plan_support.done_progress(quest: 5895, slot: 1)
      assert plan(quest_plan_support.holding(quest: 5895, credits: []))
        == Slay(quest_id: 5895, slot: 1, creatures: [26_042])
        as "the playable slot 1 comes before the stand-in at slot 0"
      assert plan(
          quest_plan_support.holding(quest: 5895, credits: [#(1, killed)]),
        )
        == AwaitUpdate(StandIn(quest_id: 5895, slot: 0))
        as "with the playable slot done, the bot waits for the stand-in"
      assert plan(
          quest_plan_support.holding(quest: 5895, credits: [
            #(0, 1),
            #(1, killed),
          ]),
        )
        == TurnIn(quest_id: 5895, receivers: [26_206])
        as "once the server credits the stand-in the quest is turned in"
      Nil
    },
  )

  // Quest 10513 with its slot 0 (21271) a stand-in on accept (type 5, visible, marked, in
  // no table of scripts): its slot 1 has flag 2, so it is closed until slot 0 is done.
  fixture_tables.changed(
    table: "QuestObjective",
    id: 21_271,
    with: [#("type", Integer(5))],
    body: fn(tables) {
      let sources = quest_plan_support.sources_over(tables:)
      let plan = fn(frames) {
        quest_plan.next(sources:, log: quest_plan_support.heard(frames:))
      }
      assert plan(quest_plan_support.holding(quest: 10_513, credits: []))
        == AwaitUpdate(StandIn(quest_id: 10_513, slot: 0))
        as "slot 1 is closed behind the stand-in, so the bot waits"
      assert plan(quest_plan_support.holding(quest: 10_513, credits: [#(0, 1)]))
        == Visit(10_513, 1, quest_plan_support.place_of(location_id: 51_736))
        as "once the stand-in is credited the bot plays slot 1"
      Nil
    },
  )

  // Quest 4526 as the fixture has it: a place script, then a stand-in on accept.
  let sources = quest_plan_support.sources()
  let plan = fn(frames) {
    quest_plan.next(sources:, log: quest_plan_support.heard(frames:))
  }
  assert plan(quest_plan_support.holding(quest: 4526, credits: [#(0, 1)]))
    == AwaitUpdate(StandIn(quest_id: 4526, slot: 1))
    as "a quest whose last open slot is a stand-in waits and never stops"
  assert plan(
      quest_plan_support.holding(quest: 4526, credits: [#(0, 1), #(1, 1)]),
    )
    == TurnIn(quest_id: 4526, receivers: [12_560])
    as "a stand-in already credited gives the turn-in"
}

pub fn a_quest_is_stood_in_only_when_every_required_slot_is_a_stand_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let sources = quest_plan_support.sources()
  let stood = fn(sources: Sources, quest_id: Int) {
    quest_plan.stood_in(sources:, quest_id:)
  }
  assert stood(sources, 3781)
    as "quest 3781's only slot is a stand-in: the server finishes it, not the bot"
  assert !stood(sources, 4526)
    as "quest 4526's slot 0 is a place script the bot plays"
  assert !stood(sources, 6837)
    as "quest 6837's only slot is a stand-in the server holds open: it stops the bot"
  assert stood(
    Sources(..sources, scripts: Scripts(..sources.scripts, held: set.new())),
    6837,
  )
    as "with nothing held the same slot is a stand-in: the held set alone made the difference"
  assert !stood(sources, 6142) as "a quest with no objective has no stand-in"
  // Quest 10518 with the three slots that are not linked made optional (flag 0x20): what
  // remains is slots 1 to 3, each linked by a creature, so a use of that creature does them.
  fixture_tables.changes(
    edits: [
      #("QuestObjective", 21_286, [#("flags", Integer(1568))]),
      #("QuestObjective", 21_288, [#("flags", Integer(547))]),
      #("QuestObjective", 21_290, [#("flags", Integer(1571))]),
    ],
    body: fn(tables) {
      assert !stood(quest_plan_support.sources_over(tables:), 10_518)
        as "a quest of linked slots is played by using their creatures"
      Nil
    },
  )
}
