//// The unlock of a path in the path window: the client's request 0x06BD, the check that
//// decides it and the 0x06BE that answers it (`opcode.0x6bd`, `opcode.0x6be`).
////
//// ```
//// 0x06BD(path), in combat?, held mask, held tokens ─▶ decide ─▶ Ignored          no frame, one log line
////                                                              Refused(code)    one 0x06BE(code, held mask)
////                                                              Asks(Unlock)     the store debits and sets the mask
//// the store's answer (the total after)             ─▶ saved_frames ─▶ 0x0967(type 9, total), 0x06BE(0, new mask)
//// ```
////
//// - **The check follows the client's own sender and caller**: a path below 4, then combat
////   (0x3F), then a path already unlocked (0xA2), then fewer tokens than the cost (0xA3).
//// - **The cost** is GameFormula 2365's `dataint0` (60), paid in AccountCurrencyType 9,
////   the Service Token, as the client's sender reads them.
//// - **A refusal is one 0x06BE** with the character's whole mask. The client ignores the mask
////   when the result is not 0, so carrying the true one is the server's choice.
//// - **A saved unlock sends the new total first**, then the new mask: the client redraws the
////   window on 0x06BE and ignores its code, so the total is current when it does. The client
////   does not settle the order, so it is the server's choice.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}

/// The AccountCurrencyType of the Service Token, the currency an unlock is paid in.
pub const service_token_type = 9

/// What the check made of a request.
pub type Decision {
  /// A path the client's own caller never sends (4 to 7): no frame, and `text` is the line the
  /// log takes.
  Ignored(text: String)
  /// A request the client's own code refuses: one 0x06BE with `code` and the held mask.
  Refused(code: Int)
  /// An unlock that is allowed: the store is asked to make it.
  Asks(unlock: Unlock)
}

/// What the store is asked to change: the mask and the token total, from what the character
/// holds to what it holds after.
pub type Unlock {
  Unlock(held_paths: Int, paths_after: Int, held: Int, after: Int)
}

/// What the tables must hold at load for the unlock: GameFormula row 2365 and the
/// AccountCurrencyType row of the Service Token.
pub fn requirements() -> List(table_store.Requirement) {
  panic as "not written"
}

/// The token cost of an unlock, the `dataint0` of GameFormula 2365.
pub fn cost(tables _tables: table_store.Tables) -> Int {
  panic as "not written"
}

/// The decision on a request for `path`: from the character's combat flag, its unlocked-paths
/// mask and its Service Token total, against `cost`.
pub fn decide(
  cost _cost: Int,
  path _path: Int,
  in_combat _in_combat: Bool,
  unlocked_paths _unlocked_paths: Int,
  tokens _tokens: Int,
) -> Decision {
  panic as "not written"
}

/// The 0x06BE of a refusal: `code` and the character's whole mask.
pub fn refused_frame(
  code _code: Int,
  unlocked_paths _unlocked_paths: Int,
) -> Frame {
  panic as "not written"
}

/// The frames of a saved unlock, in the order they are written: the new token total, then the
/// new mask with result 0.
pub fn saved_frames(unlock _unlock: Unlock) -> List(Frame) {
  panic as "not written"
}
