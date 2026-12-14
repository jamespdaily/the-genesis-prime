//// What the server answered to one press, read from the frames inside the reply window.

import bots/sitting_bot/effects.{type Effect}
import gleam/option.{type Option}

/// A message of the server and the milliseconds, on the bot's clock, at which the bot read it.
pub type Timed {
  Timed(at_ms: Int, effect: Effect)
}

/// The server's answer to a press.
pub type Answer {
  /// A cast started (0x7ff), went with rows (0x7f4) or not yet, and finished (0x7fe) or not.
  Cast(went_rows: Option(Int), finished: Bool)
  /// The press was confirmed (0x7fd) and no cast started; whether a go followed.
  Confirmed(went: Bool)
  /// The press was refused (0x7fc) with this result.
  Refused(result: Int)
  /// A go with no row: no unit was in reach.
  NoTargetInReach
  /// No frame for the press inside the reply window.
  NoAnswer
  /// The bot sent nothing: the client sends 0x9b for this ability, which the schema lacks.
  NotPressable
}

/// The answer the frames give to the press `client_cast_id` of the spell `spell4_id` sent at
/// `sent_ms`.
pub fn classify(
  client_cast_id _client_cast_id: Int,
  spell4_id _spell4_id: Int,
  sent_ms _sent_ms: Int,
  seen _seen: List(Timed),
) -> Answer {
  panic as "the classification is built in a later commit"
}

/// How long a cast that started took, from its start to its finish, when both were read.
pub fn span_ms(seen _seen: List(Timed)) -> Option(Int) {
  panic as "built in a later commit"
}

/// Whether the frames seen already hold the whole answer, so the bot need not wait out the window.
pub fn complete(answer _answer: Answer) -> Bool {
  panic as "built in a later commit"
}

/// The answer as a person reads it.
pub fn describe(answer _answer: Answer) -> String {
  panic as "built in a later commit"
}

/// The answer as the baseline file holds it.
pub fn word(answer _answer: Answer) -> String {
  panic as "built in a later commit"
}
