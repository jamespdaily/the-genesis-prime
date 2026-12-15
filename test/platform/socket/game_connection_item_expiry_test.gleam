//// The game connection's timer for the moment a held item runs out
//// (`genesis_prime/character/character_rule`, `genesis_prime/shared/item/item_expiry`): one timer,
//// set for the earliest moment of the items held, moved by every change of them, and on its
//// firing the earliest item that is due is deleted as the player's own delete is, with
//// the reason Expired. Expected values come from these places.
//// - `opcode.0x148.expired`: the removal is 0x148 with the reason 26 (Expired), which the client
////   raises as ItemRemoved and shows nothing for; the client itself removes nothing when the
////   time is up (`opcode.0x111.time_left`).
//// - `opcode.0x111.time_left`: the 0x111 of an item carries the milliseconds to its moment,
////   at least 1.
//// - The clock: the tests' connection enters at the system time
////   `game_connection_support.filetime` and at the monotonic time 1000; each step is
////   `after_ms` after that, on both clocks (`item_expiry_support.clock`), so a moment is
////   `item_expiry_support.unix_at(after_ms)`.
//// - The server's own choices, marked as guesses in the rules: a stack keeps the earlier moment
////   of what was put in it; an item bought back keeps the moment it had when it was sold (the
////   countdown does not stop on the buyback list); a refused removal tries again after
////   `place_save.save_period_ms`.
//// - Kept here: what the host does with the timer (the entry, the leave, the wait to claim) and
////   a worn item's expiry through the unit; the timer's decisions are the rows of
////   `character_rows_c3_test`.

import genesis_prime/data/message/item_removed
import genesis_prime/map/message as map_message
import genesis_prime/platform/account_session.{Claimed}
import genesis_prime/platform/socket/exchange.{
  AskStore, FromGame, FromSessions, FromStore,
} as _
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type ConnectionStep, type Outcome}
import genesis_prime/platform/store/store.{type HeldItem, ForItems, ItemsSaved}
import support/game_connection_support

import character/world_entry_support
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/unit/exchange.{type Request, FromMap}
import gleam/list
import gleam/option.{Some}
import shared/item/item_expiry_support
import tools/owned_test

fn saved() -> Outcome(exchange.Answer) {
  step.Answer(FromStore(ForItems(ItemsSaved)))
}

/// The guid and reason of each 0x148 the step wrote.
fn removed_in(taken taken: ConnectionStep(Request)) -> List(#(Int, Int)) {
  list.filter_map(game_connection_support.written(taken:), fn(frame: Frame) {
    case frame.message_id == item_removed.message_id {
      True -> {
        let assert Ok(removed) = item_removed.decode(frame.body)
          as "the 0x148 decodes"
        Ok(#(removed.item_guid, removed.reason))
      }
      False -> Error(Nil)
    }
  })
}

/// The tables with the stackable and the single row running out after an hour, for the
/// scenes that make timed items.
fn with_timed_rows(body: fn(table_store.Tables) -> a) -> a {
  item_expiry_support.tables_with(
    lifetimes: [
      #(item_expiry_support.single, 60),
      #(item_expiry_support.stackable, 1),
    ],
    body:,
  )
}

/// Three items in the inventory: g101 runs out at 60,000 ms, g102 at 30,000 ms and g103 never.
fn three_items() -> List(HeldItem) {
  [
    item_expiry_support.single_in_slot(
      guid: 101,
      bag_index: 0,
      expires_at_unix_ms: item_expiry_support.unix_at(60_000),
    ),
    item_expiry_support.single_in_slot(
      guid: 102,
      bag_index: 1,
      expires_at_unix_ms: item_expiry_support.unix_at(30_000),
    ),
    item_expiry_support.lasting(guid: 103, bag_index: 2),
  ]
}

/// Kept: the entry's start of the timer is the host's; the timer's moves with
/// each change of the items are the rows of `character_rows_c3_test`.
pub fn the_entry_starts_the_timer_for_the_earliest_moment_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_timed_rows
  let #(_, entry) =
    item_expiry_support.entered_holding(tables:, items: three_items())
  assert item_expiry_support.timers(taken: entry) == [#("start", 30_000)]
    as "the entry starts the timer for the earliest moment, g102's, 30,000 ms away"
}

/// Kept: cancelling the item expiry timer with the other stay timers is the host's carrying out of the character's CancelsStayTimers.
pub fn leaving_cancels_the_timer_and_saves_no_item_time_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_timed_rows
  // The moment is saved with the item (the store's statements write it), so the place's save
  // carries no item time; the camp's save is the place's, and leaving cancels the timer.
  let #(entered, _) =
    item_expiry_support.entered_holding(tables:, items: three_items())
  let #(state, started) =
    item_expiry_support.read_at(
      state: entered,
      bytes: game_connection_support.camp_request_message(True),
      after_ms: 1000,
    )
  let #(state, saving) =
    item_expiry_support.read_at(
      state:,
      bytes: game_connection_support.camp_finished_message(),
      after_ms: 13_000,
    )
  let assert AskStore(store.Move(store.SavePlace(..))) =
    game_connection_support.ask_request(saving)
    as "the camp's end asks the store to save the place"
  let #(left_state, left) =
    item_expiry_support.answered_at(
      state:,
      taken: saving,
      outcome: game_connection_support.place_saved(),
      after_ms: 13_000,
    )
  let #(_, camped_out) =
    item_expiry_support.answered_at(
      state: left_state,
      taken: left,
      outcome: step.Answer(FromGame(FromMap(map_message.Left))),
      after_ms: 13_000,
    )
  assert list.contains(
    list.flatten([
      item_expiry_support.timers(taken: started),
      item_expiry_support.timers(taken: saving),
      item_expiry_support.timers(taken: left),
      item_expiry_support.timers(taken: camped_out),
    ]),
    #("cancel", 0),
  )
    as "leaving the world cancels the item expiry timer with the others"
}

