//// The spend of an item with the recipes its use teaches, on the real store against a migrated
//// database of the test's own (`test/support/database_support.gleam`). Expected values come
//// from these places.
//// - The contract of `SpendItem` and `DeleteItem` (`genesis_prime/platform/store/store`): the
////   transaction takes the character's row lock, spends under the fence of the login's epoch
////   and of the item as the request holds it, and stores the recipes only when the spend
////   matched; a recipe stored already is kept; a refused id rolls the spend back.
//// - `priv/migrations/0055_character_schematic.sql`: the check `character_schematic_id_is_positive`
////   refuses the id 0, which these tests plant to make the insert fail.
//// - A request that waits on the character's row lock (`lock_character_for_save.sql`) and is
////   ended there has committed nothing.

import genesis_prime/platform/service/service.{ToWorker}
import genesis_prime/platform/store/item_gives
import genesis_prime/platform/store/store.{
  type HeldItem, type SessionEpoch, CharacterLoaded, DeleteItem, ForItems,
  ForWorld, ItemsNotSaved, ItemsSaved, LoadCharacter, SaveRefused, SpendItem,
  World,
}
import genesis_prime/platform/store/worker
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/list
import gleam/string
import platform/store/account_store_support.{type Stored}
import pog
import shared/item/item_charge_support
import support/already_there
import support/event_wait
import tools/open_wait
import tools/owned_test

const id_check = "character_schematic_id_is_positive"

const set_check = "character_action_set_unlock_set_is_one_of_four"

const recipe = 374

const other_recipe = 982

const stack_row = 1039

const single_row = 12_444

/// The items of the bags and the epoch of a login that has just read them.
fn login(stored stored: Stored) -> #(SessionEpoch, List(HeldItem)) {
  login_with(stored:, ask: fn(stored, request) { answer(stored:, request:) })
}

/// `login` that asks the store by `ask` (`answer_after_termination` on a pool that holds a
/// connection a test ended).
fn login_with(
  stored stored: Stored,
  ask ask: fn(Stored, store.Request) -> store.Answer,
) -> #(SessionEpoch, List(HeldItem)) {
  let assert ForWorld(CharacterLoaded(session_epoch:, items:, ..)) =
    ask(stored, World(LoadCharacter(stored.account, stored.character_id, 0)))
    as "the account's character loads"
  #(session_epoch, list.filter(items, fn(item) { item.location == 1 }))
}

fn spend(
  stored stored: Stored,
  epoch epoch: SessionEpoch,
  item item: HeldItem,
  stack_count stack_count: Int,
  charges charges: Int,
  learn learn: List(Int),
  open_sets open_sets: List(Int),
) -> store.Request {
  store.Items(SpendItem(
    account_id: stored.account,
    character_id: stored.character_id,
    session_epoch: epoch,
    item:,
    stack_count:,
    charges:,
    gives: item_gives.ItemGives(
      ..item_gives.nothing,
      recipes: learn,
      action_sets: open_sets,
    ),
  ))
}

fn delete(
  stored stored: Stored,
  epoch epoch: SessionEpoch,
  item item: HeldItem,
  learn learn: List(Int),
  open_sets open_sets: List(Int),
) -> store.Request {
  store.Items(DeleteItem(
    account_id: stored.account,
    character_id: stored.character_id,
    session_epoch: epoch,
    item:,
    gives: item_gives.ItemGives(
      ..item_gives.nothing,
      recipes: learn,
      action_sets: open_sets,
    ),
  ))
}

/// The recipe rows the character holds, in id order.
fn recipes(stored stored: Stored) -> List(Int) {
  account_store_support.recipes_of(
    pool: stored.store.pool,
    character_id: store.character_id_number(stored.character_id),
  )
}

/// The (count, charges) of the item row, none when it is gone.
fn row_of(stored stored: Stored, item item: HeldItem) -> List(#(Int, Int)) {
  let assert Ok(returned) = row_read(stored:, item:) as "the item row was read"
  returned.rows
}

