//// What a sitting bot says of the equip checks: each worn Novice piece moved to an empty bag
//// slot and back, and the replies the server sends judged.
////
//// ```
//// worn items ─▶ new ─▶ next_step ─▶ the bot sends 0x0182 ─▶ sent ─▶ took_* (replies) ─▶ outcomes
//// ```
////
//// - The client sends one move at a time and refuses another for 10 s (PlayerBusy), until a
////   0x0569, 0x0568, 0x056A or 0x017F clears the wait (`opcode.0x182`). The rule therefore
////   sends the next move only when the last is settled: answered with its stats and look read,
////   refused, or its window ended.
//// - A move to an empty slot is answered by 0x0569 {item guid, place} and a move onto an item
////   by 0x0568 {two guids and places}; the bot names an empty bag slot, so a 0x0568 is its own
////   error (`opcode.0x569`, `opcode.0x568`). A 0x056A carries a guid the client does not read,
////   so it belongs to the move in flight (`opcode.0x56a`).
//// - The look follows in 0x0933 {unit, item visuals}, whose slot is the piece's ItemSlot id, and
////   the stats in 0x093A {unit, properties}. A move is judged on a 0x093A of the bot's own unit
////   that names one of the piece's property ids (any one counts) and, when the piece is drawn,
////   on a 0x0933 of its slot. The shield is not drawn, so its move says nothing in a 0x0933.
////   The order of the two is not judged.
//// - A bag index is the lowest set bit of its ItemSlot row's `equippedSlotFlags`; each row's id
////   is the 0x0933 slot.
//// - The property ids are the ones the server sends for the piece
////   (`genesis_prime/unit/player/copy`), a marked guess of this tooling.
//// - The wait for a reply, 5 s, is this tooling's marked guess.
//// - Gap: only worn Novice pieces are moved; a piece that is not worn is said so, and the
////   ability and other bags are not touched.

import bots/sitting_bot/cast_checks.{type Verdict, Fail, NotSeen, Pass}
import genesis_prime/data/message/item_place.{type ItemPlace, ItemPlace}
import genesis_prime/data/message/shared_item.{type SharedItem}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// The worn location of a held item.
pub const worn_location = 0

/// The location of the bag.
pub const bag_location = 1

/// How many slots the bag of a new Novice has.
pub const bag_slots = 16

/// How long the bot waits for an answer and the frames that follow it, in milliseconds: this
/// tooling's marked guess.
pub const reply_window_ms = 5000

/// A worn piece the check moves: the name, its bag index at the worn location, the ItemSlot id
/// that is its 0x0933 slot, whether that slot is drawn, and the UnitProperty2 ids of the 0x093A
/// of which any one counts.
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
pub const pieces: List(Piece) = [
  Piece("chest", 0, 1, True, [7, 35, 42]),
  Piece("legs", 1, 2, True, [7, 35, 42]),
  Piece("shoulder", 3, 4, True, [7, 35, 42]),
  Piece("feet", 4, 5, True, [7, 35, 42]),
  Piece("hands", 5, 6, True, [7, 35, 42]),
  Piece("shield", 15, 43, False, [41, 175, 176, 178]),
  Piece("weapon", 16, 20, True, [35, 36]),
]

/// What the bot sends next: the move of the item `item_guid` of the piece from one place to
/// another.
pub type Step {
  Move(piece: Piece, item_guid: Int, from: ItemPlace, to: ItemPlace)
}

/// A move sent and what has been read of it.
type Leg {
  Leg(
    step: Step,
    sent_ms: Int,
    moved: Bool,
    swapped: Bool,
    refused: Option(Int),
    stats: Bool,
    look: Bool,
  )
}

/// What the rule has read and sent: the bot's unit, the items it wore at the start, the bag
/// slots held, and the moves sent, the newest first.
pub opaque type State {
  State(
    own_unit_id: Int,
    worn: List(SharedItem),
    occupied: Set(Int),
    legs: List(Leg),
  )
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
  State(
    own_unit_id:,
    worn: list.filter(items, fn(item) { item.location == worn_location }),
    occupied: items
      |> list.filter(fn(item) { item.location == bag_location })
      |> list.map(fn(item) { item.bag_index })
      |> set.from_list,
    legs: [],
  )
}