/// Kept: the wait to claim and the claim are the host's moves of the timer.
pub fn the_timer_is_cancelled_while_the_connection_waits_to_claim_and_started_again_when_claimed_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_timed_rows
  let #(entered, _) =
    item_expiry_support.entered_holding(tables:, items: three_items())
  // Sessions ends at 4,000 ms after the entry (watch 1 is the rule's watch on it): the wait to
  // claim cancels the timer, and the shell drops a firing already waiting.
  let #(waiting, taken) =
    item_expiry_support.at(
      state: entered,
      after_ms: 4000,
      event: step.WatchEnded(step.WatchId(1), step.Crashed),
    )
  assert item_expiry_support.timers(taken:) == [#("cancel", 0)]
    as "the wait to claim cancels the item expiry timer"
  let #(claiming, claim) =
    item_expiry_support.fired_at(
      state: waiting,
      timer: step.TimerId(1),
      after_ms: 4100,
    )
  // Claimed 4,200 ms in: g102 runs out at 30,000 ms, so 25,800 ms are left.
  let claimed = fn(after_ms) {
    item_expiry_support.answered_at(
      state: claiming,
      taken: claim,
      outcome: step.Answer(FromSessions(Claimed)),
      after_ms:,
    )
  }
  let #(_, taken) = claimed(4200)
  assert item_expiry_support.timers(taken:) == [#("start", 25_800)]
    as "the claim starts the timer again for the earliest moment"
  // Claimed after the moment passed during the wait: the timer starts at once.
  let #(back, taken) = claimed(40_000)
  assert item_expiry_support.timers(taken:) == [#("start", 0)]
    as "a moment that passed during the wait is due at once"
  let #(_, firing) =
    item_expiry_support.fired_at(
      state: back,
      timer: item_expiry_support.timer,
      after_ms: 40_000,
    )
  assert item_expiry_support.deleted_by(taken: firing).item_guid == 102
    as "the item is removed as soon as the connection is back in the world"
}

/// The boots the tests' character wears, at worn slot 4.
fn boots() -> HeldItem {
  let assert Ok(item) =
    list.find(novice_items(), fn(item) {
      item.location == 0 && item.bag_index == 4
    })
    as "the Engineer's set has boots in worn slot 4"
  item
}

fn novice_items() -> List(HeldItem) {
  world_entry_support.novice_items(
    character: game_connection_support.world_character(),
  )
}

/// Kept: the look and the properties a worn item's expiry writes after its 0x148 are the unit's, and
/// no unit rule test pins them yet; the delete of any other held item is a row of
/// `character_rows_c3_test`.
pub fn a_worn_timed_item_that_expires_leaves_as_a_delete_does_test() -> Nil {
  use <- owned_test.run(60_000)
  // The boots worn in slot 4 run out at 30,000 ms (the 37 timed rows of the client have no worn
  // slot, and the moment is on the item, not the row).
  let worn =
    store.HeldItem(
      ..boots(),
      words: store.ItemWords(
        ..boots().words,
        expires_at_unix_ms: Some(item_expiry_support.unix_at(30_000)),
      ),
    )
  let in_the_set =
    list.map(novice_items(), fn(item) {
      case item.item_guid == worn.item_guid {
        True -> worn
        False -> item
      }
    })
  let state =
    game_connection_support.entered_with_items_and_quests(
      items: in_the_set,
      quests: [],
    )
  let #(state, firing) =
    item_expiry_support.fired_at(
      state:,
      timer: item_expiry_support.timer,
      after_ms: 30_000,
    )
  assert item_expiry_support.deleted_by(taken: firing) == worn
    as "the whole item is asked of the store as a delete"
  let #(_, answered) =
    item_expiry_support.answered_at(
      state:,
      taken: firing,
      outcome: saved(),
      after_ms: 30_000,
    )
  assert list.take(game_connection_support.written_ids(answered), 3)
    == [0x0148, 0x0933, 0x093A]
    as "the delete's 0x148, then the look, then the properties: the gear is worked out again as a delete does"
  assert removed_in(taken: answered) == [#(worn.item_guid, 26)]
    as "the 0x148 carries the reason 26, Expired"
}
