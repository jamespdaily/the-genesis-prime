//// A play judges the achievements the saved state already proves, once, at its first idle
//// boundary (`achievement_stands`, `character_rule.achievements_started`): a level, a reputation,
//// a tier, a recipe, a quest, a completed achievement and a held item. An event that left no
//// state (a kill, a craft, a use) is not judged. The judging, a reward recipe and an earned title
//// are saves no player asked for, so one that gets no answer lets the player play on: the next play
//// owes each again, and the next event asks a lost judging again, before its own save. That the
//// server judges at a play is its own choice: the client holds no rule for what raises an
//// achievement's progress.

import character/character_loot_support as loot
import character/quest/dorian_support
import character/world_entry_support
import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out}
import genesis_prime/character/message as character_message
import genesis_prime/character/path_mission
import genesis_prime/character/quest/quest_log
import genesis_prime/character/reputation_standing
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/option
import gleam/set
import support/achievement_support
import support/character_rule_driver_support as driver
import support/item_builder
import support/quest_support
import tools/owned_test

/// The fixture's quest, which may be taken once.
const quest = 10_520

/// Faction2 261, a faction of the fixture, and the reputation of its level 10.
const faction = 261

const reputation = 32_000.0

/// The fixture's type 37 row of tradeskill 16's first tier.
const first_tier_row = 1470

const recipe = 3296

const item = 14_892

/// The achievements the test reads: the fixture's tier row and the added ones.
const read = [
  1470, 20_001, 20_002, 20_004, 20_005, 20_006, 20_007, 20_008, 20_009, 20_010,
  20_011, 20_012, 20_013, 20_014, 20_015, 20_016,
]

/// The use of the held item, which ticks 20_012: an event no saved state proves.
const used = achievement_earn.ItemUsed(item2_id: item)

fn with_rows(body: fn(table_store.Tables) -> Nil) -> Nil {
  achievement_support.with_listed(
    listed: [
      achievement_support.level_listing(id: 20_001, level: 10),
      achievement_support.standing_listing(id: 20_002, faction:, level: 10),
      achievement_support.schematic_listing(id: 20_004, schematics: [recipe]),
      achievement_support.listing(id: 20_005, quests: [quest]),
      achievement_support.meta_listing(id: 20_006, achievements: [20_007]),
      achievement_support.listing(id: 20_007, quests: [900_001]),
      achievement_support.item_gain_listing(id: 20_008, items: [item]),
      achievement_support.object_listing(
        id: 20_009,
        type_id: 3,
        object: 0,
        value: 1,
      ),
      achievement_support.level_listing(id: 20_010, level: 5),
      achievement_support.valued_listing(
        id: 20_011,
        type_id: 45,
        objects: [quest],
        value: 1,
      ),
      achievement_support.item_use_listing(id: 20_012, items: [item]),
      // The path total (type 62), of the path and of mission type 4 (type 63).
      achievement_support.object_listing(
        id: 20_013,
        type_id: 62,
        object: 0,
        value: 2,
      ),
      achievement_support.object_listing(
        id: 20_014,
        type_id: 63,
        object: 4,
        value: 2,
      ),
      // A friend (type 108), and TaxiNode 80 (level 3) and 7 (level 11) (type 101).
      achievement_support.object_listing(
        id: 20_015,
        type_id: 108,
        object: 0,
        value: 1,
      ),
      achievement_support.Listed(
        ..achievement_support.listing(id: 20_016, quests: [80, 7]),
        achievement_type_id: 101,
      ),
    ],
    body:,
  )
}

/// The changes of the achievements that the outs ask the store to save, of those in `read`.
fn saves(outs outs: List(Out)) -> List(List(store.HeldAchievement)) {
  use changes <- list.map(driver.achievement_changes(outs:))
  list.filter(changes, fn(change) { list.contains(read, change.achievement_id) })
}

/// A play of a level 10 character whose saved state proves every row but what is already held
/// complete.
fn played(tables tables: table_store.Tables) {
  let character =
    world_entry_support.character(
      class: 1,
      faction: driver.player_faction,
      level: 10,
    )
  let #(_, played, entered) =
    world_entry_support.entry_with_achievements(
      tables:,
      character:,
      achievements: [
        achievement_support.met(id: 20_007),
        achievement_support.met(id: 20_010),
      ],
    )
  let assert Ok(quests) =
    quest_log.from_rows(
      rows: [quest_support.completed(quest_id: quest, at: 1000)],
      tables:,
    )
    as "the completed quest is one the tables hold"
  let state =
    State(
      ..played,
      quests:,
      standings: reputation_standing.from_held(held: [
        store.HeldReputation(faction2_id: faction, value: reputation),
      ]),
      tradeskills: [
        store.HeldTradeskill(tradeskill_id: 16, experience: 0, active: True),
      ],
      schematics: set.from_list([recipe]),
      items: [
        store.HeldItem(..item_builder.held_item(), item2_id: Item2Id(item)),
      ],
      loaded: store.Character(..played.loaded, path: 0),
      // PathMission 1790 (Soldier, type 4) and 1792 (Soldier, type 7), both completed.
      path_book: path_mission.Book(
        rows: list.map([1790, 1792], fn(mission) {
          store.HeldPathMission(
            path_mission_id: mission,
            completed: True,
            objective_word: 1,
            state_word: 0,
          )
        }),
        held: set.from_list([253]),
        current: option.None,
        owed: [],
      ),
      friendships: [
        store.HeldFriendship(
          friendship_id: 1,
          other_character_id: 42,
          friendship_type: 0,
          note: "",
        ),
      ],
    )
  #(
    state,
    world_entry_support.character_rules(character: state, tables:),
    entered,
  )
}

