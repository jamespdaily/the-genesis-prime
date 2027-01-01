//// The yes at the exit of a start zone or at a capital ship, as the unit takes it
//// (genesis_prime/unit/player/objective `used`): the use is told to the character and the
//// move's timer started. The exits and their landings are the migrated database's rows;
//// 12354 is the landing of Northern Wilds' exit (Creature2 27196), 20092 of Crimson Isle's
//// (Creature2 39962, quest 5594), 21660 of the ship of Illium to Wilderrun (Creature2 47505,
//// quest 8852) and 36729 of the ship of Malgrave to Illium (Creature2 51204), the place of
//// the client's "Transportation - To Illium" (Spell4 44079).
////
//// The consoles of the two crashed ships of Western Grimvault are pressed and answered:
//// Creature2 38466 and 38467 (the Fist of Azrion) and 46791 and 46792 (the Widowmaker) cast
//// Spell4 49872, 49873, 51364 and 51368 (Spell4Base 32748, 32749, 34050 and 34054), each
//// asking yes or no (ClientSideInteraction 929, 930, 941 and 942). The landings 30459
//// (World 1061, WorldZone 2081) and 32610 (WorldZone 2309) are inside the ships, 32779 and
//// 38258 at their doors. QuestObjective 14321 (Quest2 7887) and 14618 (Quest2 8094) are the
//// use of the two entry consoles (type 12, count 1). The client's answer 1 is a yes and 2 a
//// No (`opcode.0x805.fields`). `Creature2.prerequisiteIdAnimState` 18 shuts the Fist's
//// consoles to all but the Dominion (Faction2 166) and 19 the Widowmaker's to all but the
//// Exiles (167).

import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_log
import genesis_prime/data/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/data/message/interaction_result.{type InteractionResult}
import genesis_prime/platform/step/step
import genesis_prime/shared/player/departures
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/unit/copy
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/player/copies
import genesis_prime/unit/readiness
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import root/unit_take_support
import support/character_tables
import support/dungeon_scene_support as scene
import support/portal_support
import support/quest_plan_support
import support/quest_support
import support/zone_exit_support
import tools/owned_test

const northern_wilds = 27_196

const crimson_isle = 39_962

const illium_to_wilderrun = 47_505

const malgrave_to_illium = 51_204

fn settings() -> UnitSettings {
  let settings = world_entry_support.unit_settings()
  UnitSettings(
    ..settings,
    tables: zone_exit_support.migrated(tables: settings.tables),
  )
}

/// A living player in the Northern Wilds whose copy of the quests is this.
fn holding(quests quests: QuestView) -> unit_state.State {
  let unit =
    scene.unit_at(
      place: quest_plan_support.place_of(location_id: 12_354),
      dead: False,
    )
  unit_state.State(
    ..unit,
    copies: copies.Copies(
      ..unit.copies,
      quests: copy.Quests(view: quests, held_buttons: set.new()),
    ),
  )
}

fn move_started(outs: List(unit_out.Out)) -> Bool {
  list.contains(outs, unit_out.StartTimer(timer: departures.timer, after_ms: 0))
}

fn uses_told(outs: List(unit_out.Out)) -> Int {
  list.count(outs, fn(out) {
    case out {
      unit_out.ToCharacter(character_message.Event(
        event: character_message.Counted(objective_event.Used(..)),
        ..,
      )) -> True
      _ -> False
    }
  })
}

