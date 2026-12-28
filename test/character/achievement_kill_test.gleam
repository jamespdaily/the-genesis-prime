//// The achievements a kill ticks, in the character's rule (`character_rule`: `Killed`;
//// `achievement_step`: `answered`; `owed_step`: `completing`) and the ask's table (`character_ask`). Expected values come from these places.
//// - `opcode.0xaf`, reader 0x14008c590: the message carries the entries whose words changed, each
////   with its whole new words; the client replaces them and, for a time that is not 0, raises
////   AchievementGranted and adds the points. So the entries sent are the changes only, all of a
////   batch in one frame, in the order of `achievement_earn.earned_by` (ascending achievement id).
//// - `opcode.0xae`, reader 0x14008c4d0: the entry's layout, which the frame test decodes.
//// - `0x14048c320`: a type 5 slot's creature is the object the client names, so a kill of it ticks
////   the slot. That a kill is what ticks it is the server's marked guess, as is a
////   quest-only credit ticking none (`character_shared_kill_test`).
//// - The batch is taken at the end of an input (`Completing`), after the quests the server owes and
////   before the loot: a unit event may not ask, and the draw of a drop's pick is answered inside
////   one step, so a batch behind the loot could be left for an input that never comes.
//// - The time on a completed change is the FILETIME of the input that drains the owed kills (a
////   marked choice of the server); a part-way entry keeps the time 0.
//// - `character_ask.gleam`: an ask whose answer is not seen is lost, the connection ends with
////   reason 8 and the next login loads what the store holds; the end saves only the place.
//// - The creatures are rows the fixture holds: 73464 (Virtual Battle Beast), 73465, 24099, 12516.
////   The achievements are the type 5 rows `achievement_support` adds, one slot per creature.

import character/character_loot_support as loot
import character/quest/dorian_support
import character/quest/quest_turn_in_support
import character/world_entry_support
import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{
  Answered, EndedBeforeAnswer, NoAnswerInTime, NotRunning, SavingAchievements,
  StoppedWaiting,
}
import genesis_prime/character/character_out.{
  type Out, Ask, Draw, Ends, Log, StopsWaiting,
}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules, Rules}
import genesis_prime/character/chat/dev_command
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest
import genesis_prime/data/message/achievement_update
import genesis_prime/data/message/schematic_learned.{SchematicLearned}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/step/step.{LogDebug, LogError, LogWarning}
import genesis_prime/platform/store/store.{type HeldAchievement}
import genesis_prime/shared/creature/creature_drop.{Drop, DropList}
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/unit_facts
import gleam/list
import gleam/option.{None, Some}
import support/achievement_support.{type Listed, Listed}
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import tools/owned_test

/// The Virtual Battle Beast, the creature the kill tests use.
const beast = 73_464

const dagun = 73_465

const bot = 24_099

/// A creature no achievement below names.
const bruiser = 12_516

/// The stimpack, the item of the beast's drop list.
const stimpack = 14_838

/// The type 5 achievement of most tests: two creatures, so one kill leaves it part way.
fn pair() -> Listed {
  achievement_support.creature_listing(id: 20_001, creatures: [beast, dagun])
}

/// The type 5 achievement of one creature: one kill completes it.
fn single() -> Listed {
  achievement_support.creature_listing(id: 20_002, creatures: [bot])
}

/// The entry of `pair` with the creatures' bits set, as a drain at the tests' clock leaves it.
fn pair_entry(word_a word_a: Int) -> HeldAchievement {
  case word_a {
    3 ->
      achievement_support.held(
        id: 20_001,
        word_a:,
        completed: world_entry_support.filetime,
      )
    _ -> achievement_support.ticked(id: 20_001, word_a:)
  }
}

/// The facts of a picture in which the player is dead.
fn dead() -> unit_facts.Facts {
  unit_facts.Facts(
    ..facts_support.none(),
    life: unit_facts.OwnLife(dead: True, in_combat: False, saved_health: 0),
  )
}

/// The end of an input.
fn end_of_input() -> character_message.Message {
  loot.end_of_input()
}

/// A character that killed these creatures and whose input ended, up to the ask of the store: the
/// state waiting for the answer, the rules and the changes the ask carries.
type Asked {
  Asked(
    state: State,
    rules: Rules,
    unit: unit_address.UnitAddress,
    changes: List(HeldAchievement),
  )
}