pub fn a_play_judges_what_the_saved_state_proves_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_rows
  let #(state, rules, entered) = played(tables:)
  assert character.owes_completion(state:)
    as "the connection fires the end of an input for the play"
  // Five seconds later, as the first boundary comes when the unit has settled: the entries are
  // complete from the play, whose own input a recording holds.
  let #(judged, outs) =
    driver.steps_at(state:, rules:, ms: 5000, messages: [loot.end_of_input()])
  assert saves(outs:)
    == [
      list.append(
        list.map(
          [
            first_tier_row, 20_001, 20_002, 20_004, 20_005, 20_006, 20_008,
            20_009, 20_011,
          ]
            |> list.sort(int.compare),
          achievement_support.met,
        ),
        [
          store.HeldAchievement(
            achievement_id: 20_013,
            word_a: 2,
            word_b: 0,
            completed_filetime: world_entry_support.filetime,
          ),
          achievement_support.ticked(id: 20_014, word_a: 1),
          achievement_support.met(id: 20_015),
          achievement_support.ticked(id: 20_016, word_a: 1),
        ],
      ),
    ]
    as "one save holds the level, standing, tier, recipe, quest, meta, held item, quest count, path total, friend and open taxi rows, and not the rows already complete"
  let #(_, again) =
    achievement_support.end_of_input_taken(
      state: State(..judged, asking: state.asking),
      rules:,
    )
  assert saves(outs: again) == [] as "a later boundary judges nothing"

  let #(joined, _, _) =
    world_entry_support.rejoined(
      character: State(..judged, asking: state.asking),
      entered:,
    )
  let #(_, after_join) =
    achievement_support.end_of_input_taken(state: joined, rules:)
  assert saves(outs: after_join) == []
    as "a join from inside the world judges nothing"
}

pub fn a_save_no_player_asked_for_that_gets_no_answer_lets_the_player_play_on_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_rows
  let #(owing, rules, _) = played(tables:)
  let idle = world_entry_support.judged(owing)
  let asks = [
    #("the judging of a play", owing),
    #("a reward recipe", State(..idle, recipes_owed: [2954, 1256])),
    #("an earned title", State(..idle, titles_owed: [1], recipes_owed: [2954])),
  ]
  list.each(asks, fn(ask) {
    let #(which, state) = ask
    list.each(driver.no_answers(), fn(row) {
      let #(how, outcome) = row
      let what = which <> ", " <> how
      let #(asking, asked) =
        achievement_support.end_of_input_taken(state:, rules:)
      assert driver.asks_or_ends(asked) as { what <> ": the store is asked" }
      let #(after, outs) =
        driver.steps(state: asking, rules:, messages: [
          character_message.Answered(outcome:),
        ])
      let assert [character_rule.Log(level: LogWarning, ..)] = outs
        as { what <> ": one warning, and the connection goes on" }
      assert after.asking == option.None as { what <> ": the ask is free" }
      assert !character.owes_completion(state: after)
        as { what <> ": nothing more is asked of a store that is away" }
    })
  })
}

/// The character after the store gave the ask that is out no answer, and what the rule did then.
fn unanswered(
  state state: State,
  rules rules: character_rule.Rules,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.Answered(outcome: character_ask.NoAnswerInTime),
  ])
}

/// The character after the store saved the ask that is out, and what the rule did then.
fn saved(
  state state: State,
  rules rules: character_rule.Rules,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    driver.an_achievements_answer(answer: store.AchievementsSaved),
  ])
}

/// The 0x00AF messages the outs send.
fn told(outs outs: List(Out)) {
  world_entry_support.achievement_updates(frames: driver.link_frames(outs:))
}

/// A play whose judging the store gave no answer: the character then, the rules and every entry
/// the play asked the store to save.
fn lost_judging(
  tables tables: table_store.Tables,
) -> #(State, character_rule.Rules, List(store.HeldAchievement)) {
  let #(state, rules, _) = played(tables:)
  let #(asking, first) = achievement_support.end_of_input_taken(state:, rules:)
  let assert [proved] = driver.achievement_changes(outs: first)
    as "the play judges"
  let #(lost, _) = unanswered(state: asking, rules:)
  #(lost, rules, proved)
}

