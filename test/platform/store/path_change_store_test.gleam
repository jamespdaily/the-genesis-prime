//// The path change on the real store against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - The contract of `ChangePath` (`genesis_prime/platform/store/store`): the character's
////   path and the time of its last change, and for a fee the account's tokens, change together
////   or not at all, only for the login that holds the character, the path, the mask and the
////   time the request held and, for a fee, the total it held, and only without going below 0.
////   A free change reads and changes no account row.
//// - The costs the client's tables give are not asked of the store: the request carries the
////   total after, so these tests use 10 (GameFormula 2366's `dataint01`, which
////   `path_change_cooldown_and_fee_are_the_clients_rows_test` reads from the tables) only as
////   the fee a row pays.
//// - The mask and the four path experience words are the character's own and no change of the
////   path touches them: every row finds them as they were.
//// - The migration's named checks: the mask holds the bit of the active path (0077) and the
////   time of the last change is not negative (0078).
//// - Postgres's READ COMMITTED rule: a statement that waits for a row another transaction
////   changed re-reads that row when the other commits, so the conditional update's own
////   condition on the amount is what a race meets. A test transaction holds the contested row,
////   the store's statement starts on another connection and waits, and the test commits.

import genesis_prime/character/path_window
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, AccountId, CharacterLoaded, CurrencySet,
  ForItems, Items, ItemsNotSaved, ItemsSaved, SaveRefused,
}
import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/string
import platform/store/account_store_support.{type Store}
import pog
import support/account_race_support.{type Scene, type Seated}
import support/character_support
import support/database_support
import support/table_lock_support
import tools/owned_test

/// The fee a paying row pays: GameFormula 2366's `dataint01`.
const fee = 10

/// The character table's check that the mask holds the character's own path.
const has_the_active_path = "character_unlocked_paths_has_the_active_path"

/// The character table's check that the time of the last change is not below 0.
const not_negative = "character_path_changed_at_is_not_negative"

/// The path experience the changing character starts with, one word for each path: no change
/// of the path moves it.
const experience = [11, 22, 33, 44]

// ---- the statement's rows ----

/// One `ChangePath` row: what the character and the account held before, what the request
/// holds, the answer, and everything the next look at the database finds.
type ChangeRow {
  ChangeRow(
    name: String,
    stale: Bool,
    of_another_account: Bool,
    tokens: Option(Int),
    saved_at: Option(Int),
    held_path: Int,
    path_after: Int,
    mask: Int,
    held_at: Option(Int),
    at_after: Int,
    fee: Int,
    held: Int,
    after: Int,
    answer: store.Answer,
    found: Saved,
  )
}