/// The ask a player holding `held` makes for the kills of `creatures`, the input ending at `now`.
fn asked(
  tables tables: table_store.Tables,
  held held: List(HeldAchievement),
  creatures creatures: List(Int),
  now now: step.Now,
) -> Asked {
  let #(entered, state, rules) =
    driver.a_player_holding_achievements(tables:, held:)
  let #(killed, _) =
    driver.steps(
      state:,
      rules:,
      messages: list.map(creatures, fn(creature) {
        driver.a_kill_of(creature:, from: entered.unit.address)
      }),
    )
  let #(waiting, outs) =
    character_rule.step(state: killed, rules:, now:, message: end_of_input())
  let assert [
    Ask(
      request: store.Achievements(store.SaveAchievements(changes:, ..)),
      kind: SavingAchievements(..),
    ),
  ] = driver.achievement_saves(outs:)
    as "the end of the input asks the store once to save the achievements"
  Asked(state: waiting, rules:, unit: entered.unit.address, changes:)
}

/// What the character does at the answer of the ask: its state and what it does.
fn after(
  asked asked: Asked,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  driver.steps(state: asked.state, rules: asked.rules, messages: [message])
}

pub fn a_kill_owes_the_credit_and_asks_nothing_in_the_event_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [pair()])
  let #(entered, state, rules) =
    driver.a_player_holding_achievements(tables:, held: [])
  list.each(
    [
      #("the killer alive", facts_support.none()),
      #("the killer dead", dead()),
    ],
    fn(row) {
      let #(when, facts) = row
      let #(killed, outs) =
        driver.steps(state:, rules:, messages: [
          driver.a_kill_told_with(
            creature: beast,
            faction: 0,
            from: entered.unit.address,
            facts:,
          ),
        ])
      assert killed.achievements_owed == [achievement_earn.Creature(beast)]
        as { when <> ": the kill owes the creature's subject" }
      assert !driver.asks_or_ends(outs)
        as { when <> ": a unit's event asks nothing and ends nothing" }
      assert killed.asking == None as { when <> ": no ask is open" }
      assert killed.achievements == []
        as { when <> ": nothing is ticked before the end of the input" }
    },
  )
  let #(twice, _) =
    driver.steps(state:, rules:, messages: [
      driver.a_kill_of(creature: beast, from: entered.unit.address),
      driver.a_kill_of(creature: dagun, from: entered.unit.address),
    ])
  assert twice.achievements_owed
    == [achievement_earn.Creature(beast), achievement_earn.Creature(dagun)]
    as "two kills are owed in the order they happened"
}

pub fn a_kill_of_a_creature_no_slot_names_is_not_owed_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [pair()])
  let #(entered, state, rules) =
    driver.a_player_holding_achievements(tables:, held: [])
  let #(killed, outs) =
    driver.steps(state:, rules:, messages: [
      driver.a_kill_of(creature: bruiser, from: entered.unit.address),
    ])
  assert killed.achievements_owed == []
    as "a creature no type 5 slot names owes nothing, so the end of the input has nothing to take"
  let assert [character.Money(..)] = killed.loot_owed
    as "the completion the connection fires for the kill is for its money alone"
  assert outs == [] as "and the kill writes and logs nothing"
}

pub fn an_owed_credit_that_ticks_nothing_empties_the_queue_without_an_ask_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [pair()])
  let #(entered, state, rules) =
    driver.a_player_holding_achievements(tables:, held: [pair_entry(word_a: 3)])
  let #(killed, _) =
    driver.steps(state:, rules:, messages: [
      driver.a_kill_of(creature: beast, from: entered.unit.address),
    ])
  assert killed.achievements_owed == [achievement_earn.Creature(beast)]
    as "the kill of a creature a slot names is owed, whatever the player holds"
  assert character.owes_completion(state: killed)
    as "and the connection fires the completion"
  let #(drained, outs) =
    driver.steps(state: killed, rules:, messages: [end_of_input()])
  assert drained.achievements_owed == []
    as "the end of the input empties the queue"
  assert outs == [Draw(count: 4)]
    as "and asks, writes and logs nothing, the bit being held: the one draw is the kill's money"
  assert drained.asking == None as "no ask is open"
  assert drained.achievements == [pair_entry(word_a: 3)]
    as "and the held entry is unchanged"
}

