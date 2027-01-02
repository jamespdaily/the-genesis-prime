//// The exits of the start zones, the capital ships, the crashed ships' Departments, the
//// rooms of Drusera's receivers and her story quests: the objects of Northern Wilds,
//// Everstar Grove, Crimson Isle and Levian Bay, the ships of Thayd, Illium, Wilderrun and
//// Malgrave, the Departments' consoles of Western Grimvault, and the levers, doors and
//// panels under Thayd and Illium, that ask the player yes or no
//// (`ClientSideInteraction.interactionType` 4) and take it to another place; the Unstable
//// Ground of Flamedancer Enclave (Creature2 36236), whose press asks nothing; and Drusera's
//// portals in Thayd and Illium, which have no activate spell. The client's rows hold no
//// place a press leads to, so each landing is a row of the `zone_exit` content table with
//// its source; a later exit is a new row. "The yes" below is the press where no question is
//// asked.
////
//// ```
//// content.load: rows ─▶ select(rows, tables) ─▶ Exits | refusals (the load stops)
//// the cast's Activated ─▶ landing, on the unit's copy of the quests, before the count
////   ├ Ok(place) ─▶ count ─▶ unit/movement/departures.begin, unless already leaving
////   ├ NotAnExit ─▶ not this rule's
////   └ StepsUndone ─▶ count, one log line, no move
//// ```
////
//// - **A row** is the exit's Creature2, the WorldLocation2 row it lands at and the
////   QuestObjective its yes counts, or none. A ship's names none: a goal that asks for its
////   zone counts the arrival.
//// - **The yes counts the row's objective**: a type 5 or 12 one by the creature's link to it,
////   and a place goal (type 22) with no marker, which no arrival completes, by the row
////   (`objective.counts`).
//// - **Who may press** is the press's to judge: the activate column's prerequisite, and
////   `Creature2.prerequisiteIdAnimState` (`objective_link.of`). A yes to a ship's warning
////   spell, for a player below its level, travels too.
//// - **A portal with no spell** is an InstancePortal of type 1 or 3 whose four activate
////   columns are all spell 0: the client marks its press (chooser `0x140479560`, interaction
////   kind 36) and sends 0xb3 (`0x14039d4a0`). The server offers that press to every player
////   the unit is shown to (`offers_press`), up to `portal_press_reach` from it
////   (`press_limits`). Any other creature with no activate spell is no exit: a ship whose
////   column for the player is spell 0 is not offered.
//// - **An exit waits for its quest's earlier steps.** While a quest of the log lists the
////   row's objective and it is neither open nor done, the yes moves nobody. Quests 3963 and
////   5594 cannot be abandoned (Quest2.flags 0x4000), so a player who left with a step undone
////   would keep it in a zone it had left.
//// - **An exit serves every player**: a counted use of it is never released (`is_exit`,
////   `objective.advance`).
//// - **No recovery at login**: a player saved between the yes and the move is where it
////   pressed, and uses the object again. So is a player whose server crashes after the
////   landing and before the next save (`place_save.save_period_ms`): the place and the quests
////   are saved together, so both are of before the yes.
////
//// Failure table:
////
//// | What goes wrong | What happens | Where |
//// |---|---|---|
//// | A row's creature has no Creature2 row, or is no portal with no spell and has no activate spell that asks yes or no, or nothing | The load stops, naming the row | `select` |
//// | A row's landing has no WorldLocation2 row in a world | The load stops, naming the row | `select` |
//// | A row's objective is in no quest, or its reward pane does not list the creature | The load stops, naming the row | `select` |
//// | A creature with no row | No landing | `landing` |
//// | A step before the exit's objective is undone | No landing, one log line | `landing`, `objective.used` |
//// | The player is leaving already | No second move | `objective.used` |

import genesis_prime/data/content/refusal
import genesis_prime/data/gap
import genesis_prime/data/table/client_side_interaction
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, Creature2Id, Spell4Id, WorldLocation2Id,
}
import genesis_prime/data/table/instance_portal
import genesis_prime/data/table/loader/store.{type Key} as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/spell_plan.{type Limits}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// The table's name in the log, in a refusal and of its term.
pub const table = "zone_exit"

