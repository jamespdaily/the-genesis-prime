//// How the character's rule takes a claimed place and a finished bounty
//// (`character_rule`, `path_mission`): the rows are queued, saved once at the end of the input
//// and told when the store answers. Expected values come from these places.
//// - `opcode.0xf3`: the client claims a place by mission and node, and changes nothing itself.
//// - `opcode.0x6bb` then `opcode.0x1aa`: one mission's progress, then the path's new total.
//// - PathMission 35 and 36 (Exile Explorer, episode 9), one place each, at WorldLocation2
////   8912 and 9286; 2120 (Exile Settler, episode 36 of World 51 WorldZone 13), a bounty whose
////   one quest is Quest2 3889.
//// - `GameFormula` 378: a completed mission gives 25 path experience.

import character/character_loot_support as loot
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_frame
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/path_mission
import genesis_prime/data/message/path_mission_progress.{PathMissionProgress}
import genesis_prime/data/message/path_place_request.{PathPlaceRequest}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/store/store.{HeldPathMission, PathExperience}
import genesis_prime/shared/player/path_log
import genesis_prime/shared/unit/unit_facts
import gleam/list
import gleam/option.{None}
import gleam/set
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import support/path_change_support
import support/path_unlock_support
import support/place_support
import support/quest_plan_support
import support/quest_support
import tools/owned_test

const exile = 167

/// A character of the path who holds these episodes and no mission row.
fn a_character(
  path path: Int,
  held held: List(Int),
  quests quests: List(store.QuestRow),
) -> #(State, driver.Player, Rules) {
  let #(player, rules) =
    driver.a_player_of_faction(
      tables: fixture_tables.shared(),
      faction: exile,
      level: 3,
      quests:,
    )
  let state =
    State(
      ..player.character,
      loaded: store.Character(..player.character.loaded, path:),
      path_book: path_mission.Book(
        rows: [],
        held: set.from_list(held),
        current: None,
        owed: [],
      ),
    )
  #(state, player, rules)
}

fn facts_at(place place: Place) -> unit_facts.Facts {
  unit_facts.Facts(..facts_support.none(), place:)
}

fn claim(
  mission mission: Int,
  location location: Int,
) -> character_message.Message {
  character_message.Forwarded(
    seq: 1,
    intent: intent_character.PathPlace(request: PathPlaceRequest(
      path_mission_id: mission,
      node: 0,
    )),
    facts: facts_at(quest_plan_support.place_of(location_id: location)),
  )
}

fn row(mission mission: Int) -> store.HeldPathMission {
  HeldPathMission(
    path_mission_id: mission,
    completed: True,
    objective_word: 1,
    state_word: 0,
  )
}

pub fn a_place_is_told_only_once_saved_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _, rules) = a_character(path: 3, held: [9], quests: [])
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [claim(mission: 35, location: 8912)])
  assert driver.all_frames(outs:) == [] as "the claim is not answered yet"
  let #(asking, outs) =
    driver.steps(state:, rules:, messages: [loot.end_of_input()])
  assert path_unlock_support.asked(outs:)
    == [
      driver.path_missions_save(
        state:,
        rules:,
        missions: [row(mission: 35)],
        path_experience: PathExperience(
          ..state.path_experience,
          explorer: 25,
          settler: 0,
        ),
      ),
    ]
    as "the mission row and the Explorer's new total, saved together"
  assert driver.link_frames(outs:) == [] as "nothing is told before the save"
  let #(_, outs) =
    driver.answered(
      state: asking,
      rules:,
      outcome: driver.path_missions_answer(store.PathMissionsSaved),
    )
  assert driver.link_frames(outs:)
    == [
      path_log.update_frame(progress: PathMissionProgress(
        path_mission_id: 35,
        completed: 1,
        objective_word: 1,
        state_word: 0,
      )),
      character_frame.path_experience_frame(total: 25),
    ]
    as "0x6BB, then 0x1AA"
}