pub fn the_end_of_the_input_asks_once_for_one_or_two_kills_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("one kill", [pair()], [beast], [pair_entry(word_a: 1)]),
      #("two kills on one achievement", [pair()], [beast, dagun], [
        pair_entry(word_a: 3),
      ]),
      #("two kills on two achievements", [pair(), single()], [beast, bot], [
        pair_entry(word_a: 1),
        achievement_support.met(id: 20_002),
      ]),
    ],
    fn(row) {
      let #(when, listed, creatures, changes) = row
      use tables <- achievement_support.with_listed(listed:)
      let #(entered, state, rules) =
        driver.a_player_holding_achievements(tables:, held: [])
      let #(drained, outs) =
        driver.steps(
          state:,
          rules:,
          messages: list.append(
            list.map(creatures, fn(creature) {
              driver.a_kill_of(creature:, from: entered.unit.address)
            }),
            [end_of_input()],
          ),
        )
      assert list.filter(outs, loot.is_ask)
        == [driver.achievement_ask_for(state:, rules:, changes:)]
        as { when <> ": one ask, one change for each achievement ticked" }
      assert drained.asking == Some(SavingAchievements(changes:))
        as { when <> ": the character waits for the answer" }
      assert drained.achievements_owed == []
        as { when <> ": the queue is empty" }
    },
  )
}

/// The tables of the beast's quest tests: quest 5859's rewards cleared so that its completion needs
/// no choice, and one type 5 achievement of the beast.
fn with_the_quest_and_the_beast(body body: fn(table_store.Tables) -> a) -> a {
  achievement_support.with_listed_after(
    changes: [quest_turn_in_support.unreceived_5859()],
    listed: [
      achievement_support.creature_listing(id: 20_001, creatures: [beast]),
    ],
    body:,
  )
}

/// The drop list of the beast: the stimpack.
fn beast_list() -> creature_drop.DropList {
  DropList(
    creature_id: beast,
    observed_kills: 20,
    drops: [Drop(item2_id: stimpack, weight: 3)],
    total_weight: 3,
    rank_guess: False,
  )
}

/// The rules with the beast's drop list.
fn with_the_drop(rules rules: Rules) -> Rules {
  Rules(
    ..rules,
    drops: loot.lists_for(creature: beast, items: [#(stimpack, 3)]),
  )
}

pub fn the_drain_waits_behind_an_open_ask_or_a_roll_or_a_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [pair()])
  let #(entered, state, rules) =
    driver.a_player_holding_achievements(tables:, held: [])
  let owed = [achievement_earn.Creature(beast)]
  list.each(
    [
      #(
        "an ask is open",
        State(..state, asking: Some(character_ask.Binding(bind_point_id: 3))),
      ),
      #(
        "a roll waits for the entropy",
        State(
          ..state,
          rolling: Some(character.Rolling(
            count: 4,
            waiting: character.WaitingLoot(
              drops: beast_list(),
              corpse: loot.a_corpse(),
              facts: facts_support.none(),
            ),
          )),
        ),
      ),
    ],
    fn(row) {
      let #(when, blocked) = row
      let #(killed, _) =
        driver.steps(state: blocked, rules:, messages: [
          driver.a_kill_of(creature: beast, from: entered.unit.address),
        ])
      assert killed.achievements_owed == owed
        as { when <> ": a kill taken meanwhile is owed, not lost" }
      let #(waiting, outs) =
        driver.steps(state: killed, rules:, messages: [end_of_input()])
      assert driver.achievement_saves(outs:) == []
        as { when <> ": the end of the input asks nothing yet" }
      assert waiting.achievements_owed == owed
        as { when <> ": and the kill stays owed" }
      let #(_, outs) =
        driver.steps(
          state: State(..waiting, asking: None, rolling: None),
          rules:,
          messages: [end_of_input()],
        )
      assert driver.achievement_saves(outs:)
        == [
          driver.achievement_ask_for(state:, rules:, changes: [
            pair_entry(word_a: 1),
          ]),
        ]
        as { when <> ": once it is over the next end of input asks" }
    },
  )
  // A pull of the unit's report that is out does not hold the batch, as it does not hold the loot.
  let pulling =
    State(
      ..state,
      pulling: Some(character.Pulling(request: 1, then: after_save.Playing)),
    )
  let #(_, outs) =
    driver.steps(state: pulling, rules:, messages: [
      driver.a_kill_of(creature: beast, from: entered.unit.address),
      end_of_input(),
    ])
  assert driver.achievement_saves(outs:)
    == [
      driver.achievement_ask_for(state:, rules:, changes: [
        pair_entry(word_a: 1),
      ]),
    ]
    as "a pull out: the drain asks"
  // The quests the server owes are taken first: the batch waits for the turn-in's answer.
  use quest_tables <- with_the_quest_and_the_beast
  let #(quester, rules) =
    driver.a_player_in(tables: quest_tables, level: 4, quests: [
      quest_turn_in_support.achieved(quest_id: 5859),
    ])
  let owing = State(..quester.character, completing: [5859])
  let #(killed, _) =
    driver.steps(state: owing, rules:, messages: [
      driver.a_kill_of(creature: beast, from: quester.unit.address),
    ])
  let #(waiting, outs) =
    driver.steps(state: killed, rules:, messages: [end_of_input()])
  let #(waiting, outs) = case outs {
    [Draw(count:)] ->
      driver.steps(state: waiting, rules:, messages: [
        character_message.Drawn(entropy: dorian_support.zeros(count:)),
      ])
    _ -> #(waiting, outs)
  }
  assert driver.achievement_saves(outs:) == []
    as "a quest is owed: its completion is asked first, not the batch"
  assert list.any(outs, loot.is_ask) as "the quest's turn-in asks the store"
  assert waiting.achievements_owed == owed
    as "the kill stays owed behind the quest"
}

