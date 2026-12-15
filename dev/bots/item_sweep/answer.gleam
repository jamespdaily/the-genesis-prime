//// What the server answered to the use of one item: the answer of the spell the use starts
//// (`spell_sweep/answer.classify`, read from the cast frames 0x7fd, 0x7fc, 0x7ff, 0x7fe and
//// 0x7f4) and what became of the item (0x17F, 0x148). A bot that never sent a use, or never held
//// the item, has the answer of its own.

import bots/spell_sweep/answer.{type Timed} as spell_answer
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list

/// What became of the granted item after the use.
pub type Item {
  /// A 0x148 removed the item: its use consumed it.
  Removed
  /// A 0x17F gave the stack a lower count.
  CountLowered
  /// Neither came: the item is still held as it was.
  Kept
}

/// The server's answer to the use of an item.
pub type Answer {
  /// The use was sent: the spell's answer and what became of the item.
  Used(cast: spell_answer.Answer, item: Item)
  /// The bot sent no use: the client sends none for an item whose spell has no row.
  NotSent
  /// The bot sent no use: the item was not put in its bag, so there was nothing to use.
  NotGranted
}

/// The answer the frames give to the use `client_cast_id` of the spell `spell4_id` sent at
/// `sent_ms`.
pub fn classify(
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  sent_ms sent_ms: Int,
  seen seen: List(Timed),
  frames frames: List(Frame),
  item_guid item_guid: Int,
  granted_count granted_count: Int,
) -> Answer {
  let _ = #(
    client_cast_id,
    spell4_id,
    sent_ms,
    seen,
    frames,
    item_guid,
    granted_count,
  )
  todo as "the answer to an item's use"
}

/// What the frames say became of the item with the guid.
pub fn item_of(
  frames frames: List(Frame),
  item_guid item_guid: Int,
  granted_count granted_count: Int,
) -> Item {
  let _ = #(frames, item_guid, granted_count)
  todo as "what became of the item"
}

/// Whether the use's answer is whole.
pub fn complete(answer answer: Answer) -> Bool {
  let _ = answer
  todo as "whether the answer is whole"
}

/// The word of an answer in the baseline.
pub fn word(answer answer: Answer) -> String {
  let _ = answer
  todo as "the word of the answer"
}

/// What became of the item as the baseline holds it.
pub fn detail(answer answer: Answer) -> String {
  let _ = answer
  todo as "the detail of the answer"
}

/// The answer as a person reads it.
pub fn describe(answer answer: Answer) -> String {
  let _ = answer
  todo as "the answer as text"
}
