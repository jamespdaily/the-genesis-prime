//// What the sitting bot's rule for the equip check (`bots/sitting_bot/equip_checks`) says of a
//// worn Novice piece moved to an empty bag slot and back. The client sends one move at a time
//// and refuses another for 10 s, so the rule sends the next move only after the last one is
//// settled. A move to an empty slot is answered by 0x0569 (`opcode.0x569`); the piece's look
//// follows in 0x0933 (`opcode.0x933`) and its stats in 0x093A (`opcode.0x93a`). The bag index
//// of each piece is the lowest set bit of its ItemSlot row's `equippedSlotFlags` (the
//// fixture's ItemSlot table), and the 0x0933 slot is its ItemSlot id. The stat ids a piece
//// moves are the ones the server sends for it (`genesis_prime/unit/player/copy`,
//// `shared/item/worn_visual`). The wait for a reply (5 s) is this tooling's marked guess, and
//// the sentences are its own wording.

import bots/sitting_bot/cast_checks.{Fail, NotSeen, Pass}
import bots/sitting_bot/equip_checks.{type Outcome, type State, Move, Piece}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/table/id.{ItemSlotId}
import genesis_prime/data/table/item_slot
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/fixture_tables
import support/loadout_support
import tools/owned_test

/// The bot's own unit, and a unit that is not.
const bot_unit = 1

const other_unit = 99

/// The time on the bot's clock at which a move is sent, and the times of the replies to it.
const sent_ms = 1000

const answered_ms = 1100

const stats_ms = 1200

const look_ms = 1300

/// A time long after every window.
const later_ms = 1_000_000_000

/// The seven pieces of a Novice set as the client's tables and the server's own copy give
/// them: the name, the bag index (lowest set bit of the ItemSlot row's flags), the ItemSlot id
/// that is the 0x0933 slot, whether that slot is drawn, and the UnitProperty2 ids of the
/// 0x093A, any one of which counts.
fn table() -> List(equip_checks.Piece) {
  [
    Piece("chest", 0, 1, True, [7, 35, 42]),
    Piece("legs", 1, 2, True, [7, 35, 42]),
    Piece("shoulder", 3, 4, True, [7, 35, 42]),
    Piece("feet", 4, 5, True, [7, 35, 42]),
    Piece("hands", 5, 6, True, [7, 35, 42]),
    Piece("shield", 15, 43, False, [41, 175, 176, 178]),
    Piece("weapon", 16, 20, True, [35, 36]),
  ]
}

fn named(name: String) -> equip_checks.Piece {
  let assert Ok(piece) = list.find(table(), fn(piece) { piece.name == name })
    as "the table names the piece"
  piece
}

/// The guid of the item worn as this piece.
fn guid_of(piece: equip_checks.Piece) -> Int {
  500 + piece.bag_index
}

fn worn_item(piece: equip_checks.Piece) -> SharedItem {
  loadout_support.item(
    location: equip_checks.worn_location,
    index: piece.bag_index,
    id: guid_of(piece),
  )
}

/// A bot of the unit that wears these pieces and holds these items in its bag.
fn bot_wearing(
  pieces pieces: List(String),
  bag bag: List(SharedItem),
) -> State {
  equip_checks.new(
    own_unit_id: bot_unit,
    items: list.append(
      list.map(pieces, fn(name) { worn_item(named(name)) }),
      bag,
    ),
  )
}

/// A bot that wears this piece alone and holds nothing else.
fn only(name: String) -> State {
  bot_wearing(pieces: [name], bag: [])
}

/// What the rule says of the piece with the name.
fn outcome_of(
  state state: State,
  name name: String,
  now_ms now_ms: Int,
) -> Outcome {
  let assert Ok(outcome) =
    equip_checks.outcomes(state:, now_ms:)
    |> list.find(fn(outcome) { outcome.piece.name == name })
    as "the rule says something of each piece in the table"
  outcome
}

/// The step the rule sends at `now_ms`, and the state after it is sent.
fn sent_at(
  state state: State,
  now_ms now_ms: Int,
) -> #(State, equip_checks.Step) {
  let assert Some(step) = equip_checks.next_step(state:, now_ms:)
    as "the rule has a move to send"
  #(equip_checks.sent(state:, step:, at_ms: now_ms), step)
}

