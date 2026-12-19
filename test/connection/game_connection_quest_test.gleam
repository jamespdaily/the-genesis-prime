//// The game connection's quest accept (`genesis_prime/character/quest/quest`): the client's 0x035B read inside 0x038C with the player
//// in the world. Expected values come from these places.
//// - `opcode.0x35b` and `opcode.0x35c`: the dialog's accept is location 300, bag index
////   0xFFFFFFFF and the quest in 15 bits (0x2c ff ff ff ff then 1872 << 41, as the
////   message test works it by hand); the answer is the quest in 15 bits, the state 1
////   in 32 and the objective 0 in 32, so quest 1872 is 0x0750 and state 1 sets bit 15:
////   50 87 then eight zero bytes.
//// - Quest 1872 is a communicator quest (Quest2 flags 0x404, the fixture's row) with no
////   other condition for a level 1 player, so a log that holds it mentioned (state 5)
////   lets the dialog's accept take it without a giver in reach (`CanAcceptQuest`
////   `0x140552550`, check 11).
//// - Quest 10510 "Learning to Shop" (Quest2 flags 0x0C, level 3) has one objective,
////   QuestObjective 21267, a purchase in the In-Game Store: scripted (type 5), which the
////   client never completes (`QuestObjective.type.5`), and held by the server. Its
////   Prerequisite 43306 holds type 288, whose set the client fills only from 0x018A and
////   0x018B (`opcode.0x18a`, `opcode.0x18b`), and type 109, which refuses Worlds 1537, 1634
////   and 3460.
//// - `0x1405a7c90` and `0x1404895e0`: a quest with a repeat period joins its group and the
////   group offers some of its quests, drawn from the reset time the client holds
////   (0x035F, then 0x0362). The tests' tables hold PeriodicQuestGroup 34 (set 24 of category 22,
////   which offer all their groups) with the communicator quests 1872 and 3886 (level 1, both
////   daily, weight 1) and offer 1 of them, so one is outside the offers. The draw seeds with
////   the group's id 34 plus the count 1 plus the reset time and takes the first of the two
////   quests by weight: the reset 1745488800 (Thursday 2025-04-24 10:00 UTC, the entry's) offers
////   3886, the next daily reset 1745575200 offers 1872 (worked with an independent
////   transcription of the generator, for the seeds 1745488835 and 1745575235).
//// - The saved rows are the log's: 0x35f's entry for an accepted quest is tracked with
////   no objective done (`opcode.0x35f`, flag word 2 on a new entry), so the next save
////   writes the quest in state 1, not completed, with that entry.

import genesis_prime/connection/state.{Settings}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/quest_accept.{QuestAccept}
import genesis_prime/data/message/quest_log as quest_log_message
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/quest_periodic_reset.{QuestPeriodicReset}
import genesis_prime/data/message/quest_state.{QuestState}
import genesis_prime/data/table/loader/store as store_tables
import genesis_prime/platform/socket/exchange.{AskStore} as _
import genesis_prime/platform/step/step.{
  type ConnectionStep, OwnEvent, TimerFired, TimerId,
}
import genesis_prime/platform/store/store.{Character, Move, SavePlace}
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/fixture_tables
import support/game_connection_support
import support/planted_table.{Integer}
import support/quest_support
import tools/owned_test
import unit/cast/cast_support

/// 0x035B of the dialog's place and quest 1872.
const accept_1872 = <<0x2c, 0xff, 0xff, 0xff, 0xff, 0xa1, 0x0e>>

/// 0x035C of quest 1872, state 1, objective 0.
const answer_1872 = <<0x50, 0x87, 0, 0, 0, 0, 0, 0, 0, 0>>