pub fn the_drain_reads_the_held_list_after_the_open_asks_answer_test() -> Nil {
  use <- owned_test.run(60_000)
  // A turn-in's achievements are applied first; the batch ticks on top of them.
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.listing(id: 20_001, quests: [10_520, 900_002]),
    achievement_support.creature_listing(id: 20_002, creatures: [beast]),
  ])
  let #(entered, rules, facts) =
    dorian_support.a_player_holding_at_dorian(tables:, held: [])
  let #(turning_in, outs) =
    dorian_support.turn_in_asked(entered:, rules:, facts:)
  let assert [
    Ask(
      request: store.Items(store.TurnInQuest(achievements: [_], ..)),
      kind: character_ask.TurningIn(turn_in:, ..),
    ),
  ] = outs
    as "the turn-in asks the store once, with its one tick"
  let #(killed, outs) =
    driver.steps(state: turning_in, rules:, messages: [
      driver.a_kill_of(creature: beast, from: entered.unit.address),
      character_message.Completing(facts:),
    ])
  assert driver.achievement_saves(outs:) == []
    as "the turn-in's ask is open: the batch is not asked"
  assert killed.achievements_owed == [achievement_earn.Creature(beast)]
    as "the kill waits behind it"
  let #(answered, _) =
    driver.steps(state: killed, rules:, messages: [
      character_message.Answered(
        outcome: Answered(
          answer: store.ForItems(
            store.TurnedIn(
              credits: turn_in.credits_after,
              made: [],
              account_currencies: [],
            ),
          ),
        ),
      ),
    ])
  assert answered.achievements
    == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "the turn-in's answer sets its tick"
  let #(_, outs) =
    driver.steps(state: answered, rules:, messages: [
      character_message.Completing(facts:),
    ])
  assert driver.achievement_saves(outs:)
    == [
      driver.achievement_ask_for(state: answered, rules:, changes: [
        achievement_support.met(id: 20_002),
      ]),
    ]
    as "the batch is asked once the turn-in is answered, its change on top of the tick"
  // A kill that arrives while the batch is out is drained on the held list the answer leaves.
  use tables <- achievement_support.with_listed(listed: [pair()])
  let first =
    asked(tables:, held: [], creatures: [beast], now: world_entry_support.now())
  assert first.changes == [pair_entry(word_a: 1)]
    as "the first kill ticks the first bit"
  let #(meanwhile, _) =
    driver.steps(state: first.state, rules: first.rules, messages: [
      driver.a_kill_of(creature: dagun, from: first.unit),
    ])
  assert meanwhile.achievements_owed == [achievement_earn.Creature(dagun)]
    as "the second kill is owed while the first batch is out"
  let #(saved, _) =
    driver.steps(state: meanwhile, rules: first.rules, messages: [
      driver.an_achievements_answer(answer: store.AchievementsSaved),
    ])
  assert saved.achievements == [pair_entry(word_a: 1)]
    as "the answer sets the held list the second drain reads"
  let #(_, outs) =
    driver.steps(state: saved, rules: first.rules, messages: [end_of_input()])
  assert driver.achievement_saves(outs:)
    == [
      driver.achievement_ask_for(state: saved, rules: first.rules, changes: [
        pair_entry(word_a: 3),
      ]),
    ]
    as "the second bit completes the achievement: both bits, and the draining input's time"
}