/// The `ClientSideInteraction.interactionType` of the yes-or-no question.
const yes_or_no = 4

/// No `ClientSideInteraction`: the spell asks the player nothing. No row of the table has it.
const no_interaction = 0

/// The InstancePortal.instancePortalTypeEnum values whose creature the client marks with
/// the press of interaction kind 36 (`InstancePortal.instancePortalTypeEnum`, chooser
/// `0x140479560`).
const pressed_portal_types = [1, 3]

/// How far from a portal the client takes its press, between the two bodies' edges: the
/// range of interaction kind 36 (`0x140c48b70`).
const portal_press_reach = 6.0

/// One row of the zone_exit table as the load reads it.
pub type Row {
  Row(creature_id: Int, world_location2_id: Int, objective_id: Option(Int))
}

/// The places each objective is listed at (`quest_row.listed_objectives`).
type Listed =
  Dict(Int, List(#(quest_row.Quest, Int, quest_row.Objective)))

/// A quest that lists the objective an exit's yes counts, and the objective's slot in it.
type Step {
  Step(quest_id: Int, index: Int)
}

/// Where one exit lands, the objective its yes counts, and the steps it waits on.
type Exit {
  Exit(place: Place, goal: Option(Int), steps: List(Step))
}

/// The exits of a load, by their creature.
pub opaque type Exits {
  Exits(by_creature: Dict(Int, Exit))
}

/// Why a creature does not take the player.
pub type Refusal {
  /// The creature is not an exit.
  NotAnExit
  /// The quest is held and the exit's objective is neither open nor done.
  StepsUndone(quest_id: Int)
}

/// The exits the rows make, or every row the load refuses.
pub fn select(
  rows rows: List(Row),
  tables tables: table_store.Tables,
) -> Result(Exits, List(refusal.Refusal)) {
  let listed = steps_by_objective(rows:, tables:)
  let #(exits, refusals) =
    list.fold(rows, #([], []), fn(done, row) {
      case exit_of_row(row:, tables:, listed:) {
        Ok(exit) -> #([#(row.creature_id, exit), ..done.0], done.1)
        Error(broken) -> #(done.0, [
          refusal.Refusal(
            table:,
            row: refusal.RowId(row.creature_id),
            rule: string.join(broken, "; "),
          ),
          ..done.1
        ])
      }
    })
  case refusals {
    [] -> Ok(Exits(by_creature: dict.from_list(exits)))
    [_, ..] -> Error(list.reverse(refusals))
  }
}

/// The exit a row makes, or the rules it breaks.
fn exit_of_row(
  row row: Row,
  tables tables: table_store.Tables,
  listed listed: Listed,
) -> Result(Exit, List(String)) {
  let creature_broken = case
    presses_to_leave(tables:, id: row.creature_id)
    || is_portal_with_no_spell(
      tables:,
      creature_id: Creature2Id(row.creature_id),
    )
  {
    True -> []
    False -> [
      "Creature2 "
      <> int.to_string(row.creature_id)
      <> " has no activate spell that asks yes or no, or nothing",
    ]
  }
  let landing =
    world_location2.get(tables:, id: WorldLocation2Id(row.world_location2_id))
    |> result.try(fn(found) { start_place.of_row(row: found) })
    |> result.replace_error([
      "the landing "
      <> int.to_string(row.world_location2_id)
      <> " has no WorldLocation2 row in a world",
    ])
  let steps = case row.objective_id {
    None -> Ok([])
    Some(objective_id) -> steps_of(row:, objective_id:, tables:, listed:)
  }
  case creature_broken, landing, steps {
    [], Ok(place), Ok(steps) -> Ok(Exit(place:, goal: row.objective_id, steps:))
    broken, _, _ ->
      Error(
        list.flatten([
          broken,
          result.unwrap_error(landing, []),
          result.unwrap_error(steps, []),
        ]),
      )
  }
}

