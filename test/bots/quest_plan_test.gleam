//// The tutorial bot's planner (`bots/quest_plan`): the action it asks for from the client's
//// tables and the log of what the server told, one unit of work at a time. Expected values
//// are rows of the client's tables (QuestObjective, Creature2, WorldLocation2, Spell4,
//// TargetGroup, Quest2), the migrations 0029 to 0032, and the client's addresses named at
//// each test.

import bots/aside_kind
import bots/quest_plan.{
  type Action, type Aside, type ChecklistClass, Accept, Accepted, Achieved,
  Aside, AwaitUpdate, Completed, Depart, DestroyTurret, Exhausted, Finished,
  GatedByPrerequisite, Grant, LinkOnly, NeedsRide, NeverOffered, NoCastPlace,
  NoChecklistWay, NoCollectSource, NoCreatureInGroup, NoGiver, NoGroupMember,
  NoNextQuest, NoReceiver, NoReceiverStands, NoTerminal, NoToolUnit,
  NoVirtualWay, NoZoneMarker, Pass, Press, PressOneOf, Project, ReadAgain, Slay,
  StandIn, StateOf, Stop, Talk, TurnIn, UnhandledObjective, UseTool,
  UseToolAlone, UseUnit, Visit, VisitZone, WaitsOnQuest, Way,
}
import bots/route_bot
import bots/route_bot/doors
import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest as quest_rule
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/quest/virtual_pane
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  ClassId, Creature2Id, Faction2Id, Quest2Id, QuestObjectiveId, Spell4BaseId,
  Spell4Id, UnitRaceId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/world/cave_pads
import genesis_prime/data/world/start_place
import genesis_prime/data/world/target_group
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/creature_guard_spells.{Guard, Opening}
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/place_count
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/spell_plan
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/result
import gleam/set
import gleam/string
import shared/quest/prerequisite_support
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_plan_support
import support/quest_support
import tools/owned_test
import unitest

/// The action for a log of these frames over the fixture tables.
fn plan(frames frames: List(Frame)) -> Action {
  quest_plan.next(
    sources: quest_plan_support.sources(),
    log: quest_plan_support.heard(frames:),
  )
}

/// The quest and the slot the action works on, none for an action of no slot.
fn slot_of(action action: Action) -> Result(#(Int, Int), Nil) {
  case quest_plan.named(action:) {
    Some(#(quest_id, Some(slot))) -> Ok(#(quest_id, slot))
    Some(#(_, None)) | None -> Error(Nil)
  }
}

/// What the planner asks of a quest from its start, every asked slot then heard as done:
/// the actions in order and the action that ends the walk. `first` is the quest that
/// told the faction (held and completed before `quest` when it is another).
fn walk(
  sources sources: quest_plan.Sources,
  first first: Int,
  quest quest: Int,
) -> #(List(Action), Action) {
  let start = case first == quest {
    True -> quest_plan_support.holding(quest:, credits: [])
    False -> [
      quest_plan_support.told(quest: first, state: 3),
      ..quest_plan_support.holding(quest:, credits: [])
    ]
  }
  walking(sources:, log: quest_plan_support.heard(frames: start), asked: [])
}

fn walking(
  sources sources: quest_plan.Sources,
  log log: quest_plan.Log,
  asked asked: List(Action),
) -> #(List(Action), Action) {
  let action = quest_plan.next(sources:, log:)
  case slot_of(action:) {
    Error(Nil) -> #(list.reverse(asked), action)
    Ok(#(quest, slot)) -> {
      assert list.length(asked) < 20
        as "a walk of a quest ends before twenty actions"
      walking(
        sources:,
        log: quest_plan.hear(log:, frames: [
          quest_plan_support.credited(
            quest:,
            slot:,
            progress: quest_plan_support.done_progress(quest:, slot:),
          ),
        ]),
        asked: [action, ..asked],
      )
    }
  }
}

/// The log after the action was sent and `reads` empty reads came: the reads that make a
/// wait run out.
fn after_quiet_reads(
  log log: quest_plan.Log,
  action action: Action,
  reads reads: Int,
) -> quest_plan.Log {
  list.repeat(Nil, reads)
  |> list.fold(quest_plan.sent(log:, action:), fn(log, _) {
    quest_plan.hear(log:, frames: [])
  })
}

/// The log of a history of completed quests, whose wait for the next grant has run out.
fn history(quests quests: List(Int)) -> quest_plan.Log {
  quest_plan_support.heard_one_by_one(
    list.map(quests, fn(quest) { quest_plan_support.told(quest:, state: 3) }),
  )
  |> grant_waited_out
}

/// The log once its wait for the next grant has run out.
fn grant_waited_out(log: quest_plan.Log) -> quest_plan.Log {
  after_quiet_reads(
    log:,
    action: AwaitUpdate(Grant),
    reads: quest_plan.awaiting_reads + 1,
  )
}

/// "Gates of Fire" with its tank used: goal 2 counts three of the Flank Points its
/// QuestDirection names (352: WorldLocation2 30706, 30707, 30708 first; 406: 32641), one
/// visit each.
pub fn the_bot_walks_to_three_flank_points_test() -> Nil {
  // deadline: the planner over the fixture tables
  use <- owned_test.run(60_000)
  let cases = [
    #(7664, 0, 30_706),
    #(7664, 0b1, 30_707),
    #(7664, 0b11, 30_708),
    #(8054, 0, 32_641),
  ]
  list.each(cases, fn(row) {
    let #(quest, counted, location_id) = row
    assert plan(
        frames: quest_plan_support.holding(quest:, credits: [
          #(0, 1),
          #(1, counted),
        ]),
      )
      == Visit(quest, 1, quest_plan_support.place_of(location_id:))
      as { "the visit of WorldLocation2 " <> int.to_string(location_id) }
  })
}

/// The slots of the eighteen quests the tutorials of both factions hold, in the order the
/// server grants them (migration 0031).
const tutorial_quests = [
  10_513, 10_527, 10_518, 10_529, 10_525, 10_540, 10_519, 10_520, 10_528, 10_521,
  10_532, 10_524, 10_533, 10_526, 10_541, 10_522, 10_523, 10_530,
]

pub fn an_open_slot_of_each_type_asks_for_its_action_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  let cases = [
    // type 22, QuestObjective 21271: WorldLocation2 51735
    #(
      "22",
      10_513,
      [],
      Visit(10_513, 0, quest_plan_support.place_of(location_id: 51_735)),
    ),
    // type 12 with a spell, 21324: Creature2 73419 casts Spell4 86744, castTime 1500
    #("12 with a spell", 10_527, [#(0, 1)], Press(10_527, 2, 73_419, 1500)),
    // type 12 without one, 21341: Creature2 73491 has no spell4IdActivate00
    #("12 without", 10_529, [], UseUnit(10_529, 0, 73_491)),
    // type 3, 21333
    #("3", 10_525, [#(0, 1), #(1, 3), #(2, 3)], Talk(10_525, 3, [73_663])),
    // type 18, 21319, TargetGroup 14368
    #("18", 10_525, [#(0, 1)], Talk(10_525, 1, [73_422])),
    // type 2, 21286
    #("2", 10_518, [], Slay(10_518, 0, [73_464])),
    // type 8, 21290, TargetGroup 14356
    #(
      "8",
      10_518,
      [#(0, 5), #(1, 1), #(2, 1), #(3, 1), #(4, 2)],
      Slay(10_518, 5, [73_492, 73_567]),
    ),
    // type 5, 21287, 21340 and 21318: the creatures their rows link, Spell4 85452 castTime 2000
    #("5 first", 10_518, [#(0, 5)], Press(10_518, 1, 73_463, 2000)),
    #("5 second", 10_518, [#(0, 5), #(1, 1)], Press(10_518, 2, 73_667, 2000)),
    #(
      "5 third",
      10_518,
      [#(0, 5), #(1, 1), #(2, 1)],
      Press(10_518, 3, 73_668, 2000),
    ),
    // type 14, 21294, QuestDirection 2488: its first place
    #(
      "14",
      10_520,
      [],
      Visit(10_520, 0, quest_plan_support.place_of(location_id: 51_698)),
    ),
    // type 17 and 12 of a projector: migration 0032's rows; Creature2 activateSpellCastTime
    #(
      "17 housing",
      10_525,
      [],
      Project(
        10_525,
        0,
        73_741,
        quest_plan_support.place_of(location_id: 51_617),
        1000,
      ),
    ),
    #(
      "12 combat",
      10_527,
      [#(0, 1), #(2, 1), #(3, 1)],
      Project(
        10_527,
        4,
        73_735,
        quest_plan_support.place_of(location_id: 51_615),
        1000,
      ),
    ),
    #(
      "17 cryo",
      10_520,
      [#(0, 7), #(2, 1), #(3, 1000)],
      Project(
        10_520,
        4,
        73_745,
        quest_plan_support.place_of(location_id: 51_658),
        2000,
      ),
    ),
    // type 23, 21327: the terminal of the primary receiver, the window's base of Spell4 34680
    #("23", 10_528, [#(0, 1)], Depart(10_528, 1, 73_606, 20_650)),
  ]
  list.each(cases, fn(row) {
    let #(kind, quest, credits, expected) = row
    assert plan(frames: quest_plan_support.holding(quest:, credits:))
      == expected
      as { "an open slot of type " <> kind }
  })
}

pub fn the_planner_walks_every_required_slot_of_the_eighteen_quests_in_order_test() -> Nil {
  // deadline: 5 s measured: eighteen quests over the fixture tables
  use <- owned_test.run(60_000)
  let objectives =
    list.map(tutorial_quests, fn(quest) {
      let assert Ok(row) =
        quest_row.quest_of(tables: fixture_tables.shared(), id: quest)
        as "the fixture holds the quest"
      list.length(row.objectives)
    })
    |> int.sum
  assert objectives == 78
    as "the eighteen quests hold 78 objectives (QuestObjective of the client)"
  list.each(tutorial_quests, fn(quest) {
    let #(first, sources) = case list.contains(dominion_quests, quest) {
      True -> #(10_521, quest_plan_support.dominion_sources())
      False -> #(10_513, quest_plan_support.sources())
    }
    let #(asked, end) = walk(sources:, first:, quest:)
    let slots = list.filter_map(asked, fn(action) { slot_of(action:) })
    assert list.unique(slots) == slots
      as { "no slot of quest " <> int.to_string(quest) <> " is asked twice" }
    // Each slot the quest's row does not flag optional (flag 0x20) is asked, once, as the
    // client's own rule reaches them (`quest_row.every_objective_is_done`).
    let assert Ok(row) =
      quest_row.quest_of(tables: fixture_tables.shared(), id: quest)
      as "the fixture holds the quest"
    let required =
      list.index_map(row.objectives, fn(objective, slot) { #(slot, objective) })
      |> list.filter(fn(entry) {
        !quest_row.has_flag(
          flags: { entry.1 }.flags,
          flag: quest_row.optional_flag,
        )
      })
      |> list.map(fn(entry) { #(quest, entry.0) })
    assert list.sort(slots, fn(a, b) { int.compare(a.1, b.1) }) == required
      as {
        "the slots asked of quest "
        <> int.to_string(quest)
        <> " are its required slots"
      }
    case end {
      AwaitUpdate(..) | TurnIn(..) -> Nil
      other ->
        panic as {
          "the walk of quest "
          <> int.to_string(quest)
          <> " ended in "
          <> string_of(other)
        }
    }
  })
}

/// The quests of the Dominion's tutorial (Quest2 questPlayerFactionEnum 1).
const dominion_quests = [
  10_521, 10_532, 10_524, 10_533, 10_526, 10_541, 10_522, 10_523, 10_530,
]

fn string_of(action action: Action) -> String {
  case action {
    Stop(UnhandledObjective(quest_id:, slot:, type_number:)) ->
      "an unhandled objective: quest "
      <> int.to_string(quest_id)
      <> " slot "
      <> int.to_string(slot)
      <> " type "
      <> int.to_string(type_number)
    Stop(NoGiver(quest_id:)) -> "no giver of quest " <> int.to_string(quest_id)
    Stop(..) -> "a stop"
    Accept(quest_id:, ..) -> "an accept of " <> int.to_string(quest_id)
    quest_plan.AcceptByCall(..)
    | Visit(..)
    | Talk(..)
    | UseUnit(..)
    | Press(..)
    | PressOneOf(..)
    | UseTool(..)
    | UseToolAlone(..)
    | VisitZone(..)
    | Project(..)
    | Slay(..)
    | quest_plan.PassThrough(..) -> "a slot's action"
    quest_plan.Hold(..)
    | DestroyTurret(..)
    | Depart(..)
    | TurnIn(..)
    | AwaitUpdate(..)
    | Pass(..)
    | Finished -> "an action"
  }
}

pub fn an_optional_slot_is_never_asked_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Flag 0x20 (`0x1405fbc40`): 10540 slots 0 and 2, 10513 slot 2, 10528 slots 2 and 3.
  let optional = [
    #(10_540, 0),
    #(10_540, 2),
    #(10_513, 2),
    #(10_513, 4),
    #(10_528, 2),
    #(10_528, 3),
    #(10_528, 4),
  ]
  list.each([#(10_513, 10_540), #(10_513, 10_513), #(10_513, 10_528)], fn(pair) {
    let #(asked, _) =
      walk(sources: quest_plan_support.sources(), first: pair.0, quest: pair.1)
    let slots = list.filter_map(asked, fn(action) { slot_of(action:) })
    list.each(optional, fn(slot) {
      assert !list.contains(slots, slot)
        as { "the optional slot " <> int.to_string(slot.1) <> " is asked" }
    })
  })
}

pub fn a_slot_credited_by_the_same_visit_is_not_visited_again_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // 10513's slots 1 and 2 share a marker with 3 and 4 (21279 and 21280 at 51736): the
  // visits that credited slots 0 to 2 leave the third place, 51737 (`bot_measure.route`).
  assert plan(
      frames: quest_plan_support.holding(quest: 10_513, credits: [
        #(0, 1),
        #(1, 1),
        #(2, 1),
      ]),
    )
    == Visit(10_513, 3, quest_plan_support.place_of(location_id: 51_737))
}

pub fn a_kill_count_is_asked_one_kill_at_a_time_until_needed_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // 21286 holds count 5 with flags 0x600: its progress is the count (`quest_row.needed`).
  list.each([0, 1, 2, 3, 4], fn(killed) {
    assert plan(
        frames: quest_plan_support.holding(quest: 10_518, credits: [
          #(0, killed),
        ]),
      )
      == Slay(10_518, 0, [73_464])
      as { int.to_string(killed) <> " of 5 is asked one kill more" }
  })
  assert plan(
      frames: quest_plan_support.holding(quest: 10_518, credits: [#(0, 5)]),
    )
    == Press(10_518, 1, 73_463, 2000)
    as "5 of 5 moves on"
}

pub fn a_tool_slot_with_no_pane_unit_the_bot_can_name_is_a_stop_not_a_wait_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // Quest 5041's objective 7367 is a row of the tool table whose reward pane is TargetGroup
  // 2049; with the group's seven creatures cleared it lists none, so no unit can be named.
  use tables <- fixture_tables.changed(table: "TargetGroup", id: 2049, with: [
    #("data0", Integer(0)),
    #("data1", Integer(0)),
    #("data2", Integer(0)),
    #("data3", Integer(0)),
    #("data4", Integer(0)),
    #("data5", Integer(0)),
    #("data6", Integer(0)),
  ])
  let action =
    quest_plan.next(
      sources: quest_plan_support.sources_over(tables:),
      log: quest_plan_support.heard(
        frames: quest_plan_support.holding(quest: 5041, credits: []),
      ),
    )
  assert action == Stop(NoToolUnit(quest_id: 5041, slot: 0))
    as "a tool row whose pane lists no creature is a stop that names its quest and slot, and not the wait of a stand-in"
  assert string.contains(
    quest_plan.describe(reason: NoToolUnit(quest_id: 5041, slot: 0)),
    "quest 5041 slot 0",
  )
    as "the reason says which slot it is"
}

pub fn a_partial_checklist_visits_the_first_place_whose_bit_is_unset_in_the_directions_order_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // 21294 counts 3 places (WorldLocation2 51698 to 51700), a bit each (`0x1406113b0`).
  assert plan(
      frames: quest_plan_support.holding(quest: 10_520, credits: [#(0, 0b001)]),
    )
    == Visit(10_520, 0, quest_plan_support.place_of(location_id: 51_699))
  assert plan(
      frames: quest_plan_support.holding(quest: 10_520, credits: [#(0, 0b011)]),
    )
    == Visit(10_520, 0, quest_plan_support.place_of(location_id: 51_700))
  // 21319 counts 2 units of TargetGroup 14368: one bit set is one talk short.
  assert plan(
      frames: quest_plan_support.holding(quest: 10_525, credits: [
        #(0, 1),
        #(1, 0b01),
      ]),
    )
    == Talk(10_525, 1, [73_422])
  assert plan(
      frames: quest_plan_support.holding(quest: 10_525, credits: [
        #(0, 1),
        #(1, 0b11),
      ]),
    )
    == Talk(10_525, 2, [73_662])
}

pub fn a_checklist_the_server_counts_only_by_use_is_a_press_even_with_a_direction_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest 6780 slot 1 is QuestObjective 10601 (type 14, count 5, QuestDirection 593) over
  // TargetGroup 2766, which lists Creature2 26016. Its spell4IdActivate00 is Spell4 1817
  // with no prerequisite (`table_rows -- Creature2 26016`), so it is offered a use and
  // `place_count.is_place_counted` is false: the server counts a press of a flare and
  // never a visit to the direction's place. Its activateSpellCastTime is 1500.
  list.each([0, 0b00011], fn(bits) {
    assert plan(frames: quest_plan_support.holding_at(
        quest: 6780,
        slot: 1,
        progress: bits,
      ))
      == PressOneOf(6780, 1, [Way(creature: 26_016, cast_ms: 1500)])
      as {
        "a flare is pressed with the bits " <> int.to_string(bits) <> " set"
      }
  })
}

pub fn a_checklist_with_no_direction_and_an_activate_creature_is_a_press_not_a_stop_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest 3886 slot 1 is QuestObjective 5052 (type 14, count 3, no QuestDirection) over
  // TargetGroup 1460, which lists Creature2 13623: spell4IdActivate00 is Spell4 1817 with
  // no prerequisite and activateSpellCastTime is 2000.
  assert plan(frames: quest_plan_support.holding_at(
      quest: 3886,
      slot: 1,
      progress: 0,
    ))
    == PressOneOf(3886, 1, [Way(creature: 13_623, cast_ms: 2000)])
}

pub fn a_checklist_group_lists_a_way_for_each_creature_with_an_activate_spell_and_its_own_cast_time_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest 3907 slot 0 (QuestObjective 5205, TargetGroup 1271): Creature2 13885 and 13960
  // each press Spell4 1817 with no prerequisite, with activateSpellCastTime 2000 and 1000.
  assert plan(frames: quest_plan_support.holding_at(
      quest: 3907,
      slot: 0,
      progress: 0,
    ))
    == PressOneOf(3907, 0, [
      Way(creature: 13_885, cast_ms: 2000),
      Way(creature: 13_960, cast_ms: 1000),
    ])
    as "each creature of the group has its own time"
  // Quest 7833 slot 1 (QuestObjective 14327, TargetGroup 4902, which lists 39065, 40183,
  // 40184, 40228, 40220 and 40221): the first activate spell of 39065, 40183 and 40184 has
  // the prerequisites 15802, 15804 and 15806, each a type 15 condition that passes for a
  // player under no cast, so each is a way (Spell4 41890, 41891 and 41892, cast time 0);
  // 40228 has no activate spell, so it is none; 40220 and 40221 press Spell4 1817 with no
  // prerequisite, 3000 ms each.
  assert plan(frames: quest_plan_support.holding_at(
      quest: 7833,
      slot: 1,
      progress: 0,
    ))
    == PressOneOf(7833, 1, [
      Way(creature: 39_065, cast_ms: 0),
      Way(creature: 40_183, cast_ms: 0),
      Way(creature: 40_184, cast_ms: 0),
      Way(creature: 40_220, cast_ms: 3000),
      Way(creature: 40_221, cast_ms: 3000),
    ])
    as "a creature whose prerequisite passes for a player under no cast is a way"
}

pub fn a_checklist_with_no_creature_the_server_counts_by_use_is_a_stop_naming_its_class_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Each row: the quest, the slot of its type 14 objective, the class of the stop and a
  // fragment its words hold. A creature with no activate spell, no prerequisite and no
  // quest link is offered no use (`QuestObjective.checklist.click`: the server alone sets
  // the bits of such a checklist); a creature whose spell has a prerequisite the check cannot
  // judge "depends on the player".
  let rows = [
    // 4743 slot 0: TargetGroup 2187 lists Creature2 17397, 17398 and 17399, none with an
    // activate column or a link.
    #(4743, 0, NeverOffered, "offers no use"),
    // 1823 slot 0: TargetGroup 310 lists Creature2 5138, which the table has no row of.
    #(1823, 0, NeverOffered, "offers no use"),
    // 2969 slot 0: data 0, no TargetGroup row.
    #(2969, 0, NoCreatureInGroup, "lists no creature"),
    // 4581 slot 0: TargetGroup 1611 is of type 9, which lists no creature.
    #(4581, 0, NoCreatureInGroup, "lists no creature"),
    // 3490 slot 0: Creature2 11179 has no activate spell and questAnimStateId 3490.
    #(3490, 0, LinkOnly, "only through a quest link"),
    // 3764 slot 1: Creature2 13095's spell4IdActivate00 has prerequisite 13120, whose type 54
    // the server's check does not read, so the bot's column for it cannot be judged.
    #(3764, 1, GatedByPrerequisite, "a prerequisite of the player"),
    // 4760 slot 0 (type 14, TargetGroup 1987): Creature2 17589 and 56190 cast Spell4 28131 and
    // 19718 and 56191 cast 28132 from their first column, whose prerequisite (6275, 6276)
    // asks that the patient be under a live cast of Spell4 26710 or 26711 (type 15, comparison
    // 1) with the objective open. No cast of the bot makes that, so the first column fails
    // for a player under no cast. The second column's prerequisite (18536, 18537) passes
    // through 6282, which asks that the patient be under neither cast; its spell (44914 or
    // 44916, "Healing ... Patient Fail") holds two RavelSignal effects (type 81) and no
    // Activate effect (type 7), which every other column the planner takes through a
    // prerequisite does hold. So the creatures of the group give no way.
    #(4760, 0, GatedByPrerequisite, "a prerequisite of the player"),
  ]
  list.each(rows, fn(row) {
    let #(quest, slot, class, fragment) = row
    let action =
      plan(frames: quest_plan_support.holding_at(quest:, slot:, progress: 0))
    assert action == Stop(NoChecklistWay(quest_id: quest, slot:, class:))
      as {
        "the checklist of quest "
        <> int.to_string(quest)
        <> " slot "
        <> int.to_string(slot)
      }
    let assert Stop(reason:) = action
    let words = quest_plan.describe(reason:)
    assert string.contains(words, fragment)
      as { "the words of the stop name its class: " <> words }
    assert string.contains(
      words,
      "quest " <> int.to_string(quest) <> " slot " <> int.to_string(slot),
    )
      as { "the words of the stop name the slot: " <> words }
  })
}

pub fn the_next_quest_is_an_unheld_successor_of_the_completed_set_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // Quest2 10525 names 10518 in preq_quest0 and Creature2 73491 gives it; 10529 names none.
  assert quest_plan.next(
      sources: quest_plan_support.sources(),
      log: history(quests: [10_513, 10_527, 10_518, 10_529]),
    )
    == Accept(10_525, [73_491], False)
  // The Dominion's 10526 names 10524 and Creature2 74861 gives it.
  assert quest_plan.next(
      sources: quest_plan_support.sources(),
      log: history(quests: [10_521, 10_532, 10_524, 10_533]),
    )
    == Accept(10_526, [74_861], False)
  // A quest the log holds is no candidate: 10525 held, its successors need it completed.
  let held =
    quest_plan.hear(log: history(quests: [10_513, 10_518, 10_529]), frames: [
      quest_plan_support.told(quest: 10_525, state: 1),
    ])
  assert quest_plan.next(sources: quest_plan_support.sources(), log: held)
    != Accept(10_525, [73_491], False)
    as "a held quest is not accepted again"
  // A completed quest is no candidate either: 10525 completed makes 10540 the one.
  assert quest_plan.next(
      sources: quest_plan_support.sources(),
      log: history(quests: [10_513, 10_518, 10_529, 10_525]),
    )
    == Accept(10_540, [73_421], False)
}

pub fn the_lowest_level_then_the_lowest_id_picks_among_candidates_test() -> Nil {
  // deadline: 5 s measured: planted rows over the fixture tables
  use <- owned_test.run(60_000)
  let completed = [10_513, 10_518, 10_529]
  // Two copies of Quest2 10525 (preq 10518) that no creature gives: the one chosen is
  // named by the stop of its missing giver.
  fixture_tables.added(
    table: "Quest2",
    copy_of: 10_525,
    id: 10_499,
    with: [],
    body: fn(tables) {
      assert quest_plan.next(
          sources: quest_plan_support.sources_over(tables:),
          log: history(quests: completed),
        )
        == Stop(NoGiver(10_499))
        as "of two quests of one level the lower id is chosen"
    },
  )
  fixture_tables.added(
    table: "Quest2",
    copy_of: 10_525,
    id: 10_999,
    with: [#("preq_level", Integer(0))],
    body: fn(tables) {
      assert quest_plan.next(
          sources: quest_plan_support.sources_over(tables:),
          log: history(quests: completed),
        )
        == Stop(NoGiver(10_999))
        as "a lower level is chosen before a lower id"
    },
  )
}

pub fn a_quest_the_log_holds_is_worked_before_a_new_candidate_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // 10529 granted and Accepted while 10525 is already eligible: 10529's slot 0 first.
  assert plan(frames: [
      quest_plan_support.told(quest: 10_513, state: 3),
      quest_plan_support.told(quest: 10_518, state: 3),
      ..quest_plan_support.holding(quest: 10_529, credits: [])
    ])
    == UseUnit(10_529, 0, 73_491)
}