pub fn a_saved_answer_sets_the_held_list_and_sends_one_frame_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [pair(), single()])
  let before = achievement_support.held(id: 342, word_a: 3, completed: 0)
  let later =
    step.Now(
      monotonic_ms: 0,
      filetime: world_entry_support.filetime + 10_000_000,
    )
  let asked =
    asked(tables:, held: [before], creatures: [bot, beast], now: later)
  let changes = [
    pair_entry(word_a: 1),
    achievement_support.held(id: 20_002, word_a: 1, completed: later.filetime),
  ]
  assert asked.changes == changes
    as "the ask carries one change for each achievement in ascending id: the part-way entry keeps time 0 and the complete one takes the draining input's FILETIME"
  list.each(
    [
      #("Saved", store.AchievementsSaved, []),
      #("AlreadyStored", store.AchievementsAlreadyStored, [
        "the save of the achievements 20001, 20002 was already stored: an earlier save whose answer was not seen wrote it; the client may not hold it, so it is told",
      ]),
    ],
    fn(row) {
      let #(name, answer, debug) = row
      let #(state, outs) =
        after(asked:, message: driver.an_achievements_answer(answer:))
      assert state.asking == None as { name <> ": the ask is over" }
      assert state.achievements == [before, ..changes]
        as { name <> ": the other entries, then the changes" }
      assert loot.ids(outs:) == [achievement_update.message_id]
        as { name <> ": one frame is written" }
      assert loot.achievement_updates(outs:)
        == [achievement_support.update_of(entries: changes)]
        as { name <> ": the one 0xAF holds both entries, remove 0" }
      assert list.filter_map(outs, fn(out) {
          case out {
            Log(level: LogDebug, text:) -> Ok(text)
            _ -> Error(Nil)
          }
        })
        == debug
        as { name <> ": the debug line, if the save was stored already" }
    },
  )
}

pub fn a_not_held_or_refused_answer_changes_nothing_and_sends_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [pair()])
  let before = achievement_support.held(id: 342, word_a: 3, completed: 0)
  let asked =
    asked(
      tables:,
      held: [before],
      creatures: [beast],
      now: world_entry_support.now(),
    )
  list.each(
    [
      #(
        "NotHeld",
        store.AchievementsNotHeld,
        Log(
          level: LogWarning,
          text: "the save of the achievements 20001 changed nothing: a later login holds the character",
        ),
      ),
      #(
        "Refused",
        store.AchievementsRefused(constraint: "a_check"),
        Log(
          level: LogError,
          text: "the database refused the save of the achievements 20001 by the constraint a_check; nothing was saved",
        ),
      ),
    ],
    fn(row) {
      let #(name, answer, line) = row
      let #(state, outs) =
        after(asked:, message: driver.an_achievements_answer(answer:))
      assert outs == [line] as { name <> ": the line and nothing else" }
      assert state.achievements == [before]
        as { name <> ": the held list is as it was" }
      assert state.asking == None as { name <> ": the ask is over" }
    },
  )
}

pub fn a_stale_epoch_or_a_refused_save_counts_nothing_and_sends_no_frame_test() -> Nil {
  use <- owned_test.run(60_000)
  // A type 2 row of value 2 over a group of the beast, held part way with word A 1: the next kill
  // would complete it, so the count the answer must not apply is visible.
  use tables <- achievement_support.with_listed_and_added(
    added: [
      achievement_support.AddedGroup(
        target_group_id: 30_001,
        type_id: 1,
        words: [beast],
      ),
    ],
    listed: [
      achievement_support.group_listing(id: 20_001, group: 30_001, value: 2),
    ],
  )
  let before = achievement_support.ticked(id: 20_001, word_a: 1)
  let asked =
    asked(
      tables:,
      held: [before],
      creatures: [beast],
      now: world_entry_support.now(),
    )
  assert asked.changes
    == [
      achievement_support.held(
        id: 20_001,
        word_a: 2,
        completed: world_entry_support.filetime,
      ),
    ]
    as "the kill counts the second of two and completes the row, in the ask"
  list.each(
    [
      #(
        "NotHeld (a stale epoch)",
        store.AchievementsNotHeld,
        Log(
          level: LogWarning,
          text: "the save of the achievements 20001 changed nothing: a later login holds the character",
        ),
      ),
      #(
        "Refused",
        store.AchievementsRefused(constraint: "a_check"),
        Log(
          level: LogError,
          text: "the database refused the save of the achievements 20001 by the constraint a_check; nothing was saved",
        ),
      ),
    ],
    fn(row) {
      let #(name, answer, line) = row
      let #(state, outs) =
        after(asked:, message: driver.an_achievements_answer(answer:))
      assert outs == [line] as { name <> ": the line and no frame" }
      assert state.achievements == [before]
        as { name <> ": the count stays as it was, word A 1" }
      assert state.asking == None as { name <> ": the ask is over" }
    },
  )
}