pub fn a_place_claimed_twice_is_logged_once_and_saved_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _, rules) = a_character(path: 3, held: [9], quests: [])
  let #(asking, _) =
    driver.steps(state:, rules:, messages: [
      claim(mission: 35, location: 8912),
      loot.end_of_input(),
    ])
  let #(saved, _) =
    driver.answered(
      state: asking,
      rules:,
      outcome: driver.path_missions_answer(store.PathMissionsSaved),
    )
  let #(again, outs) =
    driver.steps(state: saved, rules:, messages: [
      claim(mission: 35, location: 8912),
    ])
  assert path_unlock_support.settled(outs:) == [#(1, [])]
    as "the message is settled, so the client's next one is taken, and nothing is told"
  assert list.length(driver.warnings(outs:)) == 1 as "one log line"
  assert again.path_book == saved.path_book as "nothing is owed or changed"
  let #(_, outs) =
    driver.steps(state: again, rules:, messages: [loot.end_of_input()])
  assert path_unlock_support.asked(outs:) == [] as "and nothing is saved"
}

pub fn two_places_before_an_answer_keep_both_bits_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _, rules) = a_character(path: 3, held: [9], quests: [])
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      claim(mission: 35, location: 8912),
      claim(mission: 36, location: 9286),
    ])
  assert state.path_book.owed == [row(mission: 35), row(mission: 36)]
    as "both are owed"
  let #(_, outs) = driver.steps(state:, rules:, messages: [loot.end_of_input()])
  assert path_unlock_support.asked(outs:)
    == [
      driver.path_missions_save(
        state:,
        rules:,
        missions: [row(mission: 35), row(mission: 36)],
        path_experience: PathExperience(
          ..state.path_experience,
          explorer: 50,
          settler: 0,
        ),
      ),
    ]
    as "one save holds both, with both missions' experience"
}

pub fn a_bounty_done_before_the_episode_counts_at_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, player, rules) =
    a_character(path: 1, held: [], quests: [
      quest_support.completed(quest_id: 3889, at: 1),
    ])
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      character_message.Event(
        from: player.unit.address,
        facts: facts_at(quest_plan_support.place_of(location_id: 29_437)),
        event: character_message.ZoneChanged(world_zone_id: 13),
      ),
    ])
  let #(_, outs) =
    driver.steps(
      state: State(..state, achievements_owed: []),
      rules:,
      messages: [
        loot.end_of_input(),
      ],
    )
  assert list.contains(
    path_unlock_support.asked(outs:),
    driver.path_missions_save(
      state:,
      rules:,
      missions: [row(mission: 2120)],
      path_experience: PathExperience(
        ..state.path_experience,
        explorer: 0,
        settler: 25,
      ),
    ),
  )
    as "the episode's entry judges its bounties against the quests already done"
}

pub fn a_bounty_done_before_a_change_of_path_counts_at_the_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _, rules) =
    a_character(path: 3, held: [], quests: [
      quest_support.completed(quest_id: 3889, at: 1),
    ])
  // The character holds the Explorer path (3) and the Settler path (1).
  let #(asking, _) =
    path_change_support.requested(
      state: State(..state, unlocked_paths: 0b1010, path_changed_at: None),
      rules:,
      now: path_change_support.after(later_ms: 0),
      seq: 1,
      path: 1,
      pays: False,
      in_combat: False,
      place: place_support.at(
        world_id: 51,
        world_zone_id: 13,
        x: 1.0,
        y: 2.0,
        z: 3.0,
      ),
    )
  let #(changed, _) =
    path_unlock_support.answered(
      state: asking,
      rules:,
      answer: store.ItemsSaved,
    )
  assert changed.loaded.path == 1 as "the change is saved"
  assert changed.path_book.owed == [row(mission: 2120)]
    as "the new path's episode judges its bounties against the quests already done"
}
