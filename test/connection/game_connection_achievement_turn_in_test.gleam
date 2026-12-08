//// A turn-in on the game connection over the real store: the one transaction saves the quest and
//// the achievement it ticks, the client is told once the store answers, and the next play's list
//// holds the saved row. Expected values come from these places.
//// - `opcode.0xaf`, reader `0x14008c590`: the 0xAF carries the entry whose words changed, with its
////   whole new words (`opcode.0xae`, reader `0x14008c4d0`, gives the entry's layout); the client's
////   list holds only what a 0xAE or a 0xAF told it, so the next play's 0xAE is what a relog shows.
//// - The order is a marked choice of the server: the 0xAF follows the quest-state frame (0x35C) that
////   closes the turn-in's frames.
//// - A write whose answer is not seen may have committed (`character_ask`): the asker ends, no
////   0xAF is written for it, and the next play's 0xAE lists what the commit saved.
//// - Quest 10520 is the one Dorian Walker receives; the type 6 row is the one `achievement_support`
////   adds, naming quest 10520 and a quest no test turns in, so its first slot is ticked.
//// - The connection's own character is not the stored character, so the ask is made the stored
////   character's own (`through_the_store`). The harness cannot hold a reply back in flight: the lost
////   reply is the connection's `NoAnswerInTime`, given after the store has committed, which is the
////   state the asker and the store are in when a reply is lost.

import character/quest/quest_turn_in_support
import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/achievement_entry.{
  type AchievementEntry, AchievementEntry,
}
import genesis_prime/data/message/achievement_update.{AchievementUpdate}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{type HeldAchievement}
import genesis_prime/unit/exchange
import gleam/list
import platform/store/account_store_support.{type Stored}
import support/achievement_support
import support/game_connection_support as connection_support
import support/quest_walker_support
import tools/owned_test

/// The quest-state frame (`opcode.0x35c`) that closes a turn-in's frames.
const message_0x035c = 0x035C

/// The ticked entry the turn-in of quest 10520 saves: slot 0 of achievement 20 001.
fn the_tick() -> HeldAchievement {
  achievement_support.ticked(id: 20_001, word_a: 1)
}

/// The type 6 achievement of the tests: two slots, the quest Dorian's turn-in completes and another.
fn listed() -> List(achievement_support.Listed) {
  [achievement_support.listing(id: 20_001, quests: [10_520, 900_002])]
}

/// The connection of a character who holds quest 10520 Achieved and turns it in at Dorian, with the
/// step that takes the client's 0x035D: it ends in the ask of the store.
fn turned_in(
  tables tables: table_store.Tables,
) -> #(game_connection.State, step.ConnectionStep(exchange.Request)) {
  let state =
    quest_walker_support.in_world_with_walker(tables:, quests: [
      quest_turn_in_support.achieved(quest_id: 10_520),
    ])
  connection_support.read(
    state:,
    bytes: quest_turn_in_support.turn_in_of(quest_id: 10_520),
  )
}

/// The turn-in's ask of the store ticks the type 6 achievement; the one answer of the store saves
/// the quest and the tick together, the connection writes the 0xAF after the quest-state frame,
/// and the next play's 0xAE lists the saved entry, with the words the 0xAF sent.
pub fn a_turn_in_sends_0xaf_and_the_saved_row_is_in_the_next_plays_0xae_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- achievement_support.with_listed(listed: listed())
  let stored = a_stored_character_with_no_credits()
  let #(state, taken) = turned_in(tables:)
  let assert store.Items(store.TurnInQuest(achievements:, ..)) =
    store_support.store_request(request: connection_support.ask_request(taken))
    as "the turn-in asks the store once, for the items"
  assert achievements == [the_tick()]
    as "the ask carries the one tick of the quest's slot"
  assert connection_support.written(taken) == []
    as "nothing is written before the store has answered"
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken:,
      outcome: store_support.stored_answer(stored:, taken:),
    )
  assert list.last(connection_support.written_ids(answered))
    == Ok(achievement_update.message_id)
    as "the 0xAF is the last frame the answer writes"
  assert list.take_while(connection_support.written_ids(answered), fn(id) {
      id != achievement_update.message_id
    })
    |> list.last
    == Ok(message_0x035c)
    as "and the quest-state frame is the one before it"
  assert world_entry_support.achievement_updates(
      frames: connection_support.written(answered),
    )
    == [
      AchievementUpdate(remove: 0, entries: [
        AchievementEntry(
          achievement_id: 20_001,
          word_a: 1,
          word_b: 0,
          completed_filetime: 0,
        ),
      ]),
    ]
    as "the 0xAF holds the entry as saved"
  assert store_support.achievements_found(stored:) == [the_tick()]
    as "the next login's load holds the row the transaction saved"
  assert next_plays_lists(tables:, stored:)
    == [
      AchievementEntry(
        achievement_id: 20_001,
        word_a: 1,
        word_b: 0,
        completed_filetime: 0,
      ),
    ]
    as "the next play's 0xAE lists the same entry"
  account_store_support.stop(stored.store)
}

/// A commit whose answer is lost: the store saved the quest and the tick, the ask ends with no
/// answer in time, the connection writes no 0xAF, and the next play lists the tick.
pub fn a_committed_turn_in_whose_reply_is_lost_shows_in_the_next_plays_0xae_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- achievement_support.with_listed(listed: listed())
  let stored = a_stored_character_with_no_credits()
  let #(state, taken) = turned_in(tables:)
  let assert store.ForItems(store.TurnedIn(..)) =
    store_support.through_the_store(
      stored:,
      request: store_support.store_request(
        request: connection_support.ask_request(taken),
      ),
    )
    as "the store ran the request and committed it"
  let #(_, lost) =
    connection_support.answer(state:, taken:, outcome: step.NoAnswerInTime)
  assert world_entry_support.achievement_updates(
      frames: connection_support.written(lost),
    )
    == []
    as "no 0xAF for a write the connection was not told of"
  assert store_support.achievements_found(stored:) == [the_tick()]
    as "the next login's load holds the tick the lost commit saved"
  assert next_plays_lists(tables:, stored:)
    == [
      AchievementEntry(
        achievement_id: 20_001,
        word_a: 1,
        word_b: 0,
        completed_filetime: 0,
      ),
    ]
    as "and the next play's 0xAE lists it"
  account_store_support.stop(stored.store)
}

/// The entries of the one 0xAE the stored character's next play sends.
fn next_plays_lists(
  tables tables: table_store.Tables,
  stored stored: Stored,
) -> List(AchievementEntry) {
  let #(effects, _) =
    world_entry_support.entry_after_the_stored_load(
      tables:,
      answer: store_support.found(stored:),
    )
  let assert [listing] =
    world_entry_support.achievement_lists(frames: world_entry_support.frames_of(
      effects:,
    ))
    as "the play sends one 0xAE"
  listing.entries
}

/// The stored character the connection's own stands for: it holds no credits, as the connection's
/// character does, since a turn-in saves only while the credits the login holds are the store's.
fn a_stored_character_with_no_credits() -> Stored {
  account_store_support.stored_holding_credits(
    worn: [],
    items: [],
    starting_credits: 0,
  )
}