/// A meta of the type 5 achievement `pair` completes with it, in the same batch: the ask holds
/// both entries and the one 0xAF carries both; a stale epoch or a refused save saves nothing, so
/// neither entry is counted and no frame is sent.
pub fn a_meta_with_slots_in_one_batch_is_one_change_saved_by_one_ask_and_a_stale_epoch_saves_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    pair(),
    achievement_support.meta_listing(id: 20_003, achievements: [20_001]),
  ])
  let later =
    step.Now(
      monotonic_ms: 0,
      filetime: world_entry_support.filetime + 10_000_000,
    )
  let asked = asked(tables:, held: [], creatures: [beast, dagun], now: later)
  let changes = [
    achievement_support.held(id: 20_001, word_a: 3, completed: later.filetime),
    achievement_support.held(id: 20_003, word_a: 1, completed: later.filetime),
  ]
  assert asked.changes == changes
    as "the kills complete the type 5 row and, in the same batch, the meta that lists it: one ask, two changes in ascending id"
  assert asked.state.asking == Some(SavingAchievements(changes:))
    as "the character waits for the one answer"
  let #(saved, outs) =
    after(
      asked:,
      message: driver.an_achievements_answer(answer: store.AchievementsSaved),
    )
  assert saved.achievements == changes as "the saved answer holds both entries"
  assert loot.achievement_updates(outs:)
    == [achievement_support.update_of(entries: changes)]
    as "and the one 0xAF carries both"
  list.each(
    [
      #("NotHeld (a stale epoch)", store.AchievementsNotHeld),
      #("Refused", store.AchievementsRefused(constraint: "a_check")),
    ],
    fn(row) {
      let #(name, answer) = row
      let #(state, outs) =
        after(asked:, message: driver.an_achievements_answer(answer:))
      assert state.achievements == []
        as { name <> ": neither the row nor the meta is counted" }
      assert loot.achievement_updates(outs:) == []
        as { name <> ": no frame is sent" }
    },
  )
}

pub fn a_row_behind_an_unread_prerequisite_is_logged_once_and_asks_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows =
    achievement_support.prerequisite_of_type(
      rows: fixture_tables.rows(),
      id: 900_193,
      type_id: 5,
    )
  let rows =
    achievement_support.listed_rows(rows:, listed: [
      Listed(..pair(), prerequisite_id_server: 900_193),
    ])
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  let #(entered, state, rules) =
    driver.a_player_holding_achievements(tables:, held: [])
  let drained = fn(state) {
    let #(state, outs) =
      driver.steps(state:, rules:, messages: [
        driver.a_kill_of(creature: beast, from: entered.unit.address),
        end_of_input(),
      ])
    // The kill's money is rolled, so the next input's completion is not held behind it.
    let #(state, _) =
      driver.steps(state:, rules:, messages: [loot.drawn(<<0:32>>)])
    #(state, outs)
  }
  let #(state, outs) = drained(state)
  let unread =
    achievement_earn.Unread(
      achievement_id: 20_001,
      achievement_type_id: 5,
      prerequisite_id: 900_193,
      failure: quest.PrerequisiteUnread(gap: quest.PrerequisiteType(
        prerequisite_type: 5,
      )),
    )
  assert driver.warnings(outs) == [achievement_earn.describe(unread:)]
    as "the first kill: one warning, which names the row's prerequisite"
  assert !list.any(outs, loot.is_ask)
    as "a row behind a prerequisite the rule cannot read asks nothing"
  assert state.achievements_owed == [] as "the queue is empty"
  let #(_, outs) = drained(state)
  assert driver.warnings(outs) == [] as "the same kill again logs no warning"
  assert list.contains(
    outs,
    Log(level: LogDebug, text: achievement_earn.describe(unread:)),
  )
    as "it is a debug line"
  assert !list.any(outs, loot.is_ask) as "and asks nothing"
}