pub fn accepting_a_quest_answers_and_saves_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    game_connection_support.entered_with_quests(quests: [
      quest_support.known(1872, 5),
    ])
  let #(state, taken) =
    game_connection_support.read(
      state:,
      bytes: game_connection_support.world_message(
        message_id: 0x035B,
        body: accept_1872,
      ),
    )
  let answers =
    game_connection_support.written(taken:)
    |> list.filter(fn(frame) { frame.message_id == quest_state.message_id })
  assert list.map(answers, fn(frame) { frame.body }) == [answer_1872]
    as "opcode.0x35c: the accepted quest 1872 is answered once, in state 1 with objective 0"
  // The same request again: the quest is held (check 2), so nothing is sent.
  let #(state, taken) =
    game_connection_support.read(
      state:,
      bytes: game_connection_support.world_message(
        message_id: 0x035B,
        body: accept_1872,
      ),
    )
  assert game_connection_support.written(taken:) == []
    as "CanAcceptQuest 0x140552550 check 2: a quest already held is declined, and the connection goes on"
  // The save timer's next save carries the log.
  let #(_, taken) =
    game_connection_support.feed(state, OwnEvent(TimerFired(TimerId(2))))
  let assert AskStore(Move(SavePlace(quests:, ..))) =
    game_connection_support.ask_request(taken)
    as "the save timer asks the store to save the place and the log"
  let assert [row] = quests as "the log holds the one quest, now accepted"
  assert row.quest_id == 1872
    && quest_support.state_of(row) == 1
    && quest_support.completed_at_of(row) == None
    as "the accepted quest is saved in state 1, not completed"
  let assert Some(active) = quest_support.active_of(row)
    as "state 1 is in the client's active list"
  assert active.tracked
    && active.done_mask == 0
    && list.all(active.progress, fn(value) { value == 0 })
    as "opcode.0x35f: a new entry is tracked with no objective done and no progress"
}

/// The tests' tables with the communicator quests 1872 and 3886 made daily members of group
/// 34, which offers 1 of its quests; 9578, the group's own quest, is left out by its weight.
/// 3886 is made a quest for either faction (`questPlayerFactionEnum` 2), as the tests' character
/// would else be refused it by check 14.
fn offering_one_of_two(body body: fn(store_tables.Tables) -> Nil) -> Nil {
  fixture_tables.changes(
    edits: [
      #("Quest2", 1872, [
        #("periodicQuestGroupId", Integer(34)),
        #("questRepeatPeriodEnum", Integer(1)),
      ]),
      #("Quest2", 3886, [
        #("periodicQuestGroupId", Integer(34)),
        #("periodicQuestWeight", Integer(1)),
        #("questRepeatPeriodEnum", Integer(1)),
        #("questPlayerFactionEnum", Integer(2)),
      ]),
      #("Quest2", 9578, [#("periodicQuestWeight", Integer(0))]),
      #("PeriodicQuestGroup", 34, [
        #("periodicQuestsOffered", Integer(1)),
        #("maxPeriodicQuestsAllowed", Integer(2)),
      ]),
    ],
    body:,
  )
}

/// The quests the step answers with 0x035C, in order.
fn answered(taken taken: ConnectionStep(Request)) -> List(Int) {
  game_connection_support.written(taken:)
  |> list.filter(fn(frame) { frame.message_id == quest_state.message_id })
  |> list.map(fn(frame) {
    let assert Ok(answer) = quest_state.decode(frame.body) as "0x35c decodes"
    assert answer.state == 1 as "an accepted quest is answered in state 1"
    answer.quest_id
  })
}

pub fn an_accept_0x35b_for_a_periodic_quest_outside_its_offers_is_declined_and_one_inside_is_answered_by_0x35c_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- offering_one_of_two
  let #(state, _) =
    game_connection_support.entered_with_quests_on(tables:, quests: [
      quest_support.known(1872, 5),
      quest_support.known(3886, 5),
    ])
  let #(state, taken) =
    game_connection_support.read(state:, bytes: accept_message(1872))
  assert game_connection_support.written(taken:) == []
    as "CanAcceptQuest 0x140552e30 check 16: the group offers 3886 at the entry's reset, so 1872 is declined and the connection goes on"
  let #(_, taken) =
    game_connection_support.read(state:, bytes: accept_message(3886))
  assert answered(taken:) == [3886]
    as "opcode.0x35c: the quest the group offers is accepted and answered"
}

