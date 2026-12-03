//// What the scripted bots (`item_bot`, `quest_bot`) share: reading the frames one
//// message kind came in.

import genesis_prime/data/message/enter_world
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list

/// Every frame of the message id, decoded as the client's reader reads it, in the
/// order they came; a body the reader refuses stops the test, since the server
/// wrote it.
pub fn decoded(
  frames: List(Frame),
  message_id: Int,
  decode: fn(BitArray) -> Result(a, e),
) -> List(a) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == message_id {
      True -> {
        let assert Ok(message) = decode(frame.body)
          as "the client's reader reads a message the server wrote"
        Ok(message)
      }
      False -> Error(Nil)
    }
  })
}

/// The frames up to the `nth` 0xAD (enter world) and the frames after it; with 0, none up to
/// it and all after. A run that departed holds two: the entry's and the landing's, so 2 splits
/// the entry's frames from the landing's. A run with fewer than `nth` has all its frames in the
/// first list.
pub fn at_enter_world(
  frames: List(Frame),
  nth nth: Int,
) -> #(List(Frame), List(Frame)) {
  let #(through, after, _) =
    list.fold(frames, #([], [], 0), fn(held, frame) {
      let #(through, after, entered) = held
      case entered >= nth {
        True -> #(through, [frame, ..after], entered)
        False ->
          case frame.message_id == enter_world.message_id {
            True -> #([frame, ..through], after, entered + 1)
            False -> #([frame, ..through], after, entered)
          }
      }
    })
  #(list.reverse(through), list.reverse(after))
}

/// How many 0xAD the frames hold.
pub fn enter_worlds_in(frames: List(Frame)) -> Int {
  list.count(frames, fn(frame) { frame.message_id == enter_world.message_id })
}