pub fn a_candidate_with_no_giver_is_diagnosed_after_it_is_chosen_test() -> Nil {
  // deadline: 5 s measured: an edited row over the fixture tables
  use <- owned_test.run(60_000)
  // No tutorial quest lacks a giver, so the column of Creature2 73491 that gives 10525
  // (questIdGiven02) is cleared.
  fixture_tables.changed(
    table: "Creature2",
    id: 73_491,
    with: [#("questIdGiven02", Integer(0))],
    body: fn(tables) {
      assert quest_plan.next(
          sources: quest_plan_support.sources_over(tables:),
          log: history(quests: [10_513, 10_518, 10_529]),
        )
        == Stop(NoGiver(10_525))
    },
  )
}

pub fn an_objective_kind_with_no_action_is_a_named_stop_test() -> Nil {
  // deadline: 5 s measured: an edited row over the fixture tables
  use <- owned_test.run(60_000)
  // No tutorial objective is of type 11 (cast a spell): QuestObjective 21286 is edited.
  fixture_tables.changed(
    table: "QuestObjective",
    id: 21_286,
    with: [#("type", Integer(11))],
    body: fn(tables) {
      assert quest_plan.next(
          sources: quest_plan_support.sources_over(tables:),
          log: quest_plan_support.heard(
            frames: quest_plan_support.holding(quest: 10_518, credits: []),
          ),
        )
        == Stop(UnhandledObjective(10_518, 0, 11))
    },
  )
}

pub fn a_finished_quest_is_turned_in_or_awaited_by_its_receivers_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // Creature2 questIdReceive: 73421 takes 10525; 73491 and 74812 take 10520; none takes 10513.
  assert plan(frames: [quest_plan_support.told(quest: 10_525, state: 2)])
    == TurnIn(10_525, [73_421])
  assert plan(frames: [quest_plan_support.told(quest: 10_520, state: 2)])
    == TurnIn(10_520, [73_491, 74_812])
  assert plan(frames: [quest_plan_support.told(quest: 10_513, state: 2)])
    == AwaitUpdate(StateOf(10_513))
  // Every required slot credited and the 0x35C of its completion not yet heard.
  assert plan(
      frames: quest_plan_support.holding(quest: 10_513, credits: [
        #(0, 1),
        #(1, 1),
        #(2, 1),
        #(3, 1),
      ]),
    )
    == AwaitUpdate(StateOf(10_513))
}

/// The frames of a held quest with these slots credited as done.
fn holding_done(quest quest: Int, slots slots: List(Int)) -> List(Frame) {
  quest_plan_support.holding(
    quest:,
    credits: list.map(slots, fn(slot) {
      #(slot, quest_plan_support.done_progress(quest:, slot:))
    }),
  )
}

pub fn an_accepted_quest_whose_required_slots_are_all_done_is_turned_in_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // The client reads a stored Accepted quest as Achieved once every objective without flag
  // 0x20 is done, and a quest with no objective at once (`0x1405fbc40`; `quest_view.state`),
  // and the server turns it in on that reading (`quest_turn_in.row_and_state`), so it tells
  // no 0x35C for it and a plan that waits for one waits for ever.
  // Quest2 6142 has all six objective columns 0; Creature2 questIdReceive: 26084, 32926 and
  // 47076 take it.
  let achieved = plan(frames: [quest_plan_support.told(quest: 6142, state: 2)])
  let assert TurnIn(quest_id: 6142, receivers:) = achieved
    as "an Achieved quest is turned in at its receivers"
  assert receivers == [26_084, 32_926, 47_076]
  assert plan(frames: quest_plan_support.holding(quest: 6142, credits: []))
    == achieved
    as "an Accepted quest with no objective gives the turn-in an Achieved one gets, not a wait"
  // Quest2 5868 holds three objectives, flags 0, 3 and 40 (0x28: optional): slots 0 and 1
  // done, slot 2 never credited. Creature2 26072, 26199, 26200 and 30240 take it.
  assert plan(frames: holding_done(quest: 5868, slots: [0, 1]))
    == TurnIn(5868, [26_072, 26_199, 26_200, 30_240])
    as "the optional slot left open does not keep an Accepted quest from its turn-in"
  // Quest2 10525 holds six required objectives and Creature2 73421 takes it: with the sixth
  // open its action is asked, with all six credited it is turned in.
  assert slot_of(
      action: plan(frames: holding_done(quest: 10_525, slots: [0, 1, 2, 3, 4])),
    )
    == Ok(#(10_525, 5))
    as "one required slot still open gives that slot's action"
  assert plan(frames: holding_done(quest: 10_525, slots: [0, 1, 2, 3, 4, 5]))
    == TurnIn(10_525, [73_421])
    as "every required slot done is the turn-in"
}

pub fn a_quest_that_needs_a_mention_mentions_it_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // Quest2.flags: 10520 0x4404 and 10523 0x4404 carry 0x400; 10519 0x4008 and 10525 0x4000 not.
  let cases = [
    #([10_513, 10_540], 10_519, False),
    #([10_513, 10_519], 10_520, True),
    #([10_513, 10_518, 10_529], 10_525, False),
    #([10_521, 10_522], 10_523, True),
  ]
  list.each(cases, fn(row) {
    let #(completed, quest, mention) = row
    let assert Accept(quest_id:, mention: mentioned, ..) =
      quest_plan.next(
        sources: quest_plan_support.sources(),
        log: history(quests: completed),
      )
      as { "the planner accepts " <> int.to_string(quest) }
    assert quest_id == quest
    assert mentioned == mention
      as { "mention of quest " <> int.to_string(quest) }
    // The planner reads the flag the server's quest rule does (`quest_rule.needs_mention_flag`),
    // so the Quest2 flags above are the evidence of both.
    let assert Ok(row) =
      quest2.get(tables: fixture_tables.shared(), id: Quest2Id(quest))
      as "the fixture holds the quest"
    assert quest_row.has_flag(
        flags: row.flags,
        flag: quest_rule.needs_mention_flag,
      )
      == mention
      as { "Quest2 flags of quest " <> int.to_string(quest) }
  })
}

pub fn a_press_waits_its_creatures_cast_time_test() -> Nil {
  // deadline: 5 s measured: edited rows over the fixture tables
  use <- owned_test.run(60_000)
  // Creature2 activateSpellCastTime, else the spell's castTime: 73735, 73741 and 73743 1000,
  // 73745 and 73498 2000, 73419 1500, 73463 2000.
  let times = [
    #(10_527, [#(0, 1), #(2, 1), #(3, 1)], 73_735, 1000),
    #(10_525, [], 73_741, 1000),
    #(10_540, [], 73_743, 1000),
    #(10_520, [#(0, 7), #(2, 1), #(3, 1000)], 73_745, 2000),
    #(10_519, [], 73_498, 2000),
    #(10_527, [#(0, 1)], 73_419, 1500),
    #(10_518, [#(0, 5)], 73_463, 2000),
  ]
  list.each(times, fn(row) {
    let #(quest, credits, creature, cast_ms) = row
    let action = plan(frames: quest_plan_support.holding(quest:, credits:))
    assert cast_time_of(action:) == Ok(#(creature, cast_ms))
      as { "the press of creature " <> int.to_string(creature) }
  })
  // The creature's own time is the one read: 73498 edited to 2500.
  fixture_tables.changed(
    table: "Creature2",
    id: 73_498,
    with: [#("activateSpellCastTime", Integer(2500))],
    body: fn(tables) {
      let action =
        quest_plan.next(
          sources: quest_plan_support.sources_over(tables:),
          log: quest_plan_support.heard(
            frames: quest_plan_support.holding(quest: 10_519, credits: []),
          ),
        )
      assert cast_time_of(action:) == Ok(#(73_498, 2500))
        as "a changed creature time changes the press"
    },
  )
  // A creature time of 0 takes the spell's: Spell4 86744 edited to 1700.
  fixture_tables.changed(
    table: "Spell4",
    id: 86_744,
    with: [#("castTime", Integer(1700))],
    body: fn(tables) {
      let action =
        quest_plan.next(
          sources: quest_plan_support.sources_over(tables:),
          log: quest_plan_support.heard(
            frames: quest_plan_support.holding(quest: 10_527, credits: [#(0, 1)]),
          ),
        )
      assert cast_time_of(action:) == Ok(#(73_419, 1700))
        as "a changed spell time changes the press"
    },
  )
}

fn cast_time_of(action action: Action) -> Result(#(Int, Int), Nil) {
  case action {
    Press(creature:, cast_ms:, ..) | Project(creature:, cast_ms:, ..) ->
      Ok(#(creature, cast_ms))
    Accept(..)
    | quest_plan.AcceptByCall(..)
    | PressOneOf(..)
    | UseTool(..)
    | UseToolAlone(..)
    | VisitZone(..)
    | Visit(..)
    | Talk(..)
    | UseUnit(..)
    | Slay(..)
    | quest_plan.PassThrough(..)
    | DestroyTurret(..)
    | quest_plan.Hold(..)
    | Depart(..)
    | TurnIn(..)
    | AwaitUpdate(..)
    | Pass(..)
    | Finished
    | Stop(..) -> Error(Nil)
  }
}

pub fn a_kill_of_a_guarded_creature_is_a_turret_fight_with_its_loaded_record_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  let before_the_turrets = [#(0, 5), #(1, 1), #(2, 1), #(3, 1)]
  let assert DestroyTurret(quest_id: 10_518, slot: 4, creature: 73_494, kind:) =
    plan(frames: quest_plan_support.holding(
      quest: 10_518,
      credits: before_the_turrets,
    ))
    as "the kill of Creature2 73494 is a turret fight"
  // Migrations 0029 and 0030: charge Spell4 85469, interval 3000, guard 85474 and opening
  // 85472, which ends by its Proxy after 15000 ms.
  assert kind.attack_spell4_id == Spell4Id(85_469)
  assert kind.attack_interval_ms == 3000
  let assert Some(Guard(
    spell4_id: 85_474,
    opening: Opening(spell4_id: 85_472, ..),
    ..,
  )) = kind.guard
    as "the turret's guard is Spell4 85474 with the opening 85472"
  let assert Some(Guard(opening: Opening(ends_after_ms:, ..), ..)) = kind.guard
  assert ends_after_ms == 15_000
  // The Dominion's turret, Creature2 74862, charges with Spell4 86978.
  let #(asked, _) =
    walk(sources: quest_plan_support.sources(), first: 10_521, quest: 10_524)
  let assert [DestroyTurret(creature: 74_862, kind: dominion_kind, ..), ..] =
    list.filter(asked, fn(action) {
      case action {
        DestroyTurret(..) -> True
        _ -> False
      }
    })
    as "the Dominion's quest asks for its turret"
  assert dominion_kind.attack_spell4_id == Spell4Id(86_978)
  // A plain beast is a plain kill (the "2" row of the types test), and the injected kinds
  // are what the action carries: an interval of 2500 gives a turret of 2500.
  let tables = fixture_tables.shared()
  let sources =
    quest_plan.Sources(
      ..quest_plan_support.sources(),
      kinds: quest_plan_support.kinds_over(tables:, interval_ms: 2500),
    )
  let assert DestroyTurret(kind: changed, ..) =
    quest_plan.next(
      sources:,
      log: quest_plan_support.heard(frames: quest_plan_support.holding(
        quest: 10_518,
        credits: before_the_turrets,
      )),
    )
    as "the turret fight"
  assert changed.attack_interval_ms == 2500
    as "the interval of the injected kinds is the action's"
  assert creature_kind.kind_of(kinds: sources.kinds, creature2_id: 73_464).guard
    == None
}

pub fn the_faction_of_the_entry_picks_the_projector_row_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // Quest2 10523 holds the Dominion's Cryo objective 21311 (WorldLocation2 51657, zone
  // 5999); 10520 the Exile's, 21298 (51658, zone 5998).
  let #(dominion_asked, _) =
    walk(sources: quest_plan_support.sources(), first: 10_521, quest: 10_523)
  assert list.contains(
    dominion_asked,
    Project(
      10_523,
      4,
      73_745,
      quest_plan_support.place_of(location_id: 51_657),
      2000,
    ),
  )
    as "the Dominion's cryo projector lands at 51657"
  assert start_place.world_zone_id(quest_plan_support.place_of(
      location_id: 51_657,
    ))
    == 5999
  let #(exile_asked, _) =
    walk(sources: quest_plan_support.sources(), first: 10_513, quest: 10_520)
  assert list.contains(
    exile_asked,
    Project(
      10_520,
      4,
      73_745,
      quest_plan_support.place_of(location_id: 51_658),
      2000,
    ),
  )
    as "the Exile's cryo projector lands at 51658"
  assert start_place.world_zone_id(quest_plan_support.place_of(
      location_id: 51_658,
    ))
    == 5998
}

pub fn a_departure_arrival_ends_the_run_before_any_quest_action_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // 10528 Achieved with receivers (Creature2 53532 and 53533) would be turned in, but the
  // 0xAD that follows the departure ends the run first.
  let departing = Depart(10_528, 1, 73_606, 20_650)
  let log =
    quest_plan_support.heard(frames: [
      quest_plan_support.told(quest: 10_528, state: 2),
    ])
    |> quest_plan.sent(action: departing)
    |> quest_plan.hear(frames: [quest_plan_support.entered_world()])
  assert quest_plan.departed(log)
  assert quest_plan.next(sources: quest_plan_support.sources(), log:)
    == Finished
}

pub fn an_entry_arrival_is_not_a_departure_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  let entered =
    quest_plan_support.heard(frames: [
      quest_plan_support.entered_world(),
      quest_plan_support.told(quest: 10_513, state: 1),
    ])
  assert !quest_plan.departed(entered)
    as "the first 0xAD before any departure is the entry's"
  let departing = Depart(10_528, 1, 73_606, 20_650)
  let later =
    quest_plan.sent(log: entered, action: departing)
    |> quest_plan.hear(frames: [quest_plan_support.entered_world()])
  assert quest_plan.departed(later)
}

pub fn a_completion_and_the_next_grant_split_across_reads_wait_for_the_grant_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  let first_read =
    quest_plan_support.heard(frames: [
      quest_plan_support.told(quest: 10_513, state: 3),
      quest_plan_support.told(quest: 10_518, state: 3),
    ])
  assert quest_plan.next(sources: quest_plan_support.sources(), log: first_read)
    == AwaitUpdate(Grant)
    as "10525 is not accepted ahead of the pending grant of 10529"
  let second_read =
    quest_plan.hear(log: first_read, frames: [
      quest_plan_support.told(quest: 10_529, state: 1),
    ])
  assert quest_plan.next(
      sources: quest_plan_support.sources(),
      log: second_read,
    )
    == UseUnit(10_529, 0, 73_491)
}

pub fn a_completion_heard_on_the_4th_read_still_waits_for_the_grant_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // 10518 is turned in; its Completed comes on the 4th read, the grant of 10529 on the 5th.
  // 10525 is eligible already, but the grant wait is its own: it starts with the completion.
  let turn_in = TurnIn(10_518, [53_532])
  let sent =
    quest_plan_support.heard(frames: [
      quest_plan_support.told(quest: 10_513, state: 3),
      quest_plan_support.told(quest: 10_518, state: 2),
    ])
    |> quest_plan.sent(action: turn_in)
  let late =
    after_quiet_reads(log: sent, action: turn_in, reads: 3)
    |> quest_plan.hear(frames: [
      quest_plan_support.told(quest: 10_518, state: 3),
    ])
  assert quest_plan.next(sources: quest_plan_support.sources(), log: late)
    == AwaitUpdate(Grant)
    as "10525 is not accepted ahead of the pending grant of 10529"
}

pub fn a_completion_and_the_next_grant_coalesced_in_one_read_plan_the_grant_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  assert plan(frames: [
      quest_plan_support.told(quest: 10_513, state: 3),
      quest_plan_support.told(quest: 10_518, state: 3),
      quest_plan_support.told(quest: 10_529, state: 1),
    ])
    == UseUnit(10_529, 0, 73_491)
}

pub fn a_quest_that_changes_state_keeps_its_place_in_the_log_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  let log =
    quest_plan_support.heard(frames: [
      quest_plan_support.told(quest: 10_513, state: 1),
      quest_plan_support.told(quest: 10_527, state: 1),
      quest_plan_support.told(quest: 10_513, state: 2),
    ])
  assert quest_plan.quest_ids(log) == [10_513, 10_527]
  assert quest_plan.state_of(log, 10_513) == Some(Achieved)
}

pub fn an_empty_log_awaits_the_first_grant_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  let log = quest_plan.new()
  assert quest_plan.next(sources: quest_plan_support.sources(), log:)
    == AwaitUpdate(Grant)
  let waited =
    after_quiet_reads(
      log:,
      action: AwaitUpdate(Grant),
      reads: quest_plan.awaiting_reads + 1,
    )
  assert quest_plan.next(sources: quest_plan_support.sources(), log: waited)
    == Stop(NoNextQuest)
    as "the wait is bounded: nothing came, no faction is known"
}

pub fn an_action_is_judged_by_the_change_it_was_for_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  let action = Slay(10_518, 0, [73_464])
  let before =
    quest_plan_support.heard(
      frames: quest_plan_support.holding(quest: 10_518, credits: [#(0, 2)]),
    )
  let sent = quest_plan.sent(log: before, action:)
  // A credit that comes in a later read counts once it arrives.
  let first = quest_plan.hear(log: sent, frames: [])
  assert quest_plan.judge(action:, before:, after: first) == ReadAgain
  let delayed =
    quest_plan.hear(log: first, frames: [
      quest_plan_support.credited(quest: 10_518, slot: 0, progress: 3),
    ])
  assert quest_plan.judge(action:, before:, after: delayed)
    == quest_plan.Brought
  // A duplicate 0x361 and an update to another quest are no change of the slot.
  let duplicate =
    quest_plan.hear(log: sent, frames: [
      quest_plan_support.credited(quest: 10_518, slot: 0, progress: 2),
    ])
  assert quest_plan.judge(action:, before:, after: duplicate) == ReadAgain
  let other =
    quest_plan.hear(log: duplicate, frames: [
      quest_plan_support.told(quest: 10_527, state: 1),
      quest_plan_support.credited(quest: 10_527, slot: 0, progress: 1),
    ])
  assert quest_plan.judge(action:, before:, after: other) == ReadAgain
  // The first read and the 3 further ones of the stated bound: the 3rd read is read again,
  // the 4th, still without the change, is exhausted.
  let third = quest_plan.hear(log: other, frames: [])
  assert quest_plan.judge(action:, before:, after: third) == ReadAgain
  let fourth = quest_plan.hear(log: third, frames: [])
  assert quest_plan.awaiting_reads == 3
  assert quest_plan.judge(action:, before:, after: fourth) == Exhausted
  // A press of any creature of a checklist is judged by its own slot's progress, as a press
  // of one creature is: the 0x361 of slot 1 of quest 6780 brings it, one of slot 0 does not.
  let press = PressOneOf(6780, 1, [Way(creature: 26_016, cast_ms: 1500)])
  let held =
    quest_plan_support.heard(frames: quest_plan_support.holding_at(
      quest: 6780,
      slot: 1,
      progress: 0b001,
    ))
  let pressed = quest_plan.sent(log: held, action: press)
  let other_slot =
    quest_plan.hear(log: pressed, frames: [
      quest_plan_support.credited(quest: 6780, slot: 0, progress: 6),
    ])
  assert quest_plan.judge(action: press, before: held, after: other_slot)
    == ReadAgain
    as "a 0x361 of another slot is no change of the pressed slot"
  let counted =
    quest_plan.hear(log: pressed, frames: [
      quest_plan_support.credited(quest: 6780, slot: 1, progress: 0b011),
    ])
  assert quest_plan.judge(action: press, before: held, after: counted)
    == quest_plan.Brought
    as "a new mask of the pressed slot brings the press"
}

pub fn the_log_folds_state_and_progress_from_the_frames_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // 0x35C sets a state (1 Accepted, 2 Achieved, 3 Completed, others kept by number); 0x361
  // sets a slot's progress and a later one replaces an earlier; frames of other messages are
  // no news; a 0x361 of a quest never told is no entry.
  let log =
    quest_plan_support.heard(frames: [
      quest_plan_support.told(quest: 10_513, state: 1),
      quest_plan_support.credited(quest: 10_513, slot: 0, progress: 1),
      quest_plan_support.credited(quest: 10_513, slot: 0, progress: 3),
      quest_plan_support.told(quest: 10_527, state: 5),
      quest_plan_support.told(quest: 10_518, state: 3),
      quest_plan_support.credited(quest: 10_999, slot: 0, progress: 1),
      frame.Frame(message_id: 0x0001, body: <<>>),
    ])
  assert quest_plan.state_of(log, 10_513) == Some(Accepted)
  assert quest_plan.progress_of(log, 10_513, 0) == 3
  assert quest_plan.progress_of(log, 10_513, 1) == 0
  assert quest_plan.state_of(log, 10_527) == Some(quest_plan.OtherState(5))
  assert quest_plan.state_of(log, 10_518) == Some(Completed)
  assert quest_plan.state_of(log, 10_999) == None
  assert quest_plan.quest_ids(log) == [10_513, 10_527, 10_518]
}

pub fn an_activation_cooldown_the_tables_do_not_give_is_an_error_and_never_a_wait_of_0_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // Creature2 73735's activate spell is Spell4 87061, whose global cooldown row is
  // SpellCoolDown 100 (1500 ms, read with `table_rows`); edited to name a row no table holds.
  assert quest_plan.activation_cooldown_ms(
      tables: fixture_tables.shared(),
      creature: 73_735,
      subject: prerequisite.bare_subject(),
    )
    == Ok(1500)
  fixture_tables.changed(
    table: "Spell4",
    id: 87_061,
    with: [#("spellCoolDownIdGlobal", Integer(987_654_321))],
    body: fn(tables) {
      assert quest_plan.activation_cooldown_ms(
          tables:,
          creature: 73_735,
          subject: prerequisite.bare_subject(),
        )
        == Error(
          quest_plan.Unreadable(spell_plan.NoRow(
            table: "SpellCoolDown",
            id: 987_654_321,
          )),
        )
    },
  )
}

pub fn a_press_waits_the_longest_time_that_an_earlier_press_of_its_spell_holds_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 73605's activate spell 34681 opens an interaction (castMethod 5) and Creature2
  // 73463's, 85452, opens none (castMethod 0); each row sets the spell's own cooldown. The
  // client opens no new interaction for 1000 ms after the last (`0x14039ce20`).
  let rows = [
    #(73_605, 34_681, 0, 0, 1000),
    #(73_605, 34_681, 0, 1500, 1500),
    #(73_605, 34_681, 5000, 1500, 5000),
    #(73_463, 85_452, 0, 0, 0),
    #(73_463, 85_452, 0, 1500, 1500),
    #(73_463, 85_452, 5000, 1500, 5000),
  ]
  use #(creature, spell4_id, own_ms, cooldown_ms, wait_ms) <- list.each(rows)
  use tables <- fixture_tables.changed(table: "Spell4", id: spell4_id, with: [
    #("spellCoolDown", Integer(own_ms)),
  ])
  assert quest_plan.activation_wait_ms(
      tables:,
      creature:,
      subject: prerequisite.bare_subject(),
      cooldown_ms:,
    )
    == wait_ms
    as {
      "the wait of Creature2 "
      <> int.to_string(creature)
      <> " with its spell's own cooldown of "
      <> int.to_string(own_ms)
      <> " ms and a global one of "
      <> int.to_string(cooldown_ms)
      <> " ms"
    }
}