/// A FILETIME of 2025-04-25 10:00:00 UTC, the Friday daily reset.
const friday_10 = 133_900_488_000_000_000

pub fn a_reset_sent_in_0x362_changes_what_the_next_accept_of_a_periodic_quest_answers_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- offering_one_of_two
  let #(state, _) =
    game_connection_support.entered_with_quests_on(tables:, quests: [
      quest_support.known(1872, 5),
      quest_support.known(3886, 5),
    ])
  let #(state, taken) =
    game_connection_support.read(state:, bytes: accept_message(1872))
  assert answered(taken:) == []
    as "before the reset the group offers 3886, so 1872 is declined"
  // The daily reset passes while the player is in the world: 0x0362 tells the client, and
  // the group's offers are drawn again from the new reset time.
  let #(state, taken) =
    game_connection_support.feed_at(
      state:,
      filetime: friday_10,
      event: OwnEvent(TimerFired(TimerId(10))),
    )
  let assert [reset] =
    game_connection_support.written(taken:)
    |> list.filter(fn(frame) {
      frame.message_id == quest_periodic_reset.message_id
    })
    as "the reset sends 0x362 once"
  assert quest_periodic_reset.decode(reset.body)
    == Ok(QuestPeriodicReset(reset_time: 1_745_575_200, periods: 1))
    as "opcode.0x362: the daily reset of Friday 2025-04-25 10:00 UTC"
  let #(state, taken) =
    game_connection_support.read(state:, bytes: accept_message(3886))
  assert answered(taken:) == []
    as "after the reset the group offers 1872, so 3886 is declined"
  let #(_, taken) =
    game_connection_support.read(state:, bytes: accept_message(1872))
  assert answered(taken:) == [1872]
    as "the quest the new reset offers is accepted and answered"
}

/// 0x035B of the dialog's place (location 300, bag index 0xFFFFFFFF) for this quest.
fn accept_message(quest_id quest_id: Int) -> BitArray {
  let assert Ok(body) =
    quest_accept.encode(QuestAccept(
      item: ItemPlace(location: 300, bag_index: 0xFFFFFFFF),
      quest_id:,
    ))
    as "the request fits its fields"
  game_connection_support.world_message(message_id: 0x035B, body:)
}

