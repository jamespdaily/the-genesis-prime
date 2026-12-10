//// What the sitting bot's rule for the equip check (`bots/sitting_bot/equip_checks`) says of a
//// worn Novice piece moved to an empty bag slot and back. The client sends one move at a time
//// and refuses another for 10 s, so the rule sends the next move only after the last one is
//// settled. A move to an empty slot is answered by 0x0569 (`opcode.0x569`); the piece's look
//// follows in 0x0933 (`opcode.0x933`) and its stats in 0x093A (`opcode.0x93a`). The bag index
//// of each piece is the lowest set bit of its ItemSlot row's `equippedSlotFlags` (the
//// fixture's ItemSlot table), and the 0x0933 slot is its ItemSlot id. The stat ids a piece
//// moves are those of `Item2.novice_set` and `player.level1_gear_properties` that `gear.bases`
//// sends; which of them a move changes is the check's own marked guess. The wait for a reply is
//// `cast_checks.reply_window_ms`, this tooling's marked guess, and the sentences are its own
//// wording.

import bots/sitting_bot/cast_checks.{Fail, NotSeen, Pass}
import bots/sitting_bot/effects.{
  EquipLook, EquipMoved, EquipRefused, EquipStats, EquipSwapped,
}
import bots/sitting_bot/equip_checks.{type Outcome, type State, Move}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/message/unit_property.{UnitProperty}
import genesis_prime/data/table/id.{ItemSlotId}
import genesis_prime/data/table/item_slot
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/item/item_property
import genesis_prime/unit/sight/frames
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

fn named(name: String) -> equip_checks.Piece {
  let assert Ok(piece) =
    list.find(equip_checks.pieces, fn(piece) { piece.name == name })
    as "the table names the piece"
  piece
}

/// The state after the rule reads this reply at `at_ms`.
fn took(
  state state: State,
  effect effect: effects.EquipEffect,
  at_ms at_ms: Int,
) -> State {
  equip_checks.took(state:, effect:, at_ms:)
}

