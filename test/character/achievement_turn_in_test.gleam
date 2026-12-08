//// The achievements a turn-in ticks, in the character's rule (`character_rule`: `ask_turn_in`,
//// `turn_in_answered`) and the ask's end (`character_ask`). Expected values come from these places.
//// - `opcode.0xaf`, reader 0x14008c590: the message carries the entries whose words changed, each
////   with its whole new words; the client replaces them and, for a time that is not 0, raises
////   AchievementGranted and adds the points. So the entries sent are the changes only.
//// - The order is a marked choice of the server: the 0xAF follows the quest-state frame (0x35C)
////   that closes the turn-in's frames, because the client reads no order between them.
//// - `character_ask.gleam`: a turn-in that gets no answer in time, or whose store is not running or
////   ended, is lost: the connection ends with a line, the store may have committed it, and nothing
////   more is saved on top of it.
//// - The player is the Exile of `dorian_support`, at Dorian Walker holding quest 10520 Achieved;
////   the type 6 rows are the ones `achievement_support` adds, naming quest 10520 and others.

import character/quest/dorian_support
import character/quest/quest_turn_in_support
import character/world_entry_support
import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{
  type Out, type Rules, Ask, Ends, ToLink, ToUnit,
}
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/data/message/achievement_entry.{AchievementEntry}
import genesis_prime/data/message/achievement_update.{
  type AchievementUpdate, AchievementUpdate,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/link/message as link_message
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogError}
import genesis_prime/platform/store/store.{type HeldAchievement}
import genesis_prime/shared/unit/copy
import genesis_prime/unit/message as unit_message
import gleam/list
import support/achievement_support.{type Listed, Listed}
import support/character_rule_driver_support.{Player} as driver
import support/facts_support
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test

/// The quest-state frame (`opcode.0x35c`) that closes a turn-in's frames.
const message_0x035c = 0x035C

/// The type 6 achievement of most tests: two slots, the quest Dorian's turn-in completes and
/// another.
fn listed() -> List(Listed) {
  [achievement_support.listing(id: 20_001, quests: [10_520, 900_002])]
}

/// A turn-in the character asked the store to save: the state that waits for the answer, the rules,
/// the unit, the turn-in and the changes of achievements its request carries.
type Asked {
  Asked(
    state: State,
    rules: Rules,
    unit: unit_address.UnitAddress,
    turn_in: quest_turn_in.TurnIn,
    changes: List(HeldAchievement),
  )
}

/// The ask of the store the outs hold: the turn-in and the achievements of its request.
fn asked_from(
  state state: State,
  rules rules: Rules,
  unit unit: unit_address.UnitAddress,
  outs outs: List(Out),
) -> Asked {
  let assert [
    Ask(
      request: store.Items(store.TurnInQuest(achievements:, ..)),
      kind: character_ask.TurningIn(turn_in:, ..),
    ),
  ] = outs
    as "an accepted turn-in asks the store once"
  Asked(state:, rules:, unit:, turn_in:, changes: achievements)
}

/// The turn-in of quest 10520 at Dorian taken from a player who holds these entries, up to the
/// ask of the store.
fn asked(
  tables tables: table_store.Tables,
  held held: List(HeldAchievement),
) -> Asked {
  let #(entered, rules, facts) = dorian_support.a_player_at_dorian(tables:)
  let entered =
    Player(..entered, character: State(..entered.character, achievements: held))
  let #(state, outs) = dorian_support.turn_in_asked(entered:, rules:, facts:)
  asked_from(state:, rules:, unit: entered.unit.address, outs:)
}

/// The store's answer that a turn-in is saved: the credits it left the character, no row made.
fn saved(turn_in turn_in: quest_turn_in.TurnIn) -> character_message.Message {
  answered_with(
    answer: store.TurnedIn(
      credits: turn_in.credits_after,
      made: [],
      account_currencies: [],
    ),
  )
}

/// An answer of the store to the ask.
fn answered_with(
  answer answer: store.ItemsAnswer,
) -> character_message.Message {
  character_message.Answered(
    outcome: character_ask.Answered(answer: store.ForItems(answer:)),
  )
}

/// The frames the outs write, or settle the client's intent with, in order.
fn frames_of(outs outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Frames(frames:)) -> frames
      ToLink(link_message.Settled(frames:, ..)) -> frames
      _ -> []
    }
  })
}

/// What the character does at the message after a turn-in is asked: its state, and every frame
/// it writes, in order, once the unit applied each copy it was sent (the frames a pending copy
/// holds back are written then).
fn after(
  asked asked: Asked,
  message message: character_message.Message,
) -> #(State, List(Frame)) {
  let #(state, outs) =
    driver.steps(state: asked.state, rules: asked.rules, messages: [message])
  let applied =
    list.filter_map(outs, fn(out) {
      case out {
        ToUnit(unit_message.Copy(revision:, change:, ..)) ->
          Ok(character_message.Applied(
            from: asked.unit,
            kind: copy.kind_of(change:),
            revision:,
          ))
        _ -> Error(Nil)
      }
    })
  let #(state, released) =
    list.fold(applied, #(state, []), fn(so_far, one) {
      let #(state, outs) =
        driver.steps(state: so_far.0, rules: asked.rules, messages: [one])
      #(state, list.append(so_far.1, frames_of(outs:)))
    })
  #(state, list.append(frames_of(outs:), released))
}

