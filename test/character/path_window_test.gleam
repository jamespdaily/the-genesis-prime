//// The unlock of a path in the path window (`genesis_prime/character/path_window`): the cost
//// the client's own sender reads, and the check that decides a request in the order of the
//// client's sender and its caller. Expected values come from these places.
//// - `opcode.0x6bd`, the sender 0x14056f550 and its caller 0x140521e00: the caller sends only a
////   path below 4 and gives 0x3F when the unit's in-combat word is set (`opcode.0x89a` is the
////   word's only setter); the sender gives 0xA2 (Path_AlreadyUnlocked 162) for a path already
////   unlocked and 0xA3 (Path_InsufficientFunds 163) when AccountCurrencyType 9 holds less than
////   GameFormula 2365's `dataint0`.
//// - Tables: GameFormula 2365's `dataint0` is 60 and AccountCurrencyType 9 is the Service Token.
//// - Where the server chooses: the log line of a path from 4 to 7, and that a refusal carries the
////   character's whole mask.
////
//// The change of the active path (`opcode.0x6b2`, `opcode.0x6b3`, `opcode.0x6bc`):
//// - The client's sender 0x14056f650 sends only a path below 4 that differs from the active one,
////   is unlocked and is out of combat, with the cooldown run out or the pay flag set; its caller
////   gives 0x3F in combat. The codes of `GameLib.CodeEnumGenericError` are 0xA4
////   (Path_InsufficientFunds), 0xA5 (Path_Locked) and 0xA6 (Path_ChangeOnCooldown).
//// - Tables: GameFormula 2366's `dataint0` is 1,800 seconds and its `dataint01` is 10 tokens.
//// - Where the server chooses (marked guesses): code 1 for the same path, a free change when the
////   pay flag is set after the cooldown ran out, and the order of the frames.
//// - The days of 0x06BC: the client takes the time of the last change as now plus the days
////   (`opcode.0x6bc`), so the server sends minus the time since the change over 86,400 seconds.

import genesis_prime/character/path_window.{
  Asks, Change, ChangeAsks, ChangeIgnored, ChangeRefused, ChangeTerms, Ignored,
  Refused, Unlock,
}
import genesis_prime/data/message/float32
import genesis_prime/data/table/account_currency_type
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{AccountCurrencyTypeId, GameFormulaId}
import genesis_prime/data/table/loader/store as table_store
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/fixture_tables
import tools/owned_test

pub fn path_unlock_cost_is_the_clients_service_token_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // The client's sender compares the token total with the `dataint0` of GameFormula 2365.
  let assert Ok(formula) = game_formula.get(tables:, id: GameFormulaId(2365))
    as "the client's GameFormula holds row 2365"
  assert formula.dataint0 == 60
    as "GameFormula 2365's dataint0 is the unlock's 60 tokens"
  let assert Ok(_) =
    account_currency_type.get(tables:, id: AccountCurrencyTypeId(9))
    as "the client's AccountCurrencyType holds row 9, the Service Token"
  assert path_window.service_token_type == 9
    as "the cost is paid in AccountCurrencyType 9"
  assert path_window.cost(tables:) == Ok(formula.dataint0)
    as "the cost the rule loads is the row's dataint0"
  assert list.flat_map(path_window.requirements(), fn(requirement) {
      requirement.missing(tables)
    })
    == []
    as "the requirements hold on the client's rows"
  // A table set without the row fails the load, so no unlock is decided against a guess.
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "GameFormula",
      id: 2365,
    )
    as "the client's table holds the row"
  assert fixture_tables.edited(
      rows:,
      entries: [game_formula.entry(), account_currency_type.entry()],
      requirements: path_window.requirements(),
      derivations: [],
    )
    == Error(table_store.RowMissing(
      from_table: "the path unlock's cost",
      column: "GameFormula id",
      to_table: "GameFormula",
      id: 2365,
    ))
    as "the sender reads the cost from GameFormula 2365, so a load without the row fails"
  // The Service Token row too.
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "AccountCurrencyType",
      id: 9,
    )
    as "the client's table holds the row"
  assert fixture_tables.edited(
      rows:,
      entries: [game_formula.entry(), account_currency_type.entry()],
      requirements: path_window.requirements(),
      derivations: [],
    )
    == Error(table_store.RowMissing(
      from_table: "the path unlock's currency",
      column: "AccountCurrencyType id",
      to_table: "AccountCurrencyType",
      id: 9,
    ))
    as "the sender reads currency 9, so a load without its row fails"
}

