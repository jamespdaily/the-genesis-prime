//// The departures terminals at the end of the training simulation, and where each lands
//// the player: the rule behind "Bon Voyage" (Quest2 10528, Exile; 10530, Dominion).
////
//// ```
//// 0x97 ─▶ the terminal's prerequisite (`objective_link.of`)
////   ├ closed ─▶ 0x7fc, no 0x7fd
////   └ open ─▶ 0x7fd ─▶ yes ─▶ the cast's Activated(unit, creature)
//// Activated ─▶ landing ─ Ok(place) ─▶ objective.Used counts what is open
////                                      ─▶ State.departing = Some(place), 0 ms `timer`
//// timer ─▶ connection/departures.due ─▶ leave the tutorial map, join the landing's
//// world entry ─▶ recovered ─▶ a login between the count and the move enters at the landing
//// ```
////
//// - **The terminals** (`terminals`): each terminal's Creature2, quest, travel and choice
////   objectives and landing WorldLocation2 row. No client column ties a terminal to its
////   landing; the match rests on the choice objectives' `worldLocationsIdIndicator00`
////   rows, the world data's spawns (the world database) and the objectives' texts.
//// - **The client's gate** (`Creature2.prerequisiteIdAnimState`, `departures.no_client_gate`):
////   the server offers a terminal exactly when the client does (`objective_link.of`), and
////   `landing` answers a yes in the same cases.
//// - **The count** (`QuestObjective.type.23`): the client counts a use of any unit in the
////   objective's TargetGroup with no mask, and a faction's objectives share one group, so
////   `choice_terminal` ties each choice objective to its terminal for `objective.counts`.
//// - **The move** is an in-world 0xad and the usual burst (`0x1403b6de0.resets`) with the
////   quest log kept (`quest_log.process_wide`), by the Holocrypt's leave and join
////   (`connection/departures`).
//// - **The recovery** (`recovered`): a save between the count and the move holds the
////   counted choice and a place in the tutorial, and the next login enters at the
////   choice's landing, so no failure between them strands the player at a terminal
////   whose travel is done.

import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, Creature2Id, Faction2Id, QuestObjectiveId, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/platform/step/step.{type TimerId, TimerId}
import genesis_prime/shared/quest/quest_row.{type Quest}
import genesis_prime/shared/quest/quest_view.{type QuestView}
import gleam/bool
import gleam/list
import gleam/option.{type Option}
import gleam/result

/// One departures terminal: its Creature2, the faction's quest and travel objective
/// (a QuestObjective id), its own choice objective and the WorldLocation2 row it
/// lands the player at.
type Terminal {
  Terminal(
    creature_id: Int,
    quest_id: Int,
    travel_objective_id: Int,
    choice_objective_id: Int,
    landing_location_id: Int,
  )
}

/// The four terminals (the table above).
const terminals: List(Terminal) = [
  Terminal(
    creature_id: 73_606,
    quest_id: 10_528,
    travel_objective_id: 21_327,
    choice_objective_id: 21_328,
    landing_location_id: 42_074,
  ),
  Terminal(
    creature_id: 73_605,
    quest_id: 10_528,
    travel_objective_id: 21_327,
    choice_objective_id: 21_329,
    landing_location_id: 41_641,
  ),
  Terminal(
    creature_id: 74_773,
    quest_id: 10_530,
    travel_objective_id: 21_348,
    choice_objective_id: 21_349,
    landing_location_id: 42_148,
  ),
  Terminal(
    creature_id: 74_772,
    quest_id: 10_530,
    travel_objective_id: 21_348,
    choice_objective_id: 21_350,
    landing_location_id: 8223,
  ),
]

/// Why a terminal does not take the player.
pub type Refusal {
  /// The creature is not one of the terminals.
  NotATerminal
  /// The client does not offer the terminal: the quest is not held, or its talk is not
  /// done.
  TravelClosed
}

/// The timer that starts the move once the cast's frames are carried out. The
/// connection's own timers are below the cast rule's, which start at 1000
/// (genesis_prime/unit/cast/state `first_timer`).
pub const timer = TimerId(12)

/// Whether the timer is this rule's, for the connection to hand it to
/// `connection/departures.due`.
pub fn owns(timer candidate: TimerId) -> Bool {
  candidate == timer
}

/// The states of a quest in the client's log that the terminal's prerequisite tests with
/// its type 6 conditions (`quest_view.state`): achieved and completed.
const achieved = 2

