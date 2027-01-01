//// A Soldier holdout's quest goal at the character, from the map's news at the player's unit
//// (`genesis_prime/unit/sight/viewers`) to the quest log. Expected values come from these
//// places.
//// - `QuestObjective.type.25`: the goal's `data` is its PathSoldierEvent id.
//// - Quest 4978's goals: 13392 (type 22), then 7084 (type 25, event 99), which flags 3 close
////   until the first is done.
//// - Quest 4853's goal 6750 counts a use of Creature2 18341, the starter of its event 97. In
////   the recording of the quest the starter stays after that press, and the event begins at
////   it.

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_rule
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/data/message/soldier_event_result.{Success}
import genesis_prime/data/table/id.{PathSoldierEventId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/map/message as map_message
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view
import genesis_prime/shared/unit/copy
import genesis_prime/unit/out
import genesis_prime/unit/player/copies
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{UnitSettings}
import gleam/list
import gleam/set
import support/character_rule_driver_support as driver
import support/character_tables
import support/quest_support
import support/soldier_event_support as support
import tools/owned_test

/// The character tables naming a key that holds these events' starters.
fn tables() -> table_store.Tables {
  let base = character_tables.shared()
  let events =
    list.map([#(97, 18_341), #(99, 20_727)], fn(one) {
      support.event(tables: base, id: one.0, starter: one.1, waves: [])
    })
  support.tables(base:, events:)
}

/// Whether the goal of quest 4978's event is done after the player who holds this log is told
/// of the event's win.
fn won_counts(log: QuestLog) -> Bool {
  let tables = tables()
  let #(player, rules) = driver.a_player_in(tables:, level: 12, quests: [])
  let held =
    character.State(
      ..player.character,
      quests: log,
      sent_quests: character.quests_copy(
        quests: log,
        buttons: player.character.buttons,
      ),
    )
  let unit =
    unit_state.State(
      ..player.unit,
      copies: copies.Copies(
        ..player.unit.copies,
        quests: copy.Quests(view: quest_log.view(log:), held_buttons: set.new()),
      ),
    )
  let #(_, outs) =
    viewers.map_sent(
      entered: unit,
      unit_settings: UnitSettings(
        ..world_entry_support.unit_settings(),
        tables:,
      ),
      now: world_entry_support.now(),
      notice: map_message.SoldierEvent(map_message.SoldierEnded(
        event_id: PathSoldierEventId(99),
        result: Success,
      )),
    )
  let after =
    list.fold(outs, held, fn(state, sent) {
      case sent {
        out.ToCharacter(message:) ->
          character_rule.step(
            state:,
            rules:,
            now: world_entry_support.now(),
            message:,
          ).0
        _ -> state
      }
    })
  quest_view.objective_done(
    view: quest_log.view(log: after.quests),
    quest: quest_view.quest_of(tables:, quest_id: 4978),
    index: 1,
  )
}

pub fn a_win_counts_its_open_goal_and_no_closed_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = tables()
  let logged = fn(done) { quest_support.logged(tables:, quest_id: 4978, done:) }
  assert won_counts(logged([0])) as "the open goal counts"
  assert !won_counts(logged([])) as "the goal before it is not done"
}

pub fn a_soldier_starter_counted_by_a_use_is_not_released_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = tables()
  let advanced =
    objective.advance(
      log: quest_support.logged(tables:, quest_id: 4853, done: []),
      tables:,
      event: quest_support.a_use_event(
        creature: 18_341,
        spawn: 5,
        by_item: False,
      ),
      reused: set.new(),
      scripts: objective.no_rows(),
      now_ms: 1000,
    )
  let assert Ok(quest) = quest_row.quest_of(tables:, id: 4853)
  assert quest_view.objective_done(
    view: quest_log.view(log: advanced.log),
    quest:,
    index: 1,
  )
    as "the press does the goal 6750"
  assert list.filter(advanced.effects, fn(effect) {
      case effect {
        objective.ReleaseUnit(..) -> True
        _ -> False
      }
    })
    == []
}