/// The achievement updates among the frames, in order.
fn updates_of(frames frames: List(Frame)) -> List(AchievementUpdate) {
  world_entry_support.achievement_updates(frames:)
}

/// The update of one entry as the client's reader takes it: remove 0 and the entry's whole words.
fn update_of(entry entry: HeldAchievement) -> AchievementUpdate {
  AchievementUpdate(remove: 0, entries: [
    AchievementEntry(
      achievement_id: entry.achievement_id,
      word_a: entry.word_a,
      word_b: entry.word_b,
      completed_filetime: entry.completed_filetime,
    ),
  ])
}

pub fn a_turn_in_request_carries_the_achievement_changes_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.listing(id: 20_001, quests: [10_520, 900_002]),
    achievement_support.listing(id: 20_002, quests: [900_003, 10_520, 900_004]),
    achievement_support.listing(id: 20_003, quests: [900_005, 900_006]),
  ])
  let held = [
    achievement_support.ticked(id: 20_002, word_a: 1),
    achievement_support.ticked(id: 20_003, word_a: 1),
  ]
  let asked = asked(tables:, held:)
  assert asked.changes
    == [
      achievement_support.ticked(id: 20_001, word_a: 1),
      achievement_support.ticked(id: 20_002, word_a: 3),
    ]
    as "the request carries the entries the completed quest ticks, with their whole new words, in ascending id; the row that does not name the quest stays out"
}

pub fn a_saved_turn_in_sets_the_held_list_and_sends_0xaf_after_the_quest_frames_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: listed())
  let before = achievement_support.held(id: 342, word_a: 3, completed: 0)
  let asked = asked(tables:, held: [before])
  assert asked.changes == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "the request carries the tick"
  let #(state, frames) = after(asked:, message: saved(turn_in: asked.turn_in))
  assert state.achievements
    == [before, achievement_support.ticked(id: 20_001, word_a: 1)]
    as "the answer sets the held list: the entry the turn-in ticked joins the others, in ascending id"
  assert updates_of(frames:)
    == [update_of(entry: achievement_support.ticked(id: 20_001, word_a: 1))]
    as "one 0xAF follows, with the changed entry only and remove 0"
  let ids = list.map(frames, fn(frame) { frame.message_id })
  assert list.contains(list.window_by_2(ids), #(
    message_0x035c,
    achievement_update.message_id,
  ))
    as "the 0xAF comes right after the quest-state frame that closes the turn-in's frames"
}

pub fn a_turn_in_not_saved_leaves_the_achievements_unchanged_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: listed())
  let held = [achievement_support.held(id: 342, word_a: 3, completed: 0)]
  let asked = asked(tables:, held:)
  let refused = [
    #("the store did not save it", store.ItemsNotSaved),
    #("the database refused the row", store.SaveRefused(constraint: "c")),
  ]
  list.each(refused, fn(row) {
    let #(why, answer) = row
    let #(state, frames) = after(asked:, message: answered_with(answer:))
    assert state.achievements == held
      as { why <> ": the held list is as it was (the transaction rolled back)" }
    assert updates_of(frames:) == [] as { why <> ": no 0xAF is sent" }
  })
  assert asked.changes == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "the request carried the tick, so the answers above are the ones that leave it unset"
}

pub fn a_server_completed_quest_ticks_like_a_turned_in_one_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed_after(
    changes: [quest_turn_in_support.unreceived_5859()],
    listed: [achievement_support.listing(id: 20_001, quests: [5859, 900_002])],
  )
  let #(entered, rules) =
    driver.a_player_in(tables:, level: 4, quests: [
      quest_turn_in_support.achieved(quest_id: 5859),
    ])
  let before = achievement_support.held(id: 342, word_a: 3, completed: 0)
  let owing =
    State(..entered.character, completing: [5859], achievements: [before])
  let #(waiting, outs) =
    driver.steps(state: owing, rules:, messages: [
      character_message.Completing(facts: facts_support.none()),
    ])
  let #(state, outs) = case outs {
    [character_rule.Draw(count:)] ->
      driver.steps(state: waiting, rules:, messages: [
        character_message.Drawn(entropy: dorian_support.zeros(count:)),
      ])
    _ -> #(waiting, outs)
  }
  let asked = asked_from(state:, rules:, unit: entered.unit.address, outs:)
  assert asked.changes == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "the request carries the tick of the quest the server completed"
  let #(state, frames) = after(asked:, message: saved(turn_in: asked.turn_in))
  assert state.achievements
    == [before, achievement_support.ticked(id: 20_001, word_a: 1)]
    as "the answer sets the held list as a client's turn-in does"
  assert updates_of(frames:)
    == [update_of(entry: achievement_support.ticked(id: 20_001, word_a: 1))]
    as "and sends the 0xAF"
}

