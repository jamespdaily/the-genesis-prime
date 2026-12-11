//// What a sitting bot says of the equip checks: each worn Novice piece moved to an empty bag
//// slot and back, and the replies the server sends judged.
////
//// ```
//// worn items ─▶ new ─▶ next_step ─▶ the bot sends 0x0182 ─▶ sent ─▶ took (replies) ─▶ outcomes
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
////   on a 0x0933 of its slot: display 0 after a move off, which empties the slot, and a display
////   that is not 0 after a move back (`opcode.0x933.empty_display`). The shield is not drawn,
////   so its move says nothing in a 0x0933. The order of the two is not judged.
//// - A bag index is the lowest set bit of its ItemSlot row's `equippedSlotFlags`; each row's id
////   is the 0x0933 slot.
//// - The property ids are the ones the server gives a worn Novice piece (`gear.bases`):
////   `Item2.novice_set` names what each piece gives (the armour Assault Rating, Base Health and
////   Armor; the weapon Assault and Support Rating; the shield its four shield properties) and
////   `player.level1_gear_properties` gives the ids 7, 35, 36, 42, 41, 175, 176 and 178. The
////   client never sums items into a unit, so which of them a move changes is this check's own
////   marked guess.
//// - The wait for a reply is `cast_checks.reply_window_ms`, a marked guess of this tooling.
//// - Gap: only worn Novice pieces are moved; a piece that is not worn is said so, and the
////   ability and other bags are not touched.

import bots/sitting_bot/cast_checks.{type Verdict, Fail, NotSeen, Pass}
import bots/sitting_bot/effects.{type EquipEffect}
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

/// The UnitProperty2 ids of which a move of a piece of armour changes any one.
const armour_properties = [7, 35, 42]

/// The seven pieces of a Novice set, in the order they are moved.
pub const pieces: List(Piece) = [
  Piece("chest", 0, 1, True, armour_properties),
  Piece("legs", 1, 2, True, armour_properties),
  Piece("shoulder", 3, 4, True, armour_properties),
  Piece("feet", 4, 5, True, armour_properties),
  Piece("hands", 5, 6, True, armour_properties),
  Piece("shield", 15, 43, False, [41, 175, 176, 178]),
  Piece("weapon", 16, 20, True, [35, 36]),
]

/// What the bot sends next: the move of the item `item_guid` of the piece from one place to
/// another.
pub type Step {
  Move(piece: Piece, item_guid: Int, from: ItemPlace, to: ItemPlace)
}

/// How the server answered a move: 0x0569, 0x0568 or 0x056A with its code.
pub type Answer {
  Moved
  Swapped
  Refused(code: Int)
}

/// The answer a reply is to the move of the item, if it is one: a 0x0569 that names the item, a
/// 0x0568 that names it as either of its two, or a 0x056A, whose guid the client does not read.
pub fn answer_to(
  effect effect: EquipEffect,
  item_guid item_guid: Int,
) -> Option(Answer) {
  case effect {
    effects.EquipMoved(item_guid: moved) if moved == item_guid -> Some(Moved)
    effects.EquipSwapped(first_guid:, second_guid:)
      if first_guid == item_guid || second_guid == item_guid
    -> Some(Swapped)
    effects.EquipRefused(code:) -> Some(Refused(code:))
    _ -> None
  }
}

/// A move sent and what has been read of it: its answer, the stats and the look that followed.
type Leg {
  Leg(step: Step, sent_ms: Int, answer: Option(Answer), stats: Bool, look: Bool)
}

/// What the rule has read and sent: the bot's unit, the items it wore and the bag slots it held
/// at the start, and the moves sent, the newest first.
pub opaque type State {
  State(
    own_unit_id: Int,
    worn: List(SharedItem),
    bag: Set(Int),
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
    bag: items
      |> list.filter(fn(item) { item.location == bag_location })
      |> list.map(fn(item) { item.bag_index })
      |> set.from_list,
    legs: [],
  )
}

/// The unit this rule reads the stats and the look of.
pub fn own_unit_id(state state: State) -> Int {
  state.own_unit_id
}

/// The bag slots that hold an item: those at the start, changed by each move off that was
/// answered by 0x0569 or whose answer did not come (a late answer is not read, but the server
/// may have moved the item, so its slot is not offered to another piece) and by each move back
/// that was answered by 0x0569, the oldest first.
fn occupied(state: State) -> Set(Int) {
  list.fold(list.reverse(state.legs), state.bag, fn(held, leg) {
    let Move(from:, to:, ..) = leg.step
    case leg.answer, moves_off(leg.step) {
      Some(Moved), True | None, True -> set.insert(held, to.bag_index)
      Some(Moved), False -> set.delete(held, from.bag_index)
      _, _ -> held
    }
  })
}

/// The guid of the item worn as the piece, if the bot wears one.
fn worn_guid(state: State, piece: Piece) -> Result(Int, Nil) {
  list.find(state.worn, fn(item) { item.bag_index == piece.bag_index })
  |> result.map(fn(item) { item.item_guid })
}

/// The first bag slot that holds no item.
fn first_empty(state: State) -> Result(Int, Nil) {
  let held = occupied(state)
  int.range(from: 0, to: bag_slots, with: [], run: fn(indexes, index) {
    [index, ..indexes]
  })
  |> list.reverse
  |> list.find(fn(index) { !set.contains(held, index) })
}

