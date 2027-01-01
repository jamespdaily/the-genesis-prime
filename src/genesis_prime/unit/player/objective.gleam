//// What the unit tells the character about the quests, on the game connection: a use of a
//// creature or object, a cast that counts, a cast's quest advances, a position or zone
//// that changed, and what the player holds changing (genesis_prime/character/quest/quest_progress_step decides
//// each: the objectives, their frames, the buttons, the deadline timer, the copy of the quests
//// the unit reads, the units taken out of sight).
////
//// ```
//// use        ─▶ departures.landing and zone_exit.landing on the unit's copy of the quests
////               (before the count)
////               ─▶ Event(Counted(Used)) ─▶ then, with a landing: `State.departing` and the 0 ms timer
//// cast, talk ─▶ Event(Counted) | Event(Advanced)
//// held       ─▶ HeldChanged            (the spend of a charge, a development command's quest)
//// ```
////
//// - **The facts an event carries** are the unit's life and place, and its units only when the
////   player's quests count them (`unit_state.event_facts_of`).
//// - **An event never asks or ends the connection**: only a kill's level can (and the kill is
////   taken in `connection`); `Completing` is the one that asks, at the end of each input.
//// - **The unit only tells**: each function here returns the unit and a `ToCharacter` out; the
////   host delivers it to the character at its place among the unit's writes.

import genesis_prime/character/message as character_message
import genesis_prime/data/table/id.{Faction2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/player/departures
import genesis_prime/shared/player/zone_exit
import genesis_prime/shared/quest/objective_advance
import genesis_prime/shared/quest/objective_event
import genesis_prime/unit/movement/departures as unit_departures
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/soldier_event
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The unit and what it does after the player's yes finished a cast that used the unit
/// `target`: the use, `event` of `objective_event.Used`, is told to the character. A use
/// `by_item` counts for no objective that waits for the creature's own activate cast
/// (`objective_event.Used`). A use can also move the player
/// (genesis_prime/unit/movement/departures `begin`): a departures terminal whose landing the
/// player's log still opens (`departures.landing`, asked before the count, which can finish
/// the quest), the exit of a start zone whose quest's earlier steps are done, or a capital
/// ship (`zone_exit.landing`, asked before the count too), and a dungeon's exit, teleport pad
/// or lift (genesis_prime/data/world/dungeon), unless the player is already leaving. In a dungeon or an expedition a use that is not by
/// an item is told to the map too, for its event's goals.
pub fn used(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  target target: target_group.Unit,
  event event: objective_event.Event,
) -> #(unit_state.State, List(Out)) {
  let landing =
    departures.landing(
      tables: unit_settings.tables,
      quests: entered.copies.quests.view,
      creature_id: target.creature_id,
    )
  let start_exit =
    zone_exit.landing(
      tables: unit_settings.tables,
      quests: entered.copies.quests.view,
      creature_id: target.creature_id,
    )
  // The exit is found by the player's world, since one exit creature may serve several
  // dungeons.
  let world_id = start_place.world_id(movement.place(state: entered.movement))
  let exit_or_pad =
    dungeon.by_world(tables: unit_settings.tables, world_id:)
    |> result.try(fn(built) {
      use <- bool.guard(
        when: built.exit_creature_id != target.creature_id.value,
        return: Error(Nil),
      )
      dungeon.return_place(
        tables: unit_settings.tables,
        dungeon: built,
        faction: Faction2Id(entered.identity.faction_id),
        kept: entered.return_place,
      )
    })
    |> result.lazy_or(fn() {
      dungeon.pad_place(
        tables: unit_settings.tables,
        world_id:,
        creature_id: target.creature_id,
        done: entered.lift_goals_done,
      )
    })
  let in_copy = used_in_copy(entered:, tables: unit_settings.tables, event:)
  let #(entered, counted_outs) = counted(entered:, unit_settings:, now:, event:)
  let pressed = case event {
    objective_event.Used(unit:, by_item: False, ..) ->
      soldier_event.pressed(
        entered:,
        tables: unit_settings.tables,
        target:,
        starter: unit.spawn_id,
      )
    objective_event.Used(by_item: True, ..)
    | objective_event.TalkedTo(..)
    | objective_event.Killed(..)
    | objective_event.Cast(..)
    | objective_event.Touched(..) -> []
  }
  let told = list.flatten([in_copy, pressed, counted_outs, waiting(start_exit)])
  let to = case landing, start_exit, entered.departing {
    Ok(place), _, _ -> Some(place)
    Error(departures.NotATerminal), Ok(place), None -> Some(place)
    Error(departures.NotATerminal), Error(zone_exit.NotAnExit), None ->
      option.from_result(exit_or_pad)
    Error(departures.NotATerminal), _, _
    | Error(departures.TravelClosed), _, _
    -> None
  }
  case to {
    Some(place) -> {
      let #(entered, leaving) = unit_departures.begin(entered:, to: place)
      #(entered, list.append(told, leaving))
    }
    None -> #(entered, told)
  }
}

/// The line of an exit that does not take the player yet (`zone_exit.StepsUndone`), since the
/// client shows nothing after its yes.
fn waiting(found found: Result(Place, zone_exit.Refusal)) -> List(Out) {
  case found {
    Error(zone_exit.StepsUndone(quest_id:)) -> [
      out.Log(
        level: step.LogInfo,
        text: "the exit moves nobody: quest "
          <> int.to_string(quest_id)
          <> " has a step before it undone",
      ),
    ]
    Ok(_) | Error(zone_exit.NotAnExit) -> []
  }
}

/// The tell that has the map's events count a use (genesis_prime/map/public_event): of a
/// stored unit in the copy the player is in, of a dungeon or an expedition. A use by an
/// item counts for none.
fn used_in_copy(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  event event: objective_event.Event,
) -> List(Out) {
  case event {
    objective_event.Used(unit:, by_item: False, ..) -> {
      let place = movement.place(state: entered.movement)
      case dungeon.is_dungeon(tables:, world_id: start_place.world_id(place)) {
        True -> [
          unit_tell.to_the_map(told: map_message.UsedInCopy(
            from: entered.address,
            spawn: unit.spawn_id,
          )),
        ]
        False -> []
      }
    }
    objective_event.Used(by_item: True, ..)
    | objective_event.TalkedTo(..)
    | objective_event.Killed(..)
    | objective_event.Cast(..)
    | objective_event.Touched(..) -> []
  }
}

/// The unit and what it does after the player did this to a creature: the character is told.
pub fn counted(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  event event: objective_event.Event,
) -> #(unit_state.State, List(Out)) {
  told(entered:, unit_settings:, now:, event: character_message.Counted(event:))
}

/// The unit and what it does after a cast's QuestAdvanceObjective rows advanced the player's
/// objectives (genesis_prime/character/quest/quest_advance), `with` the event of the cast's own use or cast
/// when it made one: the character is told.
pub fn advanced(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  advances advances: List(objective_advance.Advance),
  with with: Option(objective_event.Event),
) -> #(unit_state.State, List(Out)) {
  told(
    entered:,
    unit_settings:,
    now:,
    event: character_message.Advanced(advances:, with:),
  )
}

/// The unit's event for the character, with the facts the unit reads now.
pub fn told(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  event event: character_message.Event,
) -> #(unit_state.State, List(Out)) {
  #(entered, [
    out.ToCharacter(message: character_message.Event(
      from: entered.address,
      facts: unit_state.event_facts_of(
        entered:,
        tables: unit_settings.tables,
        now:,
      ),
      event:,
    )),
  ])
}