pub fn the_departure_takes_the_terminal_of_the_bots_veteran_landing_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Each faction's departure quest at its travel slot, 1, with the talk done (slot 0):
  // 10528 (Quest2, the Exile's) and 10530 (the Dominion's). A terminal's landing is a
  // WorldLocation2 row (`departures.terminals`): Exile Human's Veteran start is 42074,
  // the landing of Terminal 73606; a Dominion Cassian's is 42148, that of Terminal 74773
  // (a retail record of the race's start in `start_place`). The windows' bases are
  // Spell4Base 20650 (Spell4 34680, Terminal 73606's activate spell) and 32969 (Spell4
  // 50279, Terminal 74773's).
  let plan_for = fn(sources, quest) {
    quest_plan.next(
      sources:,
      log: quest_plan_support.heard(
        frames: quest_plan_support.holding(quest:, credits: [#(0, 1)]),
      ),
    )
  }
  assert plan_for(quest_plan_support.sources(), 10_528)
    == Depart(10_528, 1, 73_606, 20_650)
    as "the Exile Human leaves by the terminal that lands at 42074"
  assert plan_for(quest_plan_support.dominion_sources(), 10_530)
    == Depart(10_530, 1, 74_773, 32_969)
    as "the Dominion Cassian leaves by the Levian Bay terminal, which lands at 42148"
  // A race whose Veteran landing no terminal of the quest's group serves (WorldLocation2
  // 51735, a place of the training world) has no terminal to take.
  let elsewhere =
    quest_plan.Sources(
      ..quest_plan_support.dominion_sources(),
      veteran_landing: quest_plan_support.place_of(location_id: 51_735),
    )
  assert plan_for(elsewhere, 10_530) == Stop(NoTerminal(10_530))
    as "no terminal lands there"
}

// The plan past the landing: the starting zone's quests, offered by the server's own checks.

/// The log of a bot of the Exile that completed these quests, after its first quest 10513.
fn completed_after_the_first(quests quests: List(Int)) -> quest_plan.Log {
  quest_plan_support.heard_one_by_one(
    list.map([10_513, ..quests], fn(quest) {
      quest_plan_support.told(quest:, state: 3)
    }),
  )
}

/// Whether the zone family's plan offers the quest, over the fixture tables with every creature
/// spawned.
fn offered(
  log log: quest_plan.Log,
  quest quest: Int,
) -> Result(Nil, quest_plan.Refusal) {
  quest_plan.offered(sources: zone_sources(), log:, quest_id: quest)
}

pub fn a_quest_with_the_any_flag_is_taken_when_one_prerequisite_is_completed_test() -> Nil {
  // deadline: 5 s measured: an edited row over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 9112 and 3667 hold preq_flags 1 (`table_rows -- Quest2 9112 3667`): 9112 names
  // 10528 and 6760, 3667 names 3479 and 3480. The server's own check reads the same bit
  // (`quest.gleam` `any_quest_flag`, the client's reader named there).
  assert offered(log: completed_after_the_first(quests: [10_528]), quest: 9112)
    == Ok(Nil)
    as "9112 with 10528 completed and 6760 not"
  assert offered(log: completed_after_the_first(quests: [3480]), quest: 3667)
    == Ok(Nil)
    as "3667 with only 3480 completed"
  assert offered(log: completed_after_the_first(quests: []), quest: 3667)
    == Error(quest_plan.Declined(3667, 8))
    as "3667 with neither is refused with client code 8, the missing prerequisite quests"
  // With the flag clear, the same quest needs both prerequisites.
  fixture_tables.changed(
    table: "Quest2",
    id: 3667,
    with: [#("preq_flags", Integer(0))],
    body: fn(tables) {
      let sources =
        quest_plan_support.zone_sources_over(
          tables:,
          spawned: quest_plan_support.everyone_spawned(tables:),
        )
      assert quest_plan.offered(
          sources:,
          log: completed_after_the_first(quests: [3480]),
          quest_id: 3667,
        )
        == Error(quest_plan.Declined(3667, 8))
        as "with the flag clear one prerequisite is not enough"
      assert quest_plan.offered(
          sources:,
          log: completed_after_the_first(quests: [3479, 3480]),
          quest_id: 3667,
        )
        == Ok(Nil)
        as "with the flag clear both are enough"
    },
  )
}

pub fn a_quest_with_no_prerequisite_is_a_candidate_only_when_its_giver_stands_in_the_world_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // Quest2 3741 and 3886 name no preq_quest, and Creature2 11066 (Commander Durek, Northern
  // Wilds) gives both (`table_rows -- Creature2 11066`, questIdGiven00 to 02), a creature
  // with a spawn row in world 426.
  let tables = fixture_tables.shared()
  let log = completed_after_the_first(quests: [])
  let stands = fn(spawned) {
    fn(quest) {
      quest_plan.offered(
        sources: quest_plan_support.zone_sources_over(tables:, spawned:),
        log:,
        quest_id: quest,
      )
    }
  }
  let with_giver = stands(set.from_list([11_066]))
  assert with_giver(3741) == Ok(Nil) as "3741 is taken, its giver stands in 426"
  assert with_giver(3886) == Ok(Nil) as "3886 is taken, its giver stands in 426"
  let without_giver = stands(set.new())
  let assert Error(quest_plan.GiverNotSpawned(quest_id: 3741, givers:)) =
    without_giver(3741)
    as "the quest whose giver has no spawn is refused"
  assert list.contains(givers, 11_066)
    as "the refusal names the giver, Creature2 11066"
}

pub fn a_candidate_respects_level_exclusion_and_item_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // Quest2 3487 holds preq_level 2; 3479 and 3480 name each other in questIdExclusionPreq0;
  // 3783 holds preq_item 6954 (`table_rows -- Quest2 3487 3479 3480 3783`).
  let first = completed_after_the_first(quests: [])
  assert offered(log: first, quest: 3487) == Error(quest_plan.Declined(3487, 3))
    as "a level 2 quest is not taken at level 1"
  // 3487's giver, Creature2 12959, has prerequisiteIdVisibility 3300: quest 3673 is achieved
  // or completed.
  let after_3673 = completed_after_the_first(quests: [3673])
  assert offered(
      log: quest_plan.with_level(log: after_3673, level: 2),
      quest: 3487,
    )
    == Ok(Nil)
    as "it is taken at level 2"
  let held =
    quest_plan.hear(log: first, frames: [
      quest_plan_support.told(quest: 3480, state: 1),
    ])
  assert offered(log: held, quest: 3479) == Error(quest_plan.Declined(3479, 9))
    as "3479 is not taken while 3480 is held"
  let held_the_other =
    quest_plan.hear(log: first, frames: [
      quest_plan_support.told(quest: 3479, state: 1),
    ])
  assert offered(log: held_the_other, quest: 3480)
    == Error(quest_plan.Declined(3480, 9))
    as "3480 is not taken while 3479 is held"
  assert offered(log: first, quest: 3480) == Ok(Nil)
    as "3480 is taken when 3479 is not held"
  assert offered(log: first, quest: 3783) == Error(quest_plan.Declined(3783, 7))
    as "3783 is not taken without item 6954: check 7 of CanAcceptQuest refuses it"
  // The item starts the quest, so no creature gives it (Creature2 11066 only receives it):
  // with the item held the one refusal left is the missing giver.
  assert offered(
      log: quest_plan.holding_items(log: first, items: [6954]),
      quest: 3783,
    )
    == Error(quest_plan.GiverNotSpawned(3783, []))
    as "with item 6954 the item check passes"
}

pub fn a_goal_with_one_linked_creature_keeps_its_action_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // QuestObjective 4813 (slot 0 of 3741) and 8784 (slot 1 of 5857) are of type 32; the
  // creatures that link them are Creature2 12919 (questAnimStateId 3741, index 0) and
  // 26132 (questAnimStateId 5857, index 1) (`table_rows -- Creature2 questAnimStateId=3741`).
  // The coverage line of type 32: a use of a linked creature counts.
  assert quest_plan_support.used_creature(
      action: plan(frames: quest_plan_support.holding(quest: 3741, credits: [])),
    )
    == Ok(#(3741, 0, 12_919))
    as "3741's slot 0 is a use of Creature2 12919"
  assert quest_plan_support.used_creature(
      action: plan(
        frames: quest_plan_support.holding(quest: 5857, credits: [#(0, 1)]),
      ),
    )
    == Ok(#(5857, 1, 26_132))
    as "5857's slot 1 is a use of Creature2 26132"
}

pub fn a_virtual_item_slot_no_creature_links_is_a_stop_that_names_why_test() -> Nil {
  // deadline: 5 s measured: an edited row over the fixture tables
  use <- owned_test.run(60_000)
  // QuestObjective 4813 is slot 0 of 3741, of type 32, which only Creature2 12919 links.
  // With no creature linked, the slot has no use. The server counts no kill for it either, so
  // the stop names why: its pane 4372 lists only Creature2 12919, which has creation type 8
  // (`table_rows -- TargetGroup 4372`, `table_rows -- Creature2 12919`), a creature the
  // server does not fight.
  fixture_tables.changed(
    table: "Creature2",
    id: 12_919,
    with: [#("questAnimStateId", Integer(0))],
    body: fn(tables) {
      assert quest_plan.next(
          sources: quest_plan_support.sources_over(tables:),
          log: quest_plan_support.heard(
            frames: quest_plan_support.holding(quest: 3741, credits: []),
          ),
        )
        == Stop(NoVirtualWay(3741, 0, virtual_pane.NotFought))
        as "a type 32 slot no creature links and no kill counts is a stop that names why"
    },
  )
}

/// The log of the Exile that departed from 10528 and came to the landing.
fn departed_from_10528() -> quest_plan.Log {
  quest_plan_support.heard(frames: [
    quest_plan_support.told(quest: 10_513, state: 3),
    quest_plan_support.told(quest: 10_528, state: 2),
  ])
  |> quest_plan.sent(action: Depart(10_528, 1, 73_606, 20_650))
  |> quest_plan.hear(frames: [quest_plan_support.entered_world()])
}

pub fn the_plan_goes_on_past_the_departure_when_it_has_a_zone_family_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let everyone = quest_plan_support.everyone_spawned(tables:)
  let log = departed_from_10528()
  assert quest_plan.next(sources: quest_plan_support.sources(), log:)
    == Finished
    as "with no zone family the departure ends the plan"
  // With one, the Achieved 10528 is turned in at its receivers (Creature2 53532 and 53533).
  let family = quest_plan_support.zone_sources_over(tables:, spawned: everyone)
  let assert TurnIn(quest_id: 10_528, receivers:) =
    quest_plan.next(sources: family, log:)
    as "the departure quest is turned in after the landing"
  assert list.contains(receivers, 53_532)
  // Completed, it takes the zone's first quest (the lowest level, then id) once the wait for
  // the grant is out.
  let done = waiting_for_the_next_quest()
  let assert Accept(quest_id: 3480, ..) =
    quest_plan.next(sources: family, log: done)
    as "the zone's lowest quest that is level 1 with a giver is next (3479 has a Prerequisite that never holds)"
  // A zone whose quests have no giver in the world has nothing left: the plan finishes, and
  // with no family the same log is a stop.
  let nobody = quest_plan_support.zone_sources_over(tables:, spawned: set.new())
  assert quest_plan.next(sources: nobody, log: done) == Finished
    as "no quest of the family is left: finished, no stop"
  assert quest_plan.next(
      sources: quest_plan_support.sources(),
      log: history(quests: [10_513, 10_528]),
    )
    == Stop(NoNextQuest)
    as "with no zone family the same quests, no departure heard, are a stop"
}

pub fn a_log_begun_in_a_zone_offers_that_zones_quests_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // A character made ready in its zone sends no departure, so no 0xAD follows one. The
  // zone's first quest by level then id is 3480 (`table_rows -- Quest2 3480`: level 1, no
  // prerequisite quest).
  let tables = fixture_tables.shared()
  let family =
    quest_plan_support.zone_sources_over(
      tables:,
      spawned: quest_plan_support.everyone_spawned(tables:),
    )
  let log = history(quests: [10_513, 10_528]) |> quest_plan.in_the_zone
  let assert Accept(quest_id: 3480, ..) = quest_plan.next(sources: family, log:)
    as "the zone's quests are offered to a log that began in it"
  Nil
}

pub fn an_empty_log_with_a_zone_family_takes_its_first_candidate_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // No quest was ever told, so none grants the next: the plan takes the zone's first
  // candidate with no wait. 3479, the lower id at level 1, has a Prerequisite row that
  // never holds.
  let tables = fixture_tables.shared()
  let family =
    quest_plan_support.zone_sources_over(
      tables:,
      spawned: quest_plan_support.everyone_spawned(tables:),
    )
  let log = quest_plan.new() |> quest_plan.in_the_zone
  let assert Accept(quest_id: 3480, ..) = quest_plan.next(sources: family, log:)
    as "the first candidate is taken at once"
  Nil
}

/// The log of the Exile at level 3 that departed from 10528 and completed it and 3480, its wait
/// for the next grant out: the log of the Engineer's baseline row at its stop.
fn engineer_after_3480() -> quest_plan.Log {
  departed_from_10528()
  |> quest_plan.hear(frames: [
    quest_plan_support.told(quest: 10_528, state: 3),
    quest_plan_support.told(quest: 3480, state: 1),
    quest_plan_support.told(quest: 3480, state: 3),
  ])
  |> quest_plan.with_level(level: 3)
  |> after_quiet_reads(
    action: AwaitUpdate(Grant),
    reads: quest_plan.awaiting_reads + 1,
  )
}

/// The quest an action is for, none for an action that names no quest: a pass is for the quest
/// it sets aside.
fn quest_of(action action: Action) -> Result(Int, Nil) {
  case action, quest_plan.named(action:) {
    Pass(quest_id:, ..), _ -> Ok(quest_id)
    _, Some(#(quest_id, _)) -> Ok(quest_id)
    _, None -> Error(Nil)
  }
}

/// The quests the plan passes over before it asks for an action that is no pass, in order, and
/// that action; the log folds each pass as the bot does (`sent`).
fn after_the_passes(
  sources sources: quest_plan.Sources,
  log log: quest_plan.Log,
  budget budget: Int,
) -> #(List(Aside), Action) {
  assert budget > 0 as "the plan passed over more quests than the tables hold"
  case quest_plan.next(sources:, log:) {
    Pass(quest_id:, slot:, kind:, reason:) as pass -> {
      let #(passed, action) =
        after_the_passes(
          sources:,
          log: quest_plan.sent(log:, action: pass),
          budget: budget - 1,
        )
      #([Aside(quest_id:, slot:, kind:, reason:), ..passed], action)
    }
    action -> #([], action)
  }
}

pub fn a_quest_set_aside_is_neither_worked_on_nor_offered_again_test() -> Nil {
  // deadline: 30 s measured: the planner over the fixture tables, a row at a time
  use <- owned_test.run(60_000)
  // No quest offered after 3480 is a stop once a type 5 slot is played by its script class
  // (3667 is a place script), so QuestObjective 4770, the one slot of 3667, is edited to type
  // 11 (cast a spell), a kind the plan has no action for: it cannot play 3667. A quest it set
  // aside stays in the server's log, so the plan's own rule is that the aside list, not the
  // quest's state, keeps it from being taken again.
  let set_aside =
    Pass(
      3667,
      Some(0),
      aside_kind.UnhandledObjective,
      "quest 3667 slot 0 is an objective of type 11, which the bot has no action for",
    )
  fixture_tables.changed(
    table: "QuestObjective",
    id: 4770,
    with: [#("type", Integer(11))],
    body: fn(tables) {
      let sources =
        quest_plan_support.zone_sources_over(
          tables:,
          spawned: quest_plan_support.everyone_spawned(tables:),
        )
      // Each row: what the server told of 3667 and of another quest after 3480 was completed,
      // and the quest `next` is for: the open one, or none open (the accept of another quest).
      let rows = [
        #("never told", [], Error(Nil)),
        #(
          "told Accepted",
          [quest_plan_support.told(quest: 3667, state: 1)],
          Error(Nil),
        ),
        #(
          "told Achieved",
          [quest_plan_support.told(quest: 3667, state: 2)],
          Error(Nil),
        ),
        #(
          "told Accepted, and 3089 open after it",
          [
            quest_plan_support.told(quest: 3667, state: 1),
            ..quest_plan_support.holding(quest: 3089, credits: [])
          ],
          Ok(3089),
        ),
      ]
      list.each(rows, fn(row) {
        let #(label, frames, open) = row
        let log =
          engineer_after_3480()
          |> quest_plan.hear(frames:)
          |> quest_plan.sent(action: set_aside)
        let action = quest_plan.next(sources:, log:)
        assert quest_of(action:) != Ok(3667)
          as {
            label <> ": 3667 is set aside, so it is not worked on or offered"
          }
        case open {
          Ok(quest) -> {
            assert quest_of(action:) == Ok(quest)
              as { label <> ": the next open quest is worked on" }
            Nil
          }
          Error(Nil) -> {
            let assert Accept(..) = action
              as { label <> ": with none open the plan accepts another quest" }
            Nil
          }
        }
      })
    },
  )
  // `offered` is the server's own check and holds no aside list: the same log still offers the
  // quest the plan skips.
  let log =
    engineer_after_3480()
    |> quest_plan.sent(action: set_aside)
  assert offered(log:, quest: 3667) == Ok(Nil)
    as "the server would still accept 3667; the plan's aside list is what skips it"
}

pub fn an_unplayable_quest_is_passed_over_for_the_next_offered_one_and_none_left_is_a_finish_test() -> Nil {
  // deadline: 60 s measured: the planner over the fixture tables and a scan of every quest
  use <- owned_test.run(60_000)
  // QuestObjective 4770, the one slot of 3667, is edited to type 11 (cast a spell), a kind the
  // plan has no action for: no quest offered after 3480 is otherwise a stop (3667 is a place
  // script), and 3176 and 10130, the quests of a stop class, are not offered in the zone's family.
  fixture_tables.changed(
    table: "QuestObjective",
    id: 4770,
    with: [#("type", Integer(11))],
    body: fn(tables) {
      let sources =
        quest_plan_support.zone_sources_over(
          tables:,
          spawned: quest_plan_support.everyone_spawned(tables:),
        )
      let log = engineer_after_3480()
      let assert Pass(quest_id: 3667, slot: Some(0), reason:, ..) =
        quest_plan.next(sources:, log:)
        as "the lowest offered quest has a slot no action fits: it is passed over, not a stop"
      assert reason
        == "quest 3667 slot 0 is an objective of type 11, which the bot has no action for"
      // The calls after it pass over each quest that cannot be played and take the first of
      // the offered rows (preq_level, then id) that can: the quests offered before it are
      // exactly the ones passed over.
      let #(passed, taken) = after_the_passes(sources:, log:, budget: 400)
      let assert Accept(quest_id: taken, ..) = taken
        as "the first offered quest whose slots all have actions is accepted"
      let fixture_sources = zone_sources()
      let offered_in_order =
        quest2.all(tables)
        |> list.sort(fn(left, right) {
          case int.compare(left.preq_level, right.preq_level) {
            order.Eq -> int.compare(left.id, right.id)
            other -> other
          }
        })
        |> list.filter(fn(row) {
          quest_plan.offered(sources: fixture_sources, log:, quest_id: row.id)
          == Ok(Nil)
        })
        |> list.map(fn(row) { row.id })
      assert list.take_while(offered_in_order, fn(id) { id != taken })
        == list.map(passed, fn(aside) { aside.quest_id })
        as "every quest offered before the one taken was passed over, in order"
      assert list.contains(offered_in_order, taken)
      // Every offered quest set aside leaves nothing to take: the plan is finished, not
      // stopped.
      let everyone_aside =
        list.fold(offered_in_order, log, fn(log, quest_id) {
          quest_plan.sent(
            log:,
            action: Pass(
              quest_id,
              None,
              aside_kind.NoGiver,
              "set aside by the test",
            ),
          )
        })
      assert quest_plan.next(sources:, log: everyone_aside) == Finished
        as "no offered quest left is a finish, never a stop"
      // Without the plan past the landing every stop stands: no zone family (the same quest
      // held), and a zone family before the departure.
      let held = quest_plan_support.holding(quest: 3667, credits: [])
      assert quest_plan.next(
          sources: quest_plan_support.sources_over(tables:),
          log: quest_plan_support.heard(frames: held),
        )
        == Stop(UnhandledObjective(3667, 0, 11))
        as "with no zone family the held quest is a stop"
      assert quest_plan.next(
          sources:,
          log: quest_plan_support.heard(frames: held),
        )
        == Stop(UnhandledObjective(3667, 0, 11))
        as "with a zone family and no departure heard the held quest is a stop"
      assert quest_plan.next(
          sources: quest_plan_support.sources(),
          log: history(quests: [10_513, 10_528]),
        )
        == Stop(NoNextQuest)
        as "with no zone family and nothing to take the plan stops"
    },
  )
}

pub fn the_aside_list_keeps_quest_slot_and_words_once_in_the_order_set_aside_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  let first =
    Pass(
      3667,
      Some(0),
      aside_kind.HeldObjective,
      "quest 3667 slot 0 is an objective of type 5",
    )
  let second =
    Pass(5868, None, aside_kind.NoSpawnRow, "no spawn row of Creature2 26072")
  let log =
    quest_plan_support.heard(frames: [])
    |> quest_plan.sent(action: first)
    |> quest_plan.sent(action: second)
  assert quest_plan.aside(log:)
    == [
      Aside(
        3667,
        Some(0),
        aside_kind.HeldObjective,
        "quest 3667 slot 0 is an objective of type 5",
      ),
      Aside(
        5868,
        None,
        aside_kind.NoSpawnRow,
        "no spawn row of Creature2 26072",
      ),
    ]
    as "each quest once, in the order set aside, a halt that names no slot holding none"
  // The same quest again keeps the first entry and its words, and the order.
  let again =
    log
    |> quest_plan.sent(action: Pass(
      3667,
      Some(1),
      aside_kind.UnhandledObjective,
      "another reason for the same quest",
    ))
    |> quest_plan.sent(action: second)
  assert quest_plan.aside(log: again) == quest_plan.aside(log:)
    as "a quest set aside twice is one entry, with the words it was first set aside with"
  // A quest state told later (the server's news of the quest) takes nothing out of the list.
  let told_later =
    quest_plan.hear(log:, frames: [
      quest_plan_support.told(quest: 3667, state: 1),
      quest_plan_support.told(quest: 5868, state: 3),
    ])
  assert quest_plan.aside(log: told_later) == quest_plan.aside(log:)
    as "hearing the quest's state does not set it aside again or remove it"
}

pub fn the_reward_the_bot_chooses_is_one_the_server_offers_the_class_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // 3480's first choice row is Quest2Reward 1676 (Item2 30459, ItemProficiency 3, mask 4); the
  // Engineer's Class.startingItemProficiencies is 0x42, which has no bit 4, so the server
  // offers it only the rows its mask allows and refuses a turn-in that names 1676. The bot's
  // class is the fact it holds, and the mask is the class's row.
  let tables = fixture_tables.shared()
  let choices = quest_turn_in.choices_of(tables:, quest_id: 3480)
  let assert [first, ..] = choices
  assert first.id == 1676
  let sources =
    quest_plan_support.zone_sources_over(tables:, spawned: set.new())
  let assert Some(family) = sources.zone_family
  let engineer =
    quest_plan.Sources(
      ..sources,
      zone_family: Some(quest_plan.Family(..family, class_id: ClassId(2))),
    )
  let log = quest_plan_support.heard(frames: [])
  let offered = quest_plan.offered_choices(sources: engineer, log:, choices:)
  assert !list.contains(list.map(offered, fn(reward) { reward.id }), 1676)
    as "the Engineer's mask 0x42 lacks bit 4, so 30459 is not offered"
  assert offered != []
  let medic = quest_plan.offered_choices(sources:, log:, choices:)
  assert list.contains(list.map(medic, fn(reward) { reward.id }), 1676)
    as "the Medic (bit 4) is offered the first row"
}

/// The zone family of the fixture's bot, and its wearer at the level of a log of that level.
fn bot_wearer(level level: Int) -> #(quest_plan.Family, Wearer) {
  let tables = fixture_tables.shared()
  let assert Some(family) =
    quest_plan_support.zone_sources_over(tables:, spawned: set.new()).zone_family
    as "the sources hold a zone family"
  let log = quest_plan_support.heard(frames: []) |> quest_plan.with_level(level)
  #(family, quest_plan.wearer_of(tables:, family:, log:))
}

pub fn the_bots_wearer_has_the_level_of_its_log_in_the_wearer_and_its_player_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // The connection makes the wearer's level and its player's level the character's one level
  // (`wearer.of`), and a condition on the unit's level (prerequisite type 1) reads the player's.
  // No client choice row has a prerequisite on its item, so the choices the bot is offered do
  // not show it: the wearer does.
  let #(family, wearer) = bot_wearer(level: 5)
  assert wearer.level == 5 as "the wearer is at the level of the bot's log"
  assert wearer.player.level == 5
    as "the player the prerequisites read is at that level, not at level 1"
  assert wearer.player.class_id == 4 && wearer.player.race_id == 1
    as "the wearer holds the bot's class and race"
  assert wearer.faction_id == family.factions.current
    as "the wearer holds the bot's faction"
}

pub fn the_bots_wearer_holds_the_achievements_and_the_bag_the_connections_does_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // The connection's checker holds a copy of the achievements (`Some`, however few) and the
  // class's ability bag, which holds the Recall item (Spell4Base 7575); `None` is a check that
  // does not read an achievement, a different answer. No client choice row has a prerequisite
  // on its item, so the choices do not show it: the wearer does.
  let #(_, wearer) = bot_wearer(level: 1)
  assert wearer.checker.achievements == Some(dict.new())
    as "the checker holds a copy of the achievements, an empty one"
  assert list.contains(wearer.checker.book, Spell4BaseId(7575))
    as "the checker holds the class's ability bag, with the Recall item"
  assert wearer.checker.items == [] as "the bot holds no item the checks read"
}

pub fn the_bots_asker_reads_the_checker_the_connections_does_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // The connection's asker takes the wearer's checker (`wearer.of`): the class's ability bag at
  // the level and a copy of the achievements (`Some`). A checker with an empty bag or `None`
  // answers a type-214 ability condition and an achievement condition differently from the
  // server, so the quests the bot is offered would differ from the server's.
  let tables = fixture_tables.shared()
  let sources =
    quest_plan_support.zone_sources_over(tables:, spawned: set.new())
  let assert Some(family) = sources.zone_family
    as "the sources hold a zone family"
  let log = quest_plan_support.heard(frames: []) |> quest_plan.with_level(5)
  let assert Ok(asker) = quest_plan.asker_of(sources:, family:, log:)
  assert asker.checker.achievements == Some(dict.new())
    as "the asker's checker holds a copy of the achievements, an empty one"
  assert asker.checker.book
    == ability_book.bag(loadout: family.loadout, level: 5)
    as "the asker's checker holds the class's ability bag at the log's level"
  assert asker.checker.book != [] as "the bag is not empty"
  assert asker.player == quest_plan.wearer_of(tables:, family:, log:).player
    as "the asker's player is the wearer's"
}

pub fn the_starting_zone_family_is_the_parent_chain_of_the_landing_zone_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // WorldZone 648 has parentZoneId 35, 1411 has 1305, and 1305 has 1304; 35 and 1304 have none
  // (`table_rows -- WorldZone 648 1411 1305 1304 35`). The family is the chain the client's own
  // zone check walks (`top_zone.chain_or_zone`), and the sources of the Exile hold it.
  let tables = fixture_tables.shared()
  assert top_zone.chain_or_zone(tables:, world_zone_id: 648) == [648, 35]
  assert top_zone.chain_or_zone(tables:, world_zone_id: 1411)
    == [1411, 1305, 1304]
  assert top_zone.chain_or_zone(tables:, world_zone_id: 35) == [35]
  let assert Some(family) =
    quest_plan_support.zone_sources_over(tables:, spawned: set.new()).zone_family
    as "the sources hold a zone family"
  assert family.zones == [648, 35]
}

pub fn a_quest_whose_prerequisite_row_fails_is_not_offered_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // Quest2 3479 names prerequisiteId 4106: Prerequisite 4106 holds one condition, type 1 (the
  // unit's level) compared with relation 5 (less) to 1, which no player passes
  // (`table_rows -- Quest2 3479` and `-- Prerequisite 4106`); the server refuses the accept
  // with code 12 (`quest.prerequisite_met`).
  assert offered(log: completed_after_the_first(quests: []), quest: 3479)
    == Error(quest_plan.Declined(3479, 12))
    as "3479 is not offered: its Prerequisite row never holds"
  assert offered(log: completed_after_the_first(quests: []), quest: 3480)
    == Ok(Nil)
    as "3480, its alternative with no prerequisite row, is offered"
}