/// What the database holds of the character and of the account's totals: the character's path,
/// mask, time of the last change and the four experience words, and each total as
/// `#(type, amount)` in type order.
type Saved {
  Saved(
    path: Int,
    mask: Int,
    changed_at: Option(Int),
    experience: List(Int),
    totals: List(#(Int, Int)),
  )
}

pub fn change_path_sets_the_path_and_the_time_and_debits_the_fee_together_only_for_the_current_login_and_the_held_state_test() -> Nil {
  use <- owned_test.run(120_000)
  // The character's path is 2 and it holds paths 0 and 2 (mask 5) when the rows start; a
  // paid change goes to path 0 at the time 5,000.
  let other_total = #(6, 7)
  let with_tokens = fn(amount) {
    [other_total, #(account_race_support.token_type, amount)]
  }
  let set = fn(amount) { ForItems(CurrencySet(amount:)) }
  let not_saved = ForItems(ItemsNotSaved)
  let totals = fn(tokens: Option(Int)) {
    case tokens {
      Some(amount) -> with_tokens(amount)
      None -> [other_total]
    }
  }
  let unchanged = fn(saved_at: Option(Int), tokens: Option(Int)) {
    Saved(
      path: 2,
      mask: 5,
      changed_at: saved_at,
      experience:,
      totals: totals(tokens),
    )
  }
  let changed = fn(at: Int, tokens: Option(Int)) {
    Saved(
      path: 0,
      mask: 5,
      changed_at: Some(at),
      experience:,
      totals: totals(tokens),
    )
  }
  let usual = fn(name, tokens: Option(Int), answer, found) {
    ChangeRow(
      name:,
      stale: False,
      of_another_account: False,
      tokens:,
      saved_at: None,
      held_path: 2,
      path_after: 0,
      mask: 5,
      held_at: None,
      at_after: 5000,
      fee:,
      held: 100,
      after: 90,
      answer:,
      found:,
    )
  }
  // The same row asked for free: no fee, and the total after is the total held.
  let free = fn(row: ChangeRow) { ChangeRow(..row, fee: 0, after: row.held) }
  let paid = [
    usual(
      "the path, the time and the fee change together",
      Some(100),
      set(90),
      changed(5000, Some(90)),
    ),
    ChangeRow(
      ..usual(
        "a character changed before holds that time and the new time replaces it",
        Some(100),
        set(90),
        changed(2_000_000, Some(90)),
      ),
      saved_at: Some(1000),
      held_at: Some(1000),
      at_after: 2_000_000,
    ),
    ChangeRow(
      ..usual(
        "exactly the fee held leaves 0 and the row stays",
        Some(10),
        set(0),
        changed(5000, Some(0)),
      ),
      held: 10,
      after: 0,
    ),
    ChangeRow(
      ..usual(
        "a held path that is not the saved one changes nothing",
        Some(100),
        not_saved,
        unchanged(None, Some(100)),
      ),
      held_path: 1,
    ),
    ChangeRow(
      ..usual(
        "a held mask that is not the saved one changes nothing",
        Some(100),
        not_saved,
        unchanged(None, Some(100)),
      ),
      mask: 7,
    ),
    ChangeRow(
      ..usual(
        "a held time of never when the saved one is a time changes nothing",
        Some(100),
        not_saved,
        unchanged(Some(1000), Some(100)),
      ),
      saved_at: Some(1000),
      held_at: None,
    ),
    ChangeRow(
      ..usual(
        "a held time that is not the saved time changes nothing",
        Some(100),
        not_saved,
        unchanged(Some(1000), Some(100)),
      ),
      saved_at: Some(1000),
      held_at: Some(999),
    ),
    ChangeRow(
      ..usual(
        "a held time when the character never changed changes nothing",
        Some(100),
        not_saved,
        unchanged(None, Some(100)),
      ),
      held_at: Some(1000),
    ),
    ChangeRow(
      ..usual(
        "a held total that is not the saved one changes nothing",
        Some(100),
        not_saved,
        unchanged(None, Some(100)),
      ),
      held: 99,
      after: 89,
    ),
    usual(
      "fewer saved than the request held changes nothing",
      Some(50),
      not_saved,
      unchanged(None, Some(50)),
    ),
    ChangeRow(
      ..usual(
        "a total after that is not the held total less the fee changes nothing",
        Some(100),
        not_saved,
        unchanged(None, Some(100)),
      ),
      after: 80,
    ),
    ChangeRow(
      ..usual(
        "a total after below 0 changes nothing",
        Some(5),
        not_saved,
        unchanged(None, Some(5)),
      ),
      held: 5,
      after: -5,
    ),
    ChangeRow(
      ..usual(
        "no token row changes nothing and makes no row",
        None,
        not_saved,
        unchanged(None, None),
      ),
      held: 10,
      after: 0,
    ),
    ChangeRow(
      ..usual(
        "an older login's request changes nothing",
        Some(100),
        not_saved,
        unchanged(None, Some(100)),
      ),
      stale: True,
    ),
    ChangeRow(
      ..usual(
        "a character of another account changes nothing",
        Some(100),
        not_saved,
        unchanged(None, Some(100)),
      ),
      of_another_account: True,
    ),
    ChangeRow(
      ..usual(
        "a mask without the new path's bit is refused by the check and the tokens stay",
        Some(100),
        ForItems(SaveRefused(constraint: has_the_active_path)),
        unchanged(None, Some(100)),
      ),
      path_after: 1,
    ),
    ChangeRow(
      ..usual(
        "a negative time is refused by the check and the tokens stay",
        Some(100),
        ForItems(SaveRefused(constraint: not_negative)),
        unchanged(None, Some(100)),
      ),
      at_after: -1,
    ),
  ]
  let free_rows = [
    free(usual(
      "a free change sets the path and the time",
      Some(100),
      ForItems(ItemsSaved),
      changed(5000, Some(100)),
    )),
    free(
      ChangeRow(
        ..usual(
          "a free change makes no token row",
          None,
          ForItems(ItemsSaved),
          changed(5000, None),
        ),
        held: 0,
      ),
    ),
    ChangeRow(
      ..usual(
        "a free change reads no account row, so a held total that is not the saved one does not matter",
        Some(100),
        ForItems(ItemsSaved),
        changed(5000, Some(100)),
      ),
      fee: 0,
      held: 7,
      after: 7,
    ),
    free(
      ChangeRow(
        ..usual(
          "a free change of a character that changed before replaces the time",
          Some(100),
          ForItems(ItemsSaved),
          changed(2_000_000, Some(100)),
        ),
        saved_at: Some(1000),
        held_at: Some(1000),
        at_after: 2_000_000,
      ),
    ),
    free(
      ChangeRow(
        ..usual(
          "a free change with a held path that is not the saved one changes nothing",
          Some(100),
          not_saved,
          unchanged(None, Some(100)),
        ),
        held_path: 1,
      ),
    ),
    free(
      ChangeRow(
        ..usual(
          "a free change with a held mask that is not the saved one changes nothing",
          Some(100),
          not_saved,
          unchanged(None, Some(100)),
        ),
        mask: 7,
      ),
    ),
    free(
      ChangeRow(
        ..usual(
          "a free change with a held time that is not the saved one changes nothing",
          Some(100),
          not_saved,
          unchanged(Some(1000), Some(100)),
        ),
        saved_at: Some(1000),
        held_at: None,
      ),
    ),
    free(
      ChangeRow(
        ..usual(
          "a free change of an older login changes nothing",
          Some(100),
          not_saved,
          unchanged(None, Some(100)),
        ),
        stale: True,
      ),
    ),
    free(
      ChangeRow(
        ..usual(
          "a free change of a character of another account changes nothing",
          Some(100),
          not_saved,
          unchanged(None, Some(100)),
        ),
        of_another_account: True,
      ),
    ),
    free(
      ChangeRow(
        ..usual(
          "a free change to a path the mask lacks is refused by the check",
          Some(100),
          ForItems(SaveRefused(constraint: has_the_active_path)),
          unchanged(None, Some(100)),
        ),
        path_after: 1,
      ),
    ),
    free(
      ChangeRow(
        ..usual(
          "a free change with a negative time is refused by the check",
          Some(100),
          ForItems(SaveRefused(constraint: not_negative)),
          unchanged(None, Some(100)),
        ),
        at_after: -1,
      ),
    ),
  ]
  list.each(list.append(paid, free_rows), fn(row) {
    let store = account_store_support.start_store(pool_size: 2)
    let account =
      account_store_support.insert_account(store:, login_name: "login-1")
    let character_id =
      store.character_id(character_support.insert(
        pool: store.pool,
        account:,
        name: "Ab Cd",
        class_id: 4,
        path: 2,
      ))
    seed(store:, character_id:, mask: 5, changed_at: row.saved_at)
    let other_account =
      account_store_support.insert_account(store:, login_name: "login-2")
    let other_character =
      store.character_id(character_support.insert(
        pool: store.pool,
        account: other_account,
        name: "Ef Gh",
        class_id: 4,
        path: 1,
      ))
    let AccountId(account_number) = account
    let AccountId(other_number) = other_account
    account_race_support.insert_total(
      store:,
      account: account_number,
      kind: other_total.0,
      amount: other_total.1,
    )
    case row.tokens {
      Some(amount) ->
        account_race_support.insert_total(
          store:,
          account: account_number,
          kind: account_race_support.token_type,
          amount:,
        )
      None -> Nil
    }
    // Another account holds the same currency and a character of its own.
    account_race_support.insert_total(
      store:,
      account: other_number,
      kind: account_race_support.token_type,
      amount: 40,
    )
    let others =
      Saved(
        path: 1,
        mask: 2,
        changed_at: None,
        experience: [0, 0, 0, 0],
        totals: [#(account_race_support.token_type, 40)],
      )
    let stale =
      account_store_support.login_epoch(store:, account:, character_id:)
    let epoch =
      account_store_support.login_epoch(store:, account:, character_id:)
    let other_epoch =
      account_store_support.login_epoch(
        store:,
        account: other_account,
        character_id: other_character,
      )
    let #(requested_character, requested_epoch) = case
      row.of_another_account,
      row.stale
    {
      True, _ -> #(other_character, other_epoch)
      False, True -> #(character_id, stale)
      False, False -> #(character_id, epoch)
    }
    assert account_store_support.ask(
        store:,
        request: Items(store.ChangePath(
          account_id: account,
          character_id: requested_character,
          session_epoch: requested_epoch,
          held_path: row.held_path,
          path_after: row.path_after,
          unlocked_paths: row.mask,
          held_changed_at: row.held_at,
          changed_at_after: row.at_after,
          account_currency_type_id: account_race_support.token_type,
          fee: row.fee,
          held: row.held,
          after: row.after,
        )),
      )
      == row.answer
      as row.name
    assert saved(store:, account:, character_id:) == row.found
      as {
        row.name <> ": what the database holds of the character and the account"
      }
    assert saved(store:, account: other_account, character_id: other_character)
      == others
      as {
        row.name
        <> ": the other account's character and totals are as they were"
      }
    account_store_support.stop(store)
  })
}

/// Gives the character the mask and the time of its last change the row starts from, and the
/// four experience words of `experience`, which no change of the path touches.
fn seed(
  store store: Store,
  character_id character_id: CharacterId,
  mask mask: Int,
  changed_at changed_at: Option(Int),
) -> Nil {
  let assert [soldier, settler, scientist, explorer] = experience
  let assert Ok(_) =
    pog.query(
      "update character set unlocked_paths = $2, path_changed_at = $3, soldier_experience = $4, settler_experience = $5, scientist_experience = $6, explorer_experience = $7 where character_id = $1",
    )
    |> pog.parameter(pog.int(store.character_id_number(character_id)))
    |> pog.parameter(pog.int(mask))
    |> pog.parameter(pog.nullable(pog.int, changed_at))
    |> pog.parameter(pog.int(soldier))
    |> pog.parameter(pog.int(settler))
    |> pog.parameter(pog.int(scientist))
    |> pog.parameter(pog.int(explorer))
    |> pog.execute(store.pool)
    as "the character was seeded"
  Nil
}

/// The character's path, mask, time of the last change and experience, and the account's
/// totals, read straight from the database.
fn saved(
  store store: Store,
  account account: AccountId,
  character_id character_id: CharacterId,
) -> Saved {
  let assert Ok(returned) =
    pog.query(
      "select path::int, unlocked_paths, path_changed_at, soldier_experience, settler_experience, scientist_experience, explorer_experience from character where character_id = $1",
    )
    |> pog.parameter(pog.int(store.character_id_number(character_id)))
    |> pog.returning({
      use path <- decode.field(0, decode.int)
      use mask <- decode.field(1, decode.int)
      use changed_at <- decode.field(2, decode.optional(decode.int))
      use soldier <- decode.field(3, decode.int)
      use settler <- decode.field(4, decode.int)
      use scientist <- decode.field(5, decode.int)
      use explorer <- decode.field(6, decode.int)
      decode.success(
        Saved(
          path:,
          mask:,
          changed_at:,
          experience: [soldier, settler, scientist, explorer],
          totals: [],
        ),
      )
    })
    |> pog.execute(store.pool)
    as "the character was read"
  let assert [row] = returned.rows as "the character exists"
  Saved(..row, totals: account_race_support.totals_of(store:, account:))
}

// ---- races ----

pub fn concurrent_path_changes_and_token_changes_never_double_spend_or_lose_an_add_test() -> Nil {
  use <- owned_test.run(120_000)
  two_characters_of_one_account_with_tokens_for_one()
  a_change_racing_a_turn_in_add()
  an_old_login_racing_the_new_epoch()
  a_replay_after_the_commit()
}

/// The request that changes the seated character to path `to`, which its mask holds with its
/// own, from the 5,000 ms it saves, holding `held` tokens and paying the fee.
fn changing(
  scene scene: Scene,
  character character: Seated,
  to to: Int,
  held held: Int,
) -> store.Request {
  Items(store.ChangePath(
    account_id: scene.account,
    character_id: character.id,
    session_epoch: character.epoch,
    held_path: character.path,
    path_after: to,
    unlocked_paths: both(character.path, to),
    held_changed_at: None,
    changed_at_after: 5000,
    account_currency_type_id: account_race_support.token_type,
    fee:,
    held:,
    after: held - fee,
  ))
}

/// The mask of the two paths.
fn both(first: Int, second: Int) -> Int {
  int.bitwise_or(
    int.bitwise_shift_left(1, first),
    int.bitwise_shift_left(1, second),
  )
}

/// Gives each seated character the mask of its own path and the path `to`.
fn unlock_for_all(scene scene: Scene, to to: List(Int)) -> Nil {
  list.each(list.zip(scene.characters, to), fn(pair) {
    let #(character, other) = pair
    seed(
      store: scene.store,
      character_id: character.id,
      mask: both(character.path, other),
      changed_at: None,
    )
  })
}

/// The path and the time of the last change each seated character holds, and the account's
/// tokens, read from the database.
fn paths_and_tokens(
  scene scene: Scene,
) -> #(List(#(Int, Option(Int))), Option(Int)) {
  let rows =
    list.map(scene.characters, fn(character) {
      let Saved(path:, changed_at:, ..) =
        saved(
          store: scene.store,
          account: scene.account,
          character_id: character.id,
        )
      #(path, changed_at)
    })
  let tokens = case
    list.key_find(
      account_race_support.totals_of(store: scene.store, account: scene.account),
      account_race_support.token_type,
    )
  {
    Ok(amount) -> Some(amount)
    Error(Nil) -> None
  }
  #(rows, tokens)
}

fn two_characters_of_one_account_with_tokens_for_one() -> Nil {
  // Both characters ask to change with the 10 tokens the account holds, from the total they
  // both read, and wait for the token row together: the first to get it debits, and the other
  // re-reads the new total and finds no row.
  let scene = account_race_support.scene(paths: [0, 1], tokens: fee)
  unlock_for_all(scene:, to: [2, 3])
  let assert [first, second] = scene.characters as "two characters"
  let open =
    table_lock_support.hold_open(
      pool: scene.store.pool,
      work: account_race_support.lock_the_token_row(scene),
    )
  let first_replies =
    account_race_support.start(
      scene:,
      request: changing(scene:, character: first, to: 2, held: fee),
    )
  let second_replies =
    account_race_support.start(
      scene:,
      request: changing(scene:, character: second, to: 3, held: fee),
    )
  account_race_support.await_waiting(scene:, count: 2)
  table_lock_support.release_lock(open)
  let first_answer = account_race_support.answered(first_replies)
  let second_answer = account_race_support.answered(second_replies)
  let set = ForItems(CurrencySet(amount: 0))
  let not_saved = ForItems(ItemsNotSaved)
  let #(rows, tokens) = paths_and_tokens(scene:)
  case first_answer {
    ForItems(CurrencySet(..)) -> {
      assert #(first_answer, second_answer) == #(set, not_saved)
        as "the first request paid and the second found no row"
      assert rows == [#(2, Some(5000)), #(1, None)]
        as "only the first character changed"
    }
    _ -> {
      assert #(first_answer, second_answer) == #(not_saved, set)
        as "the second request paid and the first found no row"
      assert rows == [#(0, None), #(3, Some(5000))]
        as "only the second character changed"
    }
  }
  assert tokens == Some(0) as "one fee was debited and the row stays"
  account_store_support.stop(scene.store)
}

fn a_change_racing_a_turn_in_add() -> Nil {
  // A turn-in's add of 10 tokens is written and not yet committed when the change, which
  // read 100, starts: the add stays whole, and the change finds no row.
  let scene = account_race_support.scene(paths: [0], tokens: 100)
  unlock_for_all(scene:, to: [2])
  let assert [character] = scene.characters as "one character"
  let AccountId(account_number) = scene.account
  let open =
    table_lock_support.hold_open(pool: scene.store.pool, work: fn(connection) {
      let assert Ok(_) =
        sql.add_account_currency(
          connection,
          account_number,
          [account_race_support.token_type],
          [10],
        )
        as "the turn-in's add was written"
      Nil
    })
  let replies =
    account_race_support.start(
      scene:,
      request: changing(scene:, character:, to: 2, held: 100),
    )
  account_race_support.await_waiting(scene:, count: 1)
  table_lock_support.release_lock(open)
  assert account_race_support.answered(replies) == ForItems(ItemsNotSaved)
    as "the change that read 100 finds the row changed"
  assert paths_and_tokens(scene:) == #([#(0, None)], Some(110))
    as "the add is kept whole and the path is unchanged"
  account_store_support.stop(scene.store)
}

fn an_old_login_racing_the_new_epoch() -> Nil {
  // A new login raises the epoch and holds the character's row: the old login's change waits
  // for it, and once the login commits the request's epoch is no longer the current one.
  let scene = account_race_support.scene(paths: [0], tokens: 100)
  unlock_for_all(scene:, to: [2])
  let assert [character] = scene.characters as "one character"
  let AccountId(account_number) = scene.account
  let open =
    table_lock_support.hold_open(pool: scene.store.pool, work: fn(connection) {
      let assert Ok(_) =
        sql.load_character(
          connection,
          store.character_id_number(character.id),
          account_number,
        )
        as "the new login took the character"
      Nil
    })
  let replies =
    account_race_support.start(
      scene:,
      request: changing(scene:, character:, to: 2, held: 100),
    )
  account_race_support.await_waiting(scene:, count: 1)
  table_lock_support.release_lock(open)
  assert account_race_support.answered(replies) == ForItems(ItemsNotSaved)
    as "the old login's request finds a newer epoch"
  assert paths_and_tokens(scene:) == #([#(0, None)], Some(100))
    as "nothing changed"
  account_store_support.stop(scene.store)
}

fn a_replay_after_the_commit() -> Nil {
  // The same request twice, while the token row is held: one of them is the first and
  // commits, and the other finds the path and the total changed. A third, asked after both
  // are answered, is a replay of a committed change and finds no row either.
  let scene = account_race_support.scene(paths: [0], tokens: 100)
  unlock_for_all(scene:, to: [2])
  let assert [character] = scene.characters as "one character"
  let request = changing(scene:, character:, to: 2, held: 100)
  let open =
    table_lock_support.hold_open(
      pool: scene.store.pool,
      work: account_race_support.lock_the_token_row(scene),
    )
  let first_replies = account_race_support.start(scene:, request:)
  let second_replies = account_race_support.start(scene:, request:)
  account_race_support.await_waiting(scene:, count: 2)
  table_lock_support.release_lock(open)
  let answers = [
    account_race_support.answered(first_replies),
    account_race_support.answered(second_replies),
  ]
  assert list.contains(answers, ForItems(CurrencySet(amount: 90)))
    && list.contains(answers, ForItems(ItemsNotSaved))
    as "one request changed and the other found no row"
  assert paths_and_tokens(scene:) == #([#(2, Some(5000))], Some(90))
    as "one fee was debited and the path is changed"
  assert account_store_support.ask(store: scene.store, request:)
    == ForItems(ItemsNotSaved)
    as "a replay after the commit finds no row"
  assert paths_and_tokens(scene:) == #([#(2, Some(5000))], Some(90))
    as "and changes nothing"
  account_store_support.stop(scene.store)
}

// ---- the migration over existing characters ----

pub fn a_migration_over_existing_characters_leaves_their_change_time_null_test() -> Nil {
  use <- owned_test.run(180_000)
  let shared = database_support.shared()
  let database = database_support.new_empty_database(on: shared, options: "")
  let files = database_support.migration_files()
  let #(before, from) =
    list.partition(files, fn(file) {
      string.compare(file.0, "0078") == order.Lt
    })
  let assert Ok(_) =
    database_support.migrate_over(shared:, database:, extra: before)
    as "the migrations before 0078 applied"
  assert database_support.printed(
      shared:,
      database:,
      query: "select count(*) from information_schema.columns where table_name = 'character' and column_name = 'path_changed_at'",
    )
    == "0"
    as "the database is as it was before 0078"
  // One character of each path, made as the server made them before the column.
  let assert Ok(_) =
    database_support.psql(with: shared.settings, database:, arguments: [
      "-c",
      "insert into account (login_name, srp_salt, srp_verifier, game_account_id) values ('login-1', '\\x01', '\\x02', '01234567-89ab-cdef-0123-456789abcdef'); insert into character (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z, unlocked_paths) select account_id, name, 1, 3, 1, 166, 9, path, 1387, 1100, 1.5, 2.5, 3.5, 1 << path from account, (values (0, 'Aa Bb'), (1, 'Cc Dd'), (2, 'Ee Ff'), (3, 'Gg Hh')) as made(path, name);",
    ])
    as "the characters were inserted"
  let assert [migration] =
    list.filter(from, fn(file) { string.starts_with(file.0, "0078_") })
    as "migration 0078 is a file of priv/migrations"
  let assert Ok(_) =
    database_support.migrate_over(shared:, database:, extra: [migration])
    as "migration 0078 applied over the characters"
  assert database_support.printed(
      shared:,
      database:,
      query: "select count(*) || ' of ' || (select count(*) from character) from character where path_changed_at is null",
    )
    == "4 of 4"
    as "each character kept a null time of its last change"
  assert database_support.printed(
      shared:,
      database:,
      query: "select is_nullable from information_schema.columns where table_name = 'character' and column_name = 'path_changed_at'",
    )
    == "YES"
    as "the column stays nullable: a character that never changed has no time"
  assert database_support.printed(
      shared:,
      database:,
      query: "select string_agg(conname, ' ' order by conname) from pg_constraint where conrelid = 'character'::regclass and contype = 'c' and conname like 'character_path_changed_at%'",
    )
    == not_negative
    as "the check is enforced once the column exists"
  assert database_support.printed(
      shared:,
      database:,
      query: "select count(*) from character where path_changed_at is not null",
    )
    == "0"
    as "the check left every row as it was"
  // Each character loads through the store with no time, and no time sends -1.0.
  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let assert Ok(returned) =
    pog.query(
      "select account_id, character_id, path::int from character order by path",
    )
    |> pog.returning({
      use account <- decode.field(0, decode.int)
      use character <- decode.field(1, decode.int)
      use path <- decode.field(2, decode.int)
      decode.success(#(account, character, path))
    })
    |> pog.execute(store.pool)
    as "the characters were listed"
  assert list.map(returned.rows, fn(row) { row.2 }) == [0, 1, 2, 3]
    as "one character of each path"
  list.each(returned.rows, fn(row) {
    let #(account, character, path) = row
    let assert CharacterLoaded(path_changed_at:, ..) =
      account_store_support.load_character(
        store:,
        account: AccountId(account),
        character_id: store.character_id(character),
      )
      as "the character loads"
    assert path_changed_at == None
      as { "path " <> int.to_string(path) <> " loads with no time" }
    assert path_window.change_days(changed_at: path_changed_at, now: 10_000)
      == -1.0
      as { "path " <> int.to_string(path) <> " sends -1.0 days" }
  })
  account_store_support.stop(store)
}