/// The guid of the item worn as the piece, if the bot wears one.
fn worn_guid(state: State, piece: Piece) -> Result(Int, Nil) {
  list.find(state.worn, fn(item) { item.bag_index == piece.bag_index })
  |> result.map(fn(item) { item.item_guid })
}

/// The first bag slot that holds no item.
fn first_empty(state: State) -> Result(Int, Nil) {
  int.range(from: bag_slots - 1, to: -1, with: [], run: fn(empty, index) {
    case set.contains(state.occupied, index) {
      True -> empty
      False -> [index, ..empty]
    }
  })
  |> list.first
}

/// The moves sent for the piece, the oldest first.
fn legs_of(state: State, piece: Piece) -> List(Leg) {
  state.legs
  |> list.filter(fn(leg) { leg.step.piece.name == piece.name })
  |> list.reverse
}

fn window_ends_ms(leg: Leg) -> Int {
  leg.sent_ms + reply_window_ms
}

/// Whether a frame read at `at_ms` is inside the window of the move.
fn inside(leg: Leg, at_ms: Int) -> Bool {
  at_ms >= leg.sent_ms && at_ms < window_ends_ms(leg)
}

/// Whether the move got an answer or a refusal.
fn answered_or_refused(leg: Leg) -> Bool {
  leg.moved || leg.swapped || option.is_some(leg.refused)
}

/// Whether the move is answered by 0x0569 and by nothing else.
fn answered_clean(leg: Leg) -> Bool {
  leg.moved && !leg.swapped && leg.refused == None
}

/// Whether the move waits for nothing more: refused, swapped, answered with its stats and its
/// look (the look only of a drawn piece), or its window has ended.
fn settled(leg: Leg, now_ms: Int) -> Bool {
  option.is_some(leg.refused)
  || leg.swapped
  || { leg.moved && leg.stats && { leg.look || !leg.step.piece.drawn } }
  || now_ms >= window_ends_ms(leg)
}

/// The move to send next at `now_ms` on the bot's clock, if any: none while the last move waits,
/// then the first piece in the table that is worn and whose run is not over. A piece goes off to
/// the first empty bag slot; once its move off is answered it goes back. A move nothing answered
/// or the server refused ends the run of its piece.
pub fn next_step(state state: State, now_ms now_ms: Int) -> Option(Step) {
  let waiting = case state.legs {
    [last, ..] -> !settled(last, now_ms)
    [] -> False
  }
  use <- bool.guard(waiting, None)
  list.find_map(pieces, step_of(state, _))
  |> option.from_result
}

fn step_of(state: State, piece: Piece) -> Result(Step, Nil) {
  use item_guid <- result.try(worn_guid(state, piece))
  let home = ItemPlace(location: worn_location, bag_index: piece.bag_index)
  case legs_of(state, piece) {
    [] -> {
      use index <- result.map(first_empty(state))
      Move(
        piece:,
        item_guid:,
        from: home,
        to: ItemPlace(location: bag_location, bag_index: index),
      )
    }
    [off] ->
      case answered_clean(off) {
        True -> Ok(Move(piece:, item_guid:, from: off.step.to, to: home))
        False -> Error(Nil)
      }
    [_, ..] -> Error(Nil)
  }
}

/// The state after a step is sent at `at_ms`.
pub fn sent(state state: State, step step: Step, at_ms at_ms: Int) -> State {
  State(..state, legs: [
    Leg(
      step:,
      sent_ms: at_ms,
      moved: False,
      swapped: False,
      refused: None,
      stats: False,
      look: False,
    ),
    ..state.legs
  ])
}

