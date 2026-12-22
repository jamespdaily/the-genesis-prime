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
import character/world_entry_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/experience_gained.{ExperienceGained}
import genesis_prime/data/message/player_character_state
import genesis_prime/data/message/quest_state.{QuestState}
import genesis_prime/data/message/reputation.{Reputation}
import genesis_prime/data/message/reputation_list.{ReputationList}
import genesis_prime/data/table/id.{ClassId, WorldLocation2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world_location2
import genesis_prime/platform/socket/exchange.{AskStore, FromStore} as connection_exchange
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{
  AccountId, Character, CompletedRow, ForItems, Items, ItemsNotSaved, Move,
  SavePlace, TurnInQuest, TurnedIn,
}
import genesis_prime/unit/exchange
import gleam/float
import gleam/list
import gleam/option.{None, Some}
import support/character_tables
import support/collect_placement_support as collect
import support/connection_rule_support as support
import support/game_connection_support
import support/message_support
import support/place_support
import support/quest_walker_support
import tools/owned_test

/// The Unix second the tests' connection is at.
const unix_seconds = 1_745_526_400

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
    game_connection_support.read(
      state:,
      bytes: quest_turn_in_support.turn_in_of(quest_id: 10_520),
    )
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
      outcome: step.Answer(
        FromStore(
          ForItems(TurnedIn(credits: 0, made: [], account_currencies: [])),
        ),
      ),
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
      bytes: quest_turn_in_support.turn_in_of(quest_id: 10_520),
    )
  let assert TurnInQuest(action_sets:, ..) = asked_turn_in(taken:)
    as "a TurnInQuest"
  assert action_sets
    == store.ActionSets(
      active: 0,
      opened_sets: [],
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
      outcome: step.Answer(
        FromStore(
          ForItems(TurnedIn(credits: 0, made: [], account_currencies: [])),
        ),
      ),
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

// ---- a turn-in that gives reputation ----
//
// Quest 1808 (Quest2Reward 3075: type 2, faction 260, amount 200) is made one Dorian Walker
// receives. A float is kept as its bits: 250.5 is 0x437A8000 (250.0 is 0x437A0000 and .5 adds
// 0x8000) and 200.0 is 0x43480000.

/// The connection of a character with the standing 50.5 with faction 260, quest 1808 Achieved and
/// Dorian Walker in reach, with the tables that have him receive it.
fn in_world_with_standing(
  tables tables: table_store.Tables,
) -> game_connection.State {
  quest_walker_support.in_world_with_walker_holding_standings(
    tables:,
    quests: [quest_turn_in_support.achieved(quest_id: 1808)],
    reputations: [store.HeldReputation(faction2_id: 260, value: 50.5)],
  )
}

pub fn turn_in_with_reputation_sends_0x1a5_and_relogin_lists_the_sum_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.receiving(1808),
  ])
  let state = in_world_with_standing(tables:)
  let #(state, taken) =
    game_connection_support.read(
      state:,
      bytes: quest_turn_in_support.turn_in_of(quest_id: 1808),
    )
  let assert TurnInQuest(reputations:, ..) = asked_turn_in(taken:)
    as "a TurnInQuest"
  assert reputations == [store.HeldReputation(faction2_id: 260, value: 250.5)]
    as "the standing the store is asked to save is the saved 50.5 and the 200 of the row"
  let #(_, answered) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromStore(
          ForItems(TurnedIn(credits: 1, made: [], account_currencies: [])),
        ),
      ),
    )
  let ids = game_connection_support.written_ids(answered)
  let assert [change] =
    list.filter(game_connection_support.written(answered), fn(frame) {
      frame.message_id == 0x01A5
    })
    as "one 0x1A5 for the one faction"
  assert change.body == message_support.packed([#(14, 260), #(32, 0x43480000)])
    as "opcode.0x1a5, reader 0x14008d430: the faction in 14 bits, then the float 200.0, from the lowest bit up"
  assert list.last(ids) == Ok(0x035C) as "opcode.0x35c is last"
  assert list.take_while(ids, fn(id) { id != 0x035C })
    |> list.contains(0x01A5)
    as "the change comes before the quest's state"
  // The next login finds what the turn-in asked the store to save.
  let #(joining, asked) =
    game_connection_support.joining_holding_currencies(
      in_character_select: game_connection_support.in_select(),
      character: game_connection_support.world_character(),
      saved_health: None,
      saved_experience: None,
      quests: [],
      items: world_entry_support.novice_items(
        character: game_connection_support.world_character(),
      ),
      currencies: [],
      action_sets: game_connection_support.no_action_sets(),
      reputations:,
    )
  let #(_, entered) =
    game_connection_support.answer(
      state: joining,
      taken: asked,
      outcome: step.Answer(
        connection_exchange.FromGame(
          exchange.FromMap(game_connection_support.map_answer(asked)),
        ),
      ),
    )
  let assert [character_state] =
    list.filter(game_connection_support.written(entered), fn(frame) {
      frame.message_id == 0x025E
    })
    as "the relogin's entry writes one 0x25E"
  let assert Ok(state_message) =
    player_character_state.decode(character_state.body)
    as "0x25E decodes"
  assert state_message.reputations
    == ReputationList(unread_1: 0, reputations: [
      Reputation(faction_id: 260, value: 0x437A8000),
    ])
    as "opcode.0x25e: the relogin lists the sum, 50.5 + 200 = 250.5"
}

pub fn a_refused_save_sends_no_change_and_keeps_the_quest_achieved_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.receiving(1808),
  ])
  list.each(
    [ItemsNotSaved, store.SaveRefused(constraint: "a_constraint")],
    fn(refusal) {
      let state = in_world_with_standing(tables:)
      let #(state, taken) =
        game_connection_support.read(
          state:,
          bytes: quest_turn_in_support.turn_in_of(quest_id: 1808),
        )
      let assert TurnInQuest(reputations: first, quests: first_quests, ..) =
        asked_turn_in(taken:)
        as "a TurnInQuest"
      assert first == [store.HeldReputation(faction2_id: 260, value: 250.5)]
        as "the turn-in asks for the new total"
      let #(state, answered) =
        game_connection_support.answer(
          state:,
          taken:,
          outcome: step.Answer(FromStore(ForItems(refusal))),
        )
      assert game_connection_support.written_ids(answered) == []
        as "a refused save sends no 0x1A5 and no 0x35C"
      let #(_, taken_again) =
        game_connection_support.read(
          state:,
          bytes: quest_turn_in_support.turn_in_of(quest_id: 1808),
        )
      let assert TurnInQuest(reputations: again, quests: again_quests, ..) =
        asked_turn_in(taken: taken_again)
        as "the quest is still Achieved, so the same turn-in is taken again"
      assert again == first
        as "the standing was not changed, so the ask is from the same 50.5"
      assert again_quests == first_quests
    },
  )
}