/// The moves sent for the piece, the oldest first.
fn legs_of(state: State, piece: Piece) -> List(Leg) {
  state.legs
  |> list.filter(fn(leg) { leg.step.piece.name == piece.name })
  |> list.reverse
}

/// Whether the move waits for nothing more: refused, swapped, answered with its stats and its
/// look (the look only of a drawn piece), or its window has ended.
fn settled(leg: Leg, now_ms: Int) -> Bool {
  case leg.answer {
    Some(Refused(_)) | Some(Swapped) -> True
    Some(Moved) -> leg.stats && { leg.look || !leg.step.piece.drawn }
    None -> False
  }
  || now_ms >= cast_checks.window_ends_ms(sent_ms: leg.sent_ms)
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
      case off.answer == Some(Moved) {
        True -> Ok(Move(piece:, item_guid:, from: off.step.to, to: home))
        False -> Error(Nil)
      }
    [_, ..] -> Error(Nil)
  }
}

/// The state after a step is sent at `at_ms`.
pub fn sent(state state: State, step step: Step, at_ms at_ms: Int) -> State {
  State(..state, legs: [
    Leg(step:, sent_ms: at_ms, answer: None, stats: False, look: False),
    ..state.legs
  ])
}

/// The state after the bot reads a reply at `at_ms`. Every reply belongs to the move in flight,
/// and only inside its window: a 0x0569 or 0x0568 when it names the item, a 0x056A when the move
/// is not yet answered (the client does not read the guid it carries), the stats when they name
/// one of the piece's property ids, the look when it names the slot of the piece with display 0
/// after a move off and a display that is not 0 after a move back.
pub fn took(
  state state: State,
  effect effect: EquipEffect,
  at_ms at_ms: Int,
) -> State {
  case effect {
    effects.EquipMoved(..)
    | effects.EquipSwapped(..)
    | effects.EquipRefused(..) ->
      case state.legs {
        [leg, ..older] ->
          case
            unanswered(leg)
            && cast_checks.inside_window(sent_ms: leg.sent_ms, at_ms:),
            answer_to(effect:, item_guid: leg.step.item_guid)
          {
            True, Some(answer) ->
              State(..state, legs: [Leg(..leg, answer: Some(answer)), ..older])
            _, _ -> state
          }
        [] -> state
      }
    effects.EquipFlagged(..) -> state
    effects.EquipStats(property_ids:) ->
      in_flight(
        state,
        at_ms,
        fn(leg) {
          list.any(property_ids, list.contains(leg.step.piece.property_ids, _))
        },
        fn(leg) { Leg(..leg, stats: True) },
      )
    effects.EquipLook(visuals:) ->
      in_flight(
        state,
        at_ms,
        fn(leg) { list.any(visuals, shows_direction(leg, _)) },
        fn(leg) { Leg(..leg, look: True) },
      )
  }
}

/// Whether the visual is the look the move should bring: the piece's slot with display 0 after
/// a move off, and with a display that is not 0 after a move back (`opcode.0x933.empty_display`).
fn shows_direction(leg: Leg, visual: #(Int, Int)) -> Bool {
  let #(slot, display) = visual
  slot == leg.step.piece.item_slot_id && { display == 0 } == moves_off(leg.step)
}

/// Whether the move is a move off to the bag, not a move back to the worn slot.
fn moves_off(step: Step) -> Bool {
  step.to.location == bag_location
}

fn unanswered(leg: Leg) -> Bool {
  option.is_none(leg.answer)
}

/// The state with the move in flight changed by `change`, when a frame read at `at_ms` is inside
/// its window and `wanted` holds of it.
fn in_flight(
  state: State,
  at_ms: Int,
  wanted: fn(Leg) -> Bool,
  change: fn(Leg) -> Leg,
) -> State {
  case state.legs {
    [leg, ..older] ->
      case
        cast_checks.inside_window(sent_ms: leg.sent_ms, at_ms:) && wanted(leg)
      {
        True -> State(..state, legs: [change(leg), ..older])
        False -> state
      }
    [] -> state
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
  let off = moves_off(leg.step)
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
  case leg.answer {
    Some(Refused(code:)) -> {
      let refusal =
        move <> " was refused by 0x056A with code " <> int.to_string(code)
      case off {
        True -> #(Fail, refusal)
        False -> #(Fail, item <> " is still in the bag: " <> refusal)
      }
    }
    Some(Swapped) -> #(
      Fail,
      move
        <> " was answered by a swap 0x0568, so the bot named an occupied slot, not an empty one",
    )
    Some(Moved) | None ->
      case settled(leg, now_ms) {
        False -> #(NotSeen, "still waiting for the replies to " <> move)
        True -> judge_replies(leg, piece:, move:, off:)
      }
  }
}

/// What the replies to a settled move say: no answer is NOT SEEN, an answer with a missing
/// 0x093A or a missing 0x0933 of a drawn piece (display 0 for a move off, not 0 for a move back)
/// is FAIL.
fn judge_replies(
  leg: Leg,
  piece piece: Piece,
  move move: String,
  off off: Bool,
) -> #(Verdict, String) {
  let window = int.to_string(cast_checks.reply_window_ms) <> " ms"
  case leg.answer {
    Some(Moved) -> {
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
          <> int.to_string(piece.item_slot_id)
          <> case off {
            True -> " with display 0"
            False -> " with a display that is not 0"
          },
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
    Some(_) | None -> #(
      NotSeen,
      "no answer by 0x0569 to " <> move <> " came within " <> window,
    )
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
