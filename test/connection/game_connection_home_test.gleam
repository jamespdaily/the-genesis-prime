//// The home "Housing of the Future" (Quest2 9160, 9159) earns, on a running game
//// connection with the player's unit beside it. Expected values come from these places.
//// - Quest2 9159, the Dominion's: flags 0x4, so the quest is accepted at the communicator,
////   level 14; its objectives in slot order, the hologram's use the fourth (index 3).
//// - QuestObjective 18081 (9159) and 18082 (9160), type 12: the use of Creature2 26350, the
////   Protostar housing hologram, counts.
//// - Creature2 26350 and Spell4 116: what the right-click of the hologram casts, which
////   Prerequisite 24216 keeps to level 14.
//// - HousingPropertyInfo 35, the client's one Skyplot property.
//// - `opcode.0x35b`: the accept; `opcode.0x361`: an objective's progress; `opcode.0x10e`:
////   the residence the player holds; `opcode.0x7fe`: the finish of a cast.
//// - Creature2 6153, "Generic Micro Exit Teleporter", and Spell4 1817, its activate spell:
////   the plot's exit pad, "Exit Teleporter". It leads to where the player came from (a marked
////   server guess).

import bots/bot_frames
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/quest_accept
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message.{Join, Leave, Left} as _
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/socket/exchange.{
  AskGame, AskStore, FromGame, FromStore,
} as _
import genesis_prime/platform/step/step.{type ConnectionStep, OwnEvent}
import genesis_prime/platform/store/store.{
  Character, CharacterLoaded, ForResidence, ForWorld, HeldResidence,
  LoadCharacter, ResidenceSettled, World,
}
import genesis_prime/unit/exchange.{type Request, AskMap, AskMapRun, FromMap}
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/store/account_store_support
import root/game_connection_dev_command_support as dev_support
import shared/player/departures_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/place_support
import support/quest_request_support
import support/quest_support
import support/unit_driver
import tools/owned_test

const dominion_quest = 9159

/// Creature2 26350, the Protostar housing hologram.
const hologram = 26_350

/// Creature2 6153, the plot's exit pad.
const exit_pad = 6153

const frame_0x10e = 0x010E

const frame_0x7fe = 0x07FE

const home = HeldResidence(residence_id: 12, housing_property_info_id: 35)

/// The quest taken, nothing counted.
fn taken_quest() -> store.QuestRow {
  quest_support.accepted(quest_id: dominion_quest, progress: [0, 0, 0, 0])
}

/// The quest with its four displays used, the objective before the hologram's in slot
/// order done.
fn displays_used() -> store.QuestRow {
  quest_support.active(
    quest_id: dominion_quest,
    state: 1,
    placeholder: 0,
    tracked: False,
    done_mask: 4,
    progress: [0, 0, 4, 0],
  )
}

/// The tests' character at level 14, which the hologram's activate spell asks for.
fn of_level_14() -> store.Character {
  Character(..support.world_character(), level: 14)
}

/// The objective indexes the steps tell the client a use counted for (0x361).
fn counted(steps steps: List(ConnectionStep(Request))) -> List(Int) {
  list.flat_map(steps, fn(taken) { support.written(taken:) })
  |> bot_frames.decoded(
    quest_objective_progress.message_id,
    quest_objective_progress.decode,
  )
  |> list.map(fn(told) { told.objective_index })
}

pub fn a_character_lost_after_the_settle_commits_keeps_the_home_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let #(_, entered) = support.entered_with_quests(quests: [taken_quest()])
  let assert AskStore(store.Residence(store.SettleCharacter(..)) as asked) =
    support.ask_request(entered)
    as "a player who holds the quest and no home is settled at the entry"
  let assert ForResidence(ResidenceSettled(residence:)) =
    store_support.through_the_store(stored:, request: asked)
    as "the real store saves the residence"
  // The character is lost here: it never takes the store's answer.
  let assert ForWorld(CharacterLoaded(residence: found, ..)) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the next login loads the character"
  assert found == Some(residence) as "and the home is there"
  let #(_, again) =
    support.entered_residing(
      character: support.world_character(),
      quests: [taken_quest()],
      residence:,
    )
  assert rule_support.asked(again) == None as "that login settles nothing again"
  account_store_support.stop(stored.store)
}

