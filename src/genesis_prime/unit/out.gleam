//// What the unit's rule returns beside its new state: the one vocabulary of what it does, in
//// the order it does it (the Design of #1483, 4.6 and 6.1). Types only.
////
//// ```
//// unit rule: state, input ─▶ #(state, List(Out))
//// Out ─ Write ─────────────▶ the client, through the link
////     ─ TellMap, TellUnit ─▶ the map's run, or a viewer's unit, with no answer awaited
////     ─ StartTimer, CancelTimer, Log
////     ─ ToCharacter ───────▶ the character
////     ─ End ───────────────▶ the connection ends, with the text logged as an error
//// ```
////
//// - The unit asks nothing and waits for nothing: no constructor here asks, and no state
////   holds a wait. A tell is the whole of what it sends another process.
//// - The tells are the `Tell…` requests of genesis_prime/link/exchange `Request`: the unit
////   tells the run of its map (`TellMap`: its moves, readiness, stealth, life, visibility,
////   broadcasts, snapshots, landings, chat lines and creature tells) and a viewer's unit
////   (`TellUnit`: its move chunks); the host turns each into the effect that sends it.

import genesis_prime/character/message as character_message
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/link/exchange.{type Request}
import genesis_prime/step.{type LogLevel, type TimerId}
import genesis_prime/world_map/unit_address.{type UnitAddress}

/// One thing the unit does.
pub type Out {
  /// A frame for the client: the link wraps it and writes it.
  Write(frame: Frame)
  /// A `Tell…` request for the run of the unit's map.
  TellMap(request: Request)
  /// A `Tell…` request for the unit of a viewer.
  TellUnit(to: UnitAddress, request: Request)
  StartTimer(timer: TimerId, after_ms: Int)
  CancelTimer(timer: TimerId)
  Log(level: LogLevel, text: String)
  /// What happened to the player, for the character to decide.
  ToCharacter(message: character_message.Message)
  /// A bug of the server's: the connection ends and `text` is logged as an error.
  End(text: String)
}