/// A kill of the beast by a player whose quest 5859 awaits its turn-in and whose beast owes a
/// drop, taken up to the loot: the kill owes the creature and the drop and asks nothing, the end of
/// the input starts the quest first, and the end of the input after the quest's answer asks the
/// batch with the one change `met`, with no draw of the loot. Its answer is `Saved`; the state
/// and the outs of that answer are returned, and the next end of the input draws the drop's pick.
fn the_batch_between_the_quest_and_the_loot(
  tables tables: table_store.Tables,
  met met: HeldAchievement,
) -> #(State, List(Out)) {
  let #(quester, rules) =
    driver.a_player_in(tables:, level: 4, quests: [
      quest_turn_in_support.achieved(quest_id: 5859),
    ])
  let rules = with_the_drop(rules:)
  let owing = State(..quester.character, completing: [5859])
  let #(killed, kill_outs) =
    driver.steps(state: owing, rules:, messages: [
      driver.a_kill_of(creature: beast, from: quester.unit.address),
    ])
  assert killed.loot_owed != [] as "the kill owes a drop"
  assert killed.achievements_owed == [achievement_earn.Creature(beast)]
    as "and the achievement's credit"
  assert !driver.asks_or_ends(kill_outs) && killed.asking == None
    as "and asks nothing in the event"
  // The end of the input starts the quest's turn-in.
  let #(waiting, outs) =
    driver.steps(state: killed, rules:, messages: [end_of_input()])
  let #(waiting, outs) = case outs {
    [Draw(count:)] ->
      driver.steps(state: waiting, rules:, messages: [
        character_message.Drawn(entropy: dorian_support.zeros(count:)),
      ])
    _ -> #(waiting, outs)
  }
  let assert [
    Ask(
      request: store.Items(store.TurnInQuest(..)),
      kind: character_ask.TurningIn(turn_in:, ..),
    ),
  ] = outs
    as "the quest is started first: its turn-in is the one ask, with no batch and no draw"
  // Its answer, then the next end of input asks the batch.
  let #(answered, _) =
    driver.steps(state: waiting, rules:, messages: [
      character_message.Answered(
        outcome: Answered(
          answer: store.ForItems(
            store.TurnedIn(
              credits: turn_in.credits_after,
              made: [],
              account_currencies: [],
            ),
          ),
        ),
      ),
    ])
  let #(asking, outs) =
    driver.steps(state: answered, rules:, messages: [end_of_input()])
  assert outs
    == [driver.achievement_ask_for(state: answered, rules:, changes: [met])]
    as "after the turn-in's answer the batch is the ask: no draw of the loot"
  assert asking.loot_owed != [] as "and the loot is not started yet"
  let #(_, outs) =
    driver.steps(state: asking, rules:, messages: [end_of_input()])
  assert outs == [] as "an end of input while the batch is out starts nothing"
  // The batch's answer, then the loot.
  let #(saved, saved_outs) =
    driver.steps(state: asking, rules:, messages: [
      driver.an_achievements_answer(answer: store.AchievementsSaved),
    ])
  let #(_, outs) =
    driver.steps(state: saved, rules:, messages: [end_of_input()])
  assert outs == [Draw(count: 4)]
    as "once the batch is answered the next end of input draws the pick of the drop"
  #(saved, saved_outs)
}

pub fn the_batch_is_asked_after_the_quests_and_before_the_loot_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_the_quest_and_the_beast
  let #(_, _) =
    the_batch_between_the_quest_and_the_loot(
      tables:,
      met: achievement_support.met(id: 20_001),
    )
  Nil
}

pub fn a_kill_of_a_creature_only_a_type_1_row_names_is_owed_asked_once_and_sent_in_one_0xaf_test() -> Nil {
  use <- owned_test.run(60_000)
  let met = achievement_support.met(id: 20_001)
  use tables <- achievement_support.with_listed_after(
    changes: [quest_turn_in_support.unreceived_5859()],
    listed: [
      achievement_support.counter_listing(id: 20_001, creature: beast, value: 1),
    ],
  )
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Creature(beast),
    )
    == []
    as "no checklist slot names the beast, only the counter does"
  let #(saved, outs) = the_batch_between_the_quest_and_the_loot(tables:, met:)
  assert saved.asking == None as "the batch's answer ends the ask"
  assert saved.achievements == [met]
    as "and sets the held list to the counter's entry"
  assert loot.ids(outs:) == [achievement_update.message_id]
    as "one frame is written"
  assert loot.achievement_updates(outs:)
    == [achievement_support.update_of(entries: [met])]
    as "the one 0xAF holds the counter's whole entry: word A 1, word B 0 and the input's FILETIME"
}

