//// How the character's rule saves the path missions its kills move and tells the client
//// (`character_rule`, `path_mission`): one save for the kills of an input, then a 0x6BB for
//// each mission and, when one completed, a 0x1AA with the path's new total. Expected values
//// come from these places.
//// - `opcode.0x6bb` (handler `0x14056f150`): one mission's new progress.
//// - `opcode.0x1aa` (handler `0x14056e610`): the new total of the current path.
//// - `GameFormula` 378 (`0x14067c010`): a completed mission gives 25 path experience.
//// - PathMission 1790 (episode 253, Dominion, kill creature 32807 once) and 1792 (episode
////   253, Dominion, kill a member of group 3880, which holds 32807, 9 times).
////
//// Marked guesses: the 0x6BBs go before the 0x1AA (the client does not settle the order), and
//// a path at level 30 gains nothing (`path_gain`).

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/character_rule.{type Out, type Rules, Ends}
import genesis_prime/character/message as character_message
import genesis_prime/character/path_mission
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/path_mission_progress.{PathMissionProgress}
import genesis_prime/data/message/path_mission_update.{PathMissionUpdate}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{LogDebug, LogError, LogWarning}
import genesis_prime/platform/store/store.{
  type HeldPathMission, HeldPathMission, PathExperience,
}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import support/path_unlock_support
import tools/owned_test

const dominion = 166

const soldier = 0

/// A total far past path level 30's 49,470.
const past_level_thirty = 10_000_000

/// A Dominion Soldier who holds episode 253 and no mission row, with `total` experience on the
/// Soldier path.
fn a_soldier(total total: Int) -> #(State, driver.Player, Rules) {
  let #(player, rules) =
    driver.a_player_of_faction(
      tables: fixture_tables.shared(),
      faction: dominion,
      level: 3,
      quests: [],
    )
  let held = player.character.path_experience
  let state =
    State(
      ..player.character,
      loaded: store.Character(..player.character.loaded, path: soldier),
      path_experience: PathExperience(..held, soldier: total),
      path_book: path_mission.Book(
        rows: [],
        held: set.from_list([253]),
        current: None,
        owed: [],
      ),
    )
  #(state, player, rules)
}

/// The player kills creature 32807, and the input ends. The achievements the kill owes are
/// another feature's and are dropped.
fn killed(
  state state: State,
  player player: driver.Player,
  rules rules: Rules,
) -> #(State, List(Out)) {
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      driver.a_kill_of(creature: 32_807, from: player.unit.address),
    ])
  driver.steps(state: State(..state, achievements_owed: []), rules:, messages: [
    character_message.Completing(facts: facts_support.none()),
  ])
}

fn answered(
  state state: State,
  rules rules: Rules,
  outcome outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.Answered(outcome:),
  ])
}

fn saved(answer answer: store.PathMissionsAnswer) -> character_ask.Outcome {
  character_ask.Answered(answer: store.ForPathMissions(answer:))
}

fn row(
  mission mission: Int,
  completed completed: Bool,
  word word: Int,
) -> HeldPathMission {
  HeldPathMission(
    path_mission_id: mission,
    completed:,
    objective_word: word,
    state_word: 0,
  )
}

/// The 0x6BB of the row, as the client reads it.
fn update(row row: HeldPathMission) -> Frame {
  Frame(
    message_id: 0x06BB,
    body: bit_stream.must(
      PathMissionUpdate(mission: PathMissionProgress(
        path_mission_id: row.path_mission_id,
        completed: case row.completed {
          True -> 1
          False -> 0
        },
        objective_word: row.objective_word,
        state_word: row.state_word,
      )),
      path_mission_update.encode,
    ),
  )
}

fn save_of(
  state state: State,
  rules rules: Rules,
  missions missions: List(HeldPathMission),
  soldier_total soldier_total: Int,
) -> store.Request {
  store.PathMissions(store.SavePathMissions(
    account_id: rules.account_id,
    character_id: state.character_id,
    session_epoch: state.saves.session_epoch,
    missions:,
    path_experience: PathExperience(
      ..state.path_experience,
      soldier: soldier_total,
    ),
  ))
}

/// The two rows the first kill moves: 1790 completed, 1792 one of nine.
fn first_rows() -> List(HeldPathMission) {
  [
    row(mission: 1790, completed: True, word: 1),
    row(mission: 1792, completed: False, word: 1),
  ]
}

pub fn one_kill_that_fits_two_missions_makes_one_save_and_two_progress_messages_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, player, rules) = a_soldier(total: 100)
  let #(asking, outs) = killed(state:, player:, rules:)
  assert path_unlock_support.asked(outs:)
    == [save_of(state:, rules:, missions: first_rows(), soldier_total: 125)]
    as "one save holds both missions, by id, and the experience of the completed one"
  assert driver.link_frames(outs:) == []
    as "nothing is written before the answer"
  let #(_, outs) =
    answered(state: asking, rules:, outcome: saved(store.PathMissionsSaved))
  assert driver.link_frames(outs:)
    == [
      update(row(mission: 1790, completed: True, word: 1)),
      update(row(mission: 1792, completed: False, word: 1)),
      character_frame.path_experience_frame(total: 125),
    ]
    as "a 0x6BB for each mission, by id, then the 0x1AA"
}