pub fn yes_at_an_exit_starts_the_move_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  let tables = settings.tables
  let landing = quest_plan_support.place_of(location_id: 12_354)
  let accepted =
    quest_log.view(log: quest_support.logged(tables:, quest_id: 3963, done: []))

  let #(leaving, outs) =
    scene.used_object_over(
      unit: holding(quests: accepted),
      unit_settings: settings,
      creature_id: northern_wilds,
    )
  assert leaving.departing == Some(landing)
    as "the player leaves for the exit's landing"
  assert move_started(outs) as "the move's timer is started"
  assert uses_told(outs) == 1 as "the use is told, to be counted"

  let elsewhere = quest_plan_support.place_of(location_id: 24_957)
  let already =
    unit_state.State(..holding(quests: accepted), departing: Some(elsewhere))
  let #(kept, again) =
    scene.used_object_over(
      unit: already,
      unit_settings: settings,
      creature_id: northern_wilds,
    )
  assert kept.departing == Some(elsewhere)
    as "a player already leaving keeps the landing it has"
  assert !move_started(again) as "and gets no second move"
  assert uses_told(again) == 1

  // Quest 5594 with 8249 done and 8365 not: the exit's objective is closed.
  let early =
    quest_log.view(
      log: quest_support.logged(tables:, quest_id: 5594, done: [0]),
    )
  let #(stayed, waiting) =
    scene.used_object_over(
      unit: holding(quests: early),
      unit_settings: settings,
      creature_id: crimson_isle,
    )
  assert stayed.departing == None as "the exit waits for the earlier step"
  assert !move_started(waiting)
  assert uses_told(waiting) == 1
  assert list.count(waiting, fn(out) {
      case out {
        unit_out.Log(level: step.LogInfo, ..) -> True
        _ -> False
      }
    })
    == 1
    as "one line says why nobody moved"
}

pub fn yes_at_a_ship_starts_the_move_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  let tables = settings.tables
  let landing = quest_plan_support.place_of(location_id: 21_660)
  let accepted =
    quest_log.view(log: quest_support.logged(tables:, quest_id: 8852, done: []))

  [quest_support.view_of(rows: []), accepted]
  |> list.each(fn(quests) {
    let #(leaving, outs) =
      scene.used_object_over(
        unit: holding(quests:),
        unit_settings: settings,
        creature_id: illium_to_wilderrun,
      )
    assert leaving.departing == Some(landing)
      as "the player leaves for the ship's landing, with or without the quest"
    assert move_started(outs) as "the move's timer is started"
    assert uses_told(outs) == 1 as "the use is told, to be counted"
  })

  let elsewhere = quest_plan_support.place_of(location_id: 24_957)
  let already =
    unit_state.State(..holding(quests: accepted), departing: Some(elsewhere))
  let #(kept, again) =
    scene.used_object_over(
      unit: already,
      unit_settings: settings,
      creature_id: illium_to_wilderrun,
    )
  assert kept.departing == Some(elsewhere)
    as "a player already leaving keeps the landing it has"
  assert !move_started(again) as "and gets no second move"
}

pub fn a_ship_with_no_quest_moves_the_player_too_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  let #(leaving, outs) =
    scene.used_object_over(
      unit: holding(quests: quest_support.view_of(rows: [])),
      unit_settings: settings,
      creature_id: malgrave_to_illium,
    )
  assert leaving.departing
    == Some(quest_plan_support.place_of(location_id: 36_729))
    as "the way back from Malgrave lands in Illium"
  assert move_started(outs) as "the move's timer is started"
}

const dominion = 166

const exile = 167

/// A console of a ship: its creature, the Spell4Base of its question, the landing it is
/// pressed beside, the one its yes takes the player to and the faction it is open to.
type Console {
  Console(
    creature: Int,
    spell4_base_id: Int,
    beside: Int,
    landing: Int,
    faction: Int,
  )
}

const fist_entry =
  Console(
    creature: 38_466,
    spell4_base_id: 32_748,
    beside: 32_779,
    landing: 30_459,
    faction: dominion,
  )

const fist_exit =
  Console(
    creature: 38_467,
    spell4_base_id: 32_749,
    beside: 30_459,
    landing: 32_779,
    faction: dominion,
  )

const widowmaker_entry =
  Console(
    creature: 46_791,
    spell4_base_id: 34_050,
    beside: 38_258,
    landing: 32_610,
    faction: exile,
  )

const widowmaker_exit =
  Console(
    creature: 46_792,
    spell4_base_id: 34_054,
    beside: 32_610,
    landing: 38_258,
    faction: exile,
  )

/// A ready player of the faction at the WorldLocation2 row `location_id`.
fn player_at(
  location_id location_id: Int,
  faction faction: Int,
) -> unit_state.State {
  let #(_, entered) =
    world_entry_support.entry(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction:, level: 48),
    )
  let place = quest_plan_support.place_of(location_id:)
  unit_state.State(
    ..entered,
    entered_at: place,
    movement: movement.entered(place:),
    readiness: readiness.ClientReady,
  )
}

