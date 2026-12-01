//// Looks at a mailbox without waiting, for the test that can say why the
//// message is there (or why none can be): the test took a signal that its
//// sender sent after the message, the sender is this process, or the
//// operation that would send it has returned. A message that arrives from
//// another process with no such ordering is waited for (`open_wait.received`);
//// a look at that moment passes or fails by timing.
////
//// ```
//// reason ──► look / look_selected / message / nothing / drained
////             └─ the mailbox as it is now: no wait, no bound
//// ```
////
//// The real-time rule (`ReceiveBound`) refuses a zero bound anywhere else in
//// `test/`, and refuses a call of these functions whose `because` is not a
//// plain, non-blank string written in the call.
////
//// Messages come out in the order they reached the mailbox. Erlang promises a
//// send order only per sender, so a test names the one sender whose signal it
//// took.

import gleam/erlang/process.{type Selector, type Subject}
import gleam/string

/// The next message of the subject if one is in the mailbox now. `because`
/// says why a message sent by the operation is there already; the rule reads
/// it, the look does not.
pub fn look(
  from subject: Subject(a),
  because _reason: String,
) -> Result(a, Nil) {
  process.receive(subject, 0)
}

/// The next message the selector selects if one is in the mailbox now.
pub fn look_selected(
  from selector: Selector(a),
  because _reason: String,
) -> Result(a, Nil) {
  process.selector_receive(selector, within: 0)
}

/// The next message of the subject, which must be there; when it is not, the
/// test fails naming `because`.
pub fn message(from subject: Subject(a), because reason: String) -> a {
  case look(subject, reason) {
    Ok(message) -> message
    Error(Nil) -> panic as { "no message was there, though " <> reason }
  }
}

/// Shows that no message of the subject is there; when one is, the test fails
/// naming `because` and the message.
pub fn nothing(on subject: Subject(a), because reason: String) -> Nil {
  case look(subject, reason) {
    Error(Nil) -> Nil
    Ok(stray) ->
      panic as {
        "a message was there, though "
        <> reason
        <> ": "
        <> string.inspect(stray)
      }
  }
}

/// Every message of the subject in the mailbox now, in the order they reached
/// it. Mail of other subjects stays where it is.
pub fn drained(from subject: Subject(a), because reason: String) -> List(a) {
  case look(subject, reason) {
    Ok(message) -> [message, ..drained(subject, reason)]
    Error(Nil) -> []
  }
}