pub fn a_completing_save_with_no_answer_still_has_the_end_save_the_place_test() -> Nil {
  use <- owned_test.run(10_000)
  assert character_ask.end_saves(kind: character_ask.SavingPathMissions(
    missions: first_rows(),
    path_experience: PathExperience(
      soldier: 125,
      settler: 0,
      scientist: 0,
      explorer: 0,
    ),
    total: Some(125),
  ))
    as "the ask's request holds no place, and a place save never lowers a path total"
}

pub fn a_mission_saves_answer_decides_its_messages_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, player, rules) = a_soldier(total: 100)
  let #(asking, outs) = killed(state:, player:, rules:)
  assert path_unlock_support.asked(outs:)
    == [save_of(state:, rules:, missions: first_rows(), soldier_total: 125)]
    as "the kill asks for the save"
  let told =
    list.append(list.map(first_rows(), update), [
      character_frame.path_experience_frame(total: 125),
    ])
  let #(after, outs) =
    answered(state: asking, rules:, outcome: saved(store.PathMissionsSaved))
  assert driver.link_frames(outs:) == told as "a saved row is told"
  assert after.path_book.rows == first_rows() as "and held"
  assert after.path_experience.soldier == 125 as "with the new total"
  let #(after, outs) =
    answered(
      state: asking,
      rules:,
      outcome: saved(store.PathMissionsAlreadyStored),
    )
  assert driver.link_frames(outs:) == told
    as "a row already stored is told too: the client may not hold it"
  assert after.path_book.rows == first_rows()
  assert list.any(driver.logs(outs:), fn(line) { line.0 == LogDebug })
    as "and logged"
  list.each(
    [
      #("not held", saved(store.PathMissionsNotHeld), LogWarning),
      #(
        "refused",
        saved(store.PathMissionsRefused(
          constraint: "character_path_mission_id_in_range",
        )),
        LogError,
      ),
    ],
    fn(case_) {
      let #(when, outcome, level) = case_
      let #(after, outs) = answered(state: asking, rules:, outcome:)
      assert driver.link_frames(outs:) == [] as { when <> ": nothing is told" }
      assert !driver.ends(outs:) as { when <> ": play goes on" }
      assert after.path_book.rows == [] as { when <> ": nothing is held" }
      assert after.path_experience.soldier == 100
        as { when <> ": the total is as it was" }
      let assert [#(logged, text)] = driver.logs(outs:)
        as { when <> ": one line" }
      assert logged == level as { when <> ": at this level" }
      assert string.contains(
        text,
        path_mission.save_named(missions: first_rows()),
      )
        as { when <> ": naming the save" }
    },
  )
  let named = path_mission.save_named(missions: first_rows())
  list.each(
    [
      #(character_ask.NoAnswerInTime, "the store gave no answer in time"),
      #(character_ask.NotRunning, "the store was not running"),
      #(character_ask.EndedBeforeAnswer, "the store ended before it answered"),
      #(
        character_ask.Answered(answer: store.Unavailable),
        "the store is unavailable",
      ),
    ],
    fn(case_) {
      let #(outcome, why) = case_
      let #(after, outs) = answered(state: asking, rules:, outcome:)
      assert outs == [Ends(level: LogError, text: named <> ": " <> why)]
        as { why <> ": the connection ends and nothing is written" }
      assert after.path_book.rows == []
    },
  )
}

pub fn completing_a_mission_adds_the_formula_experience_once_and_sends_0x6bb_then_0x1aa_test() -> Nil {
  use <- owned_test.run(60_000)
  // Below level 30: 25 is added to the Soldier's total, and the 0x1AA follows the 0x6BBs.
  let #(state, player, rules) = a_soldier(total: 100)
  let #(asking, _) = killed(state:, player:, rules:)
  let #(state, outs) =
    answered(state: asking, rules:, outcome: saved(store.PathMissionsSaved))
  assert list.map(driver.link_frames(outs:), fn(frame) { frame.message_id })
    == [0x06BB, 0x06BB, 0x01AA]
  assert state.path_experience.soldier == 125
  // The next kill moves 1792 alone: 1790 is complete, so no more experience.
  let #(asking, outs) = killed(state:, player:, rules:)
  assert path_unlock_support.asked(outs:)
    == [
      save_of(
        state:,
        rules:,
        missions: [row(mission: 1792, completed: False, word: 2)],
        soldier_total: 125,
      ),
    ]
    as "a completed mission is not counted again, and adds nothing"
  let #(_, outs) =
    answered(state: asking, rules:, outcome: saved(store.PathMissionsSaved))
  assert driver.link_frames(outs:)
    == [update(row(mission: 1792, completed: False, word: 2))]
  // At level 30 the mission completes and no experience is added.
  let #(state, player, rules) = a_soldier(total: past_level_thirty)
  let #(asking, outs) = killed(state:, player:, rules:)
  assert path_unlock_support.asked(outs:)
    == [
      save_of(
        state:,
        rules:,
        missions: first_rows(),
        soldier_total: past_level_thirty,
      ),
    ]
    as "a path at level 30 gains nothing"
  let #(_, outs) =
    answered(state: asking, rules:, outcome: saved(store.PathMissionsSaved))
  assert driver.link_frames(outs:) == list.map(first_rows(), update)
    as "no 0x1AA follows"
}
