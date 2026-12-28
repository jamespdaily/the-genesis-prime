//// The unit's side of a duel.

import genesis_prime/map/message.{type DuelNews}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state

/// 0xEC.
pub fn requested(
  entered entered: unit_state.State,
) -> #(unit_state.State, List(Out)) {
  #(entered, [])
}

/// 0xE9.
pub fn declined(
  entered entered: unit_state.State,
) -> #(unit_state.State, List(Out)) {
  #(entered, [])
}

/// The map's news of a duel.
pub fn told(
  entered entered: unit_state.State,
  news _news: DuelNews,
) -> #(unit_state.State, List(Out)) {
  #(entered, [])
}

/// The message of the news.
pub fn frame_of(news _news: DuelNews) -> Frame {
  Frame(message_id: 0, body: <<>>)
}
