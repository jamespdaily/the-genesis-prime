//// Where a unit is in its entry: the type the unit's state will hold (`unit/state.State.stage`)
//// and the rules of `unit/entry` read. Types only.
////
//// ```
//// start ─▶ Entering ── Begin(block) ─▶ Entered
////             │                           │
////             └─ Leave | Left | MapEnded | CharacterEnded ─▶ Ended ◀─ the same, once Entered
//// ```
////
//// `unit/take` ends the unit at its leave, its map's end and its character's end, and when the
//// map answers the leave (`Left`); an `Ended` unit drops the client's messages, the sends and the
//// timers, and still takes the character's messages and the map's end.

import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/unit/life/player_life

/// The unit's entry.
pub type Stage {
  /// Started and not yet begun: the client has been sent nothing of this unit. The unit takes
  /// each input and changes its state as it does when entered, but a `Write` it makes waits in
  /// `held` (in the order the unit made it) for `begin` to write after the burst. What is not a
  /// write (a tell, a timer, a log) is carried out at once: the client sees none of it.
  /// `life` is what the player's life decided at entry (`player_life.entering`: the health
  /// timer, or the ghost's frames of a player saved dead), which the burst carries out at its
  /// place in the client's order.
  Entering(held: List(Frame), life: List(player_life.Effect))
  /// Begun: the burst is written and every input is taken and written as it comes.
  Entered
  /// Left: its cleanup is done and no burst is ever written for the unit, and a `Begin` that
  /// comes after is dropped. The unit is alive until the map's `Left`, its map's end or its
  /// character's end, and still answers the character's `ReportNow`.
  Ended
  /// Its last message is sent and its process stops: every input is dropped, a `ReportNow`
  /// too, which gets no answer by contract (the last message carried the final report).
  Stopped
}
