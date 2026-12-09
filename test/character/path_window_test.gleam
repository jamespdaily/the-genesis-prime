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

import genesis_prime/character/path_window.{Asks, Ignored, Refused, Unlock}
import genesis_prime/data/table/account_currency_type
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{AccountCurrencyTypeId, GameFormulaId}
import genesis_prime/data/table/loader/store as table_store
import gleam/int
import gleam/list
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