pub fn a_turn_in_that_ticks_nothing_sends_no_0xaf_test() -> Nil {
  use <- owned_test.run(60_000)
  let plain = asked(tables: fixture_tables.shared(), held: [])
  assert plain.changes == []
    as "the fixture's rows name no slot for quest 10520"
  let #(_, frames) = after(asked: plain, message: saved(turn_in: plain.turn_in))
  assert list.any(frames, fn(frame) { frame.message_id == message_0x035c })
    as "the turn-in writes its quest frames"
  assert updates_of(frames:) == [] as "but no 0xAF: nothing was ticked"
  use tables <- achievement_support.with_listed(listed: listed())
  let ticking = asked(tables:, held: [])
  let #(_, frames) =
    after(asked: ticking, message: saved(turn_in: ticking.turn_in))
  assert list.length(updates_of(frames:)) == 1
    as "while a turn-in of a quest a type 6 row names sends its 0xAF"
}

pub fn an_answer_for_set_slots_or_complete_entries_builds_no_0xaf_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: listed())
  let rows = [
    #("a slot that is already set", [
      achievement_support.ticked(id: 20_001, word_a: 1),
    ]),
    #("an entry that is already complete", [
      achievement_support.completed(id: 20_001, word_a: 3),
    ]),
  ]
  list.each(rows, fn(row) {
    let #(why, held) = row
    let asked = asked(tables:, held:)
    assert asked.changes == [] as { why <> ": the request carries no change" }
    let #(state, frames) = after(asked:, message: saved(turn_in: asked.turn_in))
    assert state.achievements == held
      as { why <> ": the held list is as it was" }
    assert updates_of(frames:) == []
      as {
        why
        <> ": no 0xAF is built: a second one would raise the toast and add the points again"
      }
  })
  assert asked(tables:, held: []).changes
    == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "with nothing held the same turn-in ticks the slot"
}

pub fn a_turn_in_with_no_answer_in_time_or_a_dead_worker_ends_lost_with_no_0xaf_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: listed())
  let held = [achievement_support.held(id: 342, word_a: 3, completed: 0)]
  let asked = asked(tables:, held:)
  let rows = [
    #(
      "the deadline passed",
      character_ask.NoAnswerInTime,
      "the store gave no answer in time",
    ),
    #(
      "the worker is not running",
      character_ask.NotRunning,
      "the store was not running",
    ),
    #(
      "the worker ended before it answered",
      character_ask.EndedBeforeAnswer,
      "the store ended before it answered",
    ),
  ]
  list.each(rows, fn(row) {
    let #(when, outcome, why) = row
    let #(state, outs) =
      driver.steps(state: asked.state, rules: asked.rules, messages: [
        character_message.Answered(outcome:),
      ])
    assert outs
      == [Ends(level: LogError, text: "the turn-in of quest 10520: " <> why)]
      as {
        when
        <> ": the connection ends with the line, and nothing else is asked or written: no fallback save of the place, no frame"
      }
    assert state.achievements == held
      as { when <> ": the held list is as it was in memory" }
  })
  assert asked.changes == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "the request carried the tick the outcomes above never confirm"
}

pub fn the_gate_reads_the_character_after_the_completion_test() -> Nil {
  use <- owned_test.run(60_000)
  // Prerequisite 6232 is a level below 1; made "a level of at least 2": comparison 4 (at least)
  // against the value 2.
  use tables <- achievement_support.with_listed_after(
    changes: [
      #("Prerequisite", 6232, [
        #("prerequisiteComparisonId0", Integer(4)),
        #("value0", Integer(2)),
      ]),
    ],
    listed: [
      Listed(
        ..achievement_support.listing(id: 20_001, quests: [10_520, 900_002]),
        prerequisite_id: 6232,
      ),
    ],
  )
  let earned_at = fn(level) {
    achievement_earn.earned(
      tables:,
      held: [],
      quest_id: 10_520,
      asker: achievement_support.exile(level:),
      now_unix_ms: achievement_support.now_unix_ms,
    ).changes
  }
  assert earned_at(1) == []
    as "a character of level 1 does not meet a level of at least 2"
  assert earned_at(2) == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "and a character of level 2 does"
  let asked = asked(tables:, held: [])
  assert asked.turn_in.credited.progress.level >= 2
    as "the turn-in of quest 10520 gives experience that raises the level 1 character"
  assert asked.changes == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "the gate reads the level the turn-in reaches, which the character before it would not satisfy"
}