pub fn a_collect_objective_with_a_source_plans_the_kill_or_the_use_and_one_without_stops_naming_its_class_test() -> Nil {
  // deadline: 5 s measured: an edited row over the fixture tables
  use <- owned_test.run(60_000)
  // Quest 3777's slot 2 (QuestObjective 4859, type 4, item 6998) has the reward pane 7534 of
  // Creature2 13120, after slots 0 and 1: the source is a kill of that creature.
  assert plan(
      frames: quest_plan_support.holding(quest: 3777, credits: [
        #(0, 1),
        #(1, 1),
      ]),
    )
    == Slay(3777, 2, [13_120])
    as "a collect objective with a reward pane is a kill of the pane's creature"
  // Quest 3089's slot 0 (QuestObjective 4030, type 4, item 5966) is linked by Creature2 9066
  // (questAnimStateId 3089, index 0): the source is a use of that creature.
  assert quest_plan_support.used_creature(
      action: plan(frames: quest_plan_support.holding(quest: 3089, credits: [])),
    )
    == Ok(#(3089, 0, 9066))
    as "a collect objective with a linked creature is a use of it"
  // With the link cleared, nothing names a source (no pane, no marker): the stop names the
  // class the coverage measure lists the objective under.
  fixture_tables.changed(
    table: "Creature2",
    id: 9066,
    with: [#("questAnimStateId", Integer(0))],
    body: fn(tables) {
      assert quest_plan.next(
          sources: quest_plan_support.sources_over(tables:),
          log: quest_plan_support.heard(
            frames: quest_plan_support.holding(quest: 3089, credits: []),
          ),
        )
        == Stop(NoCollectSource(3089, 0, "nothing names a source"))
        as "a collect objective with no source is a stop naming its class"
    },
  )
}

/// One type 32 slot no creature links, planned: the edits to the fixture, the objectives in the
/// counted set, the frames of the log, the action expected and, for a stop, a phrase its
/// words must hold.
type VirtualScene {
  VirtualScene(
    why: String,
    edits: List(#(String, Int, List(#(String, planted_table.Cell)))),
    counted: List(Int),
    frames: List(Frame),
    action: Action,
    phrase: String,
  )
}

pub fn an_unlinked_type_32_slot_in_the_counted_set_plans_a_kill_and_the_others_stop_naming_their_reason_test() -> Nil {
  // deadline: 5 s measured: edited rows over the fixture tables
  use <- owned_test.run(60_000)
  // Quest 3486's slot 1 (QuestObjective 4485, type 32, count 5) has the reward pane 4985 of
  // Creature2 11924 and 11925 (`table_rows -- TargetGroup 4985`), after slot 0 (4987), which
  // is done. The server counts a kill of either, so the plan is a kill of them; a slot the
  // server does not count is a stop that names why, in the words the coverage measure prints.
  let in_3486 = quest_plan_support.holding_at(quest: 3486, slot: 1, progress: 0)
  let base =
    VirtualScene(
      why: "a slot in the counted set is a kill of its pane's creatures",
      edits: [],
      counted: [4485],
      frames: in_3486,
      action: Slay(3486, 1, [11_924, 11_925]),
      phrase: "",
    )
  let stopped = fn(slot: Int, why: virtual_pane.Stop) {
    Stop(NoVirtualWay(3486, slot, why))
  }
  let scenes = [
    base,
    VirtualScene(
      ..base,
      why: "a slot the set leaves out, though its tables count it, has no creature of its pane that stands",
      counted: [],
      action: stopped(1, virtual_pane.NoPaneCreatureStands),
      phrase: "stored spawn row",
    ),
    VirtualScene(
      ..base,
      why: "a slot with no reward pane",
      edits: [
        #("QuestObjective", 4485, [
          #("targetGroupIdRewardPane", Integer(0)),
        ]),
      ],
      counted: [],
      action: stopped(1, virtual_pane.NoPane),
      phrase: "reward pane is not set",
    ),
    VirtualScene(
      ..base,
      why: "a slot whose pane is a type 9 test lists no creature",
      edits: [
        #("QuestObjective", 4485, [
          #("targetGroupIdRewardPane", Integer(959)),
        ]),
      ],
      counted: [],
      action: stopped(1, virtual_pane.PaneListsNoCreature),
      phrase: "lists no creature",
    ),
    VirtualScene(
      ..base,
      why: "a slot whose only listed creature that has a row is not one the server fights",
      edits: [#("Creature2", 11_925, [#("CreationTypeEnum", Integer(8))])],
      counted: [],
      action: stopped(1, virtual_pane.NotFought),
      phrase: "creation type 0",
    ),
    VirtualScene(
      ..base,
      why: "a slot a spell effect advances stays with the cast",
      edits: [
        #("Spell4Effects", 89_873, [
          #("dataBits00", Integer(3486)),
          #("dataBits01", Integer(1)),
        ]),
      ],
      counted: [],
      action: stopped(1, virtual_pane.NamedByCast),
      phrase: "spell effect",
    ),
    VirtualScene(
      why: "a slot whose quest holds another unlinked type 32 slot with no pane",
      edits: [
        #("QuestObjective", 16_574, [
          #("targetGroupIdRewardPane", Integer(4985)),
        ]),
        // Visible (the client's flags are 264, hidden), so it is a slot with no pane.
        #("QuestObjective", 18_168, [#("flags", Integer(256))]),
      ],
      counted: [],
      frames: quest_plan_support.holding_at(quest: 9161, slot: 1, progress: 0),
      action: Stop(NoVirtualWay(9161, 1, virtual_pane.QuestHasAStoppedSlot)),
      phrase: "another unlinked",
    ),
  ]
  list.each(scenes, fn(scene) {
    use tables <- fixture_tables.changes(edits: scene.edits)
    let action =
      quest_plan.next(
        sources: quest_plan_support.counting(
          sources: quest_plan_support.sources_over(tables:),
          panes: scene.counted,
        ),
        log: quest_plan_support.heard(frames: scene.frames),
      )
    assert action == scene.action as scene.why
    case action {
      Stop(reason) -> {
        assert string.contains(quest_plan.describe(reason:), scene.phrase)
          as { scene.why <> ": the stop's words name the reason" }
        Nil
      }
      _ -> Nil
    }
  })
}

/// A checklist objective of a quest of the client's tables: the quest, the slot it holds the
/// objective at, the quest's slot count, and the objective.
type Checklist {
  Checklist(
    quest_id: Int,
    slot: Int,
    slots: Int,
    objective: quest_row.Objective,
  )
}

/// Each objective of a quest of the tables whose kind `keep` accepts, once for each slot that
/// holds it, in quest then slot order.
fn checklist_slots(
  tables tables: table_store.Tables,
  keep keep: fn(objective_kind.Kind) -> Bool,
) -> List(Checklist) {
  quest2.all(tables)
  |> list.flat_map(fn(row) {
    let quest_id = { quest2.id(row) }.value
    case quest_row.quest_of(tables:, id: quest_id) {
      Ok(quest) ->
        list.index_map(quest.objectives, fn(objective, slot) {
          Checklist(
            quest_id:,
            slot:,
            slots: list.length(quest.objectives),
            objective:,
          )
        })
      Error(..) -> []
    }
  })
  |> list.filter(fn(found) { keep(found.objective.kind) })
}

/// Each type 14 objective that a quest of the tables holds.
fn type_14_slots(tables tables: table_store.Tables) -> List(Checklist) {
  checklist_slots(tables:, keep: fn(kind) {
    case kind {
      objective_kind.ChecklistUse(..) -> True
      _ -> False
    }
  })
}

/// Each type 10 objective that names a TargetGroup and that a quest of the tables holds.
fn type_10_group_slots(tables tables: table_store.Tables) -> List(Checklist) {
  checklist_slots(tables:, keep: fn(kind) {
    case kind {
      objective_kind.ServerGroupChecklist(..) -> True
      _ -> False
    }
  })
}

/// What a checklist objective's rows make of it.
type Worked {
  /// The server counts a visit (`is_place_counted`).
  Visits
  /// The server counts a press of a unit of these creatures, each of which has an activate
  /// column whose prerequisite is none, or passes for a player under no cast to a spell with
  /// an Activate effect.
  Presses(creatures: List(Int))
  /// No creature of the group can be pressed, for this reason.
  Stops(class: ChecklistClass)
  /// An action the rows give no reason for.
  Other
}

/// The server's verdict on the column's prerequisite for a player under no cast and holding no
/// state (`prerequisite.bare_subject`), the check `activate.pick` makes of a column: a column
/// with no prerequisite passes.
fn verdict_for_no_cast(
  tables tables: table_store.Tables,
  column column: activate.Column,
) -> prerequisite.Verdict {
  activate.column_verdict(
    column:,
    check: activate.checker(
      activations: activate.activations(tables:),
      subject: under_no_cast(),
    ),
  )
}

/// A player under no cast: it holds no effect (Prerequisite type 102), and the check is told
/// nothing else of it.
fn under_no_cast() -> prerequisite.Subject {
  prerequisite.Subject(..prerequisite.bare_subject(), effects_held: Some([]))
}

/// Whether a Spell4Effects row of the spell has effect type 7, Activate, read from the table
/// and not from the activate plans.
fn holds_an_activate_effect(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Bool {
  list.any(spell4_effects.all(tables), fn(effect) {
    effect.spell_id == spell4_id && effect.effect_type == 7
  })
}

/// What the client's rows make of the objective, worked out from its group's creatures and
/// their activate columns (`activate.creature_of`) without the planner: a visit when the
/// server's own predicate says so, else a press of each listed creature whose first column
/// with a spell that the check of its prerequisite does not fail for a player under no cast
/// has no prerequisite, or a prerequisite that passes and a spell with an Activate effect,
/// else a stop naming why none does.
fn worked_out(
  tables tables: table_store.Tables,
  objective objective: quest_row.Objective,
) -> Worked {
  let assert Ok(row) =
    quest_objective.get(tables:, id: QuestObjectiveId(objective.objective_id))
    as "the objective's row is in the tables"
  let assert Ok(target_group_id) =
    objective_kind.used_checklist_group(objective.kind)
    as "the objective is a checklist of a group's units, of type 10 or 14"
  use <- bool.guard(
    place_count.is_place_counted(tables:, objective: row),
    Visits,
  )
  // The two goals of the crashed ships' circuits also count units of their reward panes
  // (TargetGroups 7459 and 7751), which their own conditions name; the group's one creature,
  // 37853, names the Dominion quest alone.
  let listed = case objective.objective_id {
    13_965 -> [37_853, 39_974, 39_975, 39_976, 39_977, 39_978]
    14_622 -> [50_603, 50_604, 50_605, 50_606, 50_607, 50_601]
    _ -> target_group.listed_creatures(tables:, group: target_group_id.value)
  }
  let rows =
    list.filter_map(listed, fn(creature) {
      creature2.get(tables:, id: Creature2Id(creature))
      |> result.map(fn(row) { #(creature, row) })
    })
  let columns = fn(row) { activate.creature_of(row).columns }
  let ways =
    list.filter_map(rows, fn(found) {
      let taken =
        list.find(columns(found.1), fn(column) {
          column.spell4_id != 0
          && verdict_for_no_cast(tables:, column:) != prerequisite.Fails
        })
      case taken {
        Ok(column) -> {
          let is_a_step =
            column.prerequisite_id == 0
            || holds_an_activate_effect(tables:, spell4_id: column.spell4_id)
          case verdict_for_no_cast(tables:, column:) {
            prerequisite.Passes if is_a_step -> Ok(found.0)
            prerequisite.Passes
            | prerequisite.Fails
            | prerequisite.NotRead(..) -> Error(Nil)
          }
        }
        Error(Nil) -> Error(Nil)
      }
    })
  let has_a_gated_spell =
    list.any(rows, fn(found) {
      list.any(columns(found.1), fn(column) {
        column.spell4_id != 0 && column.prerequisite_id != 0
      })
    })
  let has_a_link =
    list.any(rows, fn(found) { objective_link.has_link(row: found.1) })
  case ways, listed {
    [_, ..], _ -> Presses(ways)
    [], [] -> Stops(NoCreatureInGroup)
    [], [_, ..] if has_a_gated_spell -> Stops(GatedByPrerequisite)
    [], [_, ..] if has_a_link -> Stops(LinkOnly)
    [], [_, ..] -> Stops(NeverOffered)
  }
}

/// What the planner plans for the objective with nothing credited, in the terms of `Worked`.
fn planned_as(
  tables tables: table_store.Tables,
  found found: Checklist,
) -> Worked {
  let action =
    quest_plan.checklist_action(
      tables:,
      subject: quest_plan.holding_no_effect(),
      quest_id: found.quest_id,
      slot: found.slot,
      objective: found.objective,
      stored: 0,
    )
  case action {
    Visit(..) -> Visits
    PressOneOf(ways:, ..) -> Presses(list.map(ways, fn(way) { way.creature }))
    Stop(NoChecklistWay(class:, ..)) -> Stops(class)
    _ -> Other
  }
}

pub fn every_type_14_objective_of_the_tables_is_a_visit_a_press_or_a_named_stop_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Over the client's whole tables, each type 14 objective that a quest holds is planned as
  // the rows say (`worked_out`), and the split is the one measured at 418 objectives: 7
  // visits (quests 6279, 6512, 9056, 9073, 9537, 10520 and 10523, each at slot 0), 371
  // presses and 40 stops (never offered 14, no creature in the group 12, link only 2, gated
  // by a prerequisite 12: quest 4760 is one, whose only passing column casts the "Fail"
  // spells). A difference lists its quest, slot and both plans.
  let tables = client_tables.shared()
  let slots = type_14_slots(tables:)
  assert list.length(slots) == 418
    as "the tables hold 418 type 14 objectives in a quest"
  let planned =
    list.map(slots, fn(found) { #(found, planned_as(tables:, found:)) })
  let differing =
    list.filter_map(planned, fn(pair) {
      let expected = worked_out(tables:, objective: { pair.0 }.objective)
      case pair.1 == expected {
        True -> Error(Nil)
        False -> Ok(#({ pair.0 }.quest_id, { pair.0 }.slot, pair.1, expected))
      }
    })
  assert differing == []
    as {
      "the objectives planned other than the rows say, as quest, slot, planned and expected: "
      <> string.inspect(differing)
    }
  let of_plan = fn(wanted) {
    list.filter(planned, fn(pair) { pair.1 == wanted })
    |> list.map(fn(pair) { { pair.0 }.quest_id })
  }
  assert of_plan(Visits) == [6279, 6512, 9056, 9073, 9537, 10_520, 10_523]
    as "the visits are the place-counted objectives, all at slot 0"
  assert list.all(planned, fn(pair) { { pair.0 }.slot == 0 || pair.1 != Visits })
    as "a visit is the objective of slot 0"
  let presses =
    list.filter(planned, fn(pair) {
      case pair.1 {
        Presses(..) -> True
        Visits | Stops(..) | Other -> False
      }
    })
  assert list.length(presses) == 371
  let stops = fn(class) {
    list.length(list.filter(planned, fn(pair) { pair.1 == Stops(class) }))
  }
  assert #(
      stops(NeverOffered),
      stops(NoCreatureInGroup),
      stops(LinkOnly),
      stops(GatedByPrerequisite),
    )
    == #(14, 12, 2, 12)
}

/// Whether the server counts a use of a unit of the creature for the objective at the slot
/// of a quest that is accepted with nothing counted and every other slot done
/// (`objective.use_targets`, the rule the server's cast of a use asks).
fn the_server_counts_a_use(
  tables tables: table_store.Tables,
  found found: Checklist,
  creature creature: Int,
) -> Bool {
  let unit = quest_plan_support.unit_of(tables:, creature:)
  let all_done = int.bitwise_shift_left(1, found.slots) - 1
  let assert Ok(log) =
    quest_log.from_rows(
      rows: [
        quest_support.active(
          quest_id: found.quest_id,
          state: 1,
          placeholder: 0,
          tracked: False,
          done_mask: int.bitwise_exclusive_or(
            all_done,
            int.bitwise_shift_left(1, found.slot),
          ),
          progress: list.repeat(0, found.slots),
        ),
      ],
      tables:,
    )
    as "the rows are ones the client takes"
  objective.use_targets(
    view: quest_log.view(log:),
    tables:,
    scripts: objective.no_rows(),
  )(unit, 0, quest_support.unit_ref(unit_id: 1))
}

pub fn a_press_the_planner_plans_for_a_checklist_is_a_use_the_server_counts_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // The planner and the server's counting must agree on what a checklist counts: a stalled
  // press is a press the server does not count. Over the client's whole tables, each way of
  // each press is a creature whose use an open objective of its slot counts while its bit
  // is clear, and each visit is an objective `is_place_counted` accepts.
  let tables = client_tables.shared()
  let planned =
    list.map(type_14_slots(tables:), fn(found) {
      #(
        found,
        quest_plan.checklist_action(
          tables:,
          subject: quest_plan.holding_no_effect(),
          quest_id: found.quest_id,
          slot: found.slot,
          objective: found.objective,
          stored: 0,
        ),
      )
    })
  let presses =
    list.filter_map(planned, fn(pair) {
      case pair.1 {
        PressOneOf(ways:, ..) -> Ok(#(pair.0, ways))
        _ -> Error(Nil)
      }
    })
  assert list.length(presses) == 371 as "371 objectives are planned as a press"
  let visits =
    list.filter(planned, fn(pair) {
      case pair.1 {
        Visit(..) -> True
        _ -> False
      }
    })
  assert list.length(visits) == 7 as "7 objectives are planned as a visit"
  let uncounted_ways =
    list.flat_map(presses, fn(press) {
      let #(found, ways) = press
      list.filter_map(ways, fn(way) {
        case the_server_counts_a_use(tables:, found:, creature: way.creature) {
          True -> Error(Nil)
          False -> Ok(#(found.quest_id, found.slot, way.creature))
        }
      })
    })
  assert uncounted_ways == []
    as {
      "the ways whose use the server does not count, as quest, slot and creature: "
      <> string.inspect(uncounted_ways)
    }
  let uncounted_visits =
    list.filter_map(visits, fn(pair) {
      let assert Ok(row) =
        quest_objective.get(
          tables:,
          id: QuestObjectiveId({ pair.0 }.objective.objective_id),
        )
        as "the objective's row is in the tables"
      case place_count.is_place_counted(tables:, objective: row) {
        True -> Error(Nil)
        False -> Ok({ pair.0 }.quest_id)
      }
    })
  assert uncounted_visits == []
    as "each visit is an objective the server counts a visit for"
}

pub fn a_type_10_group_objective_is_planned_as_a_press_of_the_cannon_at_the_cast_time_of_the_column_the_server_picks_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables with the group's row set
  use <- owned_test.run(60_000)
  // Quest 3487 slot 0 is QuestObjective 4489 (type 10, count 4) over TargetGroup 1322, the
  // one creature Creature2 11251 (the client's row, which the fixture holds). The creature's spell4IdActivate00 is Spell4 56641 (castTime 0),
  // gated by Prerequisite 23269 (`prerequisiteTypeId0` 15, comparison 2, value 56662: the
  // player is under no live cast of 56662), which passes for a player under no cast;
  // spell4IdActivate01 is Spell4 56661 (castTime 4000), picked only under a live cast of 56662
  // (`table_rows -- Creature2 11251`, `-- Prerequisite 23269`, `-- Spell4 56641`).
  use tables <- quest_support.with_group(
    group: 1322,
    creature: 11_251,
    edits: [],
  )
  list.each([0, 0b0011], fn(bits) {
    let action =
      quest_plan.next(
        sources: quest_plan_support.sources_over(tables:),
        log: quest_plan_support.heard(frames: quest_plan_support.holding_at(
          quest: 3487,
          slot: 0,
          progress: bits,
        )),
      )
    assert action == PressOneOf(3487, 0, [Way(creature: 11_251, cast_ms: 0)])
      as {
        "the cannon is pressed with the bits "
        <> int.to_string(bits)
        <> " set, at the cast time of its first column"
      }
  })
}

pub fn a_cannon_is_pressed_with_the_spell_of_a_player_under_no_effect_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 24298, the cannon of quest 5604 slot 0 (QuestObjective 8268, type 14,
  // TargetGroup 2546): spell4IdActivate00 is Spell4 56651, gated by Prerequisite 23266 (the
  // player holds the effect of a failed try, type 102), and spell4IdActivate01 is Spell4 30697
  // with no prerequisite. Its activateSpellCastTime is 0 and both spells cast for 4000 ms, so
  // 30697's row is edited to 3000 to tell which spell the press is.
  use tables <- fixture_tables.changed(table: "Spell4", id: 30_697, with: [
    #("castTime", Integer(3000)),
  ])
  assert quest_plan.way_of(
      tables:,
      creature: 24_298,
      subject: quest_plan.holding_no_effect(),
    )
    == Ok(Way(creature: 24_298, cast_ms: 3000))
  assert quest_plan_support.plan_at(
      sources: quest_plan_support.sources_over(tables:),
      quest: 5604,
      slot: 0,
    )
    == PressOneOf(5604, 0, [Way(creature: 24_298, cast_ms: 3000)])
}

pub fn only_a_press_its_row_forbids_in_a_fight_needs_a_calm_player_test() -> Nil {
  use <- owned_test.run(60_000)
  // The cannon's Spell4 30697 has the caster conditions 7 (mask 227, value 0): bit 1 tests the
  // fight. The mine 24251 (42303) and the tank 24255 (35719) have 1 (mask 225), which does
  // not, and Creature2 73464 has no activate spell.
  let tables = fixture_tables.shared()
  use #(creature, needs) <- list.each([
    #(24_298, True),
    #(24_251, False),
    #(24_255, False),
    #(73_464, False),
  ])
  assert quest_plan.activation_needs_calm_caster(
      tables:,
      creature:,
      subject: under_no_cast(),
    )
    == needs
    as int.to_string(creature)
}

pub fn a_kill_goal_of_a_friendly_creature_with_a_press_is_that_press_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 5583 slot 0 (QuestObjective 8231, type 8, TargetGroup 3737: Creature2 24255 and
  // 24452, the tanks, faction 219, each with the activate spell 35719, activateSpellCastTime
  // 1000). Faction 219 is Friendly to both player factions (Faction2Relationship 726 and 944,
  // level 10), and the client refuses an attack on a Friendly unit. Quest 10518 slot 0 is the
  // kill of Creature2 73464, which the Exile may attack. A unit of each creature stands in
  // the landing world with its row's faction.
  let standing = fn(sources, tables, creatures) {
    quest_plan_support.with_units(
      sources:,
      units: list.map(creatures, fn(creature) {
        quest_plan_support.unit_of(tables:, creature:)
      }),
    )
  }
  let tanks = fn(tables) {
    quest_plan_support.plan_at(
      sources: standing(
        quest_plan_support.dominion_zone_sources_over(
          tables:,
          spawned: set.new(),
        ),
        tables,
        [24_255, 24_452],
      ),
      quest: 5583,
      slot: 0,
    )
  }
  assert tanks(fixture_tables.shared())
    == PressOneOf(5583, 0, [Way(24_255, 1000), Way(24_452, 1000)])
    as "a friendly creature with a press is pressed"
  assert quest_plan_support.plan_at(
      sources: standing(
        quest_plan_support.zone_sources_over(
          tables: fixture_tables.shared(),
          spawned: set.new(),
        ),
        fixture_tables.shared(),
        [73_464],
      ),
      quest: 10_518,
      slot: 0,
    )
    == Slay(10_518, 0, [73_464])
    as "a creature the bot may attack is fought"
  fixture_tables.changes(
    edits: [
      #("Creature2", 24_255, [#("spell4IdActivate00", Integer(0))]),
      #("Creature2", 24_452, [#("spell4IdActivate00", Integer(0))]),
    ],
    body: fn(tables) {
      let assert Stop(NoChecklistWay(quest_id: 5583, slot: 0, ..)) =
        tanks(tables)
        as "a friendly creature with no press is a stop: it is neither fought nor pressed"
      Nil
    },
  )
}

pub fn every_type_10_objective_that_names_a_group_is_a_press_or_a_named_stop_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Over the client's whole tables, each type 10 objective whose data is not 0 that a quest
  // holds (15 objectives of 14 quests: 4489, 6989, 7038, 9820, 10392, 15858, 16257, 16300,
  // 16337, 16438, 16476, 17898, 18020, 18021 and 19132, from `table_rows -- QuestObjective
  // type=10`) is planned as the rows say (`worked_out`). The server counts no visit for
  // one, so none is a visit. A difference lists its quest, slot and both plans.
  let tables = client_tables.shared()
  let slots = type_10_group_slots(tables:)
  assert list.length(slots) == 15
    as "the tables hold 15 type 10 objectives with a group in a quest"
  let planned =
    list.map(slots, fn(found) { #(found, planned_as(tables:, found:)) })
  let differing =
    list.filter_map(planned, fn(pair) {
      let expected = worked_out(tables:, objective: { pair.0 }.objective)
      case pair.1 == expected {
        True -> Error(Nil)
        False -> Ok(#({ pair.0 }.quest_id, { pair.0 }.slot, pair.1, expected))
      }
    })
  assert differing == []
    as {
      "the objectives planned other than the rows say, as quest, slot, planned and expected: "
      <> string.inspect(differing)
    }
  assert list.all(planned, fn(pair) { pair.1 != Visits && pair.1 != Other })
    as "a type 10 objective is a press or a named stop, never a visit"
  let cannon = list.find(planned, fn(pair) { { pair.0 }.quest_id == 3487 })
  assert cannon |> result.map(fn(pair) { pair.1 }) == Ok(Presses([11_251]))
    as "quest 3487's objective is a press of Creature2 11251"
}

pub fn the_bot_takes_the_column_the_server_picks_for_a_player_holding_no_cast_and_counts_each_press_it_cannot_judge_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Over every Creature2 that a plan of the client's whole tables presses (a `Press`, or a
  // way of a `PressOneOf`, of any slot's first action), the spell of the bot's column is the
  // one `activate.pick` gives for the same subject (a player under no cast, holding no
  // state), unless the pick is `Unread`: a column's prerequisite the check cannot judge,
  // which the bot's column does not skip (it skips a column only when its check fails) and
  // which a way of a checklist press refuses. Those creatures are counted.
  let tables = client_tables.shared()
  let sources = quest_plan_support.sources_over(tables:)
  let activations = activate.activations(tables:)
  let check = activate.checker(activations:, subject: under_no_cast())
  let pick_of = fn(creature: Int) {
    let assert Ok(row) = creature2.get(tables:, id: Creature2Id(creature))
      as "a creature a plan presses is a row of the tables"
    activate.pick(
      creature: activate.creature_of(row:),
      default_spell: activations.default_spell,
      check:,
    )
  }
  assert quest_plan.first_column_of(tables:, creature: 11_251)
    |> result.map(fn(found) { { found.1 }.spell4_id })
    == Ok(56_641)
    as "the cannon's column is its first: its prerequisite passes for a player under no live cast of Spell4 56662"
  assert pick_of(11_251) == activate.Picked(spell4_id: 56_641)
  let pressed =
    quest2.all(tables)
    |> list.flat_map(fn(row) {
      let quest_id = { quest2.id(row) }.value
      case quest_row.quest_of(tables:, id: quest_id) {
        Ok(quest) ->
          list.index_map(quest.objectives, fn(objective, slot) {
            quest_plan.slot_action(
              sources:,
              quest_id:,
              slot:,
              objective:,
              stored: 0,
            )
          })
        Error(..) -> []
      }
    })
    |> list.flat_map(fn(action) {
      case action {
        Press(creature:, ..) -> [creature]
        PressOneOf(ways:, ..) -> list.map(ways, fn(way) { way.creature })
        _ -> []
      }
    })
    |> list.unique
  assert list.contains(pressed, 11_251)
    as "the cannon is among the creatures the plans press"
  let differing =
    list.filter_map(pressed, fn(creature) {
      let column =
        quest_plan.first_column_of(tables:, creature:)
        |> result.map(fn(found) { { found.1 }.spell4_id })
      case pick_of(creature), column {
        activate.Unread(..), _ -> Error(Nil)
        activate.Picked(spell4_id:), Ok(taken) if spell4_id == taken ->
          Error(Nil)
        picked, _ -> Ok(#(creature, picked, column))
      }
    })
  assert differing == []
    as {
      "the creatures whose bot column is not the pick, as creature, pick and column: "
      <> string.inspect(differing)
    }
  let unread =
    list.filter(pressed, fn(creature) {
      case pick_of(creature) {
        activate.Unread(..) -> True
        _ -> False
      }
    })
  assert list.length(unread) == 52
    as { "the creatures whose pick is Unread: " <> string.inspect(unread) }
}

// The quests the bot takes by who stands to receive them. The client gives a unit the turn-in
// of a quest held Achieved (state 2), or of one with Quest2 flags bit 0 whose `CanAcceptQuest`
// passes with the mask 0xffffdfff (`QuestGivesReceiverResponse`, 0x140553030); an accepted
// quest fails that check (check 2), so accepting such a quest hides its own receiver.

/// The log of a Dominion bot after its landing at Levian Bay: it departed from 10530 and
/// completed it and these quests, and its wait for the next grant is out.
fn dominion_after_the_landing(
  completed completed: List(Int),
) -> quest_plan.Log {
  quest_plan_support.heard(frames: [
    quest_plan_support.told(quest: 10_521, state: 3),
    quest_plan_support.told(quest: 10_530, state: 2),
  ])
  |> quest_plan.sent(action: Depart(10_530, 0, 74_773, 0))
  |> quest_plan.hear(frames: [quest_plan_support.entered_world()])
  |> quest_plan.hear(
    frames: list.map([10_530, ..completed], fn(quest) {
      quest_plan_support.told(quest:, state: 3)
    }),
  )
  |> after_quiet_reads(
    action: AwaitUpdate(Grant),
    reads: quest_plan.awaiting_reads + 1,
  )
}

/// The Quest2 row of the tables.
fn row_of(
  tables tables: table_store.Tables,
  quest quest: Int,
) -> quest2.Quest2 {
  let assert Ok(row) = quest2.get(tables:, id: Quest2Id(quest))
    as "the tables hold the quest"
  row
}

pub fn a_quest_that_completes_without_being_taken_is_turned_in_at_its_receiver_not_accepted_test() -> Nil {
  // deadline: 10 s measured: the planner over the fixture tables and an edited row
  use <- owned_test.run(60_000)
  // Quest2 8967 holds flags 1, no objective and no prerequisite; Creature2 51101 gives it and
  // receives it (`table_rows -- Quest2 8967`, `Creature2 51101`). With that creature the only
  // one standing, it is the quest the Dominion bot is offered after its landing.
  let tables = fixture_tables.shared()
  let standing =
    quest_plan_support.dominion_zone_sources_over(
      tables:,
      spawned: set.from_list([51_101]),
    )
  assert quest_plan.next(
      sources: standing,
      log: dominion_after_the_landing(completed: []),
    )
    == TurnIn(8967, [51_101])
    as "past the landing 8967 is turned in at Creature2 51101, never accepted"
  // Before the landing: Quest2 3712 (flags 1, level 3, Creature2 12677 gives and receives it)
  // names no prerequisite quest, which a plan before the landing needs, so its row is edited
  // to name 10513 and to sit at level 0, the lowest of the quests 10513 opens.
  fixture_tables.changed(
    table: "Quest2",
    id: 3712,
    with: [#("preq_quest0", Integer(10_513)), #("preq_level", Integer(0))],
    body: fn(tables) {
      assert quest_plan.next(
          sources: quest_plan_support.sources_over(tables:),
          log: history(quests: [10_513]),
        )
        == TurnIn(3712, [12_677])
        as "before the landing 3712 is turned in at Creature2 12677, never accepted"
    },
  )
}

pub fn a_flagged_quest_with_an_objective_is_turned_in_without_reading_its_slots_test() -> Nil {
  // deadline: 10 s measured: two edited rows over the fixture tables
  use <- owned_test.run(60_000)
  // No flagged row of the fixture holds an objective, so Quest2 3712 (flags 1) is given
  // QuestObjective 4770 as its slot 0, edited to type 11 (cast a spell), a kind the plan has
  // no action for. The client reads the state and the flags only (0x140553030), so the quest
  // is turned in; with the flag clear the same slot is the stop the plan names.
  let edited = fn(flags, body) {
    fixture_tables.changes(
      edits: [
        #("QuestObjective", 4770, [#("type", Integer(11))]),
        #("Quest2", 3712, [
          #("objective0", Integer(4770)),
          #("flags", Integer(flags)),
        ]),
      ],
      body: fn(tables) {
        body(quest_plan.taking(
          sources: quest_plan_support.sources_over(tables:),
          log: quest_plan_support.heard(frames: []),
          row: row_of(tables:, quest: 3712),
        ))
      },
    )
  }
  assert edited(1, fn(action) { action }) == TurnIn(3712, [12_677])
    as "a flagged quest is turned in whatever its slots are"
  assert edited(0, fn(action) { action })
    == Stop(UnhandledObjective(3712, 0, 11))
    as "the same quest with the flag clear is a stop at the slot"
}

pub fn a_flagged_quest_no_creature_receives_is_set_aside_naming_why_test() -> Nil {
  // deadline: 10 s measured: the planner over the fixture tables and an edited row
  use <- owned_test.run(60_000)
  // Quest2 3721 holds flags 1 and no creature of Creature2 gives or receives it
  // (`table_rows -- Quest2 3721`): the client offers its turn-in at a creature or through the
  // communicator, and the bot has neither.
  let tables = fixture_tables.shared()
  assert quest_plan.taking(
      sources: quest_plan_support.zone_sources_over(
        tables:,
        spawned: quest_plan_support.everyone_spawned(tables:),
      ),
      log: departed_from_10528(),
      row: row_of(tables:, quest: 3721),
    )
    == Stop(NoReceiver(3721))
    as "a flagged quest with no receiver is a stop, not an accept"
  assert quest_plan.describe(reason: NoReceiver(3721))
    == "quest 3721 completes without being taken and no creature receives it"
  // Past the landing that stop sets the quest aside: Creature2 12677 gives 3712, whose row is
  // flagged, and the cell of 12677 that names 3712 as a quest it receives is emptied.
  fixture_tables.changed(
    table: "Creature2",
    id: 12_677,
    with: [#("questIdReceive00", Integer(0))],
    body: fn(tables) {
      let sources =
        quest_plan_support.zone_sources_over(
          tables:,
          spawned: set.from_list([12_677]),
        )
      assert quest_plan.next(sources:, log: engineer_after_3480())
        == Pass(
          3712,
          None,
          aside_kind.NoReceiver,
          "quest 3712 completes without being taken and no creature receives it",
        )
        as "the quest is passed over with the words of its stop"
    },
  )
}

pub fn a_quest_with_no_such_flag_and_no_receiver_standing_is_still_set_aside_test() -> Nil {
  // deadline: 10 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 5868 is given by Creature2 26025, which stands, and received by 26072, 26199, 26200
  // and 30240, none of which has a spawn row (`table_rows -- Creature2 26025 26072`); 5857 and
  // 5867, the other quests 26025 gives, are completed.
  let tables = fixture_tables.shared()
  let sources =
    quest_plan_support.dominion_zone_sources_over(
      tables:,
      spawned: set.from_list([26_025]),
    )
  let log = dominion_after_the_landing(completed: [5857, 5867])
  assert quest_plan.next(sources:, log:)
    == Pass(
      5868,
      None,
      aside_kind.NoSpawnRow,
      "no spawn row of Creature2 26072 or 26199 or 26200 or 30240",
    )
    as "a quest no one stands to receive is set aside, not accepted"
}

pub fn a_quest_with_one_receiver_standing_among_several_is_taken_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 5868 is received by 26072, 26199, 26200 and 30240; one with a spawn row is enough.
  let tables = fixture_tables.shared()
  let sources =
    quest_plan_support.dominion_zone_sources_over(
      tables:,
      spawned: set.from_list([26_025, 26_199]),
    )
  let assert Accept(quest_id: 5868, givers: [26_025], ..) =
    quest_plan.taking(
      sources:,
      log: dominion_after_the_landing(completed: [5857, 5867]),
      row: row_of(tables:, quest: 5868),
    )
    as "a quest with one of its receivers standing is accepted at its giver"
  Nil
}

pub fn a_quest_with_no_creature_receiver_that_is_not_flagged_is_taken_as_before_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 9113 holds flags 0, a creature that gives it (53533) and no creature that receives
  // it (`table_rows -- Quest2 9113`). Only a quest held Achieved is offered a turn-in by the
  // client when its flag bit 0 is clear (0x140553030), so it is taken first, and the server
  // completes or the communicator turns it in. Quest 9127 was a second example only while the
  // fixture lacked Creature2 24187, which receives it (questIdReceive11).
  let tables = fixture_tables.shared()
  let sources =
    quest_plan_support.zone_sources_over(
      tables:,
      spawned: quest_plan_support.everyone_spawned(tables:),
    )
  list.each([9113], fn(quest) {
    assert creature2.all(tables)
      |> list.filter(fn(row) {
        list.contains(creature_quest.received_quest_ids(row), quest)
      })
      == []
      as "no creature receives the quest"
    let assert Accept(quest_id: taken, ..) =
      quest_plan.taking(
        sources:,
        log: departed_from_10528(),
        row: row_of(tables:, quest:),
      )
      as "a quest with no receiver and no flag is accepted"
    assert taken == quest
  })
}

pub fn after_a_set_aside_the_next_candidate_by_level_then_id_is_taken_test() -> Nil {
  // deadline: 10 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // With Creature2 26025 and 51101 standing and 5857 and 5867 completed, the Dominion bot is
  // offered 5868 (level 1) and 8967 (level 1, the higher id): 5868 is set aside, as no
  // receiver of it stands, and the plan takes 8967 without offering 5868 again.
  let tables = fixture_tables.shared()
  let sources =
    quest_plan_support.dominion_zone_sources_over(
      tables:,
      spawned: set.from_list([26_025, 51_101]),
    )
  let #(passed, action) =
    after_the_passes(
      sources:,
      log: dominion_after_the_landing(completed: [5857, 5867]),
      budget: 10,
    )
  assert list.map(passed, fn(aside) { aside.quest_id }) == [5868]
    as "5868 is the one quest set aside, once"
  assert action == TurnIn(8967, [51_101])
    as "the next candidate by level, then id, is taken"
}

pub fn before_the_landing_the_receiver_check_is_not_made_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // `Family.spawned` holds the creatures of the landing world, so before the departure (the
  // bot stands in the tutorial's world) it says nothing of a receiver: Quest2 5868, whose
  // receivers have no spawn, is accepted until the landing, and set aside after it.
  let tables = fixture_tables.shared()
  let sources =
    quest_plan_support.dominion_zone_sources_over(
      tables:,
      spawned: set.from_list([26_025]),
    )
  let row = row_of(tables:, quest: 5868)
  let assert Accept(quest_id: 5868, ..) =
    quest_plan.taking(sources:, log: quest_plan_support.heard(frames: []), row:)
    as "before the departure the quest is accepted"
  assert quest_plan.taking(
      sources:,
      log: dominion_after_the_landing(completed: []),
      row:,
    )
    == Stop(NoReceiverStands(5868, [26_072, 26_199, 26_200, 30_240]))
    as "after the landing the same quest is a stop"
}