fn row_read(
  stored stored: Stored,
  item item: HeldItem,
) -> Result(pog.Returned(#(Int, Int)), pog.QueryError) {
  pog.query(
    "select stack_count, charges from character_item where item_guid = $1",
  )
  |> pog.parameter(pog.int(item.item_guid))
  |> pog.returning({
    use count <- decode.field(0, decode.int)
    use charges <- decode.field(1, decode.int)
    decode.success(#(count, charges))
  })
  |> pog.execute(stored.store.pool)
}

fn answer(
  stored stored: Stored,
  request request: store.Request,
) -> store.Answer {
  account_store_support.ask(store: stored.store, request:)
}

type Kind {
  Lowered(stack_count: Int, charges: Int)
  Deleted
}

type Row {
  Row(why: String, item: store.NewItem, kind: Kind, after: List(#(Int, Int)))
}

fn request_of(
  row row: Row,
  stored stored: Stored,
  epoch epoch: SessionEpoch,
  item item: HeldItem,
  learn learn: List(Int),
  open_sets open_sets: List(Int),
) -> store.Request {
  case row.kind {
    Lowered(stack_count:, charges:) ->
      spend(stored:, epoch:, item:, stack_count:, charges:, learn:, open_sets:)
    Deleted -> delete(stored:, epoch:, item:, learn:, open_sets:)
  }
}

fn rows() -> List(Row) {
  [
    Row(
      "a stack of 5 lowered to 4",
      item_charge_support.bag_item(
        item2: stack_row,
        bag_index: 0,
        count: 5,
        charges: 1,
      ),
      Lowered(stack_count: 4, charges: 1),
      [#(4, 1)],
    ),
    Row(
      "an item of 3 charges lowered to 2",
      item_charge_support.bag_item(
        item2: single_row,
        bag_index: 0,
        count: 1,
        charges: 3,
      ),
      Lowered(stack_count: 1, charges: 2),
      [#(1, 2)],
    ),
    Row(
      "the last charge: the item is deleted",
      item_charge_support.bag_item(
        item2: single_row,
        bag_index: 0,
        count: 1,
        charges: 1,
      ),
      Deleted,
      [],
    ),
    Row(
      "the last of a stack: the item is deleted",
      item_charge_support.bag_item(
        item2: stack_row,
        bag_index: 0,
        count: 1,
        charges: 1,
      ),
      Deleted,
      [],
    ),
  ]
}

/// The action sets the next load finds open by an item.
fn opened(stored stored: Stored) -> List(Int) {
  let assert ForWorld(CharacterLoaded(action_sets:, ..)) =
    answer(
      stored:,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the account's character loads"
  action_sets.opened_sets
}

/// Each kind of spend commits the item's change, the recipes and the opened set together, and
/// rolls all back when an insert fails (the recipe id 0 and the set 4 the checks refuse).
pub fn every_spend_kind_commits_item_and_recipe_together_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(rows(), fn(row) {
    let stored =
      account_store_support.stored_holding(worn: [], items: [row.item])
    let #(epoch, items) = login(stored:)
    let assert [item] = items as "the character holds the item"
    // A login raises the epoch: the reads of what is stored come before the next login's epoch is
    // used, so each request below is asked under the epoch of the read before it.
    let refused = fn(epoch, learn, open_sets, constraint, what) {
      assert answer(
          stored:,
          request: request_of(row:, stored:, epoch:, item:, learn:, open_sets:),
        )
        == ForItems(SaveRefused(constraint:))
        as { row.why <> ": the check refuses " <> what }
      assert row_of(stored:, item:) == [#(item.stack_count, item.words.charges)]
        as { row.why <> ": the item row is as it was" }
      assert recipes(stored:) == []
        as { row.why <> ": no recipe row, though the first id was fine" }
    }
    refused(epoch, [recipe, 0], [1], id_check, "the id 0")
    refused(epoch, [recipe], [4], set_check, "the set 4")
    assert opened(stored:) == [] as { row.why <> ": no set is open" }
    // The commit.
    let #(epoch, _) = login(stored:)
    assert answer(
        stored:,
        request: request_of(
          row:,
          stored:,
          epoch:,
          item:,
          learn: [recipe, other_recipe],
          open_sets: [1],
        ),
      )
      == ForItems(ItemsSaved)
      as { row.why <> ": saved" }
    assert row_of(stored:, item:) == row.after
      as { row.why <> ": the item row changed" }
    assert recipes(stored:) == [recipe, other_recipe]
      as { row.why <> ": both recipes are stored in the same commit" }
    assert opened(stored:) == [1] as { row.why <> ": and the set with them" }
    account_store_support.stop(stored.store)
  })
  // A set stored already: the spend still saves, and one row stays.
  let stored =
    account_store_support.stored_holding(worn: [], items: [
      item_charge_support.bag_item(
        item2: single_row,
        bag_index: 0,
        count: 1,
        charges: 3,
      ),
    ])
  let #(epoch, items) = login(stored:)
  let assert [item] = items as "the character holds the item"
  let lowered = fn(charges) {
    store.HeldItem(..item, words: store.ItemWords(..item.words, charges:))
  }
  list.each([#(item, 2), #(lowered(2), 1)], fn(spent) {
    assert answer(
        stored:,
        request: spend(
          stored:,
          epoch:,
          item: spent.0,
          stack_count: 1,
          charges: spent.1,
          learn: [],
          open_sets: [1],
        ),
      )
      == ForItems(ItemsSaved)
  })
  assert row_of(stored:, item:) == [#(1, 1)] as "both spends took a charge"
  assert opened(stored:) == [1] as "one row for the set"
  account_store_support.stop(stored.store)
}

/// A recipe the character holds already is kept, so a spend that teaches it again saves.
pub fn a_spend_that_teaches_a_stored_recipe_saves_and_keeps_one_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored =
    account_store_support.stored_holding(worn: [], items: [
      item_charge_support.bag_item(
        item2: single_row,
        bag_index: 0,
        count: 1,
        charges: 3,
      ),
    ])
  let #(epoch, items) = login(stored:)
  let assert [item] = items as "the character holds the item"
  assert answer(
      stored:,
      request: spend(
        stored:,
        epoch:,
        item:,
        stack_count: 1,
        charges: 2,
        learn: [
          recipe,
        ],
        open_sets: [],
      ),
    )
    == ForItems(ItemsSaved)
  let assert [lowered] =
    list.map(items, fn(held) {
      store.HeldItem(..held, words: store.ItemWords(..held.words, charges: 2))
    })
  assert answer(
      stored:,
      request: spend(
        stored:,
        epoch:,
        item: lowered,
        stack_count: 1,
        charges: 1,
        learn: [recipe],
        open_sets: [],
      ),
    )
    == ForItems(ItemsSaved)
    as "the recipe is stored already: the spend still saves"
  assert recipes(stored:) == [recipe] as "one row"
  assert row_of(stored:, item:) == [#(1, 1)]
  account_store_support.stop(stored.store)
}

/// A spend that does not match what the store holds learns nothing: a stale epoch (a later
/// login holds the character) and an item not as the server holds it both answer
/// `ItemsNotSaved`, with no recipe row.
pub fn an_item_not_held_as_expected_learns_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored =
    account_store_support.stored_holding(worn: [], items: [
      item_charge_support.bag_item(
        item2: single_row,
        bag_index: 0,
        count: 1,
        charges: 3,
      ),
    ])
  let #(stale, items) = login(stored:)
  let assert [item] = items as "the character holds the item"
  // A later login raises the character's epoch: the first login's request is stale.
  let #(current, _) = login(stored:)
  assert answer(
      stored:,
      request: spend(
        stored:,
        epoch: stale,
        item:,
        stack_count: 1,
        charges: 2,
        learn: [recipe],
        open_sets: [],
      ),
    )
    == ForItems(ItemsNotSaved)
    as "a stale session_epoch saves nothing"
  assert recipes(stored:) == [] && row_of(stored:, item:) == [#(1, 3)]
    as "no recipe and the item unchanged"
  let as_held_elsewhere =
    store.HeldItem(..item, words: store.ItemWords(..item.words, charges: 2))
  assert answer(
      stored:,
      request: spend(
        stored:,
        epoch: current,
        item: as_held_elsewhere,
        stack_count: 1,
        charges: 1,
        learn: [recipe],
        open_sets: [],
      ),
    )
    == ForItems(ItemsNotSaved)
    as "an item whose charges are not the stored ones saves nothing"
  assert answer(
      stored:,
      request: delete(
        stored:,
        epoch: current,
        item: as_held_elsewhere,
        learn: [
          recipe,
        ],
        open_sets: [],
      ),
    )
    == ForItems(ItemsNotSaved)
    as "nor does a delete of an item not as held"
  assert recipes(stored:) == [] && row_of(stored:, item:) == [#(1, 3)]
    as "no recipe and the item unchanged"
  assert answer(
      stored:,
      request: spend(
        stored:,
        epoch: current,
        item:,
        stack_count: 1,
        charges: 2,
        learn: [recipe],
        open_sets: [],
      ),
    )
    == ForItems(ItemsSaved)
    as "the same spend as the held item and the current login holds them saves"
  assert recipes(stored:) == [recipe] && row_of(stored:, item:) == [#(1, 2)]
    as "and it teaches the recipe: the refusals above were the fence, not a store that learns nothing"
  account_store_support.stop(stored.store)
}

/// A request that waits on the character's row lock and is ended there, before either statement
/// ran, committed nothing: the next entry loads the item unspent and no recipe. That the spend and
/// the recipes are one transaction is the id 0 row of `every_spend_kind_commits_item_and_recipe_together_test`.
pub fn an_interrupt_while_waiting_for_the_character_lock_commits_neither_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool_size = 5
  let stored =
    account_store_support.stored_holding_pooled(
      worn: [],
      items: [
        item_charge_support.bag_item(
          item2: single_row,
          bag_index: 0,
          count: 1,
          charges: 3,
        ),
      ],
      pool_size:,
    )
  let #(epoch, items) = login(stored:)
  let assert [item] = items as "the character holds the item"
  let pool = stored.store.pool
  // A second session holds the character's row lock.
  let locked = process.new_subject()
  let _holder =
    process.spawn_unlinked(fn() {
      let assert Ok(Nil) =
        pog.transaction(pool, fn(connection) {
          let assert Ok(_) =
            pog.query(
              "select character_id from character where character_id = $1 for update",
            )
            |> pog.parameter(
              pog.int(store.character_id_number(stored.character_id)),
            )
            |> pog.execute(connection)
            as "the character's row was locked"
          let release = process.new_subject()
          process.send(locked, release)
          process.receive_forever(release)
          Ok(Nil)
        })
        as "the lock's transaction ended"
      Nil
    })
  let release =
    open_wait.received(from: locked, what: "the character row's lock")
  // The spend waits at lock_character_for_save.
  let replies = process.new_subject()
  let assert Ok(ToWorker(pid)) =
    worker.ask(
      stored.store.name,
      spend(
        stored:,
        epoch:,
        item:,
        stack_count: 1,
        charges: 2,
        learn: [recipe],
        open_sets: [],
      ),
      account_store_support.ask_deadline(),
      fn(answer) { process.send(replies, answer) },
    )
    as "the store started a worker for the spend"
  let monitor = process.monitor(pid)
  // End the backend that waits for the lock.
  let waiting = waiting_backend(pool:)
  let assert Ok(_) =
    pog.query("select pg_terminate_backend($1)")
    |> pog.parameter(pog.int(waiting))
    |> pog.execute(pool)
    as "the waiting backend was ended"
  let _ended =
    open_wait.selected(
      selector: process.new_selector()
        |> process.select_specific_monitor(monitor, fn(down) { down }),
      what: "the spend's worker to end",
    )
  process.send(release, Nil)
  assert account_store_support.recipes_after_termination(
      pool:,
      character_id: store.character_id_number(stored.character_id),
    )
    == []
    && account_store_support.read_after_termination(fn() {
      row_read(stored:, item:)
    })
    == [#(1, 3)]
    as "nothing was committed"
  let #(next_epoch, reloaded) =
    login_with(stored:, ask: answer_after_termination)
  assert list.map(reloaded, fn(held) { #(held.stack_count, held.words.charges) })
    == [#(1, 3)]
    as "the next entry loads the item unspent"
  assert answer_after_termination(
      stored:,
      request: spend(
        stored:,
        epoch: next_epoch,
        item:,
        stack_count: 1,
        charges: 2,
        learn: [recipe],
        open_sets: [],
      ),
    )
    == ForItems(ItemsSaved)
  assert account_store_support.recipes_after_termination(
      pool:,
      character_id: store.character_id_number(stored.character_id),
    )
    == [recipe]
    as "the same spend with no lock held commits both: the interrupted one was the only reason nothing was saved"
  account_store_support.stop(stored.store)
}

/// The store's answer to `request`, asked again while the store is unavailable: a connection of
/// the pool that a test ended fails the request that meets it before running anything, and the
/// pool replaces it after its one-second reconnect backoff, so an unavailable answer committed
/// nothing.
fn answer_after_termination(
  stored stored: Stored,
  request request: store.Request,
) -> store.Answer {
  let answers = process.new_subject()
  event_wait.until("the store to answer", fn() {
    let answer = answer(stored:, request:)
    process.send(answers, answer)
    answer != store.Unavailable
  })
  let assert [answer, ..] =
    list.reverse(already_there.drained(
      from: answers,
      because: "each try of the request sent its answer before the wait ended",
    ))
    as "the last try answered"
  answer
}

/// The process id of the backend that waits for a lock: the test waits until there is one.
fn waiting_backend(pool pool: pog.Connection) -> Int {
  let query = fn() {
    pog.query(
      "select pid from pg_stat_activity where datname = current_database() and wait_event_type = 'Lock' and pid <> pg_backend_pid()",
    )
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
  }
  event_wait.until("a store request to wait for the character's row lock", fn() {
    case query() {
      Ok(pog.Returned(rows:, ..)) -> rows != []
      Error(error) ->
        panic as { "the backends were not read: " <> string.inspect(error) }
    }
  })
  let assert Ok(pog.Returned(rows: [pid, ..], ..)) = query()
    as "the waiting backend is still there"
  pid
}