/// The state with the move in flight changed by `change`, when a frame read at `at_ms` is inside
/// its window and `wanted` holds of it.
fn in_flight(
  state: State,
  at_ms: Int,
  wanted: fn(Leg) -> Bool,
  change: fn(State, Leg) -> #(State, Leg),
) -> State {
  case state.legs {
    [leg, ..older] ->
      case inside(leg, at_ms) && wanted(leg) {
        True -> {
          let #(state, leg) = change(State(..state, legs: older), leg)
          State(..state, legs: [leg, ..state.legs])
        }
        False -> state
      }
    [] -> state
  }
}

/// The state after a 0x0569 for the item guid: the answer to the move in flight when it names
/// the item. The bag slot the item went to or left is booked.
pub fn took_moved(
  state state: State,
  item_guid item_guid: Int,
  at_ms at_ms: Int,
) -> State {
  in_flight(
    state,
    at_ms,
    fn(leg) { leg.step.item_guid == item_guid && !answered_or_refused(leg) },
    fn(state, leg) {
      let Move(from:, to:, ..) = leg.step
      let occupied = case to.location == bag_location {
        True -> set.insert(state.occupied, to.bag_index)
        False -> set.delete(state.occupied, from.bag_index)
      }
      #(State(..state, occupied:), Leg(..leg, moved: True))
    },
  )
}

/// The state after a 0x0568 of two items: the answer to the move in flight when it names the
/// item.
pub fn took_swapped(
  state state: State,
  first_guid first_guid: Int,
  second_guid second_guid: Int,
  at_ms at_ms: Int,
) -> State {
  in_flight(
    state,
    at_ms,
    fn(leg) {
      { leg.step.item_guid == first_guid || leg.step.item_guid == second_guid }
      && !answered_or_refused(leg)
    },
    fn(state, leg) { #(state, Leg(..leg, swapped: True)) },
  )
}

/// The state after a 0x056A with the code: the refusal of the move in flight, since the client
/// does not read the guid it carries.
pub fn took_refused(
  state state: State,
  code code: Int,
  at_ms at_ms: Int,
) -> State {
  in_flight(state, at_ms, fn(leg) { !answered_or_refused(leg) }, fn(state, leg) {
    #(state, Leg(..leg, refused: Some(code)))
  })
}

/// The state after a 0x093A for the unit naming these UnitProperty2 ids: the stats of the move
/// in flight when they are the bot's own and name one of the piece's ids.
pub fn took_properties(
  state state: State,
  unit_id unit_id: Int,
  property_ids property_ids: List(Int),
  at_ms at_ms: Int,
) -> State {
  case unit_id == state.own_unit_id {
    False -> state
    True ->
      in_flight(
        state,
        at_ms,
        fn(leg) {
          list.any(property_ids, list.contains(leg.step.piece.property_ids, _))
        },
        fn(state, leg) { #(state, Leg(..leg, stats: True)) },
      )
  }
}

/// The state after a 0x0933 for the unit naming these slots: the look of the move in flight when
/// it is the bot's own and names the slot of the piece.
pub fn took_look(
  state state: State,
  unit_id unit_id: Int,
  slots slots: List(Int),
  at_ms at_ms: Int,
) -> State {
  case unit_id == state.own_unit_id {
    False -> state
    True ->
      in_flight(
        state,
        at_ms,
        fn(leg) { list.contains(slots, leg.step.piece.item_slot_id) },
        fn(state, leg) { #(state, Leg(..leg, look: True)) },
      )
  }
}

/// The outcome of each piece at `now_ms`, in the order of the table.
pub fn outcomes(state state: State, now_ms now_ms: Int) -> List(Outcome) {
  list.map(pieces, outcome_of(state, _, now_ms))
}

fn outcome_of(state: State, piece: Piece, now_ms: Int) -> Outcome {
  let #(verdict, reason) = case worn_guid(state, piece), legs_of(state, piece) {
    Error(Nil), _ -> #(
      NotSeen,
      "not worn: the bot holds no item at worn location "
        <> int.to_string(worn_location)
        <> ", bag index "
        <> int.to_string(piece.bag_index),
    )
    Ok(_), [] ->
      case first_empty(state) {
        Ok(_) -> #(NotSeen, "no move was sent")
        Error(Nil) -> #(NotSeen, "no empty bag slot to move it to")
      }
    Ok(_), [off] -> {
      let #(verdict, reason) = judge(off, now_ms)
      case verdict {
        Pass -> #(NotSeen, "the move back was not sent yet; " <> reason)
        Fail | NotSeen -> #(verdict, reason)
      }
    }
    Ok(_), [off, back, ..] -> {
      let #(off_verdict, off_reason) = judge(off, now_ms)
      let #(back_verdict, back_reason) = judge(back, now_ms)
      case off_verdict, back_verdict {
        Fail, _ -> #(Fail, off_reason)
        _, Fail -> #(Fail, back_reason)
        NotSeen, _ -> #(NotSeen, off_reason)
        _, NotSeen -> #(NotSeen, back_reason)
        Pass, Pass -> #(Pass, off_reason <> "; " <> back_reason)
      }
    }
  }
  Outcome(piece:, verdict:, reason:)
}

/// What the replies to one move say: the verdict and the reason.
fn judge(leg: Leg, now_ms: Int) -> #(Verdict, String) {
  let Move(piece:, item_guid:, from:, to:) = leg.step
  let off = to.location == bag_location
  let item = "item " <> int.to_string(item_guid)
  let move =
    "the move "
    <> case off {
      True -> "off"
      False -> "back"
    }
    <> " of "
    <> item
    <> " from "
    <> place(from)
    <> " to "
    <> place(to)
  case leg.refused, leg.swapped {
    Some(code), _ -> {
      let refusal =
        move <> " was refused by 0x056A with code " <> int.to_string(code)
      case off {
        True -> #(Fail, refusal)
        False -> #(Fail, item <> " is still in the bag: " <> refusal)
      }
    }
    None, True -> #(
      Fail,
      move
        <> " was answered by a swap 0x0568, so the bot named an occupied slot, not an empty one",
    )
    None, False ->
      case settled(leg, now_ms) {
        False -> #(NotSeen, "still waiting for the replies to " <> move)
        True -> judge_replies(leg, piece:, move:)
      }
  }
}