pub fn a_hand_in_at_a_newly_stood_receiver_completes_the_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 5860 is received by Creature2 26071 alone and gives no reward choice, and its circle
  // (WorldLocation2 19614) is in World 1387, where the server stands the creature once a stored
  // row holds the world. WorldLocation2 19369, 0.016 m from 19614's centre and of radius 1 m
  // too, comes first, so the creature stands at 19369's centre, inside 19614. The client's
  // turn-in (`opcode.0x35d`, the one `quest_turn_in` reads) names a creature's reach and its
  // Creature2 row and has no check against the circle, so a player 1.0 from the stood creature's
  // edge, with the quest Achieved, completes it.
  let tables = character_tables.content_tables()
  let placed = collect.placed_in(tables:, worlds: [3460, 1387])
  let assert Ok(stands_for) =
    world_location2.get(tables:, id: WorldLocation2Id(19_369))
    as "the fixture holds the circle the creature stands at"
  let assert Ok(named) =
    world_location2.get(tables:, id: WorldLocation2Id(19_614))
    as "the fixture holds the circle Quest2 5860 names"
  let assert [stand] =
    list.filter(placed.stand_rows, fn(row) {
      row.creature_id == 26_071
      && row.world_id == 1387
      && float.absolute_value(row.x -. stands_for.position0) <. 0.001
      && float.absolute_value(row.z -. stands_for.position2) <. 0.001
    })
    as "the receiver stands once at the centre of circle 19369 in World 1387"
  let across = stand.x -. named.position0
  let down = stand.z -. named.position2
  assert across *. across +. down *. down <=. named.radius *. named.radius
    as "the stand is inside the circle the quest names"
  let standing_at = fn(gap: Float) {
    place_support.at(
      world_id: 1387,
      world_zone_id: stand.area_id,
      x: stand.x,
      y: stand.y,
      z: stand.z +. gap,
    )
  }
  // The gap between the two edges is 1.0: the player's hit radius 1.2 and the creature's 1.1
  // lie in between, as `quest_walker_support.creature` has it.
  let player =
    Character(
      ..game_connection_support.world_character(),
      place: Some(standing_at(3.3)),
    )
  let state =
    quest_walker_support.in_world_as(
      tables:,
      quests: [quest_turn_in_support.achieved(quest_id: 5860)],
      character: player,
    )
  let state =
    game_connection_support.feed(
      state:,
      event: quest_walker_support.creature_appears_at(
        creature_id: 26_071,
        place: standing_at(0.0),
      ),
    ).0
  let #(_, taken) =
    game_connection_support.read(
      state:,
      bytes: quest_turn_in_support.turn_in_of(quest_id: 5860),
    )
  let assert TurnInQuest(quests:, ..) = asked_turn_in(taken:)
    as "the hand-in at the stood receiver is accepted and the store is asked"
  assert list.contains(quests, CompletedRow(quest_id: 5860, at: unix_seconds))
    as "the log is saved with quest 5860 Completed"
}