/// The state after a step of the piece is sent at `at_ms`, and answered by 0x0569, a 0x093A of
/// the ids and, when the piece is drawn, a 0x0933 of its slot.
fn answered(
  state state: State,
  at_ms at_ms: Int,
  property_ids property_ids: List(Int),
) -> #(State, equip_checks.Step) {
  let #(state, step) = sent_at(state:, now_ms: at_ms)
  let Move(piece:, item_guid:, ..) = step
  let state =
    state
    |> equip_checks.took_moved(item_guid:, at_ms: at_ms + 100)
    |> equip_checks.took_properties(
      unit_id: bot_unit,
      property_ids:,
      at_ms: at_ms + 200,
    )
  let state = case piece.drawn {
    True ->
      equip_checks.took_look(
        state:,
        unit_id: bot_unit,
        slots: [piece.item_slot_id],
        at_ms: at_ms + 300,
      )
    False -> state
  }
  #(state, step)
}

// ---- no move sent ----

/// A bot that sent no move judged no case: each piece says NOT SEEN with the reason, and
/// never PASS or FAIL. A piece it does not wear says so.
pub fn an_equip_check_with_no_move_sent_says_not_seen_test() -> Nil {
  use <- owned_test.run(5000)
  let state = bot_wearing(pieces: ["feet"], bag: [])
  let outcomes = equip_checks.outcomes(state:, now_ms: later_ms)
  assert list.map(outcomes, fn(outcome) { outcome.piece.name })
    == list.map(table(), fn(piece) { piece.name })
    as "one outcome for each piece of the table, in its order"
  let feet = outcome_of(state:, name: "feet", now_ms: later_ms)
  assert feet.verdict == NotSeen as "a worn piece nothing was sent for"
  assert string.starts_with(
    equip_checks.line(feet),
    "equip feet: NOT SEEN. no move was sent",
  )
    as "the line says no move was sent"
  let chest = outcome_of(state:, name: "chest", now_ms: later_ms)
  assert chest.verdict == NotSeen as "a piece the bot does not wear"
}

// ---- a piece moved off and back ----

/// Each piece moved off to the first empty bag slot and back to its own slot, with 0x0569 for
/// each move, a 0x093A for the bot's unit that names one of the piece's ids (the first for the
/// move off, the last for the move back, since any one counts) and, for a drawn piece, a 0x0933
/// that names its slot, passes. The piece's guid and the places are the ones in the moves.
pub fn a_worn_piece_moved_off_and_back_with_both_answers_and_stats_passes_test() -> Nil {
  use <- owned_test.run(5000)
  assert equip_checks.pieces == table()
    as "the rule moves the seven pieces of the table, in its order"
  list.each(table(), fn(piece) {
    let state = only(piece.name)
    let assert [first, ..] = piece.property_ids
    let assert Ok(last) = list.last(piece.property_ids)
    let #(state, off) = answered(state:, at_ms: sent_ms, property_ids: [first])
    assert off
      == Move(
        piece:,
        item_guid: guid_of(piece),
        from: ItemPlace(location: 0, bag_index: piece.bag_index),
        to: ItemPlace(location: 1, bag_index: 0),
      )
      as { piece.name <> " is moved to the first empty bag slot" }
    let #(state, back) =
      answered(state:, at_ms: sent_ms + 1000, property_ids: [last])
    assert back
      == Move(
        piece:,
        item_guid: guid_of(piece),
        from: ItemPlace(location: 1, bag_index: 0),
        to: ItemPlace(location: 0, bag_index: piece.bag_index),
      )
      as { piece.name <> " is moved back to its own slot" }
    let outcome = outcome_of(state:, name: piece.name, now_ms: later_ms)
    assert outcome.verdict == Pass
      as { piece.name <> " moved off and back with every reply passes" }
    assert string.starts_with(
      equip_checks.line(outcome),
      "equip " <> piece.name <> ": PASS.",
    )
    assert equip_checks.next_step(state:, now_ms: later_ms) == None
      as "a piece that is back has no further move"
  })
}

