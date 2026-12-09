//// The path unlock on the real store against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - The contract of `UnlockPath` (`genesis_prime/platform/store/store`): the account's tokens
////   and the character's unlocked paths change together or not at all, only for the login that
////   holds the character, the mask and the total the request held, and only without going
////   below 0.
//// - The costs the client's tables give are not asked of the store: the request carries the
////   total after, so these tests use 60 (GameFormula 2365's `dataint0`, which
////   `path_unlock_cost_is_the_clients_service_token_row_test` reads from the tables) only as
////   the fee two requests race for.
//// - A path is bit `n` of the mask (`opcode.0x6bc` carries the four bits): the character's
////   own path is always one of them, which the migration's named checks hold.
//// - Postgres's READ COMMITTED rule: a statement that waits for a row another transaction
////   changed re-reads that row when the other commits, so the conditional update's own
////   condition on the amount is what a race meets. A test transaction holds the contested row,
////   the store's statement starts on another connection and waits, and the test commits.

import genesis_prime/platform/service/service.{ToWorker}
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type SessionEpoch, AccountId,
  CharacterCreated, CharacterLoaded, CurrencySet, ForItems, ForWorld, Items,
  ItemsNotSaved, LoadCharacter, NewCharacter, SaveRefused, World,
}
import genesis_prime/platform/store/worker
import gleam/dynamic/decode
import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string
import load/load_wait_lock
import platform/store/account_store_support.{type Store}
import pog
import simplifile
import support/already_there
import support/character_support
import support/database_support
import support/event_wait
import tools/open_wait
import tools/owned_test

/// The service token's account currency type.
const token_type = 9

/// The fee two requests race for: GameFormula 2365's `dataint0`.
const fee = 60

/// The character table's check that the mask is from 0 to 15.
const four_bits = "character_unlocked_paths_is_in_range"

/// The character table's check that the mask holds the character's own path.
const has_the_active_path = "character_unlocked_paths_has_the_active_path"

// ---- the statement's rows ----

/// One `UnlockPath` row: what the account and the character held before, what the request
/// holds, the answer, and everything the next look at the database finds.
type UnlockRow {
  UnlockRow(
    name: String,
    stale: Bool,
    of_another_account: Bool,
    tokens: Option(Int),
    held_paths: Int,
    paths_after: Int,
    held: Int,
    after: Int,
    answer: store.Answer,
    found: Saved,
  )
}

