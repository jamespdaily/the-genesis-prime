//// The recipes a completed achievement rewards, queued and learned in one save
//// (`achievement_step`: `achievements_answered`; `quest_step`: `turn_in_answered`; `owed_step`:
//// `recipes_reconciled`; `tradeskill_step`: `learn_answered`). Expected values come from these places.
//// - TradeskillAchievementReward row 162: achievement 1471 rewards recipe 2954, a plain recipe of
////   tradeskill 16 with flags 8. Recipe 270 has flags bit 0, which the client learns itself at its
////   tier (`opcode.0x860`), so the character's set holds it already.
//// - `opcode.0x85f`: the client adds the named recipe to its list and would list a second one
////   twice, so a recipe the set holds is neither asked nor told.
//// - `Achievement.characterTitleId`: the title an achievement names; `Achievement.type44.checklist`.
//// - That the server teaches the recipe at the completion is a marked guess: no client code
////   teaches a reward recipe (`TradeskillAchievementReward.tradeSkillSchematicId00`).

import bots/bot_frames
import character/quest/dorian_support
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_out.{type Out, Ask, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/message/schematic_learned
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/copy
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option
import gleam/set
import support/achievement_support
import support/character_rule_driver_support as driver
import support/fixture_tables
import support/path_unlock_support
import support/planted_table.{Integer}
import tools/owned_test

const frame_0x85f = 0x085F

const reward = 2954

const held = 3296

const client_learned = 270

const other = 1256

/// A level 10 character of tradeskill 16, with the recipes the client learns for itself at its
/// tier and `held`.
fn crafter(tables tables: table_store.Tables) -> #(State, Rules) {
  let #(player, rules) = driver.a_player_in(tables:, level: 10, quests: [])
  let book = [
    store.HeldTradeskill(tradeskill_id: 16, experience: 0, active: True),
  ]
  #(
    State(
      ..player.character,
      tradeskills: book,
      schematics: set.insert(tradeskill_book.auto_recipes(book:, tables:), held),
    ),
    rules,
  )
}

/// The state after the store saved these entries.
fn saved(
  state state: State,
  rules rules: Rules,
  changes changes: List(store.HeldAchievement),
) -> State {
  let asking =
    State(
      ..state,
      asking: option.Some(character_ask.SavingAchievements(changes:)),
    )
  driver.steps(state: asking, rules:, messages: [
    driver.an_achievements_answer(answer: store.AchievementsSaved),
  ]).0
}

/// The list of recipes of each save the outs ask the store to learn.
fn learns(outs outs: List(Out)) -> List(List(Int)) {
  list.filter_map(path_unlock_support.asked(outs:), fn(request) {
    case request {
      store.Schematics(store.LearnSchematic(tradeskill_schematic2_ids:, ..)) ->
        Ok(tradeskill_schematic2_ids)
      _ -> Error(Nil)
    }
  })
}

/// How many copies of the items the outs send the unit.
fn item_copies(outs outs: List(Out)) -> Int {
  list.count(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(change: copy.ItemsChanged(..), ..)) -> True
      _ -> False
    }
  })
}

fn learn_answer(
  answer answer: store.SchematicsAnswer,
) -> character_message.Message {
  character_message.Answered(outcome: Answered(store.ForSchematics(answer)))
}

/// The recipes the frames of 0x85F name.
fn told(outs outs: List(Out)) -> List(Int) {
  bot_frames.decoded(
    driver.link_frames(outs:),
    frame_0x85f,
    schematic_learned.decode,
  )
  |> list.map(fn(message) { message.tradeskill_schematic2_id })
}

pub fn a_completed_achievement_queues_each_reward_recipe_once_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_rewards(
    listed: [
      achievement_support.listing(id: 20_001, quests: [900_001]),
      achievement_support.listing(id: 20_002, quests: [900_002]),
      achievement_support.listing(id: 20_003, quests: [900_003]),
    ],
    rewards: [
      #(20_001, [reward, held, client_learned]),
      #(20_001, [reward]),
      #(20_003, [other]),
    ],
  )
  let #(state, rules) = crafter(tables:)
  let complete = achievement_support.completed(id: 20_001, word_a: 1)
  let once = saved(state:, rules:, changes: [complete])
  assert once.recipes_owed == [reward]
    as "the unknown recipe is queued once: the held and the client-learned ones are not"
  assert saved(state: State(..state, recipes_owed: [reward]), rules:, changes: [
      complete,
    ]).recipes_owed
    == [reward]
    as "a recipe queued already is not queued again"
  assert saved(state:, rules:, changes: [
      achievement_support.completed(id: 20_002, word_a: 1),
    ]).recipes_owed
    == []
    as "an achievement with no reward row queues nothing"
  assert saved(state:, rules:, changes: [
      achievement_support.ticked(id: 20_003, word_a: 1),
    ]).recipes_owed
    == []
    as "an unfinished achievement queues nothing"
}