pub fn an_unanswered_save_ends_the_connection_and_the_end_saves_only_the_place_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [pair()])
  let before = achievement_support.held(id: 342, word_a: 3, completed: 0)
  let asked =
    asked(
      tables:,
      held: [before],
      creatures: [beast],
      now: world_entry_support.now(),
    )
  let ends = fn(why) {
    [
      Ends(level: LogError, text: "the save of the achievements 20001: " <> why),
    ]
  }
  list.each(
    [
      #(
        "the deadline passed",
        NoAnswerInTime,
        ends("the store gave no answer in time"),
      ),
      #(
        "the worker is not running",
        NotRunning,
        ends("the store was not running"),
      ),
      #(
        "the worker ended before it answered",
        EndedBeforeAnswer,
        ends("the store ended before it answered"),
      ),
      #(
        "the store is unavailable",
        Answered(store.Unavailable),
        ends("the store is unavailable"),
      ),
    ],
    fn(row) {
      let #(when, outcome, expected) = row
      let #(state, outs) =
        after(asked:, message: character_message.Answered(outcome:))
      assert outs == expected
        as {
          when
          <> ": the connection ends with the line and nothing else is asked or written"
        }
      assert state.achievements == [before]
        as { when <> ": the held list is as it was in memory" }
    },
  )
  assert character_ask.end_saves(kind: SavingAchievements(
    changes: asked.changes,
  ))
    as "the connection's end saves the place: the ask's request holds none"
  let #(_, outs) =
    after(asked:, message: character_message.Answered(outcome: StoppedWaiting))
  assert outs == [StopsWaiting] as "a stopping server ends the wait"
}

pub fn an_answer_of_another_kind_is_not_read_test() -> Nil {
  use <- owned_test.run(10_000)
  let changes = [achievement_support.ticked(id: 20_001, word_a: 1)]
  let kind = SavingAchievements(changes:)
  let not_its_own =
    character_ask.Ended(character_ask.NotAsked(
      text: "the save of the achievements 20001: the answer is none an achievement save asked for",
    ))
  // The kind meeting the answer of every other family of the store.
  list.each(
    [
      #("an items answer", store.ForItems(store.ItemsSaved)),
      #(
        "an items answer the store did not save",
        store.ForItems(store.ItemsNotSaved),
      ),
      #("a schematics answer", store.ForSchematics(store.Learned(added: []))),
      #("a tradeskills answer", store.ForTradeskills(store.TradeskillsSaved)),
      #("a bind answer", store.ForBind(store.BindSaved)),
      #("a move answer", store.ForMove(store.PlaceSaved)),
    ],
    fn(row) {
      let #(name, answer) = row
      assert character_ask.next(kind:, outcome: Answered(answer)) == not_its_own
        as { "the achievement save met by " <> name <> " is not asked for" }
    },
  )
  // Its own answers are read.
  list.each(
    [
      store.AchievementsSaved,
      store.AchievementsAlreadyStored,
      store.AchievementsNotHeld,
      store.AchievementsRefused(constraint: "a_check"),
    ],
    fn(answer) {
      assert character_ask.next(
          kind:,
          outcome: Answered(store.ForAchievements(answer)),
        )
        == character_ask.ReadStore(
          reading: character_ask.ForAchievement(
            character_ask.ReadSavingAchievements(changes:, answer:),
          ),
        )
        as "the achievement save reads the answer of the achievements"
    },
  )
  // Every other kind meeting the achievements' answer is not asked for.
  list.each(
    [
      #(
        character_ask.SavingPlace(then: after_save.Playing),
        "the answer is none a save of the player's place asked for",
      ),
      #(
        character_ask.Granting(grant: dev_command.Grant(
          currency_type_id: 1,
          held: 5,
        )),
        "dev command !currency 1: the answer is none a currency set asked for",
      ),
      #(
        character_ask.Learning(messages: [
          SchematicLearned(
            tradeskill_id: 17,
            tradeskill_schematic2_id: 374,
            centre_x: 0,
            centre_y: 0,
          ),
        ]),
        "the learn of the recipe 374: the answer is none a learn asked for",
      ),
      #(
        character_ask.Binding(bind_point_id: 3),
        "the bind at the bind point 3: the answer is none a bind asked for",
      ),
      #(
        character_ask.Summoning(creature2_id: Creature2Id(1), level: None),
        "the answer is none a summon asked for",
      ),
      #(character_ask.Loading, "the answer is none world entry asked for"),
      #(character_ask.Joining, "the answer is none world entry asked for"),
    ],
    fn(row) {
      let #(kind, text) = row
      assert character_ask.next(
          kind:,
          outcome: Answered(store.ForAchievements(store.AchievementsSaved)),
        )
        == character_ask.Ended(character_ask.NotAsked(text:))
        as { "a kind that asked for none of the achievements: " <> text }
    },
  )
}