/// The shield is not drawn (the client has no look slot for it), so a shield move with no 0x0933
/// passes.
pub fn a_shield_move_with_no_visual_frame_passes_test() -> Nil {
  use <- owned_test.run(5000)
  let shield = named("shield")
  assert !shield.drawn as "the table says the shield is not drawn"
  let state = only("shield")
  let #(state, _) = answered(state:, at_ms: sent_ms, property_ids: [41])
  let #(state, _) = answered(state:, at_ms: sent_ms + 1000, property_ids: [178])
  assert outcome_of(state:, name: "shield", now_ms: later_ms).verdict == Pass
}

/// A drawn slot that is moved and answered but never shown in a 0x0933 fails, and the line names
/// the message.
pub fn a_drawn_piece_moved_with_no_visual_frame_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let state = only("chest")
  let #(state, step) = sent_at(state:, now_ms: sent_ms)
  let Move(item_guid:, ..) = step
  let state =
    state
    |> equip_checks.took_moved(item_guid:, at_ms: answered_ms)
    |> equip_checks.took_properties(
      unit_id: bot_unit,
      property_ids: [7],
      at_ms: stats_ms,
    )
  let outcome = outcome_of(state:, name: "chest", now_ms: later_ms)
  assert outcome.verdict == Fail
  assert string.contains(outcome.reason, "0x0933")
    as "the reason names the look the bot never saw"
}

// ---- a move that is refused ----

/// A refused move off (0x056A) fails and names the item and the slot, and the piece is still
/// worn, so there is no move back.
pub fn a_worn_piece_moved_and_refused_fails_naming_item_and_slot_test() -> Nil {
  use <- owned_test.run(5000)
  let state = only("chest")
  let #(state, _) = sent_at(state:, now_ms: sent_ms)
  let state = equip_checks.took_refused(state:, code: 7, at_ms: answered_ms)
  let outcome = outcome_of(state:, name: "chest", now_ms: later_ms)
  assert outcome.verdict == Fail
  assert string.contains(outcome.reason, "item 500")
    as "the reason names the item"
  assert string.contains(outcome.reason, "slot 0")
    as "the reason names the slot"
  assert string.contains(outcome.reason, "code 7")
    as "the reason names the code the server sent"
  assert equip_checks.next_step(state:, now_ms: later_ms) == None
    as "a piece still worn is not moved back"
}

/// A refused move back fails and says the piece is still in the bag.
pub fn a_refused_re_equip_fails_and_says_the_piece_is_still_in_the_bag_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    answered(state: only("legs"), at_ms: sent_ms, property_ids: [7])
  let #(state, _) = sent_at(state:, now_ms: sent_ms + 1000)
  let state = equip_checks.took_refused(state:, code: 7, at_ms: sent_ms + 1100)
  let outcome = outcome_of(state:, name: "legs", now_ms: later_ms)
  assert outcome.verdict == Fail
  assert string.contains(outcome.reason, "still in the bag")
    as "the reason says where the piece is"
  assert string.contains(outcome.reason, "item 501")
    as "the reason names the item"
  assert equip_checks.next_step(state:, now_ms: later_ms) == None
    as "the run of the piece ends"
}

// ---- the stats ----

/// A move answered and shown with no 0x093A fails; a bot that waited for the window says which
/// message it did not read.
pub fn an_equip_with_no_stats_frame_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let state = only("chest")
  let #(state, step) = sent_at(state:, now_ms: sent_ms)
  let Move(item_guid:, ..) = step
  let state =
    state
    |> equip_checks.took_moved(item_guid:, at_ms: answered_ms)
    |> equip_checks.took_look(unit_id: bot_unit, slots: [1], at_ms: look_ms)
  let outcome = outcome_of(state:, name: "chest", now_ms: later_ms)
  assert outcome.verdict == Fail
  assert string.contains(outcome.reason, "0x093A")
    as "the reason names the stats the bot never saw"
}

