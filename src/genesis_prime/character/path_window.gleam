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

import genesis_prime/character/account_currency
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/path_unlock_result.{PathUnlockResult}
import genesis_prime/data/table/account_currency_type
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{AccountCurrencyTypeId, GameFormulaId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/int
import gleam/result

/// The AccountCurrencyType of the Service Token, the currency an unlock is paid in.
pub const service_token_type = 9

/// The GameFormula row whose `dataint0` is the token cost of an unlock (`opcode.0x6bd`).
const cost_formula = 2365

/// The result the client's caller sends when the character is in combat.
const in_combat_code = 0x3F

/// The result of a path the character has unlocked already.
const already_unlocked_code = 0xA2

/// The result of a character with fewer tokens than the cost.
const too_few_tokens_code = 0xA3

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
  [
    formula_requirement.row_present(
      from_table: "the path unlock's cost",
      id: cost_formula,
    ),
    table_store.Requirement(
      from_table: "the path unlock's currency",
      column: "AccountCurrencyType id",
      to_table: "AccountCurrencyType",
      missing: fn(tables) {
        case
          account_currency_type.get(
            tables:,
            id: AccountCurrencyTypeId(service_token_type),
          )
        {
          Ok(_) -> []
          Error(Nil) -> [service_token_type]
        }
      },
    ),
  ]
}

/// The token cost of an unlock, the `dataint0` of GameFormula 2365; no value when the tables
/// lack the row, which the load refuses (`requirements`).
pub fn cost(tables tables: table_store.Tables) -> Result(Int, Nil) {
  result.map(
    game_formula.get(tables:, id: GameFormulaId(cost_formula)),
    fn(row) { row.dataint0 },
  )
}

/// The name of an unlock in a log line or a refusal: the path unlock to the mask it saves.
pub fn named(unlock unlock: Unlock) -> String {
  "the path unlock to the mask " <> int.to_string(unlock.paths_after)
}

/// The decision on a request for `path`: from the character's combat flag, its unlocked-paths
/// mask and its Service Token total, against `cost`.
pub fn decide(
  cost cost: Int,
  path path: Int,
  in_combat in_combat: Bool,
  unlocked_paths unlocked_paths: Int,
  tokens tokens: Int,
) -> Decision {
  let bit = int.bitwise_shift_left(1, path)
  let held = int.bitwise_and(unlocked_paths, bit) != 0
  case path < 0 || path > 3 {
    True ->
      Ignored(
        text: "a path unlock for path "
        <> int.to_string(path)
        <> ", which the client never asks for",
      )
    False if in_combat -> Refused(code: in_combat_code)
    False if held -> Refused(code: already_unlocked_code)
    False if tokens < cost -> Refused(code: too_few_tokens_code)
    False ->
      Asks(Unlock(
        held_paths: unlocked_paths,
        paths_after: int.bitwise_or(unlocked_paths, bit),
        held: tokens,
        after: tokens - cost,
      ))
  }
}

/// The frames of a saved unlock, in the order they are written: the new token total, then the
/// new mask with result 0.
pub fn saved_frames(unlock unlock: Unlock) -> List(Frame) {
  [
    account_currency.total_frame(
      account_currency_type_id: service_token_type,
      total: unlock.after,
    ),
    result_frame(result: 0, unlocked_paths: unlock.paths_after),
  ]
}

/// The 0x06BE of `result` and the character's mask: a refusal's code with the mask the
/// character holds, or 0 with the new mask.
pub fn result_frame(
  result result: Int,
  unlocked_paths unlocked_paths: Int,
) -> Frame {
  Frame(
    message_id: path_unlock_result.message_id,
    body: bit_stream.must(
      PathUnlockResult(result:, unlocked_paths:),
      path_unlock_result.encode,
    ),
  )
}