/// The state after the rule reads the frame at `at_ms` as the bot's own unit does.
fn read(state state: State, frame frame: Frame, at_ms at_ms: Int) -> State {
  list.fold(
    effects.read_equip(frame:, own_unit_id: bot_unit),
    state,
    fn(state, effect) { took(state, effect, at_ms) },
  )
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

/// The display a Novice piece shows when it is worn: any one that is not 0.
const worn_display = 4321

/// The 0x0933 a server sends for the move: the piece's slot emptied (display 0) by a move off,
/// and shown with its display by a move back (`opcode.0x933.empty_display`).
fn look_of(step: equip_checks.Step) -> effects.EquipEffect {
  let Move(piece:, to:, ..) = step
  let display = case to.location == equip_checks.bag_location {
    True -> 0
    False -> worn_display
  }
  EquipLook(visuals: [#(piece.item_slot_id, display)])
}

/// The state after a step of the piece is sent at `at_ms`, and answered by 0x0569, a 0x093A of
/// the ids and, when the piece is drawn, the 0x0933 of its direction.
fn answered(
  state state: State,
  at_ms at_ms: Int,
  property_ids property_ids: List(Int),
) -> #(State, equip_checks.Step) {
  let #(state, step) = sent_at(state:, now_ms: at_ms)
  let Move(piece:, item_guid:, ..) = step
  let state =
    state
    |> took(EquipMoved(item_guid:), at_ms + 100)
    |> took(EquipStats(property_ids:), at_ms + 200)
  let state = case piece.drawn {
    True -> took(state, look_of(step), at_ms + 300)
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
    == list.map(equip_checks.pieces, fn(piece) { piece.name })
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
  list.each(equip_checks.pieces, fn(piece) {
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
    |> took(EquipMoved(item_guid:), answered_ms)
    |> took(EquipStats(property_ids: [7]), stats_ms)
  let outcome = outcome_of(state:, name: "chest", now_ms: later_ms)
  assert outcome.verdict == Fail
  assert string.contains(outcome.reason, "0x0933")
    as "the reason names the look the bot never saw"
  assert string.contains(outcome.reason, "slot 1")
    as "the reason names the slot the bot never saw"
}

/// The look is judged by display as well as slot: a move off must show the slot emptied
/// (display 0), so a 0x0933 that names the slot with the Novice display still set is no look,
/// and the line says which display it needed.
pub fn a_move_off_whose_look_keeps_the_display_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let state = only("chest")
  let #(state, step) = sent_at(state:, now_ms: sent_ms)
  let Move(item_guid:, ..) = step
  let state =
    state
    |> took(EquipMoved(item_guid:), answered_ms)
    |> took(EquipStats(property_ids: [7]), stats_ms)
    |> took(EquipLook(visuals: [#(1, worn_display)]), look_ms)
  let outcome = outcome_of(state:, name: "chest", now_ms: later_ms)
  assert outcome.verdict == Fail
    as "a slot that still shows its display after the move off is not emptied"
  assert string.contains(outcome.reason, "0x0933")
    as "the reason names the look"
  assert string.contains(outcome.reason, "slot 1")
    as "the reason names the slot"
  assert string.contains(outcome.reason, "display 0")
    as "the reason says the display it needed"
}

/// A move back must show the slot with a display, so a 0x0933 that names the slot with display 0
/// is no look.
pub fn a_move_back_whose_look_stays_empty_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    answered(state: only("chest"), at_ms: sent_ms, property_ids: [7])
  let #(state, step) = sent_at(state:, now_ms: sent_ms + 1000)
  let Move(item_guid:, ..) = step
  let state =
    state
    |> took(EquipMoved(item_guid:), sent_ms + 1100)
    |> took(EquipStats(property_ids: [7]), sent_ms + 1200)
    |> took(EquipLook(visuals: [#(1, 0)]), sent_ms + 1300)
  let outcome = outcome_of(state:, name: "chest", now_ms: later_ms)
  assert outcome.verdict == Fail
    as "a slot still empty after the move back is not redrawn"
  assert string.contains(outcome.reason, "slot 1")
    as "the reason names the slot"
  assert string.contains(outcome.reason, "display")
    as "the reason says it needed a display"
}

// ---- a move that is refused ----

/// A refused move off (0x056A) fails and names the item and the slot, and the piece is still
/// worn, so there is no move back.
pub fn a_worn_piece_moved_and_refused_fails_naming_item_and_slot_test() -> Nil {
  use <- owned_test.run(5000)
  let state = only("chest")
  let #(state, _) = sent_at(state:, now_ms: sent_ms)
  let state = took(state, EquipRefused(code: 7), answered_ms)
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
  let state = took(state, EquipRefused(code: 7), sent_ms + 1100)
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
    |> took(EquipMoved(item_guid:), answered_ms)
    |> took(EquipLook(visuals: [#(1, 0)]), look_ms)
  let outcome = outcome_of(state:, name: "chest", now_ms: later_ms)
  assert outcome.verdict == Fail
  assert string.contains(outcome.reason, "0x093A")
    as "the reason names the stats the bot never saw"
}

/// A 0x093A for another unit is not the bot's own stats.
pub fn a_stats_frame_for_another_unit_does_not_count_test() -> Nil {
  use <- owned_test.run(5000)
  let other_stats =
    frames.properties_changed_frame(unit_id: other_unit, properties: [
      UnitProperty(property_id: 7, base: 0, value: 0),
    ])
  assert effects.read_equip(frame: other_stats, own_unit_id: bot_unit) == []
    as "the stats of another unit are dropped before they are built"
  let state = only("chest")
  let #(state, step) = sent_at(state:, now_ms: sent_ms)
  let Move(item_guid:, ..) = step
  let state =
    state
    |> took(EquipMoved(item_guid:), answered_ms)
    |> read(other_stats, stats_ms)
    |> took(EquipLook(visuals: [#(1, 0)]), look_ms)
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
    |> took(EquipMoved(item_guid:), answered_ms)
    |> took(EquipStats(property_ids: [41, 175, 176, 178]), stats_ms)
    |> took(EquipLook(visuals: [#(1, 0)]), look_ms)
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
    took(
      state,
      EquipSwapped(first_guid: item_guid, second_guid: 777),
      answered_ms,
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
    |> took(EquipMoved(item_guid: 999), answered_ms)
    |> took(EquipSwapped(first_guid: 998, second_guid: 997), answered_ms)
    |> took(EquipStats(property_ids: [7]), stats_ms)
    |> took(EquipLook(visuals: [#(1, 0)]), look_ms)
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
    took(
      state,
      EquipMoved(item_guid:),
      sent_ms + cast_checks.reply_window_ms + 1,
    )
  let outcome = outcome_of(state:, name: "chest", now_ms: later_ms)
  assert outcome.verdict == NotSeen
  assert string.contains(outcome.reason, "no answer")
}

/// A move off answered after its window is not credited, but the item did leave its slot: the
/// next piece does not target the bag slot the first one holds.
pub fn a_move_off_answered_after_the_window_still_holds_its_bag_slot_test() -> Nil {
  use <- owned_test.run(5000)
  let state = bot_wearing(pieces: ["chest", "legs"], bag: [])
  let #(state, first) = sent_at(state:, now_ms: sent_ms)
  let Move(item_guid:, ..) = first
  let state =
    took(
      state,
      EquipMoved(item_guid:),
      sent_ms + cast_checks.reply_window_ms + 200,
    )
  let assert Some(Move(piece:, to:, ..)) =
    equip_checks.next_step(
      state:,
      now_ms: sent_ms + cast_checks.reply_window_ms + 300,
    )
    as "the window has ended, so the next piece goes"
  assert piece.name == "legs"
  assert to == ItemPlace(location: 1, bag_index: 1)
    as "the chest sits in bag slot 0, so the legs go to the next free slot"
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
  let Move(item_guid:, ..) = first
  let answered = took(state, EquipMoved(item_guid:), answered_ms)
  assert equip_checks.next_step(state: answered, now_ms: answered_ms + 1)
    == None
    as "an answer with no stats and look yet is not the end"
  let settled =
    answered
    |> took(EquipStats(property_ids: [7]), stats_ms)
    |> took(look_of(first), look_ms)
  let assert Some(Move(piece: back_piece, item_guid: back_guid, ..)) =
    equip_checks.next_step(state: settled, now_ms: look_ms + 1)
    as "the move back goes once the replies are in"
  assert back_piece.name == "chest" && back_guid == item_guid
    as "the move back is the same piece"
  // With no answer at all the window ends the wait, and the next piece goes.
  assert equip_checks.next_step(
      state:,
      now_ms: sent_ms + cast_checks.reply_window_ms - 1,
    )
    == None
    as "still inside the window"
  let assert Some(Move(piece: next, ..)) =
    equip_checks.next_step(
      state:,
      now_ms: sent_ms + cast_checks.reply_window_ms,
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

/// With all 16 bag slots full there is no slot to move to: no move is sent, and the piece says
/// NOT SEEN with that reason, not FAIL.
pub fn a_bag_with_every_slot_full_says_not_seen_for_want_of_a_slot_test() -> Nil {
  use <- owned_test.run(5000)
  let state =
    bot_wearing(
      pieces: ["chest"],
      bag: list.index_map(
        list.repeat(Nil, equip_checks.bag_slots),
        fn(_, index) {
          loadout_support.item(location: 1, index:, id: 800 + index)
        },
      ),
    )
  assert equip_checks.next_step(state:, now_ms: sent_ms) == None
    as "no move goes with no empty slot"
  let chest = outcome_of(state:, name: "chest", now_ms: later_ms)
  assert chest.verdict == NotSeen
  assert string.contains(chest.reason, "no empty bag slot")
    as "the reason says there is no empty bag slot"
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
    assert item_property.equipped_slot_index(
        slot_flags: row.equipped_slot_flags,
      )
      == Ok(piece.bag_index)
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