/// The decision on a request for `path` from a character holding `unlocked_paths` and `tokens`,
/// at the cost the client's table gives.
fn decided(
  path path: Int,
  in_combat in_combat: Bool,
  unlocked_paths unlocked_paths: Int,
  tokens tokens: Int,
) -> path_window.Decision {
  path_window.decide(cost: 60, path:, in_combat:, unlocked_paths:, tokens:)
}

pub fn a_path_unlock_is_decided_in_the_clients_order_by_the_pure_check_test() -> Nil {
  use <- owned_test.run(5000)
  // A path from 4 to 7 is never sent by the client's own caller: no frame, one log line that
  // names the path. It is decided before combat, the held mask and the tokens.
  list.each([4, 5, 6, 7], fn(path) {
    list.each(
      [#(False, 0b0001, 100), #(True, 0b0001, 100), #(True, 0b1111, 0)],
      fn(held) {
        let #(in_combat, unlocked_paths, tokens) = held
        let assert Ignored(text:) =
          decided(path:, in_combat:, unlocked_paths:, tokens:)
          as "a path from 4 to 7 is ignored whatever the rest holds"
        assert string.contains(text, "path " <> int.to_string(path))
          as "the log line names the path"
      },
    )
  })
  // The caller's combat check comes before the sender's: 0x3F, even when the path is held or
  // the tokens are short.
  list.each(
    [
      #(0b0001, 100, "the path is locked and the tokens are enough"),
      #(0b0101, 100, "the path is held"),
      #(0b0001, 0, "no tokens"),
      #(0b0101, 0, "the path is held and no tokens"),
    ],
    fn(held) {
      let #(unlocked_paths, tokens, why) = held
      assert decided(path: 2, in_combat: True, unlocked_paths:, tokens:)
        == Refused(code: 0x3F)
        as { "in combat, " <> why }
    },
  )
  // A path already unlocked, out of combat: 0xA2, before the tokens are looked at.
  assert decided(path: 2, in_combat: False, unlocked_paths: 0b0101, tokens: 100)
    == Refused(code: 0xA2)
    as "a held path is refused 0xA2"
  assert decided(path: 2, in_combat: False, unlocked_paths: 0b0101, tokens: 0)
    == Refused(code: 0xA2)
    as "a held path is refused 0xA2 before the tokens are read"
  assert decided(path: 0, in_combat: False, unlocked_paths: 0b0001, tokens: 60)
    == Refused(code: 0xA2)
    as "the active path's own bit is a held path"
  // A locked path with fewer than 60 tokens: 0xA3.
  list.each([0, 1, 59], fn(tokens) {
    assert decided(path: 2, in_combat: False, unlocked_paths: 0b0001, tokens:)
      == Refused(code: 0xA3)
      as { "a locked path with " <> int.to_string(tokens) <> " tokens" }
  })
  // No token row is a total of 0 to the rule (the held snapshot has no entry for type 9).
  assert decided(path: 3, in_combat: False, unlocked_paths: 0b0011, tokens: 0)
    == Refused(code: 0xA3)
    as "a missing token row is held as 0 tokens"
  // A locked path with 60 or more: the store is asked with the held and the new values.
  assert decided(path: 2, in_combat: False, unlocked_paths: 0b0001, tokens: 60)
    == Asks(Unlock(held_paths: 0b0001, paths_after: 0b0101, held: 60, after: 0))
    as "exactly the cost leaves 0"
  assert decided(path: 2, in_combat: False, unlocked_paths: 0b0001, tokens: 61)
    == Asks(Unlock(held_paths: 0b0001, paths_after: 0b0101, held: 61, after: 1))
    as "one over the cost leaves 1"
  assert decided(path: 3, in_combat: False, unlocked_paths: 0b0101, tokens: 100)
    == Asks(Unlock(
      held_paths: 0b0101,
      paths_after: 0b1101,
      held: 100,
      after: 40,
    ))
    as "the new mask keeps the paths already held"
  assert decided(path: 0, in_combat: False, unlocked_paths: 0b0010, tokens: 100)
    == Asks(Unlock(
      held_paths: 0b0010,
      paths_after: 0b0011,
      held: 100,
      after: 40,
    ))
    as "the check reads the mask, not the character's active path"
}

pub fn path_change_cooldown_and_fee_are_the_clients_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // The client's sender reads the cooldown from `dataint0` (seconds) and the fee from
  // `dataint01` of GameFormula 2366.
  let assert Ok(formula) = game_formula.get(tables:, id: GameFormulaId(2366))
    as "the client's GameFormula holds row 2366"
  assert formula.dataint0 == 1800
    as "GameFormula 2366's dataint0 is the cooldown's 1,800 seconds"
  assert formula.dataint01 == 10
    as "GameFormula 2366's dataint01 is the fee's 10 tokens"
  assert path_window.change_terms(tables:)
    == Ok(ChangeTerms(cooldown_ms: 1_800_000, fee: 10))
    as "the terms the rule loads are the row's, the cooldown in milliseconds"
  assert list.flat_map(path_window.requirements(), fn(requirement) {
      requirement.missing(tables)
    })
    == []
    as "the requirements hold on the client's rows"
  // A table set without the row fails the load, so no change is decided against a guess.
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "GameFormula",
      id: 2366,
    )
    as "the client's table holds the row"
  assert fixture_tables.edited(
      rows:,
      entries: [game_formula.entry(), account_currency_type.entry()],
      requirements: path_window.requirements(),
      derivations: [],
    )
    == Error(table_store.RowMissing(
      from_table: "the path change's terms",
      column: "GameFormula id",
      to_table: "GameFormula",
      id: 2366,
    ))
    as "the sender reads the cooldown and the fee from GameFormula 2366, so a load without the row fails"
}