/// A ready player beside the console presses it and answers its question.
fn answered(
  console console: Console,
  answer answer: InteractionResult,
  unit_settings unit_settings: UnitSettings,
) -> #(unit_state.State, List(unit_out.Out)) {
  let unit = player_at(location_id: console.beside, faction: console.faction)
  let unit =
    portal_support.seeing(
      unit:,
      creature_id: console.creature,
      place: portal_support.along_x(unit:, metres: 1.0),
    )
  let #(asking, outs) =
    portal_support.pressed(unit:, client_cast_id: 1, unit_settings:)
  let assert [cast_id] = portal_support.confirmed(outs:)
    as "the press of the console asks its question"
  unit_take_support.take_under(
    state: asking,
    monotonic_ms: 0,
    unit_settings:,
    input: unit_input.Intended(
      intent: intent_unit.Casting(
        cast: intent_unit.Answered(answer: ClientSideInteractionResult(
          cast_id:,
          result: answer,
          spell4_base_id_plus_one: console.spell4_base_id + 1,
        )),
      ),
    ),
  )
}

/// A yes at the console takes the player to its landing and starts the move's timer.
fn lands(
  console console: Console,
  unit_settings unit_settings: UnitSettings,
) -> Nil {
  let #(leaving, outs) =
    answered(console:, answer: interaction_result.Succeeded, unit_settings:)
  assert leaving.departing
    == Some(quest_plan_support.place_of(location_id: console.landing))
    as "the player leaves for the console's landing"
  assert move_started(outs) as "the move's timer is started"
}

pub fn a_yes_at_the_fists_entry_console_lands_inside_the_fist_test() -> Nil {
  use <- owned_test.run(60_000)
  lands(console: fist_entry, unit_settings: settings())
}

pub fn a_yes_at_the_fists_exit_console_lands_at_its_door_test() -> Nil {
  use <- owned_test.run(60_000)
  lands(console: fist_exit, unit_settings: settings())
}

pub fn a_yes_at_the_widowmakers_consoles_goes_in_and_out_of_the_widowmaker_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  list.each([widowmaker_entry, widowmaker_exit], lands(_, settings))
}

pub fn the_use_of_the_entry_console_counts_the_enter_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  let tables = settings.tables
  // #(the entry console, the quest its use is the goal of)
  [#(fist_entry, 7887), #(widowmaker_entry, 8094)]
  |> list.each(fn(row) {
    let #(console, quest_id) = row
    let #(leaving, outs) =
      answered(
        console:,
        answer: interaction_result.Succeeded,
        unit_settings: settings,
      )
    assert leaving.departing
      == Some(quest_plan_support.place_of(location_id: console.landing))
      as "the yes that is counted takes the player in"
    let assert [used] =
      list.filter_map(outs, fn(out) {
        case out {
          unit_out.ToCharacter(character_message.Event(
            event: character_message.Counted(event),
            ..,
          )) ->
            case event {
              objective_event.Used(..) -> Ok(event)
              _ -> Error(Nil)
            }
          _ -> Error(Nil)
        }
      })
      as "the use of the console is told once"
    let advanced =
      objective.advance(
        reused: set.new(),
        log: quest_support.logged(tables:, quest_id:, done: []),
        tables:,
        event: used,
        now_ms: 0,
        scripts: objective.no_rows(),
      )
    assert list.contains(
      advanced.effects,
      objective.SendProgress(quest_id:, objective_index: 0, progress: 1),
    )
      as "the use counts the goal of entering the ship"
  })
}

pub fn a_no_at_an_entry_console_moves_nobody_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  list.each([fist_entry, widowmaker_entry], fn(console) {
    // The same press answered with a yes does move, so the No is what keeps the player.
    lands(console:, unit_settings: settings)
    let #(stayed, outs) =
      answered(
        console:,
        answer: interaction_result.CancelledBeforeStart,
        unit_settings: settings,
      )
    assert stayed.departing == None as "a No leaves the player where it stands"
    assert !move_started(outs)
    assert uses_told(outs) == 0 as "and the console is not used"
  })
}