pub fn no_quest_with_the_flag_in_the_fixture_is_ever_accepted_test() -> Nil {
  // deadline: 10 s measured: the planner over every row of the fixture's Quest2
  use <- owned_test.run(60_000)
  // Every Quest2 row of the fixture with flags bit 0, with every creature standing and no
  // log entry of the quest: the plan turns it in at the creatures that receive it
  // (Creature2 `questIdReceive`), and a quest no creature receives (3721) is a named stop.
  let tables = fixture_tables.shared()
  let sources =
    quest_plan_support.zone_sources_over(
      tables:,
      spawned: quest_plan_support.everyone_spawned(tables:),
    )
  let flagged =
    list.filter(quest2.all(tables), fn(row) {
      int.bitwise_and(row.flags, 1) != 0
    })
  assert list.length(flagged) > 1 as "the fixture holds flagged quests"
  let without_receiver =
    list.filter_map(flagged, fn(row) {
      let receivers =
        creature2.all(tables)
        |> list.filter(fn(creature) {
          list.contains(creature_quest.received_quest_ids(creature), row.id)
        })
        |> list.map(fn(creature) { { creature2.id(creature) }.value })
      let action = quest_plan.taking(sources:, log: departed_from_10528(), row:)
      case receivers {
        [] -> {
          assert action == Stop(NoReceiver(row.id))
            as {
              "quest "
              <> int.to_string(row.id)
              <> " has no receiver and is a named stop"
            }
          Ok(row.id)
        }
        [_, ..] -> {
          assert action == TurnIn(row.id, receivers)
            as {
              "quest "
              <> int.to_string(row.id)
              <> " is turned in at its receivers"
            }
          Error(Nil)
        }
      }
    })
  assert without_receiver == [3721, 3724, 3725]
    as "3721, 3724 and 3725 are the flagged quests of the fixture no creature receives"
  // The client offers the turn-in in a receiver's own dialog (0x140553030, a unit dialog), so
  // past the landing a flagged quest none of whose receivers stands is a stop too: Quest2 3712
  // (flags 1) has the one receiver Creature2 12677.
  assert quest_plan.taking(
      sources: quest_plan_support.zone_sources_over(tables:, spawned: set.new()),
      log: departed_from_10528(),
      row: row_of(tables:, quest: 3712),
    )
    == Stop(NoReceiverStands(3712, [12_677]))
    as "a flagged quest with no receiver standing is a stop, not a turn-in"
}

pub fn a_passed_reason_gives_the_aside_kind_of_its_variant_test() -> Nil {
  use <- owned_test.run(5000)
  // Past the landing a reason that names a quest becomes the pass that sets it aside, with the
  // kind its variant names: the kind says what the quest lacked, one kind for each variant of
  // what the plan stops on, except that a receiver with no spawn row and a creature with no
  // spawn row are one kind (`NoSpawnRow`), as the bot's own stop of a creature with none is.
  // A reason that names no quest stays the stop that ends the plan.
  let pass = fn(quest_id, slot, kind, reason) {
    Pass(quest_id:, slot:, kind:, reason: quest_plan.describe(reason:))
  }
  let cases = [
    #(
      NoGiver(3667),
      pass(3667, None, aside_kind.NoGiver, NoGiver(3667)),
      "a quest no creature gives",
    ),
    #(
      UnhandledObjective(5626, 0, 11),
      pass(
        5626,
        Some(0),
        aside_kind.UnhandledObjective,
        UnhandledObjective(5626, 0, 11),
      ),
      "a slot of a type with no action",
    ),
    #(
      NoCollectSource(3500, 1, "no source"),
      pass(
        3500,
        Some(1),
        aside_kind.NoCollectSource,
        NoCollectSource(3500, 1, "no source"),
      ),
      "a collect slot with no source",
    ),
    #(
      NoChecklistWay(3673, 0, NoCreatureInGroup),
      pass(
        3673,
        Some(0),
        aside_kind.NoChecklistWay,
        NoChecklistWay(3673, 0, NoCreatureInGroup),
      ),
      "a checklist slot whose group lists no creature",
    ),
    #(
      NoVirtualWay(3741, 0, virtual_pane.NotFought),
      pass(
        3741,
        Some(0),
        aside_kind.NoVirtualWay,
        NoVirtualWay(3741, 0, virtual_pane.NotFought),
      ),
      "a type 32 slot no creature links",
    ),
    #(
      quest_plan.HeldObjective(5001, 2),
      pass(
        5001,
        Some(2),
        aside_kind.HeldObjective,
        quest_plan.HeldObjective(5001, 2),
      ),
      "a slot the server holds open",
    ),
    #(
      NoToolUnit(5002, 1),
      pass(5002, Some(1), aside_kind.NoToolUnit, NoToolUnit(5002, 1)),
      "a tool slot with no unit to aim at",
    ),
    #(
      quest_plan.UnknownQuest(5003),
      pass(5003, None, aside_kind.UnknownQuest, quest_plan.UnknownQuest(5003)),
      "a quest the tables hold no row of",
    ),
    #(
      NoTerminal(5004),
      pass(5004, None, aside_kind.NoTerminal, NoTerminal(5004)),
      "no terminal lands at the landing",
    ),
    #(
      NoReceiver(3712),
      pass(3712, None, aside_kind.NoReceiver, NoReceiver(3712)),
      "a quest no creature receives",
    ),
    #(
      NoReceiverStands(5868, [26_072, 26_199]),
      pass(
        5868,
        None,
        aside_kind.NoSpawnRow,
        NoReceiverStands(5868, [26_072, 26_199]),
      ),
      "receivers with no spawn in the landing world are the kind of a creature with no spawn row",
    ),
    #(NoNextQuest, Stop(NoNextQuest), "nothing left to take names no quest"),
    #(
      quest_plan.UnreadableCheck("no Quest2 row"),
      Stop(quest_plan.UnreadableCheck("no Quest2 row")),
      "an accept check that cannot be made names no quest",
    ),
  ]
  assert list.length(cases) == 13 as "one row for each of the 13 reasons"
  list.each(cases, fn(row) {
    let #(reason, expected, why) = row
    assert quest_plan.passing_a_stop(log: quest_plan.new(), reason:) == expected
      as why
  })
}

// Where every Quest2 quest stands to the final log of a bot past the landing: outside the
// zone's family, held by the log, refused by the server's check, or offered.

/// The family's sources over the fixture tables with every creature spawned.
fn zone_sources() -> quest_plan.Sources {
  let tables = fixture_tables.shared()
  quest_plan_support.zone_sources_over(
    tables:,
    spawned: quest_plan_support.everyone_spawned(tables:),
  )
}

/// Where each quest stands to the log, over `zone_sources`.
fn refusals_of(log log: quest_plan.Log) -> quest_plan.Refusals {
  let assert Ok(refusals) = quest_plan.refused(sources: zone_sources(), log:)
    as "every check the zone's quests need is readable"
  refusals
}

/// The quests of a group, as ids.
fn refused_ids(refusals refusals: quest_plan.Refusals) -> List(Int) {
  list.filter_map(refusals.refused, fn(refusal) {
    case refusal {
      quest_plan.Declined(quest_id:, ..) -> Ok(quest_id)
      quest_plan.NotRead(quest_id:, ..)
      | quest_plan.GiverNotSpawned(quest_id:, ..)
      | quest_plan.GiverHidden(quest_id:, ..) -> Ok(quest_id)
      quest_plan.OutsideFamily(..)
      | quest_plan.NoDoor(..)
      | quest_plan.ChecksUnreadable(..) -> Error(Nil)
    }
  })
}

pub fn a_declined_quest_is_kept_with_its_client_code_test() -> Nil {
  // deadline: 10 s measured: the check over every Quest2 row
  use <- owned_test.run(60_000)
  // The codes are the server's own answers for the quests the offered tests above name
  // (`table_rows -- Quest2 3487 3667 3479 3783`): 3487 holds preq_level 2, 3667 names the
  // prerequisite quests 3479 and 3480, 3479's Prerequisite row never holds, and 3783 names item
  // 6954. Each is kept as `Declined` with the code `offered` gives it.
  let refusals = refusals_of(log: departed_from_10528())
  list.each(
    [
      #(3487, 3, "level 2 at level 1: code 3"),
      #(3667, 8, "the prerequisite quests are not completed: code 8"),
      #(3479, 12, "the prerequisite row never holds: code 12"),
      #(3783, 7, "the item is not held: code 7"),
    ],
    fn(row) {
      let #(quest_id, code, why) = row
      assert list.contains(
        refusals.refused,
        quest_plan.Declined(quest_id:, code:),
      )
        as why
    },
  )
  assert list.contains(refusals.offered, 3480)
    as "3480, which nothing refuses, is offered and in no refusal"
  assert !list.contains(refused_ids(refusals:), 3480)
}

pub fn a_quest_the_log_holds_is_not_a_refusal_test() -> Nil {
  // deadline: 10 s measured: the check over every Quest2 row
  use <- owned_test.run(60_000)
  // The server answers code 2 for a quest the log holds, accepted or completed
  // (`quest.not_held`). The bot's check is not a refusal of such a quest: the log has it.
  let completed = refusals_of(log: engineer_after_3480())
  assert list.contains(completed.held, 3480) as "3480, completed, is held"
  let accepted =
    refusals_of(
      log: quest_plan.hear(log: departed_from_10528(), frames: [
        quest_plan_support.told(quest: 3480, state: 1),
      ]),
    )
  assert list.contains(accepted.held, 3480) as "3480, accepted, is held"
  list.each([completed, accepted], fn(refusals) {
    assert !list.contains(refused_ids(refusals:), 3480)
      as "a held quest is in no refusal"
    assert !list.contains(refusals.offered, 3480)
      as "a held quest is not offered again"
    assert !list.contains(refusals.outside, 3480)
    assert list.all(refusals.refused, fn(refusal) {
      case refusal {
        quest_plan.Declined(code: 2, ..) -> False
        _ -> True
      }
    })
      as "no refusal carries code 2"
  })
}

pub fn a_quest_outside_the_family_is_counted_apart_not_ranked_test() -> Nil {
  // deadline: 10 s measured: the check over every Quest2 row
  use <- owned_test.run(60_000)
  // Quest2 5855 is of WorldZone 1304, the Dominion's zone chain, outside the Exile's family
  // (648 and 35); 3480 is of 35 (`table_rows -- Quest2 5855 3480`). A quest outside is in
  // `outside` and in no refusal: it carries no code to rank.
  let tables = fixture_tables.shared()
  let refusals = refusals_of(log: departed_from_10528())
  assert list.contains(refusals.outside, 5855)
    as "5855 is outside the Exile's family"
  assert !list.contains(refusals.outside, 3480) as "3480 is in it"
  assert list.all(refusals.refused, fn(refusal) {
    case refusal {
      quest_plan.OutsideFamily(..) -> False
      _ -> True
    }
  })
    as "no refusal is an outside quest"
  let in_family = fn(quest_id) {
    list.contains([648, 35], row_of(tables:, quest: quest_id).world_zone_id)
  }
  assert list.all(refusals.outside, fn(quest_id) { !in_family(quest_id) })
    as "each outside quest is of a zone outside the family"
  assert list.all(
    list.flatten([
      refusals.held,
      refused_ids(refusals:),
      refusals.offered,
    ]),
    in_family,
  )
    as "each other quest is of a zone in it"
  // The Dominion's family is the other way round.
  let assert Ok(dominion) =
    quest_plan.refused(
      sources: quest_plan_support.dominion_zone_sources_over(
        tables:,
        spawned: quest_plan_support.everyone_spawned(tables:),
      ),
      log: dominion_after_the_landing(completed: []),
    )
  assert list.contains(dominion.outside, 3480)
    as "3480 is outside the Dominion's family"
  assert !list.contains(dominion.outside, 5855) as "5855 is in it"
  // A bot that has not gone on past the landing, or whose sources hold no family, has no
  // account: its plan reads no offer.
  assert quest_plan.refused(
      sources: zone_sources(),
      log: completed_after_the_first(quests: []),
    )
    == Ok(quest_plan.no_refusals)
    as "before the departure's arrival"
  assert quest_plan.refused(
      sources: quest_plan_support.sources(),
      log: departed_from_10528(),
    )
    == Ok(quest_plan.no_refusals)
    as "with no zone family"
}

pub fn a_not_read_quest_is_kept_with_its_gap_test() -> Nil {
  // deadline: 10 s measured: an edited row over the fixture tables
  use <- owned_test.run(60_000)
  // No Quest2 row of the 12 rows' zones is one the server cannot decide, so 3480 (flags 4,
  // nothing else refuses it) is edited to name Prerequisite 4106, whose only condition is a
  // type the server does not read (`quest.unread_gaps`, `Gap` `PrerequisiteType`).
  let assert [unread, ..] = prerequisite_support.unread_types()
    as "the client's Prerequisite types include some the server does not read"
  fixture_tables.changes(
    edits: [
      #("Quest2", 3480, [#("prerequisiteId", Integer(4106))]),
      #("Prerequisite", 4106, [
        #("prerequisiteTypeId0", Integer(unread)),
        #("prerequisiteTypeId1", Integer(0)),
        #("prerequisiteTypeId2", Integer(0)),
      ]),
    ],
    body: fn(tables) {
      let sources =
        quest_plan_support.zone_sources_over(
          tables:,
          spawned: quest_plan_support.everyone_spawned(tables:),
        )
      let assert Ok(refusals) =
        quest_plan.refused(sources:, log: departed_from_10528())
        as "an unread type is a gap, not a missing row"
      assert list.contains(
        refusals.refused,
        quest_plan.NotRead(
          quest_id: 3480,
          gap: quest_rule.PrerequisiteType(prerequisite_type: unread),
        ),
      )
        as "3480 is kept with the gap it hit"
      assert !list.contains(refusals.offered, 3480)
        as "a quest the check cannot decide is not offered"
    },
  )
}

