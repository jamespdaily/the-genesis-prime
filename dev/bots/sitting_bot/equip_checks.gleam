//// What a sitting bot says of the equip checks: each worn Novice piece moved to an empty bag
//// slot and back, and the replies judged.

import bots/sitting_bot/cast_checks.{type Verdict}
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/message/shared_item.{type SharedItem}
import gleam/option.{type Option, None}

/// The worn location of a held item.
pub const worn_location = 0

/// The location of the bag.
pub const bag_location = 1

/// How many slots the bag of a new Novice has.
pub const bag_slots = 16

/// How long the bot waits for an answer and the frames that follow it, in milliseconds.
pub const reply_window_ms = 5000

/// A worn piece the check moves.
pub type Piece {
  Piece(
    name: String,
    bag_index: Int,
    item_slot_id: Int,
    drawn: Bool,
    property_ids: List(Int),
  )
}

/// The seven pieces of a Novice set, in the order they are moved.
pub const pieces: List(Piece) = []

/// What the bot sends next.
pub type Step {
  Move(piece: Piece, item_guid: Int, from: ItemPlace, to: ItemPlace)
}

/// What the rule has read and sent.
pub opaque type State {
  State(own_unit_id: Int, items: List(SharedItem))
}

/// What the check says of one piece.
pub type Outcome {
  Outcome(piece: Piece, verdict: Verdict, reason: String)
}

/// A rule that has sent nothing, for the bot of this unit that holds these items.
pub fn new(
  own_unit_id own_unit_id: Int,
  items items: List(SharedItem),
) -> State {
  State(own_unit_id:, items:)
}

/// The move to send next at `now_ms` on the bot's clock, if any.
pub fn next_step(state _state: State, now_ms _now_ms: Int) -> Option(Step) {
  None
}

/// The state after a step is sent at `at_ms`.
pub fn sent(state state: State, step _step: Step, at_ms _at_ms: Int) -> State {
  state
}

/// The state after a 0x0569 for the item guid.
pub fn took_moved(
  state state: State,
  item_guid _item_guid: Int,
  at_ms _at_ms: Int,
) -> State {
  state
}

/// The state after a 0x0568 of two items.
pub fn took_swapped(
  state state: State,
  first_guid _first_guid: Int,
  second_guid _second_guid: Int,
  at_ms _at_ms: Int,
) -> State {
  state
}

/// The state after a 0x056A with the code.
pub fn took_refused(
  state state: State,
  code _code: Int,
  at_ms _at_ms: Int,
) -> State {
  state
}

/// The state after a 0x093A for the unit naming these UnitProperty2 ids.
pub fn took_properties(
  state state: State,
  unit_id _unit_id: Int,
  property_ids _property_ids: List(Int),
  at_ms _at_ms: Int,
) -> State {
  state
}

/// The state after a 0x0933 for the unit naming these slots.
pub fn took_look(
  state state: State,
  unit_id _unit_id: Int,
  slots _slots: List(Int),
  at_ms _at_ms: Int,
) -> State {
  state
}

/// The outcome of each piece at `now_ms`.
pub fn outcomes(state _state: State, now_ms _now_ms: Int) -> List(Outcome) {
  []
}

/// The line a person reads for an outcome.
pub fn line(outcome _outcome: Outcome) -> String {
  ""
}