pub fn a_lost_judging_is_asked_again_alone_with_the_next_event_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_rows
  let #(lost, rules, proved) = lost_judging(tables:)
  // A later boundary, so a judging made again at that moment would complete at another time.
  let #(again, outs) =
    driver.steps_at(
      state: State(..lost, achievements_owed: [used]),
      rules:,
      ms: 5000,
      messages: [loot.end_of_input()],
    )
  assert driver.achievement_changes(outs:) == [proved]
    as "the judged rows alone, with the words and the time of the first ask"
  assert driver.achievement_saves(outs:) == []
    as "as a judging, which the player did not ask for"
  let #(silent, outs) = unanswered(state: again, rules:)
  let assert [character_rule.Log(level: LogWarning, ..)] = outs
    as "no answer again: one warning, and the player plays on"
  assert !character.owes_completion(state: silent)
    as "nothing more is asked until another event"
  let #(_, outs) = achievement_support.end_of_input_taken(state: silent, rules:)
  assert driver.achievement_changes(outs:) == []
    as "the event owed to the lost ask is dropped"
}

pub fn an_answered_second_judging_tells_its_rows_then_saves_the_event_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_rows
  let #(lost, rules, proved) = lost_judging(tables:)
  let #(again, _) =
    achievement_support.end_of_input_taken(
      state: State(..lost, achievements_owed: [used]),
      rules:,
    )
  let #(judged, outs) = saved(state: again, rules:)
  assert told(outs:) == [achievement_support.update_of(proved)]
    as "the judged rows are told in one 0x00AF"
  let #(saving, outs) =
    achievement_support.end_of_input_taken(state: judged, rules:)
  let event = [achievement_support.met(id: 20_012)]
  assert driver.achievement_saves(outs:)
    == [driver.achievement_ask_for(state: saving, rules:, changes: event)]
    as "then the event is saved in a save of its own, as the player's"
  let #(_, outs) = saved(state: saving, rules:)
  assert told(outs:) == [achievement_support.update_of(event)] as "and told"
}

pub fn an_event_owed_when_the_judging_fails_makes_no_second_ask_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_rows
  let #(state, rules, _) = played(tables:)
  let #(asking, _) = achievement_support.end_of_input_taken(state:, rules:)
  // The event comes while the judging's save is out, so it is owed when no answer comes.
  let #(failed, _) =
    unanswered(state: State(..asking, achievements_owed: [used]), rules:)
  let #(_, outs) = achievement_support.end_of_input_taken(state: failed, rules:)
  assert driver.achievement_changes(outs:) == []
    as "the boundary after the failure asks nothing of a store that is away"
}

pub fn a_store_that_never_answers_never_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_rows
  let #(lost, rules, _) = lost_judging(tables:)
  list.fold([1, 2, 3, 4, 5], lost, fn(state, _event) {
    let #(asking, outs) =
      achievement_support.end_of_input_taken(
        state: State(..state, achievements_owed: [used]),
        rules:,
      )
    assert list.length(driver.achievement_changes(outs:)) == 1
      as "one ask for the event"
    let #(state, outs) = unanswered(state: asking, rules:)
    assert !driver.ends(outs:) as "the connection goes on"
    state
  })
  Nil
}

pub fn a_turn_in_after_a_judging_with_no_answer_judges_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let of_the_quest = 20_001
  let of_the_recipe = 20_002
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.listing(id: of_the_quest, quests: [quest]),
    achievement_support.schematic_listing(id: of_the_recipe, schematics: [
      recipe,
    ]),
  ])
  let #(entered, rules, facts) =
    dorian_support.a_player_holding_at_dorian(tables:, held: [])
  let turned_in = fn(stands) {
    let #(asking, outs) =
      dorian_support.turn_in_asked(
        entered: driver.Player(
          ..entered,
          character: State(
            ..entered.character,
            stands:,
            schematics: set.from_list([recipe]),
          ),
        ),
        rules:,
        facts:,
      )
    let assert [
      character_rule.Ask(kind: character_ask.TurningIn(turn_in:, ..), ..),
    ] = outs
      as "the turn-in asks the store once"
    let #(state, _) =
      dorian_support.after(
        state: asking,
        rules:,
        message: dorian_support.saved(turn_in:),
      )
    let changed =
      list.filter_map(turn_in.achievements, fn(entry) {
        case entry.achievement_id {
          id if id == of_the_quest || id == of_the_recipe -> Ok(id)
          _ -> Error(Nil)
        }
      })
    #(changed, state.stands)
  }
  assert turned_in(character.StandsAsked(
      played_filetime: world_entry_support.filetime,
    ))
    == #([of_the_quest, of_the_recipe], character.StandsJudged)
    as "the turn-in's save holds the judged rows too, so it takes none of them away, and its answer ends the judging"
  assert turned_in(entered.character.stands)
    == #([of_the_quest], entered.character.stands)
    as "a judging still owed keeps its own save"
}