pub fn a_contract_the_contracts_manager_does_not_hold_is_declined_with_17_test() -> Nil {
  // deadline: 10 s measured: an edited row over the fixture tables
  use <- owned_test.run(60_000)
  // 3480 (flags 4, nothing else refuses it) is edited to hold the contract flag 0x80000. The
  // fixture has no periodic group for it, so the contracts manager does not list it and the
  // client's ContractCanAccept refuses it: check 17 (`quest.contract`).
  fixture_tables.changed(
    table: "Quest2",
    id: 3480,
    with: [#("flags", Integer(4 + quest_row.contract_flag))],
    body: fn(tables) {
      let sources =
        quest_plan_support.zone_sources_over(
          tables:,
          spawned: quest_plan_support.everyone_spawned(tables:),
        )
      let assert Ok(refusals) =
        quest_plan.refused(sources:, log: departed_from_10528())
        as "a refused contract is a refusal, not a missing row"
      assert list.contains(
        refusals.refused,
        quest_plan.Declined(quest_id: 3480, code: 17),
      )
        as "3480 is kept with the code 17 it hit"
      assert !list.contains(refusals.offered, 3480)
        as "a refused contract is not offered"
    },
  )
}

pub fn a_quest_with_no_giver_spawn_is_kept_test() -> Nil {
  // deadline: 10 s measured: the check over every Quest2 row
  use <- owned_test.run(60_000)
  // With no creature spawned in the landing world the check passes 3480 (nothing refuses it)
  // and its giver has no spawn: `offered` gives `GiverNotSpawned` with the givers.
  let tables = fixture_tables.shared()
  let sources =
    quest_plan_support.zone_sources_over(tables:, spawned: set.new())
  let log = departed_from_10528()
  let assert Error(quest_plan.GiverNotSpawned(quest_id: 3480, givers:)) =
    quest_plan.offered(sources:, log:, quest_id: 3480)
    as "3480 is refused for its giver alone"
  assert givers != [] as "it has givers"
  let assert Ok(refusals) = quest_plan.refused(sources:, log:)
  assert list.contains(
    refusals.refused,
    quest_plan.GiverNotSpawned(quest_id: 3480, givers:),
  )
    as "the refusal keeps the quest and its givers"
  assert !list.contains(refusals.offered, 3480)
    as "a quest no giver of stands for is not offered"
}

pub fn a_set_aside_quest_is_not_among_the_refusals_test() -> Nil {
  // deadline: 10 s measured: the check over every Quest2 row
  use <- owned_test.run(60_000)
  // Each Exile row ends with 3673 and 3487 set aside (the whole-server test): the server's
  // check offers both, and the plan then sets them aside. 3673 needs 3886 completed (Quest2
  // preq_quest0, `table_rows -- Quest2 3673`). A quest set aside is still an offered one,
  // never a refusal.
  let log =
    engineer_after_3480()
    |> quest_plan.with_level(level: 4)
    |> quest_plan.hear(frames: [
      quest_plan_support.told(quest: 3886, state: 1),
      quest_plan_support.told(quest: 3886, state: 3),
    ])
    |> quest_plan.sent(action: Pass(
      3673,
      None,
      aside_kind.NoChecklistWay,
      "a checklist with no creature to press",
    ))
    |> quest_plan.sent(action: Pass(
      3741,
      Some(0),
      aside_kind.UnhandledObjective,
      "quest 3741 slot 0 is an objective of type 10",
    ))
  assert list.length(quest_plan.aside(log:)) == 2 as "both are set aside"
  let refusals = refusals_of(log:)
  list.each([3673, 3741], fn(quest_id) {
    assert list.contains(refusals.offered, quest_id)
      as { int.to_string(quest_id) <> " is offered although it is set aside" }
    assert !list.contains(refused_ids(refusals:), quest_id)
      as { int.to_string(quest_id) <> " is in no refusal" }
  })
}

pub fn a_refusal_that_changed_is_kept_as_it_stands_at_the_end_test() -> Nil {
  // deadline: 10 s measured: the check over every Quest2 row
  use <- owned_test.run(60_000)
  // The code a quest answers changes as the log does: 3479 answers 12 until 3480 is held and
  // then 9 (the exclusion check comes before the prerequisite row); 8944 (Quest2 preq_level 4)
  // answers 3 at level 3 and 12 at level 4; 5855 in the Dominion answers 12 until 6780, which
  // it names as an exclusion, is completed, then 9 (`table_rows -- Quest2 3479 8944 5855`).
  // The account of a log is the answer for that log alone.
  let declined = fn(refusals: quest_plan.Refusals, quest_id, code) {
    list.contains(refusals.refused, quest_plan.Declined(quest_id:, code:))
  }
  let before = departed_from_10528()
  let after = engineer_after_3480()
  assert declined(refusals_of(log: before), 3479, 12)
    as "3479 before 3480 is held: the prerequisite row"
  assert declined(refusals_of(log: after), 3479, 9)
    as "3479 once 3480 is held: the exclusion"
  assert !declined(refusals_of(log: after), 3479, 12)
    as "the earlier code is not kept beside the final one"
  assert declined(refusals_of(log: after), 8944, 3) as "8944 at level 3"
  assert declined(
    refusals_of(log: quest_plan.with_level(log: after, level: 4)),
    8944,
    12,
  )
    as "8944 at level 4"
  let tables = fixture_tables.shared()
  let dominion = fn(completed) {
    let assert Ok(refusals) =
      quest_plan.refused(
        sources: quest_plan_support.dominion_zone_sources_over(
          tables:,
          spawned: quest_plan_support.everyone_spawned(tables:),
        ),
        log: dominion_after_the_landing(completed:),
      )
    refusals
  }
  assert declined(dominion([]), 5855, 12) as "5855 before 6780 is completed"
  assert declined(dominion([6780]), 5855, 9) as "5855 after it"
}

pub fn the_outside_held_refused_and_offered_quests_add_up_to_the_table_test() -> Nil {
  // deadline: 10 s measured: the check over every Quest2 row
  use <- owned_test.run(60_000)
  // The four groups hold every Quest2 row once, in the table's order, and each quest is in
  // the group `offered` puts it in, for the Exile's family and the Dominion's.
  let tables = fixture_tables.shared()
  let ids = list.map(quest2.all(tables), fn(row) { row.id })
  let table_rows = list.length(ids)
  assert table_rows > 0 as "the Quest2 fixture has rows"
  let account = fn(sources, log) {
    let #(outside, held, refused, offered) =
      list.fold(ids, #([], [], [], []), fn(found, quest_id) {
        let #(outside, held, refused, offered) = found
        case quest_plan.offered(sources:, log:, quest_id:) {
          Ok(Nil) -> #(outside, held, refused, [quest_id, ..offered])
          Error(quest_plan.OutsideFamily(..)) -> #(
            [quest_id, ..outside],
            held,
            refused,
            offered,
          )
          Error(quest_plan.Declined(code: 2, ..)) -> #(
            outside,
            [quest_id, ..held],
            refused,
            offered,
          )
          Error(quest_plan.ChecksUnreadable(why:)) ->
            panic as { "a check that cannot be made: " <> why }
          Error(refusal) -> #(outside, held, [refusal, ..refused], offered)
        }
      })
    quest_plan.Refusals(
      outside: list.reverse(outside),
      held: list.reverse(held),
      refused: list.reverse(refused),
      offered: list.reverse(offered),
    )
  }
  let everyone = quest_plan_support.everyone_spawned(tables:)
  list.each(
    [
      #(
        "Exile",
        quest_plan_support.zone_sources_over(tables:, spawned: everyone),
        engineer_after_3480(),
      ),
      #(
        "Dominion",
        quest_plan_support.dominion_zone_sources_over(
          tables:,
          spawned: everyone,
        ),
        dominion_after_the_landing(completed: [5857, 5867]),
      ),
    ],
    fn(row) {
      let #(faction, sources, log) = row
      let assert Ok(refusals) = quest_plan.refused(sources:, log:)
      assert refusals == account(sources, log)
        as { faction <> ": each quest is in the group `offered` gives it" }
      assert quest_plan.counted(refusals:) == table_rows
        as { faction <> ": the four groups add up to the table" }
    },
  )
}

/// The log of the Exile that departed from 10528 and completed it, its wait for the next grant
/// out: the plan takes the zone's first quest next.
fn waiting_for_the_next_quest() -> quest_plan.Log {
  departed_from_10528()
  |> quest_plan.hear(frames: [quest_plan_support.told(quest: 10_528, state: 3)])
  |> after_quiet_reads(
    action: AwaitUpdate(Grant),
    reads: quest_plan.awaiting_reads + 1,
  )
}

pub fn a_run_stopped_on_an_unreadable_check_has_no_refusals_and_keeps_its_stop_test() -> Nil {
  // deadline: 10 s measured: an edited row over the fixture tables
  use <- owned_test.run(60_000)
  // A Prerequisite row that nests itself cannot be loaded (a row the tables lack fails the
  // check with code 12 instead). 2239 is a row no other fixture row names, since a creature's
  // would fail the load itself. 3480 is edited to name it, and it to nest itself, so the
  // check of 3480 cannot be made: the plan stops with the check's words, and the account of the
  // log is that same stop, not a partial count (`ChecksUnreadable`).
  fixture_tables.changes(
    edits: [
      #("Quest2", 3480, [#("prerequisiteId", Integer(2239))]),
      #("Prerequisite", 2239, [
        #("prerequisiteTypeId0", Integer(11)),
        #("prerequisiteComparisonId0", Integer(1)),
        #("objectId0", Integer(2239)),
        #("prerequisiteTypeId1", Integer(0)),
      ]),
    ],
    body: fn(tables) {
      let sources =
        quest_plan_support.zone_sources_over(
          tables:,
          spawned: quest_plan_support.everyone_spawned(tables:),
        )
      let log = waiting_for_the_next_quest()
      let assert Stop(reason: quest_plan.UnreadableCheck(why:) as reason) =
        quest_plan.next(sources:, log:)
        as "the plan stops on the check that cannot be made"
      assert string.contains(why, "2239")
        as {
          "the stop names the Prerequisite row that cannot be loaded: " <> why
        }
      assert quest_plan.refused(sources:, log:) == Error(reason)
        as "the account is the same stop, with no groups"
    },
  )
}

pub fn the_walker_uses_the_link_or_the_pane_of_a_type_12_objective_with_no_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 6440's type 12 objectives name no creature (data 0): the server counts the use of
  // the creature that links the slot (29398, 29400) and of the pane, which alone counts for
  // index 3 (pane 8090, Creature2 29058).
  let sources = quest_plan_support.sources()
  let assert Ok(quest) = quest_row.quest_of(tables: sources.tables, id: 6440)
    as "the fixture holds quest 6440"
  let actions =
    list.index_map(quest.objectives, fn(objective, slot) {
      quest_plan.slot_action(
        sources:,
        quest_id: 6440,
        slot:,
        objective:,
        stored: 0,
      )
    })
  assert list.drop(actions, 1)
    == [
      UseUnit(6440, 1, 29_398),
      UseUnit(6440, 2, 29_400),
      UseUnit(6440, 3, 29_058),
    ]
    as string.inspect(actions)
}

// The goal kinds the server counts: a press of a group, a cage, a cast, a kill or a talk of a
// group that lists no creature, a zone and a finished quest.

/// The action of one slot of the quest, whether or not it is optional.
fn slot_plan(
  sources sources: quest_plan.Sources,
  quest quest_id: Int,
  slot slot: Int,
) -> Action {
  let assert Ok(quest) =
    quest_row.quest_of(tables: sources.tables, id: quest_id)
    as "the fixture holds the quest"
  let assert [objective, ..] = list.drop(quest.objectives, slot)
    as "the quest has the slot"
  quest_plan.slot_action(sources:, quest_id:, slot:, objective:, stored: 0)
}

/// The action for a held quest whose slots before `slot` are done.
fn plan_at(quest quest: Int, slot slot: Int) -> Action {
  plan(quest_plan_support.holding_at(quest:, slot:, progress: 0))
}

pub fn a_choice_goal_is_a_press_of_its_groups_creatures_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // QuestObjective 12751 (type 23, count 3) of Quest2 7000: TargetGroup 4015 lists Creature2
  // 32882, 33411, 45892 and 33385, of which 33385 alone has an activate spell (Spell4 35900,
  // activateSpellCastTime 2000).
  assert plan_at(quest: 7000, slot: 0)
    == PressOneOf(7000, 0, [Way(33_385, 2000)])
}

pub fn a_departures_choice_still_names_only_its_own_terminal_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 10528: slot 1 (QuestObjective 21327) is the travel goal over TargetGroup 14367,
  // Terminals 73605 and 73606; slots 2 and 3 (21328, 21329) are the choices of 73606 and
  // 73605 (`departures.terminals`). A bot whose Veteran landing is WorldLocation2 41641,
  // Terminal 73605's, takes that terminal (Spell4Base 20651, of its Spell4 34681) and no
  // other choice.
  let sources =
    quest_plan.Sources(
      ..quest_plan_support.sources(),
      veteran_landing: quest_plan_support.place_of(location_id: 41_641),
    )
  assert slot_plan(sources:, quest: 10_528, slot: 1)
    == Depart(10_528, 1, 73_605, 20_651)
  assert slot_plan(sources:, quest: 10_528, slot: 3)
    == Depart(10_528, 3, 73_605, 20_651)
    as "the choice of 73605 names 73605"
  assert slot_plan(sources:, quest: 10_528, slot: 2) == Stop(NoTerminal(10_528))
    as "the choice of 73606 names 73606 alone, which does not land there"
}

pub fn a_cage_goal_presses_the_creature_of_its_soldier_row_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 4520 slot 2, QuestObjective 6181 (type 28, count 6): PathSoldierActivate 217 names
  // Creature2 13677, whose activate spell is Spell4 1817 with activateSpellCastTime 3000.
  assert plan_at(quest: 4520, slot: 2)
    == PressOneOf(4520, 2, [Way(13_677, 3000)])
}

pub fn a_cast_goal_with_a_pane_presses_its_spell_at_a_pane_unit_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 5625 slot 0, QuestObjective 16486 (type 11, data Spell4 30849, reward pane
  // TargetGroup 8187 = Creature2 24268). Spell4 30849: castTime 2000, range 0 to 25.
  assert plan_at(quest: 5625, slot: 0)
    == UseTool(
      5625,
      0,
      30_849,
      [24_268],
      2000,
      spell_plan.Limits(0.0, 25.0, -1.0),
      None,
    )
}

pub fn a_cast_goal_without_a_pane_presses_its_spell_with_no_target_at_its_marker_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 6805 slot 0, QuestObjective 11577 (type 11, data Spell4 35424, no reward pane,
  // marker WorldLocation2 24672). Spell4 35424: castTime 2000. The press is the client's
  // 0x9d (`opcode.0x9d`).
  assert plan_at(quest: 6805, slot: 0)
    == UseToolAlone(
      6805,
      0,
      35_424,
      quest_plan_support.place_of(location_id: 24_672),
      2000,
    )
}

pub fn a_cast_goal_that_names_no_spell_is_an_unhandled_stop_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 5126 slot 2, QuestObjective 7378: type 11, data 0.
  assert plan_at(quest: 5126, slot: 2) == Stop(UnhandledObjective(5126, 2, 11))
}

pub fn a_cast_goal_with_no_pane_and_no_marker_is_a_stop_that_says_so_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 3915 slot 3, QuestObjective 5197 (type 11, data Spell4 25306): no reward pane and
  // every worldLocationsIdIndicator 0.
  let assert Stop(NoCastPlace(3915, 3) as reason) =
    plan_at(quest: 3915, slot: 3)
  assert string.contains(quest_plan.describe(reason:), "no marker")
}

pub fn types_35_and_36_are_planned_as_a_cast_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 8825 slot 0, QuestObjective 15851 (type 35, data Spell4 45764, pane TargetGroup
  // 6525). Quest2 6975 slot 0, QuestObjective 12855 (type 36, data Spell4 69964, pane
  // TargetGroup 3926, a group of groups). Spell4 45764: castTime 4000, range 0 to 15;
  // 69964: castTime 0, range 0 to 32.
  assert plan_at(quest: 8825, slot: 0)
    == UseTool(
      8825,
      0,
      45_764,
      [46_708, 46_706, 46_698, 33_080, 32_764, 61_431],
      4000,
      spell_plan.Limits(0.0, 15.0, -1.0),
      None,
    )
  let pane =
    target_group.listed_creatures(tables: fixture_tables.shared(), group: 3926)
  assert pane != [] as "the group of groups lists creatures"
  assert plan_at(quest: 6975, slot: 0)
    == UseTool(
      6975,
      0,
      69_964,
      pane,
      0,
      spell_plan.Limits(0.0, 32.0, -1.0),
      None,
    )
}