pub fn the_recipe_queue_tries_each_recipe_once_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [])
  let #(state, rules) = crafter(tables:)
  let queued = State(..state, recipes_owed: [held, reward, other])
  let #(asking, outs) =
    achievement_support.end_of_input_taken(state: queued, rules:)
  assert learns(outs:) == [[reward, other]]
    as "the recipe the set holds is skipped and the two others are asked in one save"
  assert asking.recipes_owed == [] as "all are taken off the queue"
  let answered = fn(answer) {
    let #(after, answer_outs) =
      driver.steps(state: asking, rules:, messages: [learn_answer(answer:)])
    let #(_, next) =
      achievement_support.end_of_input_taken(state: after, rules:)
    #(
      after,
      told(outs: answer_outs),
      item_copies(outs: answer_outs),
      learns(outs: next),
    )
  }
  let #(stored, frames, copies, next) =
    answered(store.Learned(added: [reward, other]))
  assert frames == [reward, other] && copies == 1
    as "one 0x85F for each added recipe and one copy of the items"
  assert set.contains(stored.schematics, reward)
    && set.contains(stored.schematics, other)
    && next == []
    as "both are held and nothing is asked again"
  let #(_, frames, copies, _) = answered(store.Learned(added: [other]))
  assert frames == [other] && copies == 1
    as "a recipe the save did not add, as the store held it, is not told"
  let #(refused, frames, copies, next) =
    answered(store.SchematicRefused(constraint: "a_constraint"))
  assert frames == []
    && copies == 0
    && !set.contains(refused.schematics, reward)
    && next == []
    as "a refused list is dropped whole until the next play"
  let #(later, frames, _, next) = answered(store.NotHeld)
  assert frames == [] && later.recipes_owed == [] && next == []
    as "a later login holds the character: nothing is told or asked"
  // A title ask is out before any recipe is taken.
  let #(titled, outs) =
    achievement_support.end_of_input_taken(
      state: State(..queued, titles_owed: [1]),
      rules:,
    )
  assert learns(outs:) == [] && titled.recipes_owed == [held, reward, other]
    as "the titles are asked first and the queue waits"
  let #(_, waiting) =
    achievement_support.end_of_input_taken(state: titled, rules:)
  assert learns(outs: waiting) == []
    as "while the title ask is out no recipe is asked"
  let #(granted, _) =
    driver.steps(state: titled, rules:, messages: [
      character_message.Answered(
        outcome: Answered(store.ForTitles(store.TitleSaved)),
      ),
    ])
  let #(_, after_title) =
    achievement_support.end_of_input_taken(state: granted, rules:)
  assert learns(outs: after_title) == [[reward, other]]
    as "and are taken once the title is saved"
}

