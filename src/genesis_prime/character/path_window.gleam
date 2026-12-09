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
//// The change of the active path to an unlocked one, the client's request 0x06B2, its result
//// 0x06B3 and the 0x06BC that shows the new path (`opcode.0x6b2`, `opcode.0x6b3`,
//// `opcode.0x6bc`):
////
//// ```
//// 0x06B2(path, flag), in combat?, path, mask, time, tokens ─▶ decide_change ─▶ ChangeIgnored       no frame, one log line
////                                                                           ChangeRefused(code)  one 0x06B3(code)
////                                                                           ChangeAsks(Change)   the store sets path, time, tokens
//// the store's answer ─▶ change_saved_frames ─▶ 0x06B3(0), 0x0967 (a paid change), 0x06BC, the path log
//// ```
////
//// - **The check follows the client's own sender and caller**: a path below 4, then combat
////   (0x3F), then the active path (1, the server's own code), then a path not unlocked (0xA5),
////   then the cooldown: running with the flag clear is 0xA6, running with the flag set and fewer
////   tokens than the fee is 0xA4, running with the flag set and the fee held is a paid change;
////   a cooldown that ran out, or no change ever made, is a free change.
////   The cooldown and the fee are GameFormula 2366's `dataint0` (seconds) and `dataint01`.
//// - **A change time after the clock is a running cooldown**: the clock may have stepped back.
//// - **A change after the cooldown is free whatever the flag** (a marked guess: the client's
////   code does not say what the server does with a set flag once the cooldown ran out).
//// - **The days of the 0x06BC** are minus the time since the last change over a day, never above
////   0, and -1 when no change was made: the client takes its last change as now plus the days
////   (`opcode.0x6bc`).
//// - **A saved change sends** 0x06B3 with 0 first (the client clears its pending change), then
////   the new total for a paid change, then the 0x06BC of the new path (the handler of 0x06B3
////   does not check for a missing path, so the path comes straight after), then the path log of
////   the place. The order of the 0x0967 and the log is the server's choice.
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
import genesis_prime/data/message/float32
import genesis_prime/data/message/path_change_result.{PathChangeResult}
import genesis_prime/data/message/path_unlock_result.{PathUnlockResult}
import genesis_prime/data/message/player_path.{PlayerPath}
import genesis_prime/data/table/account_currency_type
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{AccountCurrencyTypeId, GameFormulaId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The AccountCurrencyType of the Service Token, the currency an unlock is paid in.
pub const service_token_type = 9

/// The GameFormula row whose `dataint0` is the token cost of an unlock (`opcode.0x6bd`).
pub const cost_formula = 2365

/// The GameFormula row whose `dataint0` is the cooldown of a path change in seconds and whose
/// `dataint01` is the tokens that skip it (`opcode.0x6b2`).
const change_formula = 2366

/// The result of a path the character holds already as its active path: the server's own code,
/// since the client's sender never sends it.
const same_path_code = 1

/// The result of a path the character has not unlocked (Path_Locked 165).
const locked_code = 0xA5

/// The result of a change inside the cooldown without the flag (Path_ChangeOnCooldown 166).
const on_cooldown_code = 0xA6

/// The result of a paid change with fewer tokens than the fee (Path_InsufficientFunds 164).
const change_too_few_tokens_code = 0xA4

/// The milliseconds of a day, the unit of the days 0x06BC carries.
const day_ms = 86_400_000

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

/// What the tables must hold at load for the unlock and the change: GameFormula rows 2365 and
/// 2366 and the AccountCurrencyType row of the Service Token.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the path unlock's cost",
      id: cost_formula,
    ),
    formula_requirement.row_present(
      from_table: "the path change's terms",
      id: change_formula,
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
  case path > 3 {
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

/// The Service Token total the account holds, 0 when it has no row.
pub fn tokens_held(
  account_currencies account_currencies: account_currency.AccountCurrencies,
) -> Int {
  account_currency.held(
    account_currencies:,
    account_currency_type_id: service_token_type,
  )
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

/// What the tables give the change of the active path: the cooldown the client waits and the
/// fee of skipping it, GameFormula row 2366's `dataint0` (seconds, held here in milliseconds)
/// and `dataint01`.
pub type ChangeTerms {
  ChangeTerms(cooldown_ms: Int, fee: Int)
}

/// What the check made of a request to change the active path.
pub type ChangeDecision {
  /// A path the client's own sender never sends (4 to 7): no frame, and `text` is the line
  /// the log takes.
  ChangeIgnored(text: String)
  /// A request the client's own code refuses: one 0x06B3 with `code`.
  ChangeRefused(code: Int)
  /// A change that is allowed: the store is asked to make it.
  ChangeAsks(change: Change)
}

/// What the store is asked to change: the active path, the time of the last change and the
/// Service Token total, from what the character holds to what it holds after. `fee` is 0 for a
/// free change, which reads and changes no token row.
pub type Change {
  Change(
    held_path: Int,
    path_after: Int,
    unlocked_paths: Int,
    held_changed_at: Option(Int),
    changed_at_after: Int,
    fee: Int,
    held: Int,
    after: Int,
  )
}

/// The terms of a path change, from GameFormula row 2366; no value when the tables lack the
/// row, which the load refuses (`requirements`).
pub fn change_terms(
  tables tables: table_store.Tables,
) -> Result(ChangeTerms, Nil) {
  result.map(
    game_formula.get(tables:, id: GameFormulaId(change_formula)),
    fn(row) {
      ChangeTerms(cooldown_ms: row.dataint0 * 1000, fee: row.dataint01)
    },
  )
}

/// The decision on a request to change to `path`, with the pay flag the client sent: from the
/// character's combat flag, its active path, its unlocked-paths mask, the time of its last
/// change and its Service Token total, at `now` in Unix milliseconds.
pub fn decide_change(
  terms terms: ChangeTerms,
  path path: Int,
  pays_to_skip_cooldown pays_to_skip_cooldown: Bool,
  in_combat in_combat: Bool,
  current_path current_path: Int,
  unlocked_paths unlocked_paths: Int,
  changed_at changed_at: Option(Int),
  tokens tokens: Int,
  now now: Int,
) -> ChangeDecision {
  let unlocked =
    int.bitwise_and(unlocked_paths, int.bitwise_shift_left(1, path)) != 0
  let cooling = case changed_at {
    Some(at) -> now - at < terms.cooldown_ms
    None -> False
  }
  let change = fn(fee) {
    ChangeAsks(Change(
      held_path: current_path,
      path_after: path,
      unlocked_paths:,
      held_changed_at: changed_at,
      changed_at_after: now,
      fee:,
      held: tokens,
      after: tokens - fee,
    ))
  }
  case path > 3 {
    True ->
      ChangeIgnored(
        text: "a path change for path "
        <> int.to_string(path)
        <> ", which the client never asks for",
      )
    False if in_combat -> ChangeRefused(code: in_combat_code)
    False if path == current_path -> ChangeRefused(code: same_path_code)
    False if !unlocked -> ChangeRefused(code: locked_code)
    False if !cooling -> change(0)
    False if !pays_to_skip_cooldown -> ChangeRefused(code: on_cooldown_code)
    False if tokens < terms.fee ->
      ChangeRefused(code: change_too_few_tokens_code)
    False -> change(terms.fee)
  }
}

/// The days 0x06BC carries: minus the time since the last change over a day, never above 0,
/// and -1 when no change was ever made. The client takes the time of its last change as now
/// plus the days.
pub fn change_days(changed_at changed_at: Option(Int), now now: Int) -> Float {
  case changed_at {
    None -> -1.0
    Some(at) if now - at <= 0 -> 0.0
    Some(at) -> float.negate(int.to_float(now - at) /. int.to_float(day_ms))
  }
}

/// The 0x06B3 of `result`.
pub fn change_result_frame(result result: Int) -> Frame {
  Frame(
    message_id: path_change_result.message_id,
    body: bit_stream.must(PathChangeResult(result:), path_change_result.encode),
  )
}

/// The 0x06BC of the active `path`, the experience on each of the four paths, the unlocked
/// mask and the `days` since the last change.
pub fn path_frame(
  path path: Int,
  experience experience: store.PathExperience,
  unlocked_paths unlocked_paths: Int,
  days days: Float,
) -> Frame {
  Frame(
    message_id: player_path.message_id,
    body: bit_stream.must(
      PlayerPath(
        path:,
        soldier_experience: experience.soldier,
        settler_experience: experience.settler,
        scientist_experience: experience.scientist,
        explorer_experience: experience.explorer,
        unlocked_paths:,
        last_path_change_days: float32.to_bits(days),
      ),
      player_path.encode,
    ),
  )
}

/// The frames of a saved change, in the order they are written: 0x06B3 with 0, the new total
/// for a paid change (`change.after`), the 0x06BC of the new path with the days 0.0 (the change
/// is made at this moment), then `path_log`, the frames of the new path's log.
pub fn change_saved_frames(
  change change: Change,
  experience experience: store.PathExperience,
  path_log path_log: List(Frame),
) -> List(Frame) {
  list.flatten([
    [change_result_frame(result: 0)],
    case change.fee > 0 {
      True -> [
        account_currency.total_frame(
          account_currency_type_id: service_token_type,
          total: change.after,
        ),
      ]
      False -> []
    },
    [
      path_frame(
        path: change.path_after,
        experience:,
        unlocked_paths: change.unlocked_paths,
        days: change_days(
          changed_at: Some(change.changed_at_after),
          now: change.changed_at_after,
        ),
      ),
    ],
    path_log,
  ])
}

/// The name of a path change in a log line or a refusal: the change to the path it saves.
pub fn change_named(change change: Change) -> String {
  "the path change to the path " <> int.to_string(change.path_after)
}