/// A 0x093A for another unit is not the bot's own stats.
pub fn a_stats_frame_for_another_unit_does_not_count_test() -> Nil {
  use <- owned_test.run(5000)
  let state = only("chest")
  let #(state, step) = sent_at(state:, now_ms: sent_ms)
  let Move(item_guid:, ..) = step
  let state =
    state
    |> equip_checks.took_moved(item_guid:, at_ms: answered_ms)
    |> equip_checks.took_properties(
      unit_id: other_unit,
      property_ids: [7],
      at_ms: stats_ms,
    )
    |> equip_checks.took_look(unit_id: bot_unit, slots: [1], at_ms: look_ms)
  assert outcome_of(state:, name: "chest", now_ms: later_ms).verdict == Fail
}

/// A 0x093A that names none of the properties of the piece is not its stats: the shield's ids
/// are not the chest's.
pub fn a_stats_frame_naming_none_of_the_pieces_properties_does_not_count_test() -> Nil {
  use <- owned_test.run(5000)
  let state = only("chest")
  let #(state, step) = sent_at(state:, now_ms: sent_ms)
  let Move(item_guid:, ..) = step
  let state =
    state
    |> equip_checks.took_moved(item_guid:, at_ms: answered_ms)
    |> equip_checks.took_properties(
      unit_id: bot_unit,
      property_ids: [41, 175, 176, 178],
      at_ms: stats_ms,
    )
    |> equip_checks.took_look(unit_id: bot_unit, slots: [1], at_ms: look_ms)
  assert outcome_of(state:, name: "chest", now_ms: later_ms).verdict == Fail
}

// ---- the answer ----

/// The bot names an empty bag slot, so the answer is 0x0569. A 0x0568 (a swap) for the item says
/// the destination held another, which is the bot's error, and fails.
pub fn a_swap_answer_to_an_empty_destination_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let state = only("chest")
  let #(state, step) = sent_at(state:, now_ms: sent_ms)
  let Move(item_guid:, ..) = step
  let state =
    equip_checks.took_swapped(
      state:,
      first_guid: item_guid,
      second_guid: 777,
      at_ms: answered_ms,
    )
  let outcome = outcome_of(state:, name: "chest", now_ms: later_ms)
  assert outcome.verdict == Fail
  assert string.contains(outcome.reason, "0x0568")
    as "the reason names the swap"
}

/// A 0x0569 or a 0x0568 that names another item is not the answer to the move.
pub fn an_answer_for_another_item_does_not_count_test() -> Nil {
  use <- owned_test.run(5000)
  let state = only("chest")
  let #(state, _) = sent_at(state:, now_ms: sent_ms)
  let state =
    state
    |> equip_checks.took_moved(item_guid: 999, at_ms: answered_ms)
    |> equip_checks.took_swapped(
      first_guid: 998,
      second_guid: 997,
      at_ms: answered_ms,
    )
    |> equip_checks.took_properties(
      unit_id: bot_unit,
      property_ids: [7],
      at_ms: stats_ms,
    )
    |> equip_checks.took_look(unit_id: bot_unit, slots: [1], at_ms: look_ms)
  let outcome = outcome_of(state:, name: "chest", now_ms: later_ms)
  assert outcome.verdict == NotSeen
  assert string.contains(outcome.reason, "no answer")
  assert equip_checks.next_step(state:, now_ms: later_ms) == None
    as "a move nothing answered is not followed by a move back"
}

/// An answer that comes after the window is no answer.
pub fn a_late_answer_after_the_window_says_not_seen_test() -> Nil {
  use <- owned_test.run(5000)
  let state = only("chest")
  let #(state, step) = sent_at(state:, now_ms: sent_ms)
  let Move(item_guid:, ..) = step
  let state =
    equip_checks.took_moved(
      state:,
      item_guid:,
      at_ms: sent_ms + equip_checks.reply_window_ms + 1,
    )
  let outcome = outcome_of(state:, name: "chest", now_ms: later_ms)
  assert outcome.verdict == NotSeen
  assert string.contains(outcome.reason, "no answer")
}

// ---- the order of the moves ----

