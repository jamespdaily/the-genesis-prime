//// What every client connection's rule asks other processes, what comes back, and what
//// taking one request, frame or answer decided: the platform's half of a connection
//// rule's vocabulary (genesis_prime/platform/client_connection holds what every rule does with it).
//// The store, the hand-off and the sessions are asked by every rule; whatever else a rule
//// asks and is answered is the rule's own `game` type (`AskGame`, `FromGame`), which this
//// module never names. Types only (`code_rule/import_rule`, row `MessageModule`).

import genesis_prime/platform/account_session
import genesis_prime/platform/hand_off
import genesis_prime/platform/step/step.{type ConnectionEffect, type Effect}
import genesis_prime/platform/store/store

/// What a connection rule asks: the platform's processes, or the game's part.
pub type Request(ask) {
  AskStore(request: store.Request)
  AskHandOff(message: hand_off.Message)
  AskSessions(message: account_session.Message)
  /// An ask of the game's part, which the rule's directory sends to its process.
  AskGame(ask: ask)
}

/// What comes back from an ask, by the process asked.
pub type Answer(answer) {
  FromStore(answer: store.Answer)
  FromHandOff(answer: hand_off.Answer)
  FromSessions(answer: account_session.Outgoing)
  FromGame(answer: answer)
}

/// What taking one request or frame, or one answer, decided.
pub type Handled(session, ask) {
  /// Go on to the next request or frame in the bytes.
  Continue(
    session: session,
    effects: List(Effect(ConnectionEffect(Request(ask)))),
  )
  /// Carry out the effects, then ask; what follows in the bytes waits.
  Asking(
    session: session,
    effects: List(Effect(ConnectionEffect(Request(ask)))),
    ask: step.Ask(Request(ask)),
  )
  /// Carry out the effects, then take no frame until another input. The
  /// effects of a rule that ends the connection hold `Stop`; one that waits for
  /// a timer or a process holds none.
  Done(session: session, effects: List(Effect(ConnectionEffect(Request(ask)))))
}
