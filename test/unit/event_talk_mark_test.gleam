//// Which units of the facts a unit marks as ones an open talk goal holds
//// (`genesis_prime/unit/player/forward`), from the goals its unit is told of. Expected
//// values come from the client's rows.
////
//// - Objectives 4641 and 4642 of PublicEvent 680 are of type 17 (TalkTo, `0x1405f5860`),
////   of TargetGroups 12471 (Creature2 68886) and 12458 (Creature2 68854). Objective 4445
////   is a use (type 3) of TargetGroup 12267 (Creature2 67961).
//// - Creature2 71762 is in no goal's group.
//// - The Mysterious Stone Head 27364 has no activate spell and gives quest 6441, whose one
////   goal (9921) is event 449.
//// - Creature2 20078 starts event 226, the one goal (7354) of quest 5029, and has no activate
////   spell. Creature2 50305 starts event 556, the one goal of quest 8945, and has one (Spell4
////   1817). That a talk starts an event is this server's guess.

import character/world_entry_support
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Active, Inactive, Succeeded,
}
import genesis_prime/data/table/id.{
  Creature2Id, PublicEventId, PublicEventObjectiveId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/public_event/goals
import genesis_prime/shared/public_event/news
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/out
import genesis_prime/unit/player/copies
import genesis_prime/unit/player/forward
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/set
import support/soldier_event_support
import tools/owned_test

/// Each shown unit, by its unit id, and its Creature2.
const creatures = [#(20, 68_886), #(21, 68_854), #(22, 67_961), #(23, 71_762)]

fn object(unit_id: Int, creature_id: Int) -> #(Int, shown.Shown) {
  #(
    unit_id,
    shown.ShownObject(
      spawn_id: SpawnId(unit_id),
      creature_id: Creature2Id(creature_id),
      faction_id: 466,
      checklist_index: 0,
      place: world_entry_support.skyplot_place(),
      hit_radius: 0.5,
      hostile_to: creature_combat.Hostile(exile: False, dominion: False),
    ),
  )
}

fn goal(id: Int, status: PublicEventObjectiveStatus) -> news.ObjectiveNews {
  news.ObjectiveNews(
    id: PublicEventObjectiveId(id),
    status:,
    count: 0,
    needed: 1,
    counted: 0,
    dynamic_required: 0,
    elapsed_ms: 0,
    place: option.None,
  )
}

pub fn the_facts_mark_exactly_the_units_an_open_talk_goal_holds_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  let unit_settings = world_entry_support.unit_settings()
  let assert Ok(unit) = unit_entry.start(start:, placement:, unit_settings:)
    as "the tables hold the level's rows"
  let entered =
    unit_state.State(
      ..unit,
      shown: dict.from_list(
        list.map(creatures, fn(one) { object(one.0, one.1) }),
      ),
    )
  let held = fn(statuses: List(news.ObjectiveNews)) {
    goals.told(
      goals: goals.none(),
      news: news.Joined(
        news.Snapshot(
          event_id: PublicEventId(680),
          team_id: 1,
          elapsed_ms: 0,
          objectives: statuses,
          places: [],
        ),
      ),
      event_of: fn(_) { Ok(PublicEventId(680)) },
    )
  }
  // Each row: the goals held, and the units marked.
  [
    #("no event", goals.none(), []),
    #("no talk goal open yet", held([goal(4445, Active)]), []),
    #(
      "the first talk open",
      held([goal(4445, Active), goal(4641, Active), goal(4642, Inactive)]),
      [20],
    ),
    #(
      "the second talk open",
      held([goal(4641, Succeeded), goal(4642, Active)]),
      [21],
    ),
    #("both done", held([goal(4641, Succeeded), goal(4642, Succeeded)]), []),
  ]
  |> list.each(fn(row) {
    let #(why, held, marked) = row
    let found =
      marked_by(
        entered: unit_state.State(..entered, goals: held),
        tables: unit_settings.tables,
      )
    assert #(why, found) == #(why, marked)
  })
}

/// The unit ids of the objects the facts mark for a talk.
fn marked_by(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
) -> List(Int) {
  let assert #(
    _,
    [out.ToCharacter(message: character_message.Forwarded(facts:, ..))],
  ) =
    forward.forwarded(
      entered:,
      tables:,
      now: world_entry_support.now(),
      seq: 1,
      intent: intent_character.LootVacuum,
    )
    as "one message for the character"
  dict.to_list(facts.units)
  |> list.filter_map(fn(one) {
    case one.1 {
      unit_facts.Object(talkable:) if talkable.event_talk -> Ok(one.0)
      unit_facts.Object(..)
      | unit_facts.Creature(..)
      | unit_facts.AnotherPlayer(..) -> Error(Nil)
    }
  })
  |> list.sort(int.compare)
}

pub fn only_an_open_goal_marks_a_starter_for_a_talk_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  let unit_settings = world_entry_support.unit_settings()
  let assert Ok(unit) = unit_entry.start(start:, placement:, unit_settings:)
    as "the tables hold the level's rows"
  let entered =
    unit_state.State(
      ..unit,
      shown: dict.from_list([
        object(20, 20_078),
        object(21, 50_305),
        object(22, 27_364),
      ]),
    )
  let tables =
    soldier_event_support.tables(base: unit_settings.tables, events: [
      soldier_event_support.event(
        tables: unit_settings.tables,
        id: 226,
        starter: 20_078,
        waves: [],
      ),
      soldier_event_support.event(
        tables: unit_settings.tables,
        id: 449,
        starter: 27_364,
        waves: [],
      ),
      soldier_event_support.event(
        tables: unit_settings.tables,
        id: 556,
        starter: 50_305,
        waves: [],
      ),
    ])
  let holding = fn(view: QuestView) {
    unit_state.State(
      ..entered,
      copies: copies.Copies(
        ..entered.copies,
        quests: copy.Quests(view:, held_buttons: set.new()),
      ),
    )
  }
  let logged = fn(quest_id, done) {
    holding(soldier_event_support.logged(tables:, quest_id:, done:))
  }
  // Each row: the player, and the units marked.
  [
    #("the quest is not held, so its goal is closed", entered, []),
    #("the goal is open", logged(5029, []), [20]),
    #("the goal is done", logged(5029, [0]), []),
    #("the starter has an activate spell", logged(8945, []), []),
    // A stone head gives the quest of its own event: before the quest is accepted its talk
    // offers the quest and starts nothing.
    #("the stone head's quest is not accepted", entered, []),
    #("the stone head's goal is open", logged(6441, []), [22]),
  ]
  |> list.each(fn(row) {
    let #(why, player, marked) = row
    assert #(why, marked_by(entered: player, tables:)) == #(why, marked)
  })
}