/// The client refuses a move for 10 s after another, so the next move goes only after the last
/// one is answered and its stats and look are read, or when the window has ended.
pub fn the_next_move_goes_only_after_the_last_answer_or_the_window_test() -> Nil {
  use <- owned_test.run(5000)
  let state = bot_wearing(pieces: ["chest", "legs"], bag: [])
  let #(state, first) = sent_at(state:, now_ms: sent_ms)
  assert equip_checks.next_step(state:, now_ms: sent_ms + 1) == None
    as "nothing goes while the first move waits"
  let Move(item_guid:, piece:, ..) = first
  let answered = equip_checks.took_moved(state:, item_guid:, at_ms: answered_ms)
  assert equip_checks.next_step(state: answered, now_ms: answered_ms + 1)
    == None
    as "an answer with no stats and look yet is not the end"
  let settled =
    answered
    |> equip_checks.took_properties(
      unit_id: bot_unit,
      property_ids: [7],
      at_ms: stats_ms,
    )
    |> equip_checks.took_look(
      unit_id: bot_unit,
      slots: [piece.item_slot_id],
      at_ms: look_ms,
    )
  let assert Some(Move(piece: back_piece, item_guid: back_guid, ..)) =
    equip_checks.next_step(state: settled, now_ms: look_ms + 1)
    as "the move back goes once the replies are in"
  assert back_piece.name == "chest" && back_guid == item_guid
    as "the move back is the same piece"
  // With no answer at all the window ends the wait, and the next piece goes.
  assert equip_checks.next_step(
      state:,
      now_ms: sent_ms + equip_checks.reply_window_ms - 1,
    )
    == None
    as "still inside the window"
  let assert Some(Move(piece: next, ..)) =
    equip_checks.next_step(
      state:,
      now_ms: sent_ms + equip_checks.reply_window_ms,
    )
    as "the window has ended, so the next piece goes"
  assert next.name == "legs"
}

/// The target is the first bag slot that holds no item. Only the bag (location 1) counts: an item
/// of another location at the same index does not fill it.
pub fn the_first_empty_bag_slot_is_the_target_test() -> Nil {
  use <- owned_test.run(5000)
  let state =
    bot_wearing(pieces: ["chest"], bag: [
      loadout_support.item(location: 1, index: 0, id: 800),
      loadout_support.item(location: 1, index: 1, id: 801),
      loadout_support.item(location: 4, index: 2, id: 802),
      loadout_support.item(location: 1, index: 3, id: 803),
    ])
  let assert Some(Move(to:, ..)) =
    equip_checks.next_step(state:, now_ms: sent_ms)
  assert to == ItemPlace(location: 1, bag_index: 2)
    as "the first of the 16 bag slots that holds nothing"
  assert equip_checks.bag_slots == 16
}

// ---- the join to the client's table ----

/// Each piece's bag index is the lowest set bit of the flags of its ItemSlot row, and the row's
/// id is the slot a 0x0933 names (`ItemSlot.equippedSlotFlags`).
pub fn the_bag_index_to_slot_join_names_the_item_slot_table_test() -> Nil {
  use <- owned_test.run(5000)
  let tables = fixture_tables.shared()
  assert list.length(equip_checks.pieces) == 7
    as "the rule has the seven pieces"
  list.each(equip_checks.pieces, fn(piece) {
    let assert Ok(row) =
      item_slot.get(tables:, id: ItemSlotId(piece.item_slot_id))
      as { "the fixture has the ItemSlot row of " <> piece.name }
    let lowest =
      int.bitwise_and(row.equipped_slot_flags, -row.equipped_slot_flags)
    assert lowest == int.bitwise_shift_left(1, piece.bag_index)
      as { piece.name <> "'s bag index is the lowest set bit of its flags" }
  })
}

// ---- a piece the bot does not wear ----

/// A piece missing from the worn list is not moved and says so; the bot goes on to the next.
pub fn a_piece_missing_from_the_worn_list_says_not_seen_test() -> Nil {
  use <- owned_test.run(5000)
  let state = only("feet")
  let assert Some(Move(piece:, ..)) =
    equip_checks.next_step(state:, now_ms: sent_ms)
    as "the bot skips the pieces it does not wear"
  assert piece.name == "feet"
  let shoulder = outcome_of(state:, name: "shoulder", now_ms: later_ms)
  assert shoulder.verdict == NotSeen
  assert string.starts_with(
    equip_checks.line(shoulder),
    "equip shoulder: NOT SEEN.",
  )
  assert string.contains(shoulder.reason, "not worn")
    as "the reason says the piece is not worn"
}