/// Whether the client marks the creature with a portal's press.
fn is_pressed_portal(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> Bool {
  {
    use row <- result.try(creature2.get(tables:, id: creature_id))
    instance_portal.get(tables:, id: creature2.instance_portal_id(row))
  }
  |> result.map(fn(portal) {
    list.contains(pressed_portal_types, portal.instance_portal_type_enum)
  })
  |> result.unwrap(False)
}

/// Whether the creature is such a portal and has no activate spell in any column.
fn is_portal_with_no_spell(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> Bool {
  is_pressed_portal(tables:, creature_id:)
  && case creature2.get(tables:, id: creature_id) {
    Ok(row) ->
      list.all(activate.creature_of(row:).columns, fn(column) {
        column.spell4_id == 0
      })
    Error(Nil) -> False
  }
}

/// Whether the server offers the creature's press to whoever is shown it, as an exit that is
/// a portal with no spell: no quest goal and no spell column says who may take it.
pub fn offers_press(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> Bool {
  is_portal_with_no_spell(tables:, creature_id:)
  && is_exit(tables:, creature_id:)
}

/// How far the client takes a press that sends 0xb3 at the creature: a portal's reach, or
/// that of any other use (`activate.use_limits`).
pub fn press_limits(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> Limits {
  case is_pressed_portal(tables:, creature_id:) {
    True -> activate.reach_limits(max: portal_press_reach)
    False -> activate.use_limits
  }
}

/// Whether one of the creature's activate spells asks yes or no, or asks nothing: the yes,
/// or the press, is then all the player does to leave.
fn presses_to_leave(tables tables: table_store.Tables, id id: Int) -> Bool {
  case creature2.get(tables:, id: Creature2Id(id)) {
    Error(Nil) -> False
    Ok(row) ->
      list.any(activate.creature_of(row:).columns, fn(column) {
        let asked = interaction_type(tables:, spell4_id: column.spell4_id)
        asked == Ok(yes_or_no) || asked == Ok(no_interaction)
      })
  }
}

/// The `interactionType` of the interaction the spell's base names, `no_interaction` for a
/// base that names none.
fn interaction_type(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Result(Int, Nil) {
  use spell <- result.try(spell4.get(tables:, id: Spell4Id(spell4_id)))
  use base <- result.try(spell4_base.get(
    tables:,
    id: spell4.spell4_base_id_base_spell(spell),
  ))
  let named = spell4_base.client_side_interaction_id(base)
  use <- bool.guard(named.value == 0, Ok(no_interaction))
  use interaction <- result.map(client_side_interaction.get(tables:, id: named))
  interaction.interaction_type
}

/// Where the quests that list an objective a row names list their objectives
/// (`quest_row.listed_objectives`).
fn steps_by_objective(
  rows rows: List(Row),
  tables tables: table_store.Tables,
) -> Listed {
  let named =
    list.filter_map(rows, fn(row) { option.to_result(row.objective_id, Nil) })
  quest2.all(tables)
  |> list.filter(fn(quest) {
    list.any(quest_row.objective_ids(quest:), list.contains(named, _))
  })
  |> list.filter_map(fn(quest) { quest_row.quest_of(tables:, id: quest.id) })
  |> quest_row.listed_objectives
}

/// The steps of the row's objective, or the rule it breaks: a quest lists it, and its
/// reward pane lists the exit's creature.
fn steps_of(
  row row: Row,
  objective_id objective_id: Int,
  tables tables: table_store.Tables,
  listed listed: Listed,
) -> Result(List(Step), List(String)) {
  case dict.get(listed, objective_id) {
    Error(Nil) ->
      Error([
        "no Quest2 row lists the objective " <> int.to_string(objective_id),
      ])
    Ok(places) ->
      case
        list.all(places, fn(place) {
          target_group.listed_creatures(tables:, group: { place.2 }.reward_pane)
          |> list.contains(row.creature_id)
        })
      {
        True ->
          Ok(
            list.map(places, fn(place) {
              Step(quest_id: { place.0 }.id, index: place.1)
            }),
          )
        False ->
          Error([
            "QuestObjective "
            <> int.to_string(objective_id)
            <> "'s reward pane does not list Creature2 "
            <> int.to_string(row.creature_id),
          ])
      }
  }
}

/// No exit.
pub fn none() -> Exits {
  Exits(by_creature: dict.new())
}

/// Puts the exits under the key, once.
pub fn put(key key: Key, exits exits: Exits) -> Nil {
  table_store.put_content(key:, table:, id: 0, value: exits)
}

/// The exit of a creature, of the load the tables are read with.
fn exit_of(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> Result(Exit, Nil) {
  let exits: Exits = table_store.content_of(tables:, table:, id: 0)
  dict.get(exits.by_creature, creature_id.value)
}

/// Whether the creature is an exit. An exit serves every player who passes, so a counted
/// use of it is never released (`objective.advance`).
pub fn is_exit(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> Bool {
  result.is_ok(exit_of(tables:, creature_id:))
}

/// The QuestObjective the yes at the creature counts, if it is an exit whose row names one.
pub fn goal(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> Option(Int) {
  exit_of(tables:, creature_id:)
  |> option.from_result
  |> option.then(fn(exit) { exit.goal })
}

/// The landing of an exit for the player's log, asked before the use is counted.
pub fn landing(
  tables tables: table_store.Tables,
  quests quests: QuestView,
  creature_id creature_id: Creature2Id,
) -> Result(Place, Refusal) {
  use exit <- result.try(
    exit_of(tables:, creature_id:) |> result.replace_error(NotAnExit),
  )
  case list.find(exit.steps, waits_on(tables:, quests:, step: _)) {
    Ok(step) -> Error(StepsUndone(quest_id: step.quest_id))
    Error(Nil) -> Ok(exit.place)
  }
}

/// Whether the log holds the step's quest with its objective neither open nor done.
fn waits_on(
  tables tables: table_store.Tables,
  quests quests: QuestView,
  step step: Step,
) -> Bool {
  list.contains(quest_view.active_ids(view: quests), step.quest_id)
  && {
    let quest = quest_view.quest_of(tables:, quest_id: step.quest_id)
    !quest_view.objective_open(view: quests, quest:, index: step.index)
    && !quest_view.objective_done(view: quests, quest:, index: step.index)
  }
}

/// What the exits leave out or guess.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Zone exits",
      missing: "where the four exits land: the client's rows name no place for the yes. Those of Northern Wilds and Everstar Grove land at the circle of their quest's receiver, those of Crimson Isle and Levian Bay where the client's teleport to the next zone from the sky map does, guesses of the server",
    ),
    gap.Entry(
      area: "Zone exits",
      missing: "that an exit waits for the steps before its own: the client opens it for the achievement alone, so the wait is the server's choice, and a player who says yes with a step undone is told nothing",
    ),
    gap.Entry(
      area: "Zone exits",
      missing: "an exit of a later zone, or a ship of the Northern Wastes (Creature2 67489 and 67501), whose landing is not known has no row, so its yes moves nobody",
    ),
    gap.Entry(
      area: "Zone exits",
      missing: "where the consoles of the crashed ships' Departments lead: the client's rows name no landing, and which console leads to which place is bezgelor's",
    ),
    gap.Entry(
      area: "Zone exits",
      missing: "that a goal to find a place with no marker (QuestObjective 14634, Department 5150) counts at the yes at its console and not on the landing inside, a guess of the server",
    ),
    gap.Entry(
      area: "Zone exits",
      missing: "where a capital ship lands: the client's rows name no place for the yes. Most land where a client teleport spell to that zone leads; the two into Malgrave and the two into Crimson Badlands at places taken from bezgelor, those of Crimson Badlands marked as its guesses",
    ),
    gap.Entry(
      area: "Zone exits",
      missing: "that the landing of the ship of Thayd to Whitevale lies outside the zone quest 8800 asks for: the client's map names Thermock Lake East at the landing pad and Thermock Hold two metres off, so the goal counts once the player steps that way",
    ),
    gap.Entry(
      area: "Zone exits",
      missing: "a ship back from Crimson Badlands: no object there is a row, so a player leaves by recall",
    ),
    gap.Entry(
      area: "Zone exits",
      missing: "a combat gate on an exit or a ship: the client's rows name none, so the server lets a player in combat leave, a marked guess",
    ),
    gap.Entry(
      area: "Zone exits",
      missing: "whether the client offers the press of a ship to a mounted player, or closes its question on a hit: not traced, and a player who says yes mounted lands on foot",
    ),
  ]
}