/// The sources of a bot whose landing world's units are these: the creature of each and the
/// creature set it holds, with the faction and race of its row.
fn with_units(units units: List(#(Int, Int))) -> quest_plan.Sources {
  let tables = fixture_tables.shared()
  quest_plan_support.with_units(
    sources: quest_plan_support.sources(),
    units: list.map(units, fn(unit) {
      let #(creature, set_id) = unit
      target_group.Unit(
        ..quest_plan_support.unit_of(tables:, creature:),
        set_id:,
      )
    }),
  )
}

pub fn a_kill_goal_by_faction_names_the_standing_creatures_its_group_holds_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 4536 slot 0, QuestObjective 6176 (type 8, TargetGroup 1584: type 9, set values
  // 16040, 16041 and 16042, so it lists no creature). Migration 0063 gives Creature2 16632
  // the value 16040; 16630 has none.
  let sources = with_units([#(16_630, 0), #(16_632, 16_040)])
  assert quest_plan.next(
      sources:,
      log: quest_plan_support.heard(
        frames: quest_plan_support.holding(quest: 4536, credits: []),
      ),
    )
    == Slay(4536, 0, [16_632])
}

pub fn a_virtual_item_whose_pane_is_a_creature_set_is_a_kill_of_its_standing_members_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 5348 slot 0, QuestObjective 7911 (type 32, count 10, reward pane TargetGroup 6209:
  // type 9, set value 22680, so it lists no creature). Migration 0063 gives Creature2 23301 and
  // 23302 that value; 16632 has another.
  let planned = fn(units) {
    quest_plan.next(
      sources: quest_plan_support.counting(sources: with_units(units), panes: [
        7911,
      ]),
      log: quest_plan_support.heard(
        frames: quest_plan_support.holding(quest: 5348, credits: []),
      ),
    )
  }
  assert planned([#(16_632, 16_040), #(23_302, 22_680), #(23_301, 22_680)])
    == Slay(5348, 0, [23_301, 23_302])
  let action = planned([#(16_632, 16_040)])
  let assert Stop(
    NoVirtualWay(5348, 0, virtual_pane.PaneListsNoCreature) as reason,
  ) = action
    as string.inspect(action)
  assert string.contains(
    quest_plan.describe(reason:),
    "none of the bot's world's units carries",
  )
}

pub fn a_group_goal_with_no_standing_member_is_a_stop_that_names_the_group_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // The same goal with no unit of set 16040 to 16042 in the landing world.
  let sources = with_units([#(16_630, 0)])
  let action =
    quest_plan.next(
      sources:,
      log: quest_plan_support.heard(
        frames: quest_plan_support.holding(quest: 4536, credits: []),
      ),
    )
  let assert Stop(NoGroupMember(4536, 0, 1584) as reason) = action
    as string.inspect(action)
  assert string.contains(quest_plan.describe(reason:), "TargetGroup 1584")
}

pub fn a_talk_goal_by_creature_set_names_the_standing_creatures_its_group_holds_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 5853 slot 1, QuestObjective 8895 (type 18, TargetGroup 2787: type 9, set value
  // 25575, so it lists no creature). The talk-sets migration gives Creature2 34846 the
  // value; 16630 has none.
  let next = fn(sources) {
    quest_plan.next(
      sources:,
      log: quest_plan_support.heard(frames: quest_plan_support.holding_at(
        quest: 5853,
        slot: 1,
        progress: 0,
      )),
    )
  }
  assert next(with_units([#(16_630, 0), #(34_846, 25_575)]))
    == Talk(5853, 1, [34_846])
  // With no unit of the set standing, the stop names the group.
  let action = next(with_units([#(16_630, 0)]))
  let assert Stop(NoGroupMember(5853, 1, 2787) as reason) = action
    as string.inspect(action)
  assert string.contains(quest_plan.describe(reason:), "TargetGroup 2787")
}

pub fn a_zone_goal_whose_marker_lies_in_the_zone_is_a_visit_that_reports_that_zone_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 5312 slot 0, QuestObjective 18862 (type 17, WorldZone 122). Its marker,
  // WorldLocation2 49373, lies in WorldZone 2548 of World 51, whose parent is 122.
  assert zone_plan(zone: 122, world: 51, quest: 5312, slot: 0)
    == VisitZone(
      5312,
      0,
      quest_plan_support.place_of(location_id: 49_373),
      2548,
    )
}

pub fn a_zone_goal_whose_marker_lies_elsewhere_is_a_stop_that_needs_a_ride_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 5270 slot 0, QuestObjective 18860 (type 17, WorldZone 122). Its marker,
  // WorldLocation2 15902, lies in WorldZone 21, under 455. The words say whether the zone
  // the goal names, 122, lies in the zone tree of the bot's leg.
  let assert Stop(NeedsRide(5270, 0, True) as in_leg) =
    zone_plan(zone: 122, world: 51, quest: 5270, slot: 0)
  assert string.contains(quest_plan.describe(reason: in_leg), "lies in the leg")
  let assert Stop(NeedsRide(5270, 0, False) as out_of_it) =
    zone_plan(zone: 78, world: 51, quest: 5270, slot: 0)
  assert string.contains(
    quest_plan.describe(reason: out_of_it),
    "lies outside the leg",
  )
}

/// The action for the slot of a bot whose zone family is that of `zone`, in World `world`.
fn zone_plan(
  zone zone: Int,
  world world_id: Int,
  quest quest: Int,
  slot slot: Int,
) -> Action {
  slot_plan(
    sources: quest_plan_support.in_world(
      sources: exile_in_zone(zone:),
      world_id:,
    ),
    quest:,
    slot:,
  )
}

pub fn a_zone_goal_whose_marker_is_in_another_world_needs_a_ride_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 9716 slot 0, QuestObjective 18657 (type 17, WorldZone 2121). Its marker,
  // WorldLocation2 47843, lies in WorldZone 2834, under 2121, in World 1061: a bot of World
  // 51 that walked to those coordinates would stand somewhere else and report the zone.
  let assert Stop(NeedsRide(9716, 0, ..)) =
    zone_plan(zone: 122, world: 51, quest: 9716, slot: 0)
  assert zone_plan(zone: 122, world: 1061, quest: 9716, slot: 0)
    == VisitZone(
      9716,
      0,
      quest_plan_support.place_of(location_id: 47_843),
      2834,
    )
}

pub fn a_zone_goal_behind_a_teleporter_is_a_visit_of_the_teleporter_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 8804 slot 0 (QuestObjective 15806) and 7499 slot 0 (13594), both type 17,
  // WorldZone 1477. Their marker, WorldLocation2 21761, lies in WorldZone 1415 of World 990,
  // outside 1477; WorldLocation2 21763 lies in zone 2569, under it.
  let hillside = quest_plan_support.place_of(location_id: 21_761)
  let lab = quest_plan_support.place_of(location_id: 21_763)
  let assert Ok(another_world) =
    start_place.place(
      world_id: 51,
      world_zone_id: 2569,
      x: start_place.x(lab),
      y: start_place.y(lab),
      z: start_place.z(lab),
      facing: start_place.unturned,
    )
    as "World 51 is a world"
  let to = fn(landing) {
    [cave_pads.PlacePad(pad: hillside, landing:, side: None)]
  }
  // #(case, quest, the stored teleporters, whether the bot rides)
  let rows = [
    #("the Aurin's quest", 8804, to(lab), True),
    #("the Mordesh's quest", 7499, to(lab), True),
    #("no stored teleporter", 8804, [], False),
    #("a teleporter that lands in another zone", 8804, to(hillside), False),
    #("a teleporter to another world", 8804, to(another_world), False),
  ]
  list.each(rows, fn(row) {
    let #(name, quest, teleporters, rides) = row
    let sources =
      quest_plan.Sources(
        ..quest_plan_support.in_world(
          sources: exile_in_zone(zone: 1414),
          world_id: 990,
        ),
        teleporters:,
      )
    let action = slot_plan(sources:, quest:, slot: 0)
    case rides {
      True -> {
        assert action == VisitZone(quest, 0, hillside, 2569) as name
      }
      False -> {
        let assert Stop(NeedsRide(..)) = action as name
        Nil
      }
    }
  })
}

pub fn a_zone_goal_with_no_marker_is_a_stop_of_its_own_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 5714 slot 1, QuestObjective 8519 (type 17): it names no WorldLocation2, so
  // nothing says a ride would reach it.
  let assert Stop(NoZoneMarker(5714, 1) as reason) =
    zone_plan(zone: 122, world: 51, quest: 5714, slot: 1)
  assert string.contains(quest_plan.describe(reason:), "no marker")
  assert quest_plan.set_aside_kind(reason:) == Some(aside_kind.NoZoneMarker)
}

/// The log of a Dominion bot of level 10 in its zone that holds these frames' quests.
fn dominion_log(frames frames: List(Frame)) -> quest_plan.Log {
  quest_plan_support.heard(frames:)
  |> quest_plan.in_the_zone
  |> quest_plan.with_level(level: 10)
}

/// The sources of a Dominion bot in WorldZone 78, with every creature spawned.
fn dominion_in_zone_78() -> quest_plan.Sources {
  let tables = fixture_tables.shared()
  quest_plan_support.in_zone(
    sources: quest_plan_support.dominion_zone_sources_over(
      tables:,
      spawned: quest_plan_support.everyone_spawned(tables:),
    ),
    zone: 78,
  )
}

pub fn a_finish_goal_takes_the_named_quest_first_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 6603 slot 0, QuestObjective 10269 (type 24, data Quest2 6607). 6607 is offered
  // while 6603 is held (Prerequisite 10914).
  let sources = dominion_in_zone_78()
  // From the offer: 6607 is not offered until 6603 is held, so 6603 is taken first.
  let assert Ok(row) = quest2.get(tables: sources.tables, id: Quest2Id(6603))
    as "the fixture holds Quest2 6603"
  let action = quest_plan.taking(sources:, log: dominion_log(frames: []), row:)
  let assert Accept(quest_id: 6603, ..) = action as string.inspect(action)
  let held = [quest_plan_support.told(quest: 6603, state: 1)]
  let action = quest_plan.next(sources:, log: dominion_log(frames: held))
  let assert Accept(quest_id: 6607, ..) = action as string.inspect(action)
  let both = list.append(held, [quest_plan_support.told(quest: 6607, state: 1)])
  let action = quest_plan.next(sources:, log: dominion_log(frames: both))
  assert option.map(quest_plan.named(action:), fn(at) { at.0 }) == Some(6607)
    as "the held named quest is played before the one that waits on it"
}

pub fn a_finish_goal_whose_quest_was_set_aside_is_a_stop_that_names_it_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  let log =
    quest_plan_support.heard(frames: [
      quest_plan_support.told(quest: 6603, state: 1),
    ])
    |> quest_plan.sent(action: Pass(
      6607,
      None,
      aside_kind.NoGiver,
      "set aside before",
    ))
  let action = quest_plan.next(sources: quest_plan_support.sources(), log:)
  let assert Stop(WaitsOnQuest(6603, 0, 6607) as reason) = action
    as string.inspect(action)
  // At the offer too: 6603 is not taken while the quest it names is set aside.
  let sources = quest_plan_support.sources()
  let assert Ok(row) = quest2.get(tables: sources.tables, id: Quest2Id(6603))
    as "the fixture holds Quest2 6603"
  let assert Stop(WaitsOnQuest(6603, 0, 6607)) =
    quest_plan.taking(sources:, log:, row:)
  assert string.contains(quest_plan.describe(reason:), "quest 6607")
}

/// The next action of an Exile in Everstar Grove (WorldZone 1414 of World 990) whose log
/// holds the quests of `held` as accepted and those of `done` as completed, over `tables`.
fn in_everstar(
  tables tables: table_store.Tables,
  held held: List(Int),
  done done: List(Int),
) -> Action {
  let sources =
    quest_plan_support.in_world(
      sources: quest_plan.Sources(..exile_in_zone(zone: 1414), tables:),
      world_id: 990,
    )
    // The kill goals of 6303 and 6305 (QuestObjective 9684 and 13520, type 32), which the
    // server counts.
    |> quest_plan_support.counting(panes: [9684, 13_520])
  let log =
    quest_plan_support.heard(frames: list.append(
      list.map(done, quest_plan_support.told(quest: _, state: 3)),
      list.map(held, quest_plan_support.told(quest: _, state: 1)),
    ))
    |> quest_plan.in_the_zone
    |> quest_plan.with_level(level: 3)
  quest_plan.next(sources:, log:)
}

/// Whether the action is the pass of quest 7540, which waits on 6305.
fn waits_on_6305(action: Action) -> Bool {
  case action {
    Pass(quest_id: 7540, reason:, ..) -> string.contains(reason, "quest 6305")
    _ -> False
  }
}

pub fn the_quests_before_a_quest_to_finish_are_taken_first_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 7540's slot 0 (QuestObjective 13654) finishes 6305, which follows 6303
  // (preq_quest0); 6303 follows 6302 and is offered while 7540 is held (Prerequisite 14130).
  // Creature2 27725 gives 6303 and 6305.
  let tables = fixture_tables.shared()
  let offered = in_everstar(tables:, held: [7540], done: [6302])
  let assert Accept(quest_id: 6303, ..) = offered as string.inspect(offered)
  let held = in_everstar(tables:, held: [7540, 6303], done: [6302])
  assert option.map(quest_plan.named(action: held), fn(at) { at.0 })
    == Some(6303)
    as string.inspect(held)
  // 6305 is offered only once its communicator call rang (flag 0x400), which is not this
  // test's matter: without the flag it is offered, and taken itself.
  fixture_tables.changed(
    table: "Quest2",
    id: 6305,
    with: [#("flags", Integer(12))],
    body: fn(tables) {
      let next = in_everstar(tables:, held: [7540], done: [6302, 6303])
      let assert Accept(quest_id: 6305, ..) = next as string.inspect(next)
      Nil
    },
  )
  // With 6303 done and 6305's call not rung, nothing before it is left to take.
  let waiting = in_everstar(tables:, held: [7540], done: [6302, 6303])
  assert waits_on_6305(waiting) as string.inspect(waiting)
}

pub fn two_quests_that_wait_on_each_other_end_the_search_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 6303 made to follow 6305, which follows it: neither is offered.
  fixture_tables.changed(
    table: "Quest2",
    id: 6303,
    with: [#("preq_quest0", Integer(6305))],
    body: fn(tables) {
      let action = in_everstar(tables:, held: [7540], done: [6302])
      assert waits_on_6305(action) as string.inspect(action)
    },
  )
  // The search goes on past the pair: 6303 also follows 6304, which the log holds.
  fixture_tables.changed(
    table: "Quest2",
    id: 6303,
    with: [#("preq_quest0", Integer(6305)), #("preq_quest01", Integer(6304))],
    body: fn(tables) {
      let action = in_everstar(tables:, held: [7540, 6304], done: [6302])
      assert option.map(quest_plan.named(action:), fn(at) { at.0 })
        == Some(6304)
        as string.inspect(action)
    },
  )
}

/// The sources of an Exile standing in `zone`, with every creature spawned.
fn exile_in_zone(zone zone: Int) -> quest_plan.Sources {
  let tables = fixture_tables.shared()
  quest_plan_support.in_zone(
    sources: quest_plan_support.zone_sources_over(
      tables:,
      spawned: quest_plan_support.everyone_spawned(tables:),
    ),
    zone:,
  )
}

pub fn a_quest_whose_every_giver_is_hidden_is_not_offered_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 4826's one giver, Creature2 18029, has prerequisiteIdVisibility 7759: quest 5465
  // is achieved or completed, or quest 4825 is taken. The quest has flag 0x400, and its call
  // (CommunicatorMessages 1816) rings in World 51 once 4987 is completed.
  let sources =
    exile_in_zone(zone: 463) |> quest_plan_support.in_world(world_id: 51)
  let log =
    quest_plan.new()
    |> quest_plan.in_the_zone
    |> quest_plan.with_level(level: 12)
  assert quest_plan.offered(sources:, log:, quest_id: 4826)
    == Error(quest_plan.GiverHidden(4826, [#(18_029, 7759)]))
  let after =
    quest_plan_support.heard(frames: [
      quest_plan_support.told(quest: 5465, state: 3),
      quest_plan_support.told(quest: 4987, state: 3),
    ])
    |> quest_plan.in_the_zone
    |> quest_plan.with_level(level: 12)
  assert quest_plan.offered(sources:, log: after, quest_id: 4826) == Ok(Nil)
}

pub fn a_giver_with_a_visibility_check_the_server_does_not_read_is_offered_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Prerequisite 7759 edited to one condition of type 47, which the visibility check does not
  // read (`visibility.hidden`), so the giver stays shown.
  fixture_tables.changed(
    table: "Prerequisite",
    id: 7759,
    with: [
      #("prerequisiteTypeId0", Integer(47)),
      #("prerequisiteTypeId1", Integer(0)),
      #("prerequisiteTypeId2", Integer(0)),
    ],
    body: fn(tables) {
      let sources =
        quest_plan.Sources(..exile_in_zone(zone: 463), tables:)
        |> quest_plan_support.in_world(world_id: 51)
      let log =
        quest_plan_support.heard(frames: [
          quest_plan_support.told(quest: 4987, state: 3),
        ])
        |> quest_plan.in_the_zone
        |> quest_plan.with_level(level: 12)
      assert quest_plan.offered(sources:, log:, quest_id: 4826) == Ok(Nil)
    },
  )
}

pub fn a_giver_an_achievement_shows_is_offered_to_a_bot_that_has_it_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 9707 (WorldZone 122, level 50): its one giver, Creature2 67381, has
  // prerequisiteIdVisibility 35288, and the quest has Prerequisite 35315. Each asks for
  // achievement 5598 (type 7).
  let sources = exile_in_zone(zone: 122)
  let log =
    quest_plan.new()
    |> quest_plan.in_the_zone
    |> quest_plan.with_level(level: 50)
  let assert Error(_) = quest_plan.offered(sources:, log:, quest_id: 9707)
  let log =
    quest_plan.with_achievements(log:, achievements: set.from_list([5598]))
  assert quest_plan.offered(sources:, log:, quest_id: 9707) == Ok(Nil)
}

pub fn a_completed_repeatable_quest_is_not_offered_again_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 5284 (WorldZone 459, flags 0x21: it completes itself and is repeatable).
  let sources = exile_in_zone(zone: 459)
  let fresh =
    quest_plan.new()
    |> quest_plan.in_the_zone
    |> quest_plan.with_level(level: 10)
  assert quest_plan.offered(sources:, log: fresh, quest_id: 5284) == Ok(Nil)
    as "it is offered before it is completed"
  let done =
    quest_plan_support.heard(frames: [
      quest_plan_support.told(quest: 5284, state: 3),
    ])
    |> quest_plan.in_the_zone
    |> quest_plan.with_level(level: 10)
  let offered = quest_plan.offered(sources:, log: done, quest_id: 5284)
  assert offered == Error(quest_plan.Declined(5284, 2))
    as string.inspect(offered)
}

/// The Dominion sources past the landing with these creatures spawned.
fn dominion_calls(spawned spawned: List(Int)) -> quest_plan.Sources {
  quest_plan_support.dominion_zone_sources_over(
    tables: fixture_tables.shared(),
    spawned: set.from_list(spawned),
  )
}

/// The sources with the leg's zone this one, the zones the bot's checks read kept.
fn leg_zone(
  sources sources: quest_plan.Sources,
  zone zone: Int,
) -> quest_plan.Sources {
  let assert Some(family) = sources.zone_family as "the sources have a family"
  quest_plan.Sources(
    ..sources,
    zone_family: Some(quest_plan.Family(..family, zone:)),
  )
}

pub fn a_quest_whose_call_has_not_rung_is_not_offered_test() -> Nil {
  // deadline: 10 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 5868 (flags 0x404, level 1, no prerequisite quest) is delivered by one
  // CommunicatorMessages row, 2679, which asks for 5857 and 5867 Completed, and both come
  // after 5856. Its giver is Creature2 26025; 6780's is 26024 and its receiver 26014.
  let sources = dominion_calls(spawned: [26_025, 26_199, 26_024, 26_014])
  let log = dominion_after_the_landing(completed: [])
  assert quest_plan.offered(sources:, log:, quest_id: 5868)
    == Error(quest_plan.Declined(5868, 11))
    as "the client refuses a quest of flag 0x400 it does not hold Mentioned (code 11)"
  let action = quest_plan.next(sources:, log:)
  let assert Accept(quest_id: 6780, ..) = action as string.inspect(action)
  Nil
}

pub fn a_quest_whose_call_rings_is_mentioned_and_accepted_test() -> Nil {
  // deadline: 10 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Row 2679 holds once 5857 and 5867 are Completed; its creature, 26025, gives 5868.
  let sources = dominion_calls(spawned: [26_025, 26_199])
  let log = dominion_after_the_landing(completed: [5856, 6780, 5857, 5867])
  assert quest_plan.next(sources:, log:)
    == Accept(quest_id: 5868, givers: [26_025], mention: True)
}

pub fn a_call_that_rang_while_a_quest_ran_is_kept_after_it_test() -> Nil {
  // deadline: 10 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Row 2678 delivers 5867 while 5857 is Accepted or Achieved (state 12), in WorldZone 1304,
  // under Prerequisite 19054. The client keeps the mention once 5857 is completed.
  let sources = dominion_calls(spawned: [26_025])
  let running =
    dominion_after_the_landing(completed: [5856, 6780])
    |> quest_plan.hear(frames: [
      quest_plan_support.told(quest: 5857, state: 1),
      quest_plan_support.credited(quest: 5857, slot: 1, progress: 1),
    ])
  let after = fn(log) {
    quest_plan.hear(log:, frames: [
      quest_plan_support.told(quest: 5857, state: 3),
    ])
    |> quest_plan.offered(sources:, log: _, quest_id: 5867)
  }
  assert after(quest_plan.ring(sources:, log: running)) == Ok(Nil)
    as "the ring heard while 5857 ran is kept"
  assert after(running) == Error(quest_plan.Declined(5867, 11))
    as "a call that never rang delivers nothing once 5857 is completed"
}

pub fn a_quest_no_call_delivers_is_never_offered_test() -> Nil {
  // deadline: 10 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 7016 (flags 0x404, level 5, WorldZone 583) is named by no CommunicatorMessages
  // row. Creature2 24627 gives it and 26908 receives it.
  let sources =
    dominion_calls(spawned: [24_627, 26_908])
    |> quest_plan_support.in_zone(zone: 583)
  let log =
    dominion_after_the_landing(completed: [])
    |> quest_plan.with_level(level: 10)
  assert quest_plan.offered(sources:, log:, quest_id: 7016)
    == Error(quest_plan.Declined(7016, 11))
}

pub fn a_call_the_server_starts_rings_in_a_zone_under_the_legs_test() -> Nil {
  // deadline: 10 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Row 2596 (flags 1: the server starts it) delivers 5860 in WorldZone 1310, under 1306,
  // under Levian Bay (1304). The bot reports no sub-zone, so it takes a call of a zone under
  // its leg's as heard: the bot's own guess. 5860 asks for 5857, and by its Prerequisite
  // 11845 for 5859 taken; Creature2 26071 gives it.
  let sources = dominion_calls(spawned: [26_071])
  let log = dominion_after_the_landing(completed: [5856, 6780, 5857, 5859])
  assert quest_plan.offered(sources:, log:, quest_id: 5860) == Ok(Nil)
  // Northern Wilds (35) does not hold WorldZone 1310.
  assert quest_plan.offered(
      sources: leg_zone(sources:, zone: 35),
      log:,
      quest_id: 5860,
    )
    == Error(quest_plan.Declined(5860, 11))
    as "a leg of another zone hears no call of this one"
}

pub fn a_quest_handed_in_by_the_communicator_is_taken_with_no_receiver_standing_test() -> Nil {
  // deadline: 10 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 9426 holds flags 8 (`Quest2.flags.0x8`): the client offers its turn-in through the
  // communicator (0x140553030). Its one receiver, Creature2 25811, stands nowhere; 58639
  // gives it.
  let tables = fixture_tables.shared()
  // Slot 2 kills a member of TargetGroup 9166, which lists no creature: a unit of the
  // creature set 60157, which its sub-group 9165 names, stands in the world. It has its
  // row's faction 696: a unit Friendly to the player is refused an attack (0x1403ad540).
  let sources =
    dominion_calls(spawned: [58_639])
    |> quest_plan_support.in_zone(zone: 583)
    |> quest_plan_support.with_units(units: [
      target_group.Unit(
        creature_id: Creature2Id(26_100),
        faction_id: Faction2Id(696),
        unit_race_id: UnitRaceId(0),
        set_id: 60_157,
      ),
    ])
  assert quest_plan.taking(
      sources:,
      log: dominion_after_the_landing(completed: []),
      row: row_of(tables:, quest: 9426),
    )
    == Accept(quest_id: 9426, givers: [58_639], mention: False)
}

pub fn a_quest_handed_in_where_the_exit_lands_is_taken_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // 5866 is received by Creature2 30240 in World 22, where Levian Bay's exit lands; 3963 by
  // 16622 and 6844 by 30682 in World 51, where the Exile exits land (the world database's
  // spawns). Creature2 50949, 12959 and 28869 give them. Each quest is planned in its start
  // leg: Levian Bay (World 1387), Northern Wilds (426) and Everstar Grove (990).
  let tables = fixture_tables.shared()
  use #(quest, giver, receiver, world_id, zone) <- list.each([
    #(5866, 50_949, 30_240, 1387, 1304),
    #(3963, 12_959, 16_622, 426, 35),
    #(6844, 28_869, 30_682, 990, 1414),
  ])
  let row = row_of(tables:, quest:)
  let log = dominion_after_the_landing(completed: [])
  let leg = fn(spawned) {
    dominion_calls(spawned:)
    |> quest_plan_support.in_world(world_id:)
    |> quest_plan_support.in_zone(zone:)
  }
  let shut = leg([giver])
  let assert Some(family) = shut.zone_family as "the sources have a family"
  let exit =
    quest_plan.Sources(
      ..shut,
      zone_family: Some(
        quest_plan.Family(..family, past_exit: set.from_list([receiver])),
      ),
    )
  // 6844's one goal is a visit of WorldZone 1558, which its marker does not lie in, so the
  // bot still cannot play it; its receiver no longer stands in the way.
  let taken = quest_plan.taking(sources: exit, log:, row:)
  case quest {
    6844 -> {
      let assert Stop(NeedsRide(6844, 0, ..)) = taken as string.inspect(taken)
      Nil
    }
    _ -> {
      let assert Accept(quest_id:, ..) = taken as string.inspect(taken)
      assert quest_id == quest
    }
  }
  assert quest_plan.taking(sources: shut, log:, row:)
    == Stop(NoReceiverStands(quest, [receiver]))
    as "with no exit no one stands to receive it"
  // Held and done: no turn-in before the move, and one at the receiver after it.
  let done =
    quest_plan.hear(log:, frames: [
      quest_plan_support.told(quest:, state: 2),
    ])
  assert quest_plan.next(sources: exit, log: done) == Finished
    as "the turn-in waits for the exit's move"
  assert quest_plan.next(sources: leg([receiver]), log: done)
    == TurnIn(quest, [receiver])
}

pub fn a_cast_goal_without_a_pane_presses_a_targeted_spell_at_its_cast_group_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 6334 slot 0 (type 35) names Spell4 30193 and no reward pane. The spell's base
  // has cast group TargetGroup 2448, which lists Creature2 23417 and 23488.
  let sources = quest_plan_support.sources()
  let assert Ok(row) = quest_row.quest_of(tables: sources.tables, id: 6334)
    as "the fixture holds quest 6334"
  let assert [objective, ..] = row.objectives as "6334 has a slot 0"
  let action =
    quest_plan.slot_action(
      sources:,
      quest_id: 6334,
      slot: 0,
      objective:,
      stored: 0,
    )
  let assert UseTool(
    quest_id: 6334,
    slot: 0,
    spell4_id: 30_193,
    creatures: [23_417, 23_488],
    cast_ms: 2000,
    ..,
  ) = action
    as string.inspect(action)
  Nil
}

pub fn a_quest_received_only_past_the_exit_is_taken_after_the_others_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 5866 (level 2, after 5864 and 5865) is given by Creature2 50949 and received by
  // 30240 where Levian Bay's exit lands, and its goal is that exit's press. 50949 is seen
  // once 8826 is done (its prerequisiteIdVisibility 19189). Quest2 8964 (level 2, the higher
  // id) completes without being taken at Creature2 51018.
  let shut = dominion_calls(spawned: [50_949, 51_018])
  let assert Some(family) = shut.zone_family as "the sources have a family"
  let sources =
    quest_plan.Sources(
      ..shut,
      zone_family: Some(
        quest_plan.Family(..family, past_exit: set.from_list([30_240])),
      ),
    )
  let log =
    dominion_after_the_landing(completed: [5864, 5865, 8826])
    |> quest_plan.with_level(level: 2)
  assert quest_plan.offered(sources:, log:, quest_id: 5866) == Ok(Nil)
    as "5866 is offered beside 8964"
  assert quest_plan.next(sources:, log:) == TurnIn(8964, [51_018])
    as "the zone's other quest comes before the one that leads out"
  let after =
    quest_plan.hear(log:, frames: [
      quest_plan_support.told(quest: 8964, state: 3),
    ])
    |> after_quiet_reads(
      action: AwaitUpdate(Grant),
      reads: quest_plan.awaiting_reads + 1,
    )
  let assert Accept(quest_id: 5866, ..) = quest_plan.next(sources:, log: after)
    as "the quest that leads out is taken once no other is left"
  Nil
}

pub fn a_call_for_a_quest_of_the_next_leg_is_kept_test() -> Nil {
  // deadline: 10 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // CommunicatorMessages 1373 delivers 3886 (WorldZone 35) while 3668 is Achieved, in
  // WorldZone 35; Creature2 11066 gives it. A leg whose quests are of other zones hears it
  // all the same, and the leg that holds 3886 still has the mention.
  let next =
    quest_plan_support.zone_sources_over(
      tables: fixture_tables.shared(),
      spawned: set.from_list([11_066]),
    )
  let assert Some(family) = next.zone_family as "the sources have a family"
  let this =
    quest_plan.Sources(
      ..next,
      zone_family: Some(quest_plan.Family(..family, zones: [1])),
    )
  let log =
    quest_plan_support.heard(frames: [
      quest_plan_support.told(quest: 3668, state: 2),
    ])
    |> quest_plan.in_the_zone
  let after =
    quest_plan.ring(sources: this, log:)
    |> quest_plan.hear(frames: [
      quest_plan_support.told(quest: 3668, state: 3),
    ])
  assert quest_plan.offered(sources: next, log: after, quest_id: 3886)
    == Ok(Nil)
}

pub fn a_state_that_starts_and_ends_within_one_read_still_rings_test() -> Nil {
  // deadline: 10 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Row 2678 delivers 5867 while 5857 is Accepted or Achieved: one read tells 5857 taken,
  // its slot 1 credited and 5857 completed.
  let sources = dominion_calls(spawned: [26_025])
  let log =
    quest_plan.hear_ringing(
      sources:,
      log: dominion_after_the_landing(completed: [5856, 6780]),
      frames: [
        quest_plan_support.told(quest: 5857, state: 1),
        quest_plan_support.credited(quest: 5857, slot: 1, progress: 1),
        quest_plan_support.told(quest: 5857, state: 3),
      ],
      level: 1,
    )
  assert quest_plan.offered(sources:, log:, quest_id: 5867) == Ok(Nil)
}

pub fn a_quest_lost_to_deaths_returns_once_the_level_reaches_it_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // Quest2 3487 holds conLevel 5. Each row: the level at which it was set aside, the kind of
  // the pass, the bot's level later, what returns and why.
  let tables = fixture_tables.shared()
  let deaths = aside_kind.RepeatedDeath
  let rows = [
    #(3, deaths, 4, [], "below the quest's conLevel"),
    #(3, deaths, 5, [3487], "at the quest's conLevel"),
    #(6, deaths, 6, [], "no level gained since the loss"),
    #(6, deaths, 7, [3487], "one level above the loss"),
    #(3, aside_kind.NoSpawnRow, 9, [], "set aside for another reason"),
  ]
  list.each(rows, fn(row) {
    let #(lost_at, kind, level, expected, why) = row
    let log =
      quest_plan_support.heard(frames: [])
      |> quest_plan.with_level(level: lost_at)
      |> quest_plan.sent(action: Pass(3487, Some(2), kind, "lost"))
      |> quest_plan.with_level(level:)
    assert quest_plan.returns(tables:, log:) == expected as why
  })
}

pub fn a_returned_quest_that_was_abandoned_starts_from_its_first_slot_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // Quest 3487 with slots 0 and 1 done, set aside at its third slot. An abandon is told as
  // 0x35C state 6 and drops the server's entry (`quest_log.hold`), and a retaken quest counts
  // from nothing (`quest_log.used`). Each row: whether it was abandoned, the slot the plan
  // plays once the quest returns, the progress of slot 0 and why.
  use tables <- quest_support.with_group(
    group: 1322,
    creature: 11_251,
    edits: [],
  )
  let sources = quest_plan_support.sources_over(tables:)
  let done = quest_plan_support.done_progress(quest: 3487, slot: 0)
  let abandon = [quest_plan_support.told(quest: 3487, state: 6)]
  let accept = [quest_plan_support.told(quest: 3487, state: 1)]
  let rows = [
    #(abandon, accept, 0, 0, "an abandoned quest starts again"),
    #([], [], 2, done, "a quest never abandoned keeps its progress"),
  ]
  list.each(rows, fn(row) {
    let #(dropped, taken, slot, progress, why) = row
    let log =
      quest_plan_support.heard(frames: quest_plan_support.holding_at(
        quest: 3487,
        slot: 2,
        progress: 0,
      ))
      |> quest_plan.with_level(level: 3)
      |> quest_plan.sent(action: Pass(
        3487,
        Some(2),
        aside_kind.RepeatedDeath,
        "lost",
      ))
      |> quest_plan.hear(frames: dropped)
      |> quest_plan.with_level(level: 5)
      |> quest_plan.returned(quest_id: 3487)
      |> quest_plan.hear(frames: taken)
    assert quest_plan.aside(log:) == [] as why
    assert quest_plan.progress_of(log:, quest_id: 3487, slot: 0) == progress
      as why
    assert quest_plan.named(action: quest_plan.next(sources:, log:))
      == Some(#(3487, Some(slot)))
      as why
  })
}

pub fn a_returned_quest_is_lost_at_its_first_death_test() -> Nil {
  // deadline: 5 s measured
  use <- owned_test.run(60_000)
  // The bot's own rule: a quest is given up at its third death, and one that came back at
  // its first, so a return costs one death at most. Each row: the log, the quest, its deaths,
  // whether they give it up and why.
  let fresh = quest_plan_support.heard(frames: [])
  let back =
    fresh
    |> quest_plan.with_level(level: 5)
    |> quest_plan.sent(action: Pass(
      3487,
      Some(2),
      aside_kind.RepeatedDeath,
      "lost",
    ))
    |> quest_plan.with_level(level: 6)
    |> quest_plan.returned(quest_id: 3487)
  let rows = [
    #(fresh, 3487, 2, False, "a first loss, not yet at the third death"),
    #(fresh, 3487, 3, True, "a first loss at the third death"),
    #(back, 3487, 1, True, "a loss after a return at the first death"),
    #(back, 3480, 2, False, "another quest keeps its three"),
  ]
  list.each(rows, fn(row) {
    let #(log, quest_id, deaths, expected, why) = row
    assert quest_plan.lost_to_deaths(log:, quest_id:, deaths:, limit: 3)
      == expected
      as why
  })
  // Set aside for another reason after its return, it is not brought back by a level.
  let other =
    back
    |> quest_plan.sent(action: Pass(3487, None, aside_kind.NoSpawnRow, "gone"))
    |> quest_plan.with_level(level: 50)
  assert quest_plan.returns(tables: fixture_tables.shared(), log: other) == []
}

pub fn the_bot_waits_for_a_hidden_goal_nothing_can_count_test() -> Nil {
  use <- owned_test.run(60_000)
  // 7911 slot 1 (14311, type 10), 6479 slot 1 (16571, type 14) and 7148 slot 2 (13426, type
  // 32) name nothing to count, so the server finishes each with its quest and no action of
  // the bot's does.
  let sources =
    quest_plan_support.finishing_hidden(
      sources: quest_plan_support.sources(),
      standing: set.new(),
    )
  list.each([#(7911, 1), #(6479, 1), #(7148, 2)], fn(goal) {
    let #(quest, slot) = goal
    assert slot_plan(sources:, quest:, slot:)
      == AwaitUpdate(StandIn(quest, slot))
  })
}

pub fn a_tool_whose_target_must_be_wounded_names_the_percent_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // The TargetCast of Spell4 43164, the tool of quest 8604, is Prerequisite 17071: a target
  // at 50 % of its health or less. The tool of quest 5041 (Spell4 28447) asks no wound.
  let assert UseTool(spell4_id: 43_164, wound:, ..) =
    plan(frames: quest_plan_support.holding(quest: 8604, credits: []))
  assert wound == Some(50)
  let assert UseTool(spell4_id: 28_447, wound: unwounded, ..) =
    plan(frames: quest_plan_support.holding(quest: 5041, credits: []))
  assert unwounded == None
}

