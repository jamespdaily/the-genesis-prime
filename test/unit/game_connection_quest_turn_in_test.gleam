//// The game connection's quest turn-in (`genesis_prime/character/quest/quest_turn_in`): the client's 0x035D read inside 0x038C with
//// Dorian Walker (Creature2 74812) in reach, and the store's answer. Expected values
//// come from these places.
//// - `opcode.0x35c`: the answer is the quest in 15 bits, the state in 32 and the
////   objective in 32; a turn-in is state 3 (`0x1405fbdc0.state_3`) with objective 0.
//// - `opcode.0x111`, `opcode.0x1ac`, `opcode.0x938`, `opcode.0x919`: an item made, the
////   experience of kind 3, the level the experience makes and the credits the player holds.
//// - The turn-in's time is the connection's clock in Unix seconds: the tests' FILETIME
////   133,900,000,000,000,000 is 13,390,000,000,000 ms after 1601, and 11,644,473,600,000 ms
////   lie between 1601 and 1970, so 1,745,526,400 s after 1970.
//// - The quest rows saved are the next login's: a quest saved Completed is no longer
////   Achieved, so a second turn-in of it is refused and asks nothing (`0x140553030`).
//// - Kept: the one flow of a turn-in through the connection, the bytes the client sends and
////   the frames it reads; the turn-in's decisions are the rows of `character_rows_c3_test`.

import character/ability/limited_action_set_support as limited
import character/quest/quest_turn_in_support
import genesis_prime/data/message/experience_gained.{ExperienceGained}
import genesis_prime/data/message/quest_state.{QuestState}
import genesis_prime/data/table/id.{ClassId}
import genesis_prime/platform/socket/exchange.{AskStore, FromStore} as _
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{
  AccountId, Character, CompletedRow, ForItems, Items, Move, SavePlace,
  TurnInQuest, TurnedIn,
}
import genesis_prime/unit/exchange
import gleam/list
import support/character_tables
import support/connection_rule_support as support
import support/game_connection_support
import support/quest_walker_support
import tools/owned_test

/// The Unix second the tests' connection is at.
const unix_seconds = 1_745_526_400

/// The client's 0x035D for quest `quest_id` and no reward choice.
fn turn_in_of(quest_id quest_id: Int) -> BitArray {
  game_connection_support.world_message(
    message_id: 0x035D,
    body: quest_turn_in_support.body(scene: quest_turn_in_support.scene(
      quest_id:,
    )),
  )
}

/// The store's ask for a turn-in, the pieces a test checks.
fn asked_turn_in(
  taken taken: step.ConnectionStep(exchange.Request),
) -> store.ItemsRequest {
  let assert AskStore(Items(request)) =
    game_connection_support.ask_request(taken)
    as "the accepted turn-in is the store's ask"
  request
}