/// The clock of the change tests, in whole milliseconds.
const now = 10_000_000_000

/// The cooldown of the client's rows, in milliseconds.
const cooldown = 1_800_000

/// The decision on a request to change to `path` at the client's rows (a cooldown of 1,800,000
/// ms and a fee of 10), at `now`.
fn change_decided(
  path path: Int,
  pays pays: Bool,
  in_combat in_combat: Bool,
  current_path current_path: Int,
  unlocked_paths unlocked_paths: Int,
  changed_at changed_at: option.Option(Int),
  tokens tokens: Int,
) -> path_window.ChangeDecision {
  path_window.decide_change(
    terms: ChangeTerms(cooldown_ms: cooldown, fee: 10),
    path:,
    pays_to_skip_cooldown: pays,
    in_combat:,
    current_path:,
    unlocked_paths:,
    changed_at:,
    tokens:,
    now:,
  )
}

pub fn a_path_change_is_decided_in_the_clients_order_by_the_pure_check_test() -> Nil {
  use <- owned_test.run(5000)
  // A path from 4 to 7 is never sent by the client's own sender: no frame, one log line that
  // names the path. It is decided before combat, the held mask and the cooldown.
  list.each([4, 5, 6, 7], fn(path) {
    list.each(
      [
        #(False, False, 0b0011, None, 100),
        #(True, True, 0b1111, Some(now - 1), 0),
        #(True, False, 0b0001, Some(now - cooldown), 100),
      ],
      fn(held) {
        let #(in_combat, pays, unlocked_paths, changed_at, tokens) = held
        let assert ChangeIgnored(text:) =
          change_decided(
            path:,
            pays:,
            in_combat:,
            current_path: 0,
            unlocked_paths:,
            changed_at:,
            tokens:,
          )
          as "a path from 4 to 7 is ignored whatever the rest holds"
        assert string.contains(text, "path " <> int.to_string(path))
          as "the log line names the path"
      },
    )
  })
  // The caller's combat check comes before everything the sender checks: 0x3F with the same
  // path, a locked path or a running cooldown as well.
  list.each(
    [
      #(0, 0b0011, Some(now - 1), "the same path with a running cooldown"),
      #(1, 0b0011, None, "a free change"),
      #(2, 0b0011, None, "a locked path"),
      #(2, 0b0111, Some(now - 1), "a running cooldown"),
    ],
    fn(held) {
      let #(path, unlocked_paths, changed_at, why) = held
      list.each([False, True], fn(pays) {
        assert change_decided(
            path:,
            pays:,
            in_combat: True,
            current_path: 0,
            unlocked_paths:,
            changed_at:,
            tokens: 100,
          )
          == ChangeRefused(code: 0x3F)
          as { "in combat, " <> why }
      })
    },
  )
  // The same path, out of combat: the server's own code 1, before the held mask and the
  // cooldown are read.
  assert change_decided(
      path: 1,
      pays: False,
      in_combat: False,
      current_path: 1,
      unlocked_paths: 0b0011,
      changed_at: None,
      tokens: 100,
    )
    == ChangeRefused(code: 1)
    as "the active path is refused with code 1"
  assert change_decided(
      path: 1,
      pays: True,
      in_combat: False,
      current_path: 1,
      unlocked_paths: 0b0011,
      changed_at: Some(now - 1),
      tokens: 100,
    )
    == ChangeRefused(code: 1)
    as "the active path is refused with code 1 inside a cooldown too"
  assert change_decided(
      path: 1,
      pays: False,
      in_combat: False,
      current_path: 1,
      unlocked_paths: 0b0001,
      changed_at: None,
      tokens: 100,
    )
    == ChangeRefused(code: 1)
    as "the same path is decided before the held mask"
  // A locked path: 0xA5, before the cooldown is read.
  list.each(
    [
      #(None, False, 100),
      #(Some(now - 1), True, 100),
      #(Some(now - 1), False, 0),
    ],
    fn(held) {
      let #(changed_at, pays, tokens) = held
      assert change_decided(
          path: 2,
          pays:,
          in_combat: False,
          current_path: 0,
          unlocked_paths: 0b0011,
          changed_at:,
          tokens:,
        )
        == ChangeRefused(code: 0xA5)
        as "a locked path is refused 0xA5 whatever the cooldown and the tokens"
    },
  )
  // A running cooldown with the flag clear: 0xA6, even with tokens to pay.
  assert change_decided(
      path: 1,
      pays: False,
      in_combat: False,
      current_path: 0,
      unlocked_paths: 0b0011,
      changed_at: Some(now - 1),
      tokens: 100,
    )
    == ChangeRefused(code: 0xA6)
    as "a running cooldown with the flag clear is refused 0xA6"
  // A running cooldown with the flag set and fewer than 10 tokens, or no token row (held as
  // 0): 0xA4.
  list.each([0, 1, 9], fn(tokens) {
    assert change_decided(
        path: 1,
        pays: True,
        in_combat: False,
        current_path: 0,
        unlocked_paths: 0b0011,
        changed_at: Some(now - 1),
        tokens:,
      )
      == ChangeRefused(code: 0xA4)
      as { "the flag set with " <> int.to_string(tokens) <> " tokens" }
  })
  // The flag set and 10 or more tokens: the store is asked for the fee, with the held total.
  assert change_decided(
      path: 1,
      pays: True,
      in_combat: False,
      current_path: 0,
      unlocked_paths: 0b0011,
      changed_at: Some(now - 1),
      tokens: 10,
    )
    == ChangeAsks(Change(
      held_path: 0,
      path_after: 1,
      unlocked_paths: 0b0011,
      held_changed_at: Some(now - 1),
      changed_at_after: now,
      fee: 10,
      held: 10,
      after: 0,
    ))
    as "exactly the fee leaves 0"
  assert change_decided(
      path: 3,
      pays: True,
      in_combat: False,
      current_path: 2,
      unlocked_paths: 0b1101,
      changed_at: Some(now - 1_000_000),
      tokens: 100,
    )
    == ChangeAsks(Change(
      held_path: 2,
      path_after: 3,
      unlocked_paths: 0b1101,
      held_changed_at: Some(now - 1_000_000),
      changed_at_after: now,
      fee: 10,
      held: 100,
      after: 90,
    ))
    as "the ask holds the mask, the held time and the total less the fee"
  // No change yet, or the whole cooldown since: a free change, whatever the flag and the
  // tokens; the ask has fee 0 and the total is not touched.
  list.each(
    [None, Some(now - cooldown), Some(now - cooldown - 1)],
    fn(changed_at) {
      list.each([False, True], fn(pays) {
        list.each([0, 9, 100], fn(tokens) {
          assert change_decided(
              path: 1,
              pays:,
              in_combat: False,
              current_path: 0,
              unlocked_paths: 0b0011,
              changed_at:,
              tokens:,
            )
            == ChangeAsks(Change(
              held_path: 0,
              path_after: 1,
              unlocked_paths: 0b0011,
              held_changed_at: changed_at,
              changed_at_after: now,
              fee: 0,
              held: tokens,
              after: tokens,
            ))
            as "a cooldown that ran out is a free change, with the flag set or not"
        })
      })
    },
  )
  // The edge: one millisecond short of the cooldown is still running.
  assert change_decided(
      path: 1,
      pays: False,
      in_combat: False,
      current_path: 0,
      unlocked_paths: 0b0011,
      changed_at: Some(now - cooldown + 1),
      tokens: 100,
    )
    == ChangeRefused(code: 0xA6)
    as "1,799,999 ms since the last change is a running cooldown"
  // A change time after now (the clock stepped back) is a running cooldown.
  assert change_decided(
      path: 1,
      pays: False,
      in_combat: False,
      current_path: 0,
      unlocked_paths: 0b0011,
      changed_at: Some(now + 1),
      tokens: 100,
    )
    == ChangeRefused(code: 0xA6)
    as "a change time after now is a running cooldown"
  assert change_decided(
      path: 1,
      pays: True,
      in_combat: False,
      current_path: 0,
      unlocked_paths: 0b0011,
      changed_at: Some(now + 1_000_000_000),
      tokens: 9,
    )
    == ChangeRefused(code: 0xA4)
    as "a change time far after now is a running cooldown, and the flag needs the fee"
}