pub fn a_linked_item_slot_names_every_creature_that_is_pressed_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Slot 0 of quest 8050 (QuestObjective 14551) and of its Dominion twin 7971 (14367) are
  // type 32: the creatures 40114 to 40121 and 39122 to 39128 link them, and each has the
  // activate spell 41294 of 2000 ms. A slot one creature links is a use of that creature,
  // as `a_goal_with_one_linked_creature_keeps_its_action_test` holds.
  list.each(
    [
      #(8050, [40_114, 40_115, 40_116, 40_117, 40_118, 40_119, 40_120, 40_121]),
      #(7971, [39_122, 39_123, 39_124, 39_125, 39_126, 39_127, 39_128]),
    ],
    fn(row) {
      let #(quest, creatures) = row
      let assert PressOneOf(planned, 0, ways) =
        plan(frames: quest_plan_support.holding(quest:, credits: []))
      assert planned == quest
      assert list.map(ways, fn(way) { #(way.creature, way.cast_ms) })
        == list.map(creatures, fn(creature) { #(creature, 2000) })
        as int.to_string(quest)
    },
  )
}

/// The log of a level 45 character in its zone that was told these quests' states, one read
/// each, and whose wait for the next grant has run out.
fn lab_log(told told: List(#(Int, Int))) -> quest_plan.Log {
  quest_plan_support.heard_one_by_one(
    list.map(told, fn(quest) {
      quest_plan_support.told(quest: quest.0, state: quest.1)
    }),
  )
  |> quest_plan.in_the_zone
  |> quest_plan.with_level(level: 45)
  |> grant_waited_out
}

/// An Exile in Malgrave with the ground's stands and the stored doors.
fn exile_in_malgrave() -> quest_plan.Sources {
  quest_plan_support.malgrave_sources(
    faction: quest_plan_support.exile,
    spawned: quest_plan_support.ground_stands,
  )
}

/// The sources of a bot that stands in Exo-Lab XC42.
fn in_the_lab(sources sources: quest_plan.Sources) -> quest_plan.Sources {
  quest_plan.Sources(..sources, here: Some(doors.ground(1833)))
}

pub fn quest_6844_needs_a_ride_with_the_stored_exits_loaded_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 6844 asks for a visit of WorldZone 1558. Everstar Grove's exit (Creature2 32269)
  // lands at WorldLocation2 23560, in zone 1569 under 1558: a start zone's exit is no door,
  // so the goal still needs a ride.
  let doors = quest_plan_support.lab_doors()
  assert doors.next_door(
      doors:,
      from: doors.ground(1061),
      to: doors.ground(1833),
    )
    != None
    as "the stored rows are loaded"
  let sources =
    quest_plan.Sources(
      ..exile_in_zone(zone: 1414)
      |> quest_plan_support.in_world(world_id: 990),
      doors:,
    )
  let assert Stop(NeedsRide(6844, 0, ..)) =
    slot_plan(sources:, quest: 6844, slot: 0)
  Nil
}

pub fn a_zone_goal_behind_a_door_is_at_the_landing_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // QuestObjective 13656 (Quest2 7375) and 15226 (8551) ask for WorldZone 1978. Their
  // marker, WorldLocation2 28512, lies in zone 1948 of World 1061, outside it. Creature2
  // 36236 lands at WorldLocation2 29589, in zone 4240 under 1978.
  let landing = quest_plan_support.place_of(location_id: 29_589)
  use #(quest, faction) <- list.each([
    #(7375, quest_plan_support.exile),
    #(8551, quest_plan_support.dominion),
  ])
  let sources =
    quest_plan_support.malgrave_sources(
      faction:,
      spawned: quest_plan_support.ground_stands,
    )
  let held = lab_log(told: [#(quest, 1)])
  assert quest_plan.next(sources:, log: held)
    == VisitZone(quest, 0, landing, 4240)
    as "on the ground the goal is the door's landing"
  assert quest_plan.next(sources: in_the_lab(sources:), log: held)
    == AwaitUpdate(StandIn(quest, 0))
    as "inside, the goal waits for its count"
  // With neither quest in the log the client refuses the press (Prerequisite 16933).
  let shut = quest_plan.opened(sources:, log: lab_log(told: []))
  let assert Stop(NeedsRide(..)) = slot_plan(sources: shut, quest:, slot: 0)
    as "a door the character may not press is no way"
  Nil
}

pub fn a_giver_behind_a_door_offers_only_when_it_opens_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 7384 is given by Creature2 36606 alone, which stands in World 1833. The door
  // there opens with 7375 accepted (Prerequisite 16933).
  let sources = exile_in_malgrave()
  assert quest_plan.offered(sources:, log: lab_log(told: []), quest_id: 7384)
    == Error(quest_plan.GiverNotSpawned(7384, [36_606]))
  assert quest_plan.offered(
      sources:,
      log: lab_log(told: [#(7375, 1)]),
      quest_id: 7384,
    )
    == Ok(Nil)
  // Inside, with 7375 no longer held, the door is shut and the giver stands all the same.
  assert quest_plan.offered(
      sources: in_the_lab(sources:),
      log: lab_log(told: [#(7374, 3)]),
      quest_id: 7384,
    )
    == Ok(Nil)
}

pub fn the_plan_goes_here_then_the_ground_then_a_door_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 7375 and 7376 have their goals in World 1833 and are handed in over the
  // communicator (flags 0x8); 7384 is Creature2 36606's there. 7378 is handed in to 42670 on
  // the ground alone (flags 0x4). The door in is Creature2 36236, the way back the pad at
  // WorldLocation2 29589 to 32715.
  let sources = exile_in_malgrave()
  let lab = in_the_lab(sources:)
  let landing = quest_plan_support.place_of(location_id: 29_589)
  let door =
    doors.Door(
      from: doors.ground(1061),
      way: doors.Pressed(creature: 36_236),
      landing:,
    )
  let way_back =
    doors.Door(
      from: doors.ground(1833),
      way: doors.Stepped(pad: landing),
      landing: quest_plan_support.place_of(location_id: 32_715),
    )
  let turn = fn(sources, told) {
    let log = lab_log(told:)
    let action = quest_plan.next(sources:, log:)
    let through = case quest_plan.passage(sources:, log:, action:) {
      quest_plan.By(door:, ..) -> Some(door)
      quest_plan.Here | quest_plan.NoWay(..) -> None
    }
    #(action, through)
  }
  assert turn(sources, [#(7375, 1), #(7378, 2)])
    == #(TurnIn(7378, [42_670]), None)
    as "a ground quest is finished before the bot takes a door"
  assert turn(sources, [#(7374, 3), #(7375, 1)])
    == #(VisitZone(7375, 0, landing, 4240), Some(door))
    as "in by the door"
  assert turn(lab, [#(7378, 2), #(7375, 2)]) == #(TurnIn(7375, [42_670]), None)
    as "a hand-in by communicator is done where the bot stands"
  assert turn(lab, [#(7374, 3), #(7375, 3)])
    == #(Accept(7384, [36_606], False), None)
    as "a new quest here comes before a new one on the ground"
  assert turn(lab, [#(7374, 3), #(7375, 3), #(7384, 3)])
    == #(Accept(7376, [42_670], True), Some(way_back))
    as "then the ground's"
  let #(action, through) = turn(sources, [#(7375, 3), #(7376, 1)])
  assert option.map(quest_plan.named(action:), fn(at) { at.0 }) == Some(7376)
    && through == Some(door)
    as "in again for the held quest"
  // 7376 is handed in over the communicator (flags 0x8), so no door is taken for it. Its
  // receiver 42670 is planted behind the door alone, since no client row puts it there.
  let behind =
    quest_plan.Sources(
      ..quest_plan_support.malgrave_sources(
        faction: quest_plan_support.exile,
        spawned: [35_945, 36_236],
      ),
      doors: quest_plan_support.doors_standing(lab: [
        42_670,
        ..quest_plan_support.lab_stands
      ]),
    )
  assert turn(behind, [#(7375, 3), #(7376, 2)])
    == #(TurnIn(7376, [42_670]), None)
    as "called in from where the bot stands"
  // With no door the order is the log's: 7375 first, which needs a ride.
  let no_door = quest_plan.Sources(..sources, doors: doors.none())
  let assert #(quest_plan.Pass(quest_id: 7375, ..), None) =
    turn(no_door, [#(7375, 1), #(7378, 2)])
    as "today's order"
  Nil
}

pub fn a_run_limited_to_some_quests_takes_up_no_other_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  let lab = in_the_lab(sources: exile_in_malgrave())
  let log = lab_log(told: [#(7374, 3), #(7375, 3)])
  let limited = fn(quests) {
    quest_plan.Sources(..lab, only: Some(set.from_list(quests)))
  }
  assert quest_plan.next(sources: lab, log:) == Accept(7384, [36_606], False)
    as "with no limit the quest of the lab"
  assert quest_plan.next(sources: limited([7376]), log:)
    == Accept(7376, [42_670], True)
    as "the only one named"
  assert quest_plan.next(sources: limited([7375]), log:) == Finished
    as "none of the named is left to take"
  // Quest2 6603 slot 0 waits on Quest2 6607, which is offered while 6603 is held.
  let only_6603 =
    quest_plan.Sources(
      ..dominion_in_zone_78(),
      only: Some(set.from_list([6603])),
    )
  let held =
    dominion_log(frames: [quest_plan_support.told(quest: 6603, state: 1)])
  let action = quest_plan.next(sources: only_6603, log: held)
  assert option.map(quest_plan.named(action:), fn(at) { at.0 }) != Some(6607)
    as "a quest a finish goal names is taken only when the run names it"
}

pub fn the_flame_watchers_call_gives_the_way_to_the_cube_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // CommunicatorMessages 3580 and 4281 ring in WorldZone 1928 once 7374 or 8570 is
  // completed, and Creature2 35945 gives 7375 and 8551 (questIdGiven02 and 06). Both quests
  // hold preq_quest0 and flags 0x400.
  use #(quest, before, faction) <- list.each([
    #(7375, 7374, quest_plan_support.exile),
    #(8551, 8570, quest_plan_support.dominion),
  ])
  let at = fn(spawned) {
    quest_plan_support.malgrave_sources(faction:, spawned:)
  }
  let sources = at([35_945])
  let done = lab_log(told: [#(before, 3)])
  assert quest_plan.offered(sources:, log: done, quest_id: quest) == Ok(Nil)
  assert quest_plan.next(sources:, log: done) == Accept(quest, [35_945], True)
    as "taken from the Flame-Watcher, with a mention"
  assert quest_plan.offered(sources:, log: lab_log(told: []), quest_id: quest)
    == Error(quest_plan.Declined(quest, 8))
    as "the quest before is not done"
  // The bot stands in WorldZone 35; the family's zones stay the Enclave's.
  let assert Some(family) = sources.zone_family as "the sources have a family"
  let away =
    quest_plan.Sources(
      ..sources,
      zone_family: Some(quest_plan.Family(..family, zone: 35)),
    )
  assert quest_plan.offered(sources: away, log: done, quest_id: quest)
    == Error(quest_plan.Declined(quest, 11))
    as "the call rings in another zone"
  assert quest_plan.offered(sources: at([]), log: done, quest_id: quest)
    == Error(quest_plan.GiverNotSpawned(quest, [35_945]))
    as "no giver stands"
}

pub fn a_portal_is_open_only_while_its_quest_is_accepted_test() -> Nil {
  // deadline: 20 s measured: the stored exits and pads over the fixture tables
  use <- owned_test.run(60_000)
  // Creature2 50377 and 50402 show while Quest2 8869 or 8870 is accepted (Prerequisite
  // 20634). Quest state 1 is accepted, 2 achieved.
  let story = doors.ground(2173)
  use #(faction, world_id, zone, quest) <- list.each([
    #(quest_plan_support.exile, 51, 137, 8869),
    #(quest_plan_support.dominion, 22, 1402, 8870),
  ])
  let sources = quest_plan_support.capital_sources(faction:, world_id:, zone:)
  let open = fn(told) {
    let log = lab_log(told:)
    doors.next_door(
      doors: quest_plan.opened(sources:, log:).doors,
      from: doors.ground(world_id),
      to: story,
    )
    != None
  }
  assert !open([]) as "not offered"
  assert open([#(quest, 1)]) as "accepted"
  assert !open([#(quest, 2)]) as "achieved"
}

pub fn a_story_quest_is_offered_on_any_leg_and_no_other_quest_of_its_zone_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // The ten quests of Drusera and the two the chains start with, of zones 122 and 2191.
  assert route_bot.story_quests(side: route_bot.Exile)
    == [10_096, 8869, 8872, 9084, 9086, 9088]
  assert route_bot.story_quests(side: route_bot.Dominion)
    == [10_097, 8870, 8873, 9085, 9089, 9090]
  // A leg in Malgrave, whose zones hold neither. Quest2 9578 is another quest of zone 122.
  let malgrave =
    quest_plan_support.malgrave_sources(
      faction: quest_plan_support.exile,
      spawned: quest_plan_support.ground_stands,
    )
  let sources =
    quest_plan.Sources(
      ..malgrave,
      story: set.from_list(route_bot.story_quests(side: route_bot.Exile)),
    )
  let offered = fn(quest_id) {
    quest_plan.offered(sources:, log: lab_log(told: []), quest_id:)
  }
  list.each(route_bot.story_quests(side: route_bot.Exile), fn(quest_id) {
    assert offered(quest_id) != Error(quest_plan.OutsideFamily(quest_id:))
  })
  assert offered(9578) == Error(quest_plan.OutsideFamily(9578))
}

pub fn a_goal_with_no_way_there_sets_the_quest_aside_by_its_place_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 9088's first goal is the marker in Thayd (World 51). No door leads there from
  // Malgrave (World 1061).
  let malgrave =
    quest_plan_support.malgrave_sources(
      faction: quest_plan_support.exile,
      spawned: quest_plan_support.ground_stands,
    )
  let sources =
    quest_plan.Sources(
      ..malgrave,
      doors: doors.standing_in(
        doors: quest_plan_support.capital_doors(quest_plan_support.exile),
        world: 1061,
      ),
      story: set.from_list([9088]),
      only: Some(set.from_list([9088])),
    )
  let held = lab_log(told: [#(9088, 1)])
  assert quest_plan.next(sources:, log: held)
    == quest_plan.Pass(
      quest_id: 9088,
      slot: Some(0),
      kind: aside_kind.NeedsRide,
      reason: "no door leads to World 51",
    )
    as "a held quest is set aside"
  // 9086 completed at level 45, the call of 9088 rings (CommunicatorMessages 5427), and the
  // quest is not taken.
  let not_held = quest_plan.ring(sources:, log: lab_log(told: [#(9086, 3)]))
  assert quest_plan.next(sources:, log: not_held) == Finished
    as "a quest not held is not taken"
}

/// The sources of a character of the faction on a capital's leg that takes up one quest.
fn taking_up(
  faction faction: Int,
  world_id world_id: Int,
  zone zone: Int,
  quest quest: Int,
) -> quest_plan.Sources {
  quest_plan.Sources(
    ..quest_plan_support.capital_sources(faction:, world_id:, zone:),
    only: Some(set.from_list([quest])),
  )
}

/// Whether the quest is refused because no door leads to it.
fn refused_for_a_door(
  sources sources: quest_plan.Sources,
  log log: quest_plan.Log,
  quest_id quest_id: Int,
) -> Bool {
  let assert Ok(refusals) = quest_plan.refused(sources:, log:)
    as "the plan reads the offers"
  list.any(refusals.refused, fn(refusal) {
    case refusal {
      quest_plan.NoDoor(quest_id: refused, ..) -> refused == quest_id
      _ -> False
    }
  })
}

pub fn a_leg_in_the_other_capital_takes_no_portal_it_cannot_come_back_from_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Creature2 50431 (World 51) and 50439 (World 22) lead to World 2189, and its pad sends each
  // side to its own capital: an Exile of World 22 who takes the portal there lands in World 51
  // and no door leads back.
  use #(faction, world_id, zone, quest) <- list.each([
    #(quest_plan_support.exile, 22, 1402, 8872),
    #(quest_plan_support.dominion, 51, 137, 8873),
  ])
  let sources = taking_up(faction:, world_id:, zone:, quest:)
  let held = lab_log(told: [#(quest, 1)])
  assert doors.next_door(
      doors: quest_plan.opened(sources:, log: held).doors,
      from: doors.ground(world_id),
      to: doors.ground(2189),
    )
    == None
    as "no way through the other capital's portal"
  let assert quest_plan.Pass(kind: aside_kind.NeedsRide, ..) =
    quest_plan.next(sources:, log: held)
    as "the held quest is set aside"
}

pub fn a_story_quest_with_no_way_on_a_leg_stays_for_a_later_one_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 8870 is given by a call (CommunicatorMessages 4983) and handed in to Creature2
  // 61415, who stands in the Enigma Chamber under Illium. No door leaves Farside (World 1421).
  let at = fn(world_id, zone) {
    taking_up(
      faction: quest_plan_support.dominion,
      world_id:,
      zone:,
      quest: 8870,
    )
  }
  let farside = at(1421, 936)
  let done = quest_plan.ring(sources: farside, log: lab_log([#(10_097, 3)]))
  let action = quest_plan.next(sources: farside, log: done)
  assert action == Finished as "neither taken nor set aside"
  assert refused_for_a_door(sources: farside, log: done, quest_id: 8870)
  let carried = quest_plan.sent(log: done, action:)
  let wilderrun = at(22, 1402)
  assert quest_plan.next(
      sources: wilderrun,
      log: quest_plan.ring(sources: wilderrun, log: carried),
    )
    == Accept(8870, [61_415], True)
    as "taken on the leg that has the way"
}

pub fn a_quest_whose_giver_no_door_leads_to_is_not_taken_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // A Dominion character on the leg in Thayd (World 51) has no way to Creature2 61415.
  let sources =
    taking_up(
      faction: quest_plan_support.dominion,
      world_id: 51,
      zone: 137,
      quest: 8870,
    )
  let done = quest_plan.ring(sources:, log: lab_log([#(10_097, 3)]))
  assert quest_plan.next(sources:, log: done) == Finished
  let assert Ok(refusals) = quest_plan.refused(sources:, log: done)
  assert list.contains(
    refusals.refused,
    quest_plan.NoDoor(8870, doors.Area(22, Some(doors.Chamber))),
  )
    as "refused by the place of its receiver"
}

pub fn a_story_quest_with_a_goal_no_door_leads_to_is_not_taken_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest2 9085 is handed in to Creature2 61415, whom the doors under Illium reach. Its
  // second goal is a zone of a story world, and these stands hold no portal into it.
  let sources =
    taking_up(
      faction: quest_plan_support.dominion,
      world_id: 22,
      zone: 1402,
      quest: 9085,
    )
  let done = quest_plan.ring(sources:, log: lab_log([#(8873, 3)]))
  assert quest_plan.next(sources:, log: done) == Finished
    as "neither taken nor set aside"
  assert refused_for_a_door(sources:, log: done, quest_id: 9085)
}

pub fn a_giver_behind_a_shut_door_is_asked_for_by_call_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Creature2 61415 is planted in World 2173 alone (WorldLocation2 38712), behind the portal
  // 50402, which shows only while 8870 is held. No client row stands it there.
  let places =
    quest_plan_support.capital_places()
    |> dict.upsert(22, fn(held) {
      dict.delete(option.unwrap(held, dict.new()), 61_415)
    })
    |> dict.insert(
      2173,
      dict.from_list([#(61_415, [quest_plan_support.position_of(38_712)])]),
    )
  let sources =
    taking_up(
      faction: quest_plan_support.dominion,
      world_id: 22,
      zone: 1402,
      quest: 8870,
    )
  let planted =
    quest_plan.Sources(
      ..sources,
      doors: doors.of(
          side: quest_plan_support.dominion,
          exits: quest_plan_support.stored_exits(),
          pads: quest_plan_support.stored_pads(),
          stands: doors.stands(rooms: quest_plan_support.rooms(), places:),
          rooms: quest_plan_support.rooms(),
          legs: route_bot.door_legs(),
        )
        |> doors.standing_in(world: 22),
    )
  let done = quest_plan.ring(sources: planted, log: lab_log([#(10_097, 3)]))
  assert quest_plan.next(sources: planted, log: done)
    == quest_plan.AcceptByCall(8870)
}

pub fn a_goal_with_every_door_shut_is_not_walked_to_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // The one door here is the portal 50377, planted to land under Illium (WorldLocation2
  // 45956), and no pad. It is shut without 8869 or 8870. 9088's first goal is in Thayd.
  let malgrave =
    quest_plan_support.malgrave_sources(
      faction: quest_plan_support.exile,
      spawned: quest_plan_support.ground_stands,
    )
  let sources =
    quest_plan.Sources(
      ..malgrave,
      doors: doors.of(
        side: quest_plan_support.exile,
        exits: [#(50_377, quest_plan_support.place_of(45_956))],
        pads: [],
        stands: doors.stands(
          rooms: quest_plan_support.rooms(),
          places: quest_plan_support.capital_places(),
        ),
        rooms: quest_plan_support.rooms(),
        legs: route_bot.door_legs(),
      ),
      story: set.from_list([9088]),
      only: Some(set.from_list([9088])),
    )
  assert !doors.is_empty(sources.doors) as "a door is stored"
  assert quest_plan.next(sources:, log: lab_log(told: [#(9088, 1)]))
    == quest_plan.Pass(
      quest_id: 9088,
      slot: Some(0),
      kind: aside_kind.NeedsRide,
      reason: "no door leads to World 51",
    )
}

pub fn a_story_quest_whose_giver_no_door_leads_to_is_refused_by_its_place_test() -> Nil {
  // deadline: 20 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // 8870's call has not rung, so only Creature2 61415 in the Enigma Chamber would give it.
  // No door leaves Farside (World 1421).
  let sources =
    taking_up(
      faction: quest_plan_support.dominion,
      world_id: 1421,
      zone: 936,
      quest: 8870,
    )
  assert quest_plan.offered(
      sources:,
      log: lab_log([#(10_097, 3)]),
      quest_id: 8870,
    )
    == Error(quest_plan.NoDoor(8870, doors.Area(22, Some(doors.Chamber))))
}

pub fn a_goal_with_six_linked_creatures_is_pressed_on_any_of_them_test() -> Nil {
  // deadline: 5 s measured: the planner over the fixture tables
  use <- owned_test.run(60_000)
  // Quest 5931 slot 0 (QuestObjective 8944, type 32, count 20): Creature2 13704, 13705,
  // 13706, 14290, 14294 and 14295 link it. 13704 has one stand in World 22 and 14290,
  // 14294 and 14295 have 7, 7 and 6, so the press is of any of them. Each casts its
  // activate spell for its own activateSpellCastTime.
  let assert PressOneOf(5931, 0, ways) =
    plan(frames: quest_plan_support.holding_at(
      quest: 5931,
      slot: 0,
      progress: 0,
    ))
    as "a slot several creatures link is a press of any of them"
  assert list.map(ways, fn(way) { way.creature })
    |> list.sort(int.compare)
    == [13_704, 13_705, 13_706, 14_290, 14_294, 14_295]
}

pub fn the_bot_presses_the_circuits_of_its_own_side_test() -> Nil {
  use <- owned_test.run(60_000)
  // The circuits of each ship hold a priority condition (Prerequisite 14763 and 20740, type
  // 94) naming objective 1 of their quest, 7682 or 8096. Creature2 37853 names 7682 alone,
  // though TargetGroup 4685, the group of both objectives, lists it.
  let tables = fixture_tables.shared()
  let pressed = fn(quest_id) {
    let assert Ok(quest) = quest_row.quest_of(tables:, id: quest_id)
      as "the fixture holds the quest"
    let assert Ok(objective) = list.first(list.drop(quest.objectives, 1))
      as "the quest's second objective is its circuits"
    let assert PressOneOf(ways:, ..) =
      quest_plan.checklist_action(
        tables:,
        quest_id:,
        slot: 1,
        objective:,
        stored: 0,
      )
      as "the circuits are pressed"
    list.map(ways, fn(way) { way.creature }) |> list.sort(int.compare)
  }

  assert pressed(7682) == [37_853, 39_974, 39_975, 39_976, 39_977, 39_978]
    as "the Dominion bot presses the six circuits of its ship"
  assert pressed(8096) == [50_601, 50_603, 50_604, 50_605, 50_606, 50_607]
    as "the Exile bot presses its ship's six and not 37853, which names the other quest"
}
