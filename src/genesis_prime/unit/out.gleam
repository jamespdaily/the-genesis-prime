//// What the unit's rule returns beside its new state: the one vocabulary of what it does, in
//// the order it does it. Types only.
////
//// ```
//// unit rule: state, input ─▶ #(state, List(Out))
//// Out ─ Write ─────────────▶ the client, through the link
////     ─ TellMap, TellMove ─▶ the map's run, or a viewer's unit, with no answer awaited
////     ─ StartTimer, CancelTimer, Log
////     ─ ToCharacter ───────▶ the character
////     ─ End ───────────────▶ the connection ends, with the text logged as an error and a notice when there is one
//// ```
////
//// - The unit asks nothing and waits for nothing: a tell is the whole of what it sends another
////   process, and no state holds a wait. `TellMap` holds a `Request` of genesis_prime/unit/exchange
////   that wraps one of the map's tells (`map/message` `Told`), built by `genesis_prime/unit/tell`
////   `to_the_map`, so a new tell of the map is a variant of `Told` alone. The host logs an error for
////   a `TellMap` of any other request and sends nothing.
//// - The unit tells the run of its map (`TellMap`: its moves, readiness, stealth, life,
////   visibility, broadcasts, snapshots, landings, chat lines and creature tells) and a
////   viewer's unit (`TellMove`: a chunk of its move, the one tell between units).

import gleam/list
import gleam/option.{type Option}

import genesis_prime/character/message as character_message
import genesis_prime/data/message/disconnect_reason.{type DisconnectReason}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel, type TimerId}
import genesis_prime/shared/unit/move_stamp.{type Move}
import genesis_prime/unit/exchange.{type Request}

/// One thing the unit does.
pub type Out {
  /// A frame for the client: the link wraps it and writes it.
  Write(frame: Frame)
  /// A `Tell…` request for the run of the unit's map.
  TellMap(request: Request)
  /// A chunk of the unit's move for the unit of a viewer, stamped with the generation of the
  /// sight (genesis_prime/shared/unit/move_stamp).
  TellMove(to: UnitAddress, move: Move)
  StartTimer(timer: TimerId, after_ms: Int)
  CancelTimer(timer: TimerId)
  Log(level: LogLevel, text: String)
  /// What happened to the player, for the character to decide.
  ToCharacter(message: character_message.Message)

  /// The connection ends and `text` is logged as an error. With a `notice` the client is told
  /// the reason first (0x036A); with none it is not. A notice is made only by a copy the unit
  /// cannot take, as the sole out of its step (`take` `copied`). The character keeps the state
  /// the copy's step made; the place and health it saves are the unit's last report.
  End(text: String, notice: Option(DisconnectReason))
}

/// The frames among `outs`, in order: what the unit writes to the client.
pub fn frames(outs outs: List(Out)) -> List(Frame) {
  list.filter_map(outs, fn(out) {
    case out {
      Write(frame:) -> Ok(frame)
      TellMap(..)
      | TellMove(..)
      | StartTimer(..)
      | CancelTimer(..)
      | Log(..)
      | ToCharacter(..)
      | End(..) -> Error(Nil)
    }
  })
}