// Kept: a store round trip, the save and then the login of the quest row.
pub fn accepting_learning_to_shop_leaves_its_store_purchase_open_across_the_save_and_the_login_test() -> Nil {
  use <- owned_test.run(30_000)
  // Quest2 10510 (flags 0x0C, level 3, either faction) names Prerequisite 43306: title 400
  // not owned (type 288, comparison 2) and a world other than 1537, 1634 and 3460 (41782).
  // The tests' character stands in World 3460, so its third world is changed to 1000 here;
  // the real row's worlds are tested at the end and in `quest_accept_test`.
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 41_782, with: [
    #("objectId2", Integer(1000)),
  ])
  let character =
    Character(..game_connection_support.world_character(), level: 3)
  let mentioned = [quest_support.known(10_510, 5)]
  let holding_it = fn(held) {
    Settings(
      ..game_connection_support.settings(),
      tables:,
      held_objectives: set.from_list(held),
    )
  }
  let accept = fn(state) {
    game_connection_support.read(
      state:,
      bytes: accept_message(quest_id: 10_510),
    )
  }
  let #(state, entry) =
    game_connection_support.entered_under(
      settings: holding_it([21_267]),
      character:,
      quests: mentioned,
    )
  let #(state, taken) = accept(state)
  let answers = game_connection_support.written(taken:)
  assert game_connection_support.decoded(
      answers,
      quest_state.message_id,
      quest_state.decode,
    )
    == [QuestState(quest_id: 10_510, state: 1, objective_id: 0)]
    as "opcode.0x35c: the accepted quest is answered once, in state 1 with objective 0, and no state 2 follows"
  assert !list.contains(
    cast_support.ids(frames: answers),
    quest_objective_progress.message_id,
  )
    as "opcode.0x361: nothing is counted for the held store purchase"
  // The save timer's next save carries the log.
  let #(_, saving) =
    game_connection_support.feed(state, OwnEvent(TimerFired(TimerId(2))))
  let assert AskStore(Move(SavePlace(quests: saved, ..))) =
    game_connection_support.ask_request(saving)
    as "the save timer asks the store to save the place and the log"
  let assert [row] = saved as "the log holds the one quest"
  assert row.quest_id == 10_510
    && quest_support.state_of(row) == 1
    && quest_support.completed_at_of(row) == None
    as "the quest is saved in state 1, not completed"
  let assert Some(active) = quest_support.active_of(row)
    as "state 1 is in the client's active list"
  assert active.done_mask == 0 && active.progress == [0]
    as "opcode.0x35f: the store purchase is not done"
  // A new connection entered from the saved row.
  let #(_, login) =
    game_connection_support.entered_under(
      settings: holding_it([21_267]),
      character:,
      quests: saved,
    )
  let login_frames = game_connection_support.written(taken: login)
  let assert [log] =
    game_connection_support.decoded(
      login_frames,
      quest_log_message.message_id,
      quest_log_message.decode,
    )
    as "a login writes 0x35F"
  let assert [shopping] =
    list.filter(log.active, fn(active) { active.quest_id == 10_510 })
    as "the log holds Learning to Shop"
  assert shopping.state == 1 && shopping.progress == [0]
    as "opcode.0x35f: still accepted, with no progress"
  assert list.filter(cast_support.ids(frames: login_frames), fn(id) {
      id == quest_objective_progress.message_id || id == quest_state.message_id
    })
    == []
    as "the login's settle leaves a held objective open: no 0x361 and no 0x35c"
  // The same accept with no hold: the stand-in completes it, so the hold is what keeps
  // the quest open above.
  let #(state, _) =
    game_connection_support.entered_under(
      settings: holding_it([]),
      character:,
      quests: mentioned,
    )
  let #(_, completing) = accept(state)
  let completing_frames = game_connection_support.written(taken: completing)
  assert list.filter(cast_support.ids(frames: completing_frames), fn(id) {
      id == quest_objective_progress.message_id || id == quest_state.message_id
    })
    == [
      quest_state.message_id,
      quest_objective_progress.message_id,
      quest_state.message_id,
    ]
    as "with no hold: 0x35c state 1, 0x361 for the objective, then 0x35c state 2"
  // The client's title set is filled only by 0x018A and 0x018B, so with neither sent it
  // is empty and type 288 reads 'no title owned'. A step that starts sending them must
  // give the condition its real set.
  let everything =
    list.flatten([
      cast_support.ids(frames: game_connection_support.written(taken: entry)),
      cast_support.ids(frames: answers),
      cast_support.ids(frames: login_frames),
      cast_support.ids(frames: completing_frames),
    ])
  assert !list.contains(everything, 0x018A)
    && !list.contains(everything, 0x018B)
    as "opcode.0x18a and opcode.0x18b: the server sends no owned title"
  // The real row: World 3460 is refused by Prerequisite 41782, as the client's own check
  // refuses it, and a request the client would not send is left unanswered.
  let #(state, _) =
    game_connection_support.entered_under(
      settings: game_connection_support.settings(),
      character:,
      quests: mentioned,
    )
  let #(_, refused) = accept(state)
  assert game_connection_support.written(taken: refused) == []
    as "Prerequisite 41782 names World 3460: the quest is refused there and nothing is sent"
}