pub fn turned_in_answer_sends_rewards_then_state_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 10520 gives 1055 experience, which is the level 2 (XpPerLevel 2 starts at 655).
  let state =
    quest_walker_support.in_world_with_walker(
      tables: character_tables.shared(),
      quests: [quest_turn_in_support.achieved(quest_id: 10_520)],
    )
  let #(state, taken) =
    game_connection_support.read(state:, bytes: turn_in_of(quest_id: 10_520))
  let assert TurnInQuest(
    account_id:,
    character_id:,
    save_sequence:,
    experience:,
    level:,
    quests:,
    credits_held:,
    credits_after:,
    placed:,
    ..,
  ) = asked_turn_in(taken:)
    as "a TurnInQuest"
  assert account_id == AccountId(7) && character_id == store.character_id(42)
  assert save_sequence == 1 as "the first save of the connection"
  assert experience == 1055 && level == 2
    as "the override 1055 from 0 is level 2's range"
  assert quests
    == [
      CompletedRow(quest_id: 10_520, at: unix_seconds),
    ]
    as "the log is saved with the quest Completed at the connection's Unix second"
  assert credits_held == 0 && credits_after == 0 && placed == []
    as "quest 10520 has no reward row, and difficulty 6 pays no credits"
  assert support.writes(taken) == []
    as "nothing is written before the store has saved the turn-in"
  let #(_, answered) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromStore(ForItems(TurnedIn(credits: 0, made: [])))),
    )
  assert game_connection_support.written_ids(answered)
    == [0x01AC, 0x0938, 0x093A, 0x035C]
    as "the experience, the level it made and the properties the level moves, then the quest's state last"
  let frames = game_connection_support.written(answered)
  let assert [gained, ..] = frames
  assert experience_gained.decode(gained.body)
    == Ok(ExperienceGained(
      experience: 1055,
      rest_experience_used: 0,
      bonus_experience: 0,
      source_kind: 3,
      source_unit_id: 0,
    ))
    as "opcode.0x1ac: kind 3 for a quest, from no unit"
  let assert Ok(state_frame) = list.last(frames)
  assert quest_state.decode(state_frame.body)
    == Ok(QuestState(quest_id: 10_520, state: 3, objective_id: 0))
    as "opcode.0x35c: the quest in state 3 with objective 0"
  // The turn-in's save is the player's save: a Spellslinger of level 10 that saved the sitting's first
  // bar with Quick Draw at tier 2 (the 0xB1 of the builder) asks the store to save both.
  let spellslinger =
    quest_walker_support.in_world_as(
      tables: character_tables.shared(),
      quests: [quest_turn_in_support.achieved(quest_id: 10_520)],
      character: Character(
        ..game_connection_support.world_character(),
        class_id: ClassId(limited.spellslinger),
        level: 10,
      ),
    )
  let #(spellslinger, _) =
    game_connection_support.feed(
      state: spellslinger,
      event: quest_walker_support.walker_appears(),
    )
  let #(spellslinger, _) =
    game_connection_support.read(
      state: spellslinger,
      bytes: game_connection_support.world_message(
        message_id: 0x00B1,
        body: limited.body_with(
          ids: limited.ids_a,
          set: 0,
          tier_changes: [#(27_638, 2)],
          amp_ids: [220, 221, 222, 259],
        ),
      ),
    )
  let #(asked, taken) =
    game_connection_support.read(
      state: spellslinger,
      bytes: turn_in_of(quest_id: 10_520),
    )
  let assert TurnInQuest(action_sets:, ..) = asked_turn_in(taken:)
    as "a TurnInQuest"
  assert action_sets
    == store.ActionSets(
      slots: limited.rows_of(set: 0, ids: limited.ids_a),
      tiers: [
        store.AbilityTierRow(action_set: 0, spell4_base_id: 27_638, tier: 2),
      ],
      amps: [
        store.AmpRow(action_set: 0, eldan_augmentation_id: 220),
        store.AmpRow(action_set: 0, eldan_augmentation_id: 221),
        store.AmpRow(action_set: 0, eldan_augmentation_id: 222),
        store.AmpRow(action_set: 0, eldan_augmentation_id: 259),
      ],
    )
    as "the ask carries the 12 slot rows of the bar, the tier row and the four AMP rows, the whole list a place save carries"
  // The turn-in neither loses nor erases the picks: the next timer's save carries the same rows.
  let #(answered, _) =
    game_connection_support.answer(
      state: asked,
      taken:,
      outcome: step.Answer(FromStore(ForItems(TurnedIn(credits: 0, made: [])))),
    )
  let #(_, later) =
    game_connection_support.feed(
      state: answered,
      event: step.OwnEvent(step.TimerFired(step.TimerId(2))),
    )
  let assert AskStore(Move(SavePlace(action_sets: later_sets, ..))) =
    game_connection_support.ask_request(later)
    as "the timer asks the store to save the place"
  assert later_sets == action_sets
    as "after the turn-in's answer the next place save carries the same slots, tier and AMP rows"
}
// ---- the server completes a quest no creature receives ----
//
// Quest 1857 (Quest2: flags 0, no Creature2 names it as its receiver) has one objective,
// 1961, a kill of one creature (type 2, count 1), which these tests make the Beast
// (Creature2 73464). It has no reward row, so the rows 4819 and 4821 of quest 5859 (the
// fixed items Item2 81917 and 29661) are moved to it where a test needs items. Quest
// 5859 (flags 0; Creature2 26071 receives it, so `quest_turn_in_support.unreceived_5859`
// clears that) is the quest a log holds Achieved at entry.