/// What the replies to a settled move say: no answer is NOT SEEN, an answer with a missing
/// 0x093A or a missing 0x0933 of a drawn piece is FAIL.
fn judge_replies(
  leg: Leg,
  piece piece: Piece,
  move move: String,
) -> #(Verdict, String) {
  let window = int.to_string(reply_window_ms) <> " ms"
  case leg.moved {
    False -> #(
      NotSeen,
      "no answer by 0x0569 to " <> move <> " came within " <> window,
    )
    True -> {
      let stats = case leg.stats {
        True -> []
        False -> [
          "no 0x093A of the bot's own unit named a property of "
          <> piece.name
          <> " ("
          <> string.join(list.map(piece.property_ids, int.to_string), ", ")
          <> ")",
        ]
      }
      let look = case leg.look || !piece.drawn {
        True -> []
        False -> [
          "no 0x0933 of the bot's own unit named slot "
          <> int.to_string(piece.item_slot_id),
        ]
      }
      case list.append(stats, look) {
        [] -> #(Pass, move <> " was answered by 0x0569 and shown")
        missing -> #(
          Fail,
          move
            <> " was answered by 0x0569, but "
            <> string.join(missing, " and ")
            <> " within "
            <> window,
        )
      }
    }
  }
}

fn place(place: ItemPlace) -> String {
  case place.location == worn_location {
    True -> "worn slot " <> int.to_string(place.bag_index)
    False -> "bag slot " <> int.to_string(place.bag_index)
  }
}

/// The line a person reads for an outcome.
pub fn line(outcome outcome: Outcome) -> String {
  "equip "
  <> outcome.piece.name
  <> ": "
  <> cast_checks.word(verdict: outcome.verdict)
  <> ". "
  <> outcome.reason
}