pub fn an_owner_who_uses_the_hologram_counts_it_and_goes_to_their_plot_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) =
    support.entered_residing(
      character: of_level_14(),
      quests: [displays_used()],
      residence: home,
    )
  let state = departures_support.seeing(state:, creature_id: hologram)
  let #(state, pressed) = departures_support.press_at(state:, ms: 0)
  let #(_, _, steps) =
    support.casts_left(
      state:,
      pending: support.cast_timers(steps: [pressed], ms: 0),
      until_ms: 10_000,
      steps: [pressed],
    )
  let #(before, from_the_move) =
    list.split_while(steps, fn(taken) { rule_support.asked(taken) == None })
  let assert [moving, ..] = from_the_move
    as "the use takes the owner out of the map"
  assert support.ask_request(moving) == support.leave_asked()
    as "the move to the plot starts with the leave of the map the player is in"
  assert counted(steps: list.append(before, [moving])) == [3]
    as "QuestObjective 18081: the use is counted, before the player is moved"
}

pub fn a_hologram_use_while_the_settle_is_out_waits_and_then_visits_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) =
    support.entered_under(
      settings: support.settings(),
      character: of_level_14(),
      quests: [quest_support.known(quest_id: dominion_quest, state: 5)],
    )
  let state = departures_support.seeing(state:, creature_id: hologram)
  unit_driver.keeping_messages_while_asked()
  let #(state, pressed) = departures_support.press_at(state:, ms: 0)
  let #(state, accepted) =
    support.at(
      state:,
      ms: 1,
      event: OwnEvent(
        step.Read(support.world_message(
          message_id: quest_accept.message_id,
          body: quest_request_support.accept_body(
            location: 300,
            bag_index: 4_294_967_295,
            quest_id: dominion_quest,
          ),
        )),
      ),
    )
  let assert AskStore(store.Residence(store.SettleCharacter(..))) =
    support.ask_request(accepted)
    as "the accept settles the player, who holds no home"
  let #(state, _, cast) =
    support.casts_left(
      state:,
      pending: support.cast_timers(steps: [pressed], ms: 0),
      until_ms: 10_000,
      steps: [],
    )
  assert list.all(cast, fn(taken) {
    rule_support.asked(taken) == None && support.written_ids(taken) == []
  })
    as "the hologram's cast ends while the store has not answered: its end waits, so the connection neither writes nor asks for it"
  let #(_, answered) =
    support.answer(
      state:,
      taken: accepted,
      outcome: step.Answer(
        FromStore(ForResidence(ResidenceSettled(residence: home))),
      ),
    )
  let assert [first, ..after] = support.written_ids(answered)
  assert first == frame_0x10e
    as "opcode.0x10e: the answer gives the client its residence first"
  assert list.contains(after, frame_0x7fe)
    as "opcode.0x7fe: then the cast that waited finishes"
  assert support.ask_request(answered) == support.leave_asked()
    as "and the use takes the player to their plot"
}

/// Where the player stands on its plot: at the height of the plot's arrival place, since a
/// place below the plot is inside a house, and a login there with none arrives on the plot.
fn the_plot_place() -> Place {
  place_support.at(
    world_id: 1229,
    world_zone_id: 1136,
    x: 29.128599166870117,
    y: -708.0,
    z: -560.18798828125,
  )
}

/// The player in the world on its plot, holding the place it left.
fn on_the_plot() -> game_connection.State {
  support.entered_returning(
    character: Character(
      ..support.world_character(),
      place: Some(the_plot_place()),
    ),
    residence: home,
    return_place: place_support.left_for_a_plot(),
  ).0
}

/// The use of the exit pad from the plot: the state and the step that asks the leave.
fn pad_used(
  state state: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  // The pad stands 2.5 east of the player.
  let on_plot = the_plot_place()
  let state =
    departures_support.seeing_at(
      state:,
      creature_id: exit_pad,
      place: start_place.moved(
        place: on_plot,
        x: start_place.x(on_plot) +. 2.5,
        y: start_place.y(on_plot),
        z: start_place.z(on_plot),
      ),
    )
  let #(state, pressed) = departures_support.press_at(state:, ms: 0)
  let #(state, _, steps) =
    support.casts_left(
      state:,
      pending: support.cast_timers(steps: [pressed], ms: 0),
      until_ms: 10_000,
      steps: [pressed],
    )
  let assert [moving, ..] =
    list.drop_while(steps, fn(taken) { rule_support.asked(taken) == None })
    as "the use takes the player out of the map"
  #(state, moving)
}