pub fn the_days_in_0x06bc_are_minus_the_seconds_since_the_last_change_over_86400_and_never_positive_test() -> Nil {
  use <- owned_test.run(5000)
  // No change ever made: -1.0, the client's "no cooldown".
  assert float32.to_bits(path_window.change_days(changed_at: None, now:))
    == 0xBF800000
    as "no change yet is -1.0"
  // A change at this very millisecond: +0.0, so the client's last change is now (a -0.0 would
  // be a different bit pattern).
  assert float32.to_bits(path_window.change_days(changed_at: Some(now), now:))
    == 0
    as "a change now is +0.0"
  // The float32 of the exact quotient: minus the milliseconds over 86,400,000.
  list.each(
    [
      #(1, 0xB246D751),
      #(1000, 0xB7422E45),
      #(600_000, 0xBBE38E39),
      #(1_799_999, 0xBCAAAAA4),
      #(1_800_000, 0xBCAAAAAB),
      #(86_400_000, 0xBF800000),
      #(90_000_000, 0xBF855555),
      #(31_536_000_000, 0xC3B68000),
    ],
    fn(row) {
      let #(since, bits) = row
      assert float32.to_bits(path_window.change_days(
          changed_at: Some(now - since),
          now:,
        ))
        == bits
        as { int.to_string(since) <> " ms since the change" }
    },
  )
  // A change time after now is 0.0, never positive: the client would read a last change in the
  // future.
  list.each([1, 1000, 1_000_000_000], fn(ahead) {
    assert float32.to_bits(path_window.change_days(
        changed_at: Some(now + ahead),
        now:,
      ))
      == 0
      as { "a change time " <> int.to_string(ahead) <> " ms after now is +0.0" }
  })
}