/// What the database holds of the character and of the account's totals: the character's
/// mask, and each total as `#(type, amount)` in type order.
type Saved {
  Saved(mask: Int, totals: List(#(Int, Int)))
}

pub fn unlock_path_sets_the_mask_and_debits_the_tokens_together_only_for_the_current_login_and_the_held_state_test() -> Nil {
  use <- owned_test.run(90_000)
  // The character's path is 2, so it holds bit 2 (4) when the rows start.
  let own = 4
  let other_total = #(6, 7)
  let with_tokens = fn(amount) { [other_total, #(token_type, amount)] }
  let set = fn(amount) { ForItems(CurrencySet(amount:)) }
  let not_saved = ForItems(ItemsNotSaved)
  let unchanged = fn(tokens: Option(Int)) {
    Saved(mask: own, totals: case tokens {
      Some(amount) -> with_tokens(amount)
      None -> [other_total]
    })
  }
  let usual = fn(name, tokens: Option(Int), answer, found) {
    UnlockRow(
      name:,
      stale: False,
      of_another_account: False,
      tokens:,
      held_paths: own,
      paths_after: 5,
      held: 100,
      after: 40,
      answer:,
      found:,
    )
  }
  list.each(
    [
      usual(
        "the mask and the tokens change together",
        Some(100),
        set(40),
        Saved(mask: 5, totals: with_tokens(40)),
      ),
      UnlockRow(
        ..usual(
          "exactly the fee held leaves 0 and the row stays",
          Some(60),
          set(0),
          Saved(mask: 5, totals: with_tokens(0)),
        ),
        held: 60,
        after: 0,
      ),
      UnlockRow(
        ..usual(
          "a held mask that is not the saved one changes nothing",
          Some(100),
          not_saved,
          unchanged(Some(100)),
        ),
        held_paths: 6,
        paths_after: 7,
      ),
      UnlockRow(
        ..usual(
          "a held total that is not the saved one changes nothing",
          Some(100),
          not_saved,
          unchanged(Some(100)),
        ),
        held: 99,
        after: 39,
      ),
      usual(
        "fewer saved than the request held changes nothing",
        Some(50),
        not_saved,
        unchanged(Some(50)),
      ),
      UnlockRow(
        ..usual(
          "a total after below 0 changes nothing",
          Some(50),
          not_saved,
          unchanged(Some(50)),
        ),
        held: 50,
        after: -10,
      ),
      UnlockRow(
        ..usual(
          "no token row and the fee held changes nothing and makes no row",
          None,
          not_saved,
          unchanged(None),
        ),
        held: 60,
        after: 0,
      ),
      UnlockRow(
        ..usual(
          "no token row and 0 held changes nothing and makes no row",
          None,
          not_saved,
          unchanged(None),
        ),
        held: 0,
        after: 0,
      ),
      UnlockRow(
        ..usual(
          "an older login's request changes nothing",
          Some(100),
          not_saved,
          unchanged(Some(100)),
        ),
        stale: True,
      ),
      UnlockRow(
        ..usual(
          "a character of another account changes nothing",
          Some(100),
          not_saved,
          unchanged(Some(100)),
        ),
        of_another_account: True,
      ),
      UnlockRow(
        ..usual(
          "a new mask without the active path's bit is refused by the check and the tokens stay",
          Some(100),
          ForItems(SaveRefused(constraint: has_the_active_path)),
          unchanged(Some(100)),
        ),
        paths_after: 1,
      ),
      UnlockRow(
        ..usual(
          "a mask of 16 is refused by the check and the tokens stay",
          Some(100),
          ForItems(SaveRefused(constraint: four_bits)),
          unchanged(Some(100)),
        ),
        paths_after: 20,
      ),
    ],
    fn(row) {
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
      insert_total(
        store:,
        account: account_number,
        kind: other_total.0,
        amount: other_total.1,
      )
      case row.tokens {
        Some(amount) ->
          insert_total(
            store:,
            account: account_number,
            kind: token_type,
            amount:,
          )
        None -> Nil
      }
      // Another account holds the same currency and a character of its own.
      insert_total(store:, account: other_number, kind: token_type, amount: 40)
      let others = Saved(mask: 2, totals: [#(token_type, 40)])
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
          request: unlock_request(
            account:,
            character_id: requested_character,
            epoch: requested_epoch,
            held_paths: row.held_paths,
            paths_after: row.paths_after,
            held: row.held,
            after: row.after,
          ),
        )
        == row.answer
        as row.name
      assert saved(store:, account:, character_id:) == row.found
        as {
          row.name
          <> ": what the database holds of the character and the account"
        }
      assert saved(
          store:,
          account: other_account,
          character_id: other_character,
        )
        == others
        as {
          row.name
          <> ": the other account's character and totals are as they were"
        }
      account_store_support.stop(store)
    },
  )
}

fn unlock_request(
  account account: AccountId,
  character_id character_id: CharacterId,
  epoch epoch: SessionEpoch,
  held_paths held_paths: Int,
  paths_after paths_after: Int,
  held held: Int,
  after after: Int,
) -> store.Request {
  Items(store.UnlockPath(
    account_id: account,
    character_id:,
    session_epoch: epoch,
    held_paths:,
    paths_after:,
    account_currency_type_id: token_type,
    held:,
    after:,
  ))
}

fn insert_total(
  store store: Store,
  account account: Int,
  kind kind: Int,
  amount amount: Int,
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "insert into account_currency (account_id, account_currency_type_id, amount) values ($1, $2, $3)",
    )
    |> pog.parameter(pog.int(account))
    |> pog.parameter(pog.int(kind))
    |> pog.parameter(pog.int(amount))
    |> pog.execute(store.pool)
    as "the total was inserted"
  Nil
}

/// The character's mask and the account's totals, read straight from the database.
fn saved(
  store store: Store,
  account account: AccountId,
  character_id character_id: CharacterId,
) -> Saved {
  let AccountId(account_number) = account
  let assert Ok(returned) =
    pog.query(
      "select account_currency_type_id, amount from account_currency where account_id = $1 order by account_currency_type_id",
    )
    |> pog.parameter(pog.int(account_number))
    |> pog.returning({
      use kind <- decode.field(0, decode.int)
      use amount <- decode.field(1, decode.int)
      decode.success(#(kind, amount))
    })
    |> pog.execute(store.pool)
    as "the totals were read"
  Saved(mask: mask_of(store:, character_id:), totals: returned.rows)
}

fn mask_of(store store: Store, character_id character_id: CharacterId) -> Int {
  account_store_support.character_int(
    store:,
    column: "unlocked_paths",
    character_id: store.character_id_number(character_id),
  )
}

// ---- races ----

pub fn concurrent_unlocks_and_token_changes_never_double_spend_or_lose_an_add_test() -> Nil {
  use <- owned_test.run(120_000)
  two_characters_of_one_account_with_tokens_for_one()
  an_unlock_racing_a_turn_in_add()
  an_old_login_racing_the_new_epoch()
  a_replay_after_the_commit()
}

/// A request of a store on its own, in a pool big enough to hold a lock of the test's: the
/// account, its characters (each its path, its id and the epoch of a login that has just
/// read it) and the total of tokens the account holds. `arrivals` receives a message each
/// time a started request is answered.
type Scene {
  Scene(
    store: Store,
    account: AccountId,
    characters: List(Seated),
    arrivals: Subject(Nil),
  )
}

type Seated {
  Seated(id: CharacterId, path: Int, epoch: SessionEpoch)
}

fn scene(paths paths: List(Int), tokens tokens: Int) -> Scene {
  let store = account_store_support.start_store(pool_size: 5)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let AccountId(account_number) = account
  insert_total(
    store:,
    account: account_number,
    kind: token_type,
    amount: tokens,
  )
  let characters =
    list.index_map(paths, fn(path, index) {
      let id =
        store.character_id(character_support.insert(
          pool: store.pool,
          account:,
          name: "Ab C" <> string.slice("defgh", index, 1),
          class_id: 4,
          path:,
        ))
      Seated(
        id:,
        path:,
        epoch: account_store_support.login_epoch(
          store:,
          account:,
          character_id: id,
        ),
      )
    })
  Scene(store:, account:, characters:, arrivals: process.new_subject())
}

/// The request that unlocks path `unlocking` for the seated character, holding `held` tokens
/// and the character's own path alone.
fn unlocking(
  scene scene: Scene,
  character character: Seated,
  path unlocking: Int,
  held held: Int,
) -> store.Request {
  unlock_request(
    account: scene.account,
    character_id: character.id,
    epoch: character.epoch,
    held_paths: int.bitwise_shift_left(1, character.path),
    paths_after: int.bitwise_or(
      int.bitwise_shift_left(1, character.path),
      int.bitwise_shift_left(1, unlocking),
    ),
    held:,
    after: held - fee,
  )
}

/// The mask each seated character holds and the account's tokens, read from the database.
fn masks_and_tokens(scene scene: Scene) -> #(List(Int), Option(Int)) {
  let masks =
    list.map(scene.characters, fn(character) {
      mask_of(store: scene.store, character_id: character.id)
    })
  let Saved(totals:, ..) =
    saved(
      store: scene.store,
      account: scene.account,
      character_id: character_id_of(scene),
    )
  #(masks, case list.key_find(totals, token_type) {
    Ok(amount) -> Some(amount)
    Error(Nil) -> None
  })
}

fn character_id_of(scene: Scene) -> CharacterId {
  let assert [first, ..] = scene.characters as "the scene has a character"
  first.id
}

/// A transaction of another connection that has run `work` and holds what it took until
/// `commit`.
type Open {
  Open(release: Subject(Nil), committed: Subject(Nil))
}

fn hold_open(store store: Store, work work: fn(pog.Connection) -> Nil) -> Open {
  let held = process.new_subject()
  let committed = process.new_subject()
  let _holder =
    process.spawn(fn() {
      let release = process.new_subject()
      let assert Ok(Nil) =
        pog.transaction(store.pool, fn(connection) {
          work(connection)
          process.send(held, release)
          let Nil =
            open_wait.received(
              from: release,
              what: "the test to commit the other change",
            )
          Ok(Nil)
        })
        as "the other session's transaction ran"
      process.send(committed, Nil)
    })
  let release =
    open_wait.received(from: held, what: "the other session holds its rows")
  Open(release:, committed:)
}

fn commit(open: Open) -> Nil {
  process.send(open.release, Nil)
  open_wait.received(from: open.committed, what: "the other session committed")
}

/// Starts a request of the store and gives the subject its answer comes on.
fn start(
  scene scene: Scene,
  request request: store.Request,
) -> Subject(store.Answer) {
  let replies = process.new_subject()
  let assert Ok(ToWorker(_)) =
    worker.ask(scene.store.name, request, fn(answer) {
      process.send(replies, answer)
      process.send(scene.arrivals, Nil)
    })
    as "the store started a worker"
  replies
}

fn answered(replies: Subject(store.Answer)) -> store.Answer {
  open_wait.received(from: replies, what: "the store's answer")
}

/// Returns once `count` statements of the database wait for a lock, which are the requests
/// waiting for what the test's transaction holds. Postgres sends no event for a statement
/// that starts to wait, so the test reads the database's own wait state every millisecond.
/// A request answered before the lock is released ends the wait too, and fails the test: it
/// did not wait for what the transaction holds.
fn await_waiting(scene scene: Scene, count count: Int) -> Nil {
  let waiting = fn() { load_wait_lock.waiting(pool: scene.store.pool) }
  event_wait.until(
    int.to_string(count) <> " statements of the database to wait for a lock",
    fn() {
      waiting() >= count
      || result.is_ok(already_there.look(
        from: scene.arrivals,
        because: "the wait looks again every millisecond, so an answer that has not arrived yet is found by a later look",
      ))
    },
  )
  assert waiting() >= count
    as "a request was answered before the lock was released: it does not wait for the row the other transaction holds"
}

/// Takes the lock of the account's token row, changing nothing.
fn lock_the_token_row(scene scene: Scene) -> fn(pog.Connection) -> Nil {
  let AccountId(account_number) = scene.account
  fn(connection) {
    let assert Ok(_) =
      pog.query(
        "select amount from account_currency where account_id = $1 and account_currency_type_id = $2 for update",
      )
      |> pog.parameter(pog.int(account_number))
      |> pog.parameter(pog.int(token_type))
      |> pog.execute(connection)
      as "the token row was locked"
    Nil
  }
}

fn two_characters_of_one_account_with_tokens_for_one() -> Nil {
  // Both characters ask to unlock a path with the 60 tokens the account holds, from the
  // total they both read, and wait for the token row together: the first to get it debits,
  // and the other re-reads the new total and finds no row.
  let scene = scene(paths: [0, 1], tokens: fee)
  let assert [first, second] = scene.characters as "two characters"
  let open = hold_open(store: scene.store, work: lock_the_token_row(scene))
  let first_replies =
    start(
      scene:,
      request: unlocking(scene:, character: first, path: 2, held: fee),
    )
  let second_replies =
    start(
      scene:,
      request: unlocking(scene:, character: second, path: 3, held: fee),
    )
  await_waiting(scene:, count: 2)
  commit(open)
  let first_answer = answered(first_replies)
  let second_answer = answered(second_replies)
  let set = ForItems(CurrencySet(amount: 0))
  let not_saved = ForItems(ItemsNotSaved)
  let #(masks, tokens) = masks_and_tokens(scene:)
  case first_answer {
    ForItems(CurrencySet(..)) -> {
      assert #(first_answer, second_answer) == #(set, not_saved)
        as "the first request paid and the second found no row"
      assert masks == [1 + 4, 2] as "only the first character unlocked"
    }
    _ -> {
      assert #(first_answer, second_answer) == #(not_saved, set)
        as "the second request paid and the first found no row"
      assert masks == [1, 2 + 8] as "only the second character unlocked"
    }
  }
  assert tokens == Some(0) as "one fee was debited and the row stays"
  account_store_support.stop(scene.store)
}

fn an_unlock_racing_a_turn_in_add() -> Nil {
  // A turn-in's add of 10 tokens is written and not yet committed when the unlock, which
  // read 100, starts: the add stays whole, and the unlock finds no row.
  let scene = scene(paths: [0], tokens: 100)
  let assert [character] = scene.characters as "one character"
  let AccountId(account_number) = scene.account
  let open =
    hold_open(store: scene.store, work: fn(connection) {
      let assert Ok(_) =
        sql.add_account_currency(connection, account_number, [token_type], [10])
        as "the turn-in's add was written"
      Nil
    })
  let replies =
    start(scene:, request: unlocking(scene:, character:, path: 2, held: 100))
  await_waiting(scene:, count: 1)
  commit(open)
  assert answered(replies) == ForItems(ItemsNotSaved)
    as "the unlock that read 100 finds the row changed"
  assert masks_and_tokens(scene:) == #([1], Some(110))
    as "the add is kept whole and the mask is unchanged"
  account_store_support.stop(scene.store)
}

fn an_old_login_racing_the_new_epoch() -> Nil {
  // A new login raises the epoch and holds the character's row: the old login's unlock waits
  // for it, and once the login commits the request's epoch is no longer the current one.
  let scene = scene(paths: [0], tokens: 100)
  let assert [character] = scene.characters as "one character"
  let AccountId(account_number) = scene.account
  let open =
    hold_open(store: scene.store, work: fn(connection) {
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
    start(scene:, request: unlocking(scene:, character:, path: 2, held: 100))
  await_waiting(scene:, count: 1)
  commit(open)
  assert answered(replies) == ForItems(ItemsNotSaved)
    as "the old login's request finds a newer epoch"
  assert masks_and_tokens(scene:) == #([1], Some(100)) as "nothing changed"
  account_store_support.stop(scene.store)
}

fn a_replay_after_the_commit() -> Nil {
  // The same request twice, while the token row is held: one of them is the first and
  // commits, and the other finds the mask and the total changed. A third, asked after both
  // are answered, is a replay of a committed unlock and finds no row either.
  let scene = scene(paths: [0], tokens: 100)
  let assert [character] = scene.characters as "one character"
  let request = unlocking(scene:, character:, path: 2, held: 100)
  let open = hold_open(store: scene.store, work: lock_the_token_row(scene))
  let first_replies = start(scene:, request:)
  let second_replies = start(scene:, request:)
  await_waiting(scene:, count: 2)
  commit(open)
  let answers = [answered(first_replies), answered(second_replies)]
  assert list.contains(answers, ForItems(CurrencySet(amount: 40)))
    && list.contains(answers, ForItems(ItemsNotSaved))
    as "one request unlocked and the other found no row"
  assert masks_and_tokens(scene:) == #([5], Some(40))
    as "one fee was debited and the path is unlocked"
  assert account_store_support.ask(store: scene.store, request:)
    == ForItems(ItemsNotSaved)
    as "a replay after the commit finds no row"
  assert masks_and_tokens(scene:) == #([5], Some(40)) as "and changes nothing"
  account_store_support.stop(scene.store)
}

// ---- the saved mask ----

pub fn a_created_character_holds_its_path_as_the_only_unlocked_path_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let created =
    list.map(
      [#(0, "Aa Bb"), #(1, "Cc Dd"), #(2, "Ee Ff"), #(3, "Gg Hh")],
      fn(named) {
        let assert CharacterCreated(character_id:) =
          account_store_support.create_saved_at(
            store:,
            account:,
            character: NewCharacter(
              ..account_store_support.a_new_character(named.1),
              path: named.0,
            ),
            slots: 4,
            saved_at_unix_ms: account_store_support.machine_unix_ms(),
          )
          as "the character was created"
        #(named.0, character_id)
      },
    )
  list.each(created, fn(one) {
    let #(path, character_id) = one
    let own = int.bitwise_shift_left(1, path)
    assert mask_of(store:, character_id:) == own
      as {
        "the create saved path " <> int.to_string(path) <> " as its only bit"
      }
    let assert ForWorld(CharacterLoaded(unlocked_paths:, ..)) =
      account_store_support.ask(
        store:,
        request: World(LoadCharacter(account, character_id, 0)),
      )
      as "the character loads"
    assert unlocked_paths == own
      as { "the load gives the mask of path " <> int.to_string(path) }
  })
  // Path 2's character: the table refuses a mask that is not its own or is out of range, and
  // takes one that holds its path.
  let assert [_, _, #(_, character_id), _] = created as "four characters"
  let write = fn(mask: Int) {
    pog.query(
      "update character set unlocked_paths = $1 where character_id = $2",
    )
    |> pog.parameter(pog.int(mask))
    |> pog.parameter(pog.int(store.character_id_number(character_id)))
    |> pog.execute(store.pool)
  }
  let refused_by = fn(mask: Int) -> Result(String, pog.QueryError) {
    case write(mask) {
      Error(pog.ConstraintViolated(constraint:, ..)) -> Ok(constraint)
      Error(failure) -> Error(failure)
      Ok(_) -> Ok("no check")
    }
  }
  assert refused_by(0) == Ok(has_the_active_path) as "no path at all"
  assert refused_by(11) == Ok(has_the_active_path)
    as "a mask that lacks the character's own path"
  assert refused_by(20) == Ok(four_bits) as "a mask above 15"
  assert refused_by(-1) == Ok(four_bits) as "a negative mask"
  assert mask_of(store:, character_id:) == 4
    as "each refused write left the mask"
  assert refused_by(15) == Ok("no check") as "all four paths"
  assert mask_of(store:, character_id:) == 15
  assert refused_by(4) == Ok("no check") as "its own path alone"
  account_store_support.stop(store)
}

// ---- the migration over existing characters ----

pub fn a_migration_over_existing_characters_gives_each_the_mask_of_its_own_path_test() -> Nil {
  use <- owned_test.run(180_000)
  let shared = database_support.shared()
  let database = database_support.new_empty_database(on: shared, options: "")
  let files = migration_files()
  let #(before, from) =
    list.partition(files, fn(file) {
      string.compare(file.0, "0077") == order.Lt
    })
  let assert Ok(_) =
    database_support.migrate_over(shared:, database:, extra: before)
    as "the migrations before 0077 applied"
  assert printed(
      shared:,
      database:,
      query: "select count(*) from information_schema.columns where table_name = 'character' and column_name = 'unlocked_paths'",
    )
    == "0"
    as "the database is as it was before 0077"
  // One character of each path, made as the server made them before the column.
  let assert Ok(_) =
    database_support.psql(with: shared.settings, database:, arguments: [
      "-c",
      "insert into account (login_name, srp_salt, srp_verifier, game_account_id) values ('login-1', '\\x01', '\\x02', '01234567-89ab-cdef-0123-456789abcdef'); insert into character (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z) select account_id, name, 1, 3, 1, 166, 9, path, 1387, 1100, 1.5, 2.5, 3.5 from account, (values (0, 'Aa Bb'), (1, 'Cc Dd'), (2, 'Ee Ff'), (3, 'Gg Hh')) as made(path, name);",
    ])
    as "the characters were inserted"
  let assert [migration] =
    list.filter(from, fn(file) { string.starts_with(file.0, "0077_") })
    as "migration 0077 is a file of priv/migrations"
  let assert Ok(_) =
    database_support.migrate_over(shared:, database:, extra: [migration])
    as "migration 0077 applied over the characters"
  assert printed(
      shared:,
      database:,
      query: "select string_agg(path || ':' || unlocked_paths, ' ' order by path) from character",
    )
    == "0:1 1:2 2:4 3:8"
    as "each character holds the bit of its own path"
  assert printed(
      shared:,
      database:,
      query: "select is_nullable from information_schema.columns where table_name = 'character' and column_name = 'unlocked_paths'",
    )
    == "NO"
    as "the column is not null once the rows are filled"
  assert printed(
      shared:,
      database:,
      query: "select string_agg(conname, ' ' order by conname) from pg_constraint where conrelid = 'character'::regclass and contype = 'c' and conname like 'character_unlocked_paths%'",
    )
    == has_the_active_path <> " " <> four_bits
    as "both checks are enforced after the backfill"
}

/// The files of `priv/migrations`, each its name and its text, in name order.
fn migration_files() -> List(#(String, String)) {
  let folder = "priv/migrations"
  let assert Ok(names) = simplifile.read_directory(folder)
    as "the migration folder"
  names
  |> list.filter(string.ends_with(_, ".sql"))
  |> list.sort(string.compare)
  |> list.map(fn(name) {
    let assert Ok(text) = simplifile.read(folder <> "/" <> name)
      as "a migration file"
    #(name, text)
  })
}

fn printed(
  shared shared: database_support.Shared,
  database database: String,
  query query: String,
) -> String {
  let assert Ok(printed) =
    database_support.psql(with: shared.settings, database:, arguments: [
      "-At",
      "-c",
      query,
    ])
    as "the query ran"
  string.trim(printed)
}
