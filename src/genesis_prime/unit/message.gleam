//// What the unit takes from the link and the character: its inbox (the Design of #1483, 4.2 and
//// 4.3). While the unit is part of the connection's own process, the host delivers each message
//// at once, in the order the sender's step made it, and takes the unit's answer before the next
//// input. Types only (`code_rule/import_rule`, row `MessageModule`).
////
//// ```
//// link ─ Client(seq, intent) ─▶ unit ─ Forwarded(seq, intent, facts) ─▶ character
//// character ─ Copy(revision, change, before) ─▶ unit ─ Applied(from, kind, revision) ─▶ character
//// character ─ ReportNow(request) ─▶ unit ─ Reported(from, request, report) ─▶ character
//// character ─ Release(unit_id) ─▶ unit ─ tells its map
//// character ─ Leave ─▶ unit (its viewers, casts and timers end), then Leave(unit) ─▶ map
//// ```
////
//// - **A copy is the character's value of something the unit reads** (genesis_prime/shared/copy).
////   The unit applies it only above the revision it holds, writes `before` first and then its
////   own frames of the change, and answers `Applied` (genesis_prime/game/copies).
//// - **The character's frames of the change ride in `before`** where the order is the unit's
////   burst after them (the answer of the ability builder before the spells its AMPs start; the
////   gain 0x1ac before 0x938); any frame the character writes after the unit's burst rides in
////   `Settled` (genesis_prime/link/message).
//// - **No message here names its sender yet.** The character has no address until part 8; the
////   unit has the one character it was made with. `Applied` names the unit
////   (genesis_prime/character/message), which is the pair the stale-sender rows need.

import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/intent/character as intent_character
import genesis_prime/shared/chat_tell.{type Said}
import genesis_prime/shared/copy.{type Change}

/// A message the unit takes.
pub type Message {
  /// A client intent the character decides after the unit has read the facts it needs
  /// (`CharacterAfterUnit` in genesis_prime/game/routing): the link numbered it `seq` and
  /// holds the client's next frame until the character settles that number. The unit reads
  /// the facts at the moment it takes it and forwards it (`Forwarded`).
  Client(seq: Int, intent: intent_character.Intent)
  /// The character's copy of one kind: applied only when `revision` is above the held one of
  /// that kind, after `before`, the character's frames that go first.
  Copy(revision: Int, change: Change, before: List(Frame))
  /// Report the place and health now: the character saves the player and numbered the save
  /// `request` (genesis_prime/character/message `Reported`).
  ReportNow(request: Int)
  /// The unit `unit_id` an objective counted is taken out of sight for everyone for the release
  /// time (`objective.ReleaseUnit`): the unit tells its map, after the frames before it.
  Release(unit_id: Int)
  /// The unit leaves its stay: its viewers, casts, strikes, resource and life timers and the
  /// stay's timers end as today's `world_left` ends them (the chat groups are the character's),
  /// then the character asks the map to take the player out. A camp writes no frame of its own
  /// here: 0x0594 is the link's (`link_message.ToSelect`).
  Leave
  /// A line of local chat the character accepted: the unit tells its map, which relays it to
  /// each player that sees the unit (genesis_prime/shared/chat_tell `Said`).
  Say(said: Said)
}