pub fn the_exit_pad_takes_the_player_to_where_it_came_from_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, moving) = pad_used(state: on_the_plot())
  let assert AskGame(AskMapRun(map:, message: Leave(..), ..)) =
    support.ask_request(moving)
    as "the move starts with the leave of the map the player is in"
  assert map == MapId(world_id: 1229, instance: 12) as "which is the plot's"
  let #(_, joining) =
    support.answer(
      state:,
      taken: moving,
      outcome: step.Answer(FromGame(FromMap(Left))),
    )
  let assert AskGame(AskMap(message: Join(place:, ..), ..)) =
    support.ask_request(joining)
    as "once the player has left, a map is asked to take it"
  assert place == place_support.left_for_a_plot() as "at the place it came from"
}

/// The place and the return place the stored character's next login finds.
fn stored_pair(
  stored stored: account_store_support.Stored,
) -> #(Option(Place), Option(Place)) {
  let assert CharacterLoaded(character:, return_place:, ..) =
    store_support.found(stored:)
    as "the next login loads the character"
  #(character.place, return_place)
}

/// The save the save timer asks, committed by the real store: the state, the step that asked
/// it and the request.
fn saved(
  stored stored: account_store_support.Stored,
  state state: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request), store.Request) {
  let #(state, asking) = dev_support.save_timer_fires(state:)
  let assert AskStore(store.Move(store.SavePlace(..)) as request) =
    support.ask_request(asking)
    as "the save timer saves the place"
  assert store_support.through_the_store(stored:, request:)
    == store.ForMove(store.PlaceSaved)
    as "the store commits it"
  #(state, asking, request)
}

pub fn a_return_save_whose_answer_is_lost_is_asked_again_and_both_places_agree_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let #(state, asking, request) = saved(stored:, state: on_the_plot())
  let #(state, waiting) =
    support.answer(state:, taken: asking, outcome: step.NoAnswerInTime)
  assert rule_support.asked(waiting) == None as "the save waits before it asks"
  let #(_, again) =
    support.feed(
      state:,
      event: OwnEvent(step.TimerFired(connection_state.save_retry_timer)),
    )
  assert support.ask_request(again) == AskStore(request)
    as "the same request is asked again, the return place in it"
  let assert store.Move(store.SavePlace(return_place:, ..)) = request
  assert return_place == Some(place_support.left_for_a_plot())
    as "which holds the place the player left"
  let _answer = store_support.through_the_store(stored:, request:)
  assert stored_pair(stored:)
    == #(Some(the_plot_place()), Some(place_support.left_for_a_plot()))
    as "both places agree, as one save wrote them"
  account_store_support.stop(stored.store)
}

pub fn a_character_lost_before_the_next_save_logs_in_at_the_last_saved_pair_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  // A save outside the plot: no return place.
  let #(outside, _) =
    support.entered_residing(
      character: support.world_character(),
      quests: [],
      residence: home,
    )
  let #(_, _, _) = saved(stored:, state: outside)
  let before = stored_pair(stored:)
  assert before.1 == None as "a character that left for no plot keeps none"
  // The player leaves its plot and is lost before the next save: the move asks the store
  // nothing, so the pair saved last is what a login finds.
  let leaves = fn(before) {
    let #(state, moving) = pad_used(state: on_the_plot())
    let #(_, joining) =
      support.answer(
        state:,
        taken: moving,
        outcome: step.Answer(FromGame(FromMap(Left))),
      )
    list.each([moving, joining], fn(taken) {
      let assert True = case support.ask_request(taken) {
        AskGame(AskMap(..)) | AskGame(AskMapRun(..)) -> True
        _ -> False
      }
        as "the move asks only maps"
    })
    assert stored_pair(stored:) == before as "the last saved pair loads"
  }
  leaves(before)
  let #(_, _, _) = saved(stored:, state: on_the_plot())
  let on_plot = #(Some(the_plot_place()), Some(place_support.left_for_a_plot()))
  assert stored_pair(stored:) == on_plot as "a save on the plot writes both"
  leaves(on_plot)
  account_store_support.stop(stored.store)
}
