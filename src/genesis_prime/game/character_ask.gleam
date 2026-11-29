//// The character's asks and how each ends (the Design of #1483, 4.8 and 4.9): one table, kind
//// by outcome. A pure rule, read by genesis_prime/game/character_rule at an `Answered` and by
//// the host, which waits for the answer.
////
//// ```
//// kind ───────────────── outcome ──────────────────────────────────────────▶ next
//// TurningIn   an answer of the turn-in ─▶ Read   (quest_turn_in.answered: saved, or not saved)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8, the pending work discarded,
////                                                nothing saved (the store may be committing)
//// SavingPlace an answer of the save    ─▶ Read   (movement.saved: the lines)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ WarnsAndGoesOn   a warning, then `then` goes on
//// either      the server began stopping ─▶ Stopped
////             an answer none it asked   ─▶ NotAsked
//// ```
////
//// - **Each later kind is a row**: 7b1 adds the item moves, the buys and sells and the currency
////   (an item move whose wait ended without an answer saves the place), 7b2 the spend, 7c2 the
////   summon, the join and the leave.
//// - **The settle deadline is read from this table** at part 11a: each kind's longest wait.

import genesis_prime/game/quest_turn_in.{type TurnIn}
import genesis_prime/game/shown
import genesis_prime/message/disconnect_reason.{type DisconnectReason}
import genesis_prime/step.{type LogLevel}
import genesis_prime/store
import gleam/option.{type Option}

/// What a save of the player's place is for, so its answer knows what comes next.
pub type AfterSave {
  /// The save the timer asked for: the player goes on playing.
  Playing
  /// The connection ends once the save is answered, whatever the answer: `notice` is written
  /// first when there is one, then the connection stops.
  Leaving(notice: Option(DisconnectReason))
  /// The player camps: once the save is answered, whatever the answer, the map's run is asked
  /// to take the player out.
  Camped
}

/// An ask the character has out. It is held in the state while it is out, and the next message
/// of the character is its answer.
pub type Kind {
  /// A turn-in the store is asked to save, made against `facts` (the place and life the ask
  /// carries, and what its answer counts), for the client's intent `seq` when a 0x035D asked it
  /// and for none when the server completes the quest.
  TurningIn(turn_in: TurnIn, facts: shown.Facts, seq: Option(Int))
  /// The place saved, with a report the unit gave, and what follows the answer.
  SavingPlace(then: AfterSave)
}

/// How an ask ended, as the shell tells the character.
pub type Outcome {
  /// The store answered.
  Answered(answer: store.Answer)
  /// A process the ask did not ask answered.
  Misdirected
  /// The asked process was not running.
  NotRunning
  /// The asked process ended before it answered.
  EndedBeforeAnswer
  /// No answer came before the deadline: it is not known whether the asked process acted.
  NoAnswerInTime
  /// The server began stopping, so the shell stopped waiting.
  StoppedWaiting
}

/// What an ended ask does next.
pub type Next {
  /// The answer is the ask's own: the rule of the kind reads it.
  Read(answer: store.Answer)
  /// There is no answer to read and the player goes on, with this line first; what follows the
  /// ask (`AfterSave`) is as if it had answered.
  WarnsAndGoesOn(level: LogLevel, text: String)
  /// The connection ends with reason 8 and the ask's pending work is discarded: nothing more
  /// is saved, for the store may be committing it.
  Lost(text: String)
  /// The server began stopping: the connection stops waiting.
  Stopped
  /// The answer is none this ask asked: reason 8, a server's bug.
  NotAsked(text: String)
}

/// What the ask `kind` does at `outcome`.
pub fn next(kind _kind: Kind, outcome _outcome: Outcome) -> Next {
  panic as "part 7a2, phase 2"
}