const completed = 3

/// The terminal of a creature.
fn terminal_of(creature_id creature_id: Creature2Id) -> Result(Terminal, Nil) {
  list.find(terminals, fn(terminal) {
    terminal.creature_id == creature_id.value
  })
}

/// The quest the terminal's faction holds, read from the tables the load checked
/// (`requirements`).
fn quest_of(
  tables tables: table_store.Tables,
  terminal terminal: Terminal,
) -> Quest {
  let assert Ok(quest) = quest_row.quest_of(tables:, id: terminal.quest_id)
    as "the load checked the terminal's quest and its objectives"
  quest
}

/// The slot of the objective in the quest.
fn index_of(
  quest quest: Quest,
  objective_id objective_id: Int,
) -> Result(Int, Nil) {
  list.index_map(quest.objectives, fn(objective, index) { #(index, objective) })
  |> list.find(fn(slot) { { slot.1 }.objective_id == objective_id })
  |> result.map(fn(slot) { slot.0 })
}

/// The slot of an objective the load checked is one of the terminal's quest.
fn checked_index_of(quest quest: Quest, objective_id objective_id: Int) -> Int {
  let assert Ok(index) = index_of(quest:, objective_id:)
    as "the load checked that the quest holds the terminal's objectives"
  index
}

/// Whether the terminal's travel objective is open in the log: the quest is in the
/// active list, the travel is not done and its talk is (`quest_view.objective_open`).
fn travel_open(
  tables tables: table_store.Tables,
  quests quests: QuestView,
  terminal terminal: Terminal,
) -> Bool {
  let quest = quest_of(tables:, terminal:)
  quest_view.objective_open(
    view: quests,
    quest:,
    index: checked_index_of(quest:, objective_id: terminal.travel_objective_id),
  )
}

/// Whether the terminal's choice objective is done in a quest the log holds in its
/// active list.
fn choice_done(
  tables tables: table_store.Tables,
  quests quests: QuestView,
  terminal terminal: Terminal,
) -> Bool {
  let quest = quest_of(tables:, terminal:)
  list.contains(quest_view.active_ids(view: quests), terminal.quest_id)
  && quest_view.objective_done(
    view: quests,
    quest:,
    index: checked_index_of(quest:, objective_id: terminal.choice_objective_id),
  )
}

/// The place of the terminal's landing row.
fn landing_row(
  tables tables: table_store.Tables,
  terminal terminal: Terminal,
) -> Result(Place, Nil) {
  use row <- result.try(world_location2.get(
    tables:,
    id: WorldLocation2Id(terminal.landing_location_id),
  ))
  start_place.of_row(row:)
}

/// The place of the terminal's landing row, which the load checked.
fn place_of(
  tables tables: table_store.Tables,
  terminal terminal: Terminal,
) -> Place {
  let assert Ok(place) = landing_row(tables:, terminal:)
    as "the load checked the terminal's landing row"
  place
}

/// The landing of a terminal for the player's log, when the client offers the terminal
/// (`Prerequisite` 41793 and 42982): the faction's travel objective is open, or its quest
/// is achieved (state 2) or completed (state 3). The WorldLocation2 row's place.
pub fn landing(
  tables tables: table_store.Tables,
  quests quests: QuestView,
  creature_id creature_id: Creature2Id,
) -> Result(Place, Refusal) {
  use terminal <- result.try(
    terminal_of(creature_id:) |> result.replace_error(NotATerminal),
  )
  let quest_state =
    quest_view.state(view: quests, quest: quest_of(tables:, terminal:))
  case
    travel_open(tables:, quests:, terminal:)
    || quest_state == achieved
    || quest_state == completed
  {
    True -> Ok(place_of(tables:, terminal:))
    False -> Error(TravelClosed)
  }
}

/// The terminal a choice objective belongs to, by the objective's QuestObjective id (its
/// `worldLocationsIdIndicator00` row, in world 3460, is the terminal's place; see the
/// module doc); `None` for an objective that is not a terminal's choice, which any unit
/// of its group counts (`objective.counts`).
pub fn choice_terminal(objective_id objective_id: Int) -> Option(Creature2Id) {
  list.find(terminals, fn(terminal) {
    terminal.choice_objective_id == objective_id
  })
  |> result.map(fn(terminal) { Creature2Id(terminal.creature_id) })
  |> option.from_result
}

/// Whether the creature is one of the four terminals. A terminal serves every player who
/// passes and is not spent by a use, so a counted use of it is never released
/// (`objective.advance`).
pub fn is_terminal(creature_id creature_id: Creature2Id) -> Bool {
  result.is_ok(terminal_of(creature_id:))
}

/// The place a character enters the world at, given the place it was saved at and its
/// saved quest log: the landing of the terminal whose choice objective the log holds done
/// while the saved place is still in the training simulation (a save between the count
/// and the move), the saved place otherwise.
pub fn recovered(
  tables tables: table_store.Tables,
  quests quests: QuestView,
  place place: Place,
) -> Place {
  use <- bool.guard(
    when: start_place.world_id(place) != start_place.training_world,
    return: place,
  )
  case
    list.find(terminals, fn(terminal) {
      choice_done(tables:, quests:, terminal:)
    })
  {
    Ok(terminal) -> place_of(tables:, terminal:)
    Error(Nil) -> place
  }
}

const from_table = "the server's departures terminals"

/// Whether the objective of the pair is a use of a TargetGroup (type 23) whose group holds
/// the pair's terminal, so a use of the terminal counts it (`objective.counts`).
fn counts_its_terminal(
  tables tables: table_store.Tables,
  pair pair: #(Int, Terminal),
) -> Bool {
  let #(objective_id, terminal) = pair
  case
    quest_objective.get(tables:, id: QuestObjectiveId(objective_id)),
    creature2.get(tables:, id: Creature2Id(terminal.creature_id))
  {
    Ok(objective), Ok(creature) ->
      case objective_kind.used_group(objective_kind.of_row(objective)) {
        Ok(target_group_id) ->
          target_group.contains(
            tables:,
            group: target_group_id.value,
            unit: target_group.Unit(
              creature_id: Creature2Id(terminal.creature_id),
              faction_id: Faction2Id(creature.faction_id),
              unit_race_id: creature2.unit_race_id(creature),
              // A terminal is read from its Creature2 row alone, so it carries 0 and no
              // TargetGroup of type 9 holds it: a departure that waits on a type 9 group is
              // not served (genesis_prime/shared/creature/creature_set).
              set_id: 0,
            ),
          )
        Error(Nil) -> False
      }
    _, _ -> False
  }
}

/// The load's checks that each terminal's Creature2, its travel and choice objectives
/// (QuestObjective rows of type 23 whose TargetGroup holds the terminal), its quest with
/// those objectives in its slots and its landing's WorldLocation2 row (in a world) are in
/// the client's tables, so a client without one fails the server's start.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table:,
      column: "Creature2 id",
      to_table: "Creature2",
      missing: fn(tables) {
        list.map(terminals, fn(terminal) { terminal.creature_id })
        |> list.filter(fn(creature_id) {
          result.is_error(creature2.get(tables:, id: Creature2Id(creature_id)))
        })
      },
    ),
    table_store.Requirement(
      from_table:,
      column: "QuestObjective id",
      to_table: "QuestObjective",
      missing: fn(tables) {
        list.flat_map(terminals, fn(terminal) {
          [
            #(terminal.travel_objective_id, terminal),
            #(terminal.choice_objective_id, terminal),
          ]
        })
        |> list.filter(fn(pair) { !counts_its_terminal(tables:, pair:) })
        |> list.map(fn(pair) { pair.0 })
        |> list.unique
      },
    ),
    table_store.Requirement(
      from_table:,
      column: "Quest2 id",
      to_table: "Quest2",
      missing: fn(tables) {
        list.filter(terminals, fn(terminal) {
          quest_row.quest_of(tables:, id: terminal.quest_id)
          |> result.map(fn(quest) {
            result.is_error(index_of(
              quest:,
              objective_id: terminal.travel_objective_id,
            ))
            || result.is_error(index_of(
              quest:,
              objective_id: terminal.choice_objective_id,
            ))
          })
          |> result.unwrap(True)
        })
        |> list.map(fn(terminal) { terminal.quest_id })
        |> list.unique
      },
    ),
    table_store.Requirement(
      from_table:,
      column: "WorldLocation2 id",
      to_table: "WorldLocation2",
      missing: fn(tables) {
        list.filter(terminals, fn(terminal) {
          result.is_error(landing_row(tables:, terminal:))
        })
        |> list.map(fn(terminal) { terminal.landing_location_id })
      },
    ),
  ]
}