pub fn a_turn_in_that_completes_an_achievement_queues_its_title_and_recipes_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows =
    achievement_support.listed_rows(rows: fixture_tables.rows(), listed: [
      achievement_support.listing(id: 20_001, quests: [10_520]),
    ])
    |> achievement_support.rewarding(rewards: [#(20_001, [reward])])
  let assert Ok(rows) =
    fixture_tables.change(rows:, table: "Achievement", id: 20_001, with: [
      #("characterTitleId", Integer(1)),
    ])
    as "the added achievement names title 1"
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  let #(entered, rules, facts) =
    dorian_support.a_player_holding_at_dorian(tables:, held: [])
  let #(asking, outs) = dorian_support.turn_in_asked(entered:, rules:, facts:)
  let assert [Ask(kind: character_ask.TurningIn(turn_in:, ..), ..)] = outs
    as "the turn-in asks the store once"
  let #(state, _) =
    dorian_support.after(
      state: asking,
      rules:,
      message: dorian_support.saved(turn_in:),
    )
  assert state.titles_owed == [1] as "the saved turn-in owes the title"
  assert state.recipes_owed == [reward] as "and the reward recipe"
  let #(titled, outs) = achievement_support.end_of_input_taken(state:, rules:)
  let assert [store.Titles(store.SaveTitle(title_id: 1, ..))] =
    path_unlock_support.asked(outs:)
    as "the next boundary asks for the title"
  let #(granted, _) =
    driver.steps(state: titled, rules:, messages: [
      character_message.Answered(
        outcome: Answered(store.ForTitles(store.TitleSaved)),
      ),
    ])
  let #(_, after_title) =
    achievement_support.end_of_input_taken(state: granted, rules:)
  assert learns(outs: after_title) == [[reward]]
    as "and the one after it asks for the recipe"
}

pub fn a_taught_recipe_feeds_the_recipe_checklist_and_its_reward_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_rewards(
    listed: [achievement_support.schematic_listing(20_001, [reward])],
    rewards: [#(20_001, [other])],
  )
  let #(state, rules) = crafter(tables:)
  let #(asking, _) =
    achievement_support.end_of_input_taken(
      state: State(..state, recipes_owed: [reward]),
      rules:,
    )
  let #(learned, _) =
    driver.steps(state: asking, rules:, messages: [
      learn_answer(answer: store.Learned(added: [reward])),
    ])
  let #(saving, outs) =
    achievement_support.end_of_input_taken(state: learned, rules:)
  let complete =
    store.HeldAchievement(
      achievement_id: 20_001,
      word_a: 1,
      word_b: 0,
      completed_filetime: world_entry_support.filetime,
    )
  assert reward_saves(outs:) == [#(True, [complete])]
    as "the taught recipe completes the checklist that lists it, in a judging"
  let #(rewarded, _) =
    driver.steps(state: saving, rules:, messages: [
      driver.an_achievements_answer(answer: store.AchievementsSaved),
    ])
  let #(_, next) =
    achievement_support.end_of_input_taken(state: rewarded, rules:)
  assert learns(outs: next) == [[other]] as "and its reward is learned in turn"
}

/// The achievement saves the outs ask of the store, of the two the test adds: whether each is a
/// judging, which the player did not ask for, and its entries.
fn reward_saves(
  outs outs: List(Out),
) -> List(#(Bool, List(store.HeldAchievement))) {
  let added = fn(changes: List(store.HeldAchievement)) {
    list.filter(changes, fn(change) {
      list.contains([20_001, 20_002], change.achievement_id)
    })
  }
  list.filter_map(outs, fn(out) {
    case out {
      Ask(kind: character_ask.JudgingAchievements(changes:), ..) ->
        Ok(#(True, added(changes)))
      Ask(kind: character_ask.SavingAchievements(changes:), ..) ->
        Ok(#(False, added(changes)))
      _ -> Error(Nil)
    }
  })
}

pub fn the_checklists_of_reward_recipes_are_judged_once_when_the_queue_is_empty_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.schematic_listing(20_001, [reward]),
    achievement_support.schematic_listing(20_002, [other]),
  ])
  let #(state, rules) = crafter(tables:)
  let complete = fn(filetime) {
    list.map([20_001, 20_002], fn(id) {
      store.HeldAchievement(
        achievement_id: id,
        word_a: 1,
        word_b: 0,
        completed_filetime: filetime,
      )
    })
  }
  // The store's answers come five seconds after the entry, so the two moments differ.
  let answered = fn(asking) {
    driver.steps_at(state: asking, rules:, ms: 5000, messages: [
      learn_answer(answer: store.Learned(added: [reward, other])),
    ]).0
  }
  list.each(
    [
      #(
        "in play, complete from the first learn",
        state.stands,
        world_entry_support.after(ms: 5000).filetime,
      ),
      #(
        "at a play that still owes its judging, complete from the play",
        character.StandsOwed(played_filetime: world_entry_support.filetime),
        world_entry_support.filetime,
      ),
    ],
    fn(row) {
      let #(which, stands, filetime) = row
      let queued = State(..state, stands:, recipes_owed: [reward, other])
      let #(first, outs) =
        achievement_support.end_of_input_taken(state: queued, rules:)
      assert learns(outs:) == [[reward, other]] && reward_saves(outs:) == []
        as { which <> ": the queue is learned before any achievement is asked" }
      let #(judging, outs) =
        achievement_support.end_of_input_taken(state: answered(first), rules:)
      assert reward_saves(outs:) == [#(True, complete(filetime))]
        as { which <> ": one judging holds both checklists" }
      let #(judged, _) =
        driver.steps(state: judging, rules:, messages: [
          driver.an_achievements_answer(answer: store.AchievementsSaved),
        ])
      let #(_, outs) =
        achievement_support.end_of_input_taken(state: judged, rules:)
      assert reward_saves(outs:) == [] as { which <> ": and nothing after it" }
    },
  )
}

pub fn a_reward_recipes_tick_with_no_answer_is_earned_at_the_next_play_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.schematic_listing(20_001, [reward]),
  ])
  let #(state, rules) = crafter(tables:)
  let #(asking, _) =
    achievement_support.end_of_input_taken(
      state: State(..state, recipes_owed: [reward]),
      rules:,
    )
  let #(learned, _) =
    driver.steps(state: asking, rules:, messages: [
      learn_answer(answer: store.Learned(added: [reward])),
    ])
  let #(saving, outs) =
    achievement_support.end_of_input_taken(state: learned, rules:)
  let assert [#(_, [_])] = reward_saves(outs:) as "the checklist is ticked"
  let #(_, outs) =
    driver.steps(state: saving, rules:, messages: [
      character_message.Answered(outcome: character_ask.NoAnswerInTime),
    ])
  let assert [character_out.Log(level: LogWarning, ..)] = outs
    as "one warning, and the player plays on"
  // The next play holds the recipe the store stored and no entry of the achievement.
  let #(_, played, _) =
    world_entry_support.entry_with_achievements(
      tables:,
      character: world_entry_support.character(
        class: 1,
        faction: driver.player_faction,
        level: 10,
      ),
      achievements: [],
    )
  let #(_, outs) =
    achievement_support.end_of_input_taken(
      state: State(..played, schematics: set.from_list([reward])),
      rules:,
    )
  assert reward_saves(outs:)
    == [
      #(True, [
        store.HeldAchievement(
          achievement_id: 20_001,
          word_a: 1,
          word_b: 0,
          completed_filetime: world_entry_support.filetime,
        ),
      ]),
    ]
    as "the next play earns it"
}
