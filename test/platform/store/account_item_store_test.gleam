//// Takes from the account's inventory on the real store, against a migrated database of the
//// test's own (`test/support/database_support.gleam`). Expected values come from the store's
//// contract in the doc comments of `AccountItemsRequest` and `AccountItemsAnswer`
//// (`genesis_prime/platform/store/store`): a take deletes the entry and gives what it grants in
//// one transaction, only while the login is the character's current one, the account holds the
//// entry and each raised stack is as the request holds it; an entry of a multi-claim item is
//// kept. The store is told what a take grants, so the AccountItem ids here name rows only.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{
  type AccountId, type AccountItemGrant, type AccountItemsAnswer, AccountId,
  AccountItemAdded, AccountItemGone, AccountItemNotSaved, AccountItemOverCap,
  AccountItemSaveRefused, AccountItemTaken, AccountItems, AddAccountItem,
  ForAccountItems, GrantedCurrency, GrantedEntitlement, GrantedItem,
  HeldAccountItem, Placed, StackGrowth, TakeAccountItem,
}
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/result
import gleam/string
import load/load_wait_lock
import platform/store/account_store_support.{type Store}
import pog
import support/account_race_support
import support/database_support
import support/event_wait
import tools/open_wait
import tools/owned_test
import unitest

const reward_item = 90_844

const protobucks = 14

fn added(
  store store: Store,
  account account: AccountId,
  account_item_id account_item_id: Int,
) -> Int {
  let assert ForAccountItems(AccountItemAdded(held:, account_currencies: _)) =
    account_store_support.ask(
      store:,
      request: AccountItems(AddAccountItem(
        account_id: account,
        account_item_id:,
      )),
    )
    as "the entry is added"
  assert held.account_item_id == account_item_id
  held.entry_id
}

fn take(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  entry_id entry_id: Int,
  keeps_entry keeps_entry: Bool,
  grant grant: AccountItemGrant,
) -> AccountItemsAnswer {
  let assert ForAccountItems(answer) =
    account_store_support.ask(
      store:,
      request: AccountItems(TakeAccountItem(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        entry_id:,
        keeps_entry:,
        grant:,
      )),
    )
    as "a take is answered with the answer of the account's items"
  answer
}

fn login(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> store.SessionEpoch {
  account_store_support.login_epoch(
    store:,
    account:,
    character_id: store.character_id(character_id),
  )
}

fn one_stack(bag_index: Int) -> AccountItemGrant {
  GrantedItem(account_store_support.one_new_stack(
    item2: reward_item,
    bag_index:,
  ))
}

/// The account's stored entitlement counts, by id.
fn entitlements_of(
  store store: Store,
  account account: AccountId,
) -> List(#(Int, Int)) {
  let AccountId(account_id) = account
  let assert Ok(returned) =
    pog.query(
      "select entitlement_id, entitlement_count from account_entitlement where account_id = $1 order by 1",
    )
    |> pog.parameter(pog.int(account_id))
    |> pog.returning({
      use entitlement_id <- decode.field(0, decode.int)
      use entitlement_count <- decode.field(1, decode.int)
      decode.success(#(entitlement_id, entitlement_count))
    })
    |> pog.execute(store.pool)
    as "the entitlement rows were read"
  returned.rows
}

fn stacks_of(store store: Store, character_id character_id: Int) -> List(Int) {
  account_store_support.stack_counts_of(
    store:,
    character_id:,
    item2: reward_item,
  )
}

pub fn a_take_deletes_the_entry_and_grants_in_one_transaction_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let their_epoch = login(store:, account:, character_id: theirs)
  let their_entry = added(store:, account:, account_item_id: 180)
  let assert AccountItemTaken(made: [their_stack], total: None) =
    take(
      store:,
      account:,
      character_id: theirs,
      epoch: their_epoch,
      entry_id: their_entry,
      keeps_entry: False,
      grant: one_stack(0),
    )
    as "a take of an item answers the stack it made"
  assert their_stack.item2_id == Item2Id(reward_item)
  assert account_store_support.account_items_of(store:, account:) == []
    as "the entry is deleted"
  assert stacks_of(store:, character_id: theirs) == [1]

  let epoch = login(store:, account:, character_id: mine)
  let currency = added(store:, account:, account_item_id: 2485)
  assert take(
      store:,
      account:,
      character_id: mine,
      epoch:,
      entry_id: currency,
      keeps_entry: False,
      grant: GrantedCurrency(protobucks, 5),
    )
    == AccountItemTaken(made: [], total: Some(5))
    as "a take of a currency item answers the total after it"
  assert account_store_support.account_items_of(store:, account:) == []
  assert account_race_support.totals_of(store:, account:) == [#(protobucks, 5)]

  let multi = added(store:, account:, account_item_id: 28)
  let assert AccountItemTaken(made: [mine_stack], total: None) =
    take(
      store:,
      account:,
      character_id: mine,
      epoch:,
      entry_id: multi,
      keeps_entry: True,
      grant: one_stack(0),
    )
    as "a multi-claim take gives the item"
  assert account_store_support.account_items_of(store:, account:)
    == [HeldAccountItem(multi, 28)]
    as "and keeps the entry"

  // Nothing of a take is saved when one of its rows is not as the request holds it.
  let entry = added(store:, account:, account_item_id: 180)
  let held = [HeldAccountItem(multi, 28), HeldAccountItem(entry, 180)]
  let refused = fn(grant) {
    take(
      store:,
      account:,
      character_id: mine,
      epoch:,
      entry_id: entry,
      keeps_entry: False,
      grant:,
    )
  }
  let assert AccountItemSaveRefused(constraint: _) = refused(one_stack(0))
    as "a slot that holds an item refuses the take"
  let grown = fn(item_guid, item2_id, held_count) {
    refused(
      GrantedItem(
        Placed(
          item2_id: Item2Id(item2_id),
          grow: [StackGrowth(item_guid:, held_count:, new_count: 2)],
          make: [],
        ),
      ),
    )
  }
  assert grown(987_654_321, reward_item, 1) == AccountItemNotSaved
    as "a stack the database does not hold"
  assert grown(their_stack.item_guid, reward_item, 1) == AccountItemNotSaved
    as "a stack of another character"
  assert grown(mine_stack.item_guid, reward_item + 1, 1) == AccountItemNotSaved
    as "a stack of another Item2"
  assert grown(mine_stack.item_guid, reward_item, 9) == AccountItemNotSaved
    as "a stack with another count"
  assert account_store_support.account_items_of(store:, account:) == held
    as "every entry is still held"
  assert stacks_of(store:, character_id: mine) == [1]
  assert stacks_of(store:, character_id: theirs) == [1]
  assert account_race_support.totals_of(store:, account:) == [#(protobucks, 5)]

  // An entitlement: the entry goes unless it is multi-claim, and the count is added to what
  // is stored.
  let slots = fn(entry_id, epoch, keeps_entry) {
    take(
      store:,
      account:,
      character_id: mine,
      epoch:,
      entry_id:,
      keeps_entry:,
      grant: GrantedEntitlement(entitlement_id: 75, count: 2, most_stored: 23),
    )
  }
  let bank = added(store:, account:, account_item_id: 3085)
  assert slots(bank, epoch, False) == AccountItemTaken(made: [], total: Some(2))
  let kept = added(store:, account:, account_item_id: 3085)
  assert slots(kept, epoch, True) == AccountItemTaken(made: [], total: Some(4))
  assert entitlements_of(store:, account:) == [#(75, 4)]
  let held = list.append(held, [HeldAccountItem(kept, 3085)])
  assert account_store_support.account_items_of(store:, account:) == held
  // A later login of the character saves nothing of it.
  let _newer = login(store:, account:, character_id: mine)
  assert slots(kept, epoch, False) == AccountItemNotSaved
  assert entitlements_of(store:, account:) == [#(75, 4)]
  assert account_store_support.account_items_of(store:, account:) == held
  account_store_support.stop(store)
}

pub fn two_takes_at_the_entitlement_cap_grant_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = account_race_support.scene(paths: [0, 1], tokens: 100)
  let account_race_support.Scene(store:, account:, characters:, arrivals: _) =
    scene
  let AccountId(account_id) = account
  let grant = fn(entitlement_id, most_stored) {
    GrantedEntitlement(entitlement_id:, count: 1, most_stored:)
  }
  let request = fn(seated: account_race_support.Seated, entry_id, grant) {
    AccountItems(TakeAccountItem(
      account_id: account,
      character_id: seated.id,
      session_epoch: seated.epoch,
      entry_id:,
      keeps_entry: False,
      grant:,
    ))
  }
  let assert [first, second] = characters
  let entry = fn() { added(store:, account:, account_item_id: 727) }
  let answered = fn(request) {
    let assert ForAccountItems(answer) =
      account_store_support.ask(store:, request:)
      as "a take is answered with the answer of the account's items"
    answer
  }

  // One after the other: the second finds the count at the most it may be.
  let one = entry()
  let other = entry()
  assert answered(request(first, one, grant(49, 1)))
    == AccountItemTaken(made: [], total: Some(1))
  assert answered(request(second, other, grant(49, 1)))
    == AccountItemOverCap(stored: 1)
  assert account_store_support.account_items_of(store:, account:)
    == [HeldAccountItem(other, 727)]
    as "the refused entry is kept"

  // What is given lowers the most that may be stored, to none here.
  assert answered(request(first, other, grant(74, 0)))
    == AccountItemOverCap(stored: 0)

  // Both at once, each with its own entry: both wait for the account's row.
  let left = entry()
  let right = entry()
  let answers =
    account_race_support.asked_over(
      scene:,
      lock: fn(connection) {
        let assert Ok(_) =
          pog.query(
            "select 1 from account where account_id = $1 for no key update",
          )
          |> pog.parameter(pog.int(account_id))
          |> pog.execute(connection)
          as "the account's row was locked"
        Nil
      },
      requests: [
        request(first, left, grant(48, 1)),
        request(second, right, grant(48, 1)),
      ],
    )
  let taken = ForAccountItems(AccountItemTaken(made: [], total: Some(1)))
  let refused = ForAccountItems(AccountItemOverCap(stored: 1))
  assert answers == [taken, refused] || answers == [refused, taken]
    as "one take wins and the other finds the entitlement at its most"
  assert entitlements_of(store:, account:) == [#(48, 1), #(49, 1)]
  assert list.length(account_store_support.account_items_of(store:, account:))
    == 2
  account_store_support.stop(store)
}

/// Both takes are under way before either ends: the test holds the entry's row until both wait.
pub fn two_takes_of_one_single_claim_entry_grant_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = account_race_support.scene(paths: [0, 1], tokens: 100)
  let account_race_support.Scene(store:, account:, characters:, arrivals: _) =
    scene
  let entry = added(store:, account:, account_item_id: 2485)
  let answers =
    account_race_support.asked_over(
      scene:,
      lock: fn(connection) {
        let assert Ok(_) =
          pog.query(
            "select 1 from account_item where account_item_row_id = $1 for update",
          )
          |> pog.parameter(pog.int(entry))
          |> pog.execute(connection)
          as "the entry's row was locked"
        Nil
      },
      requests: list.map(characters, fn(seated) {
        AccountItems(TakeAccountItem(
          account_id: account,
          character_id: seated.id,
          session_epoch: seated.epoch,
          entry_id: entry,
          keeps_entry: False,
          grant: GrantedCurrency(protobucks, 5),
        ))
      }),
    )
  let taken = ForAccountItems(AccountItemTaken(made: [], total: Some(5)))
  let gone = ForAccountItems(AccountItemGone(total: Some(5)))
  assert answers == [taken, gone] || answers == [gone, taken]
    as "one take wins and the other finds the entry gone"
  assert account_race_support.totals_of(store:, account:)
    == [#(account_race_support.token_type, 100), #(protobucks, 5)]
    as "the currency is given once"
  assert account_store_support.account_items_of(store:, account:) == []
  account_store_support.stop(store)
}

/// The account's row is referenced by every account currency row, so a take that locks it
/// against that reference would deadlock with another character's first grant of a currency.
pub fn a_take_and_a_first_currency_grant_of_the_account_both_commit_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 4)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let AccountId(account_id) = account
  let epoch = login(store:, account:, character_id: mine)
  let entry = added(store:, account:, account_item_id: 2485)

  // The grant's transaction keeps the take's write waiting until the take holds its locks.
  let locked = process.new_subject()
  let granted = process.new_subject()
  let _grant =
    process.spawn(fn() {
      let release = process.new_subject()
      let outcome =
        pog.transaction(store.pool, fn(connection) {
          let assert Ok(_) =
            pog.query("lock table account_item in share mode")
            |> pog.execute(connection)
            as "the entries are held against writes"
          process.send(locked, release)
          let Nil =
            open_wait.received(
              from: release,
              what: "the take to wait for the grant",
            )
          sql.add_account_currency(connection, account_id, [protobucks], [5])
        })
      process.send(granted, result.is_ok(outcome))
    })
  let release = open_wait.received(from: locked, what: "the grant's lock")
  let taken = process.new_subject()
  let _take =
    process.spawn(fn() {
      process.send(
        taken,
        take(
          store:,
          account:,
          character_id: mine,
          epoch:,
          entry_id: entry,
          keeps_entry: False,
          grant: GrantedCurrency(protobucks, 5),
        ),
      )
    })
  event_wait.until("the take to wait for the grant's lock", fn() {
    load_wait_lock.waiting(pool: store.pool) != 0
  })
  process.send(release, Nil)
  assert open_wait.received(from: granted, what: "the grant's end")
    as "the grant committed"
  assert open_wait.received(from: taken, what: "the take's answer")
    == AccountItemTaken(made: [], total: Some(10))
    as "and the take added to it"
  assert account_race_support.totals_of(store:, account:) == [#(protobucks, 10)]
  account_store_support.stop(store)
}

pub fn a_take_of_an_entry_taken_after_the_list_was_loaded_answers_gone_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, older, mine) =
    account_store_support.two_characters(store:, class_id: 1)
  let older_epoch = login(store:, account:, character_id: older)
  let entry = added(store:, account:, account_item_id: 2485)
  // The newer login loads the list with the entry; the older login's take commits after it.
  let epoch = login(store:, account:, character_id: mine)
  let claim = fn(character_id, epoch) {
    take(
      store:,
      account:,
      character_id:,
      epoch:,
      entry_id: entry,
      keeps_entry: False,
      grant: GrantedCurrency(protobucks, 5),
    )
  }
  assert claim(older, older_epoch) == AccountItemTaken(made: [], total: Some(5))
  assert claim(mine, epoch) == AccountItemGone(total: Some(5))
    as "a gone currency entry answers what the account holds now"
  assert take(
      store:,
      account:,
      character_id: mine,
      epoch:,
      entry_id: entry,
      keeps_entry: False,
      grant: one_stack(0),
    )
    == AccountItemGone(total: None)
    as "a gone item entry has no total"
  assert account_race_support.totals_of(store:, account:) == [#(protobucks, 5)]
    as "nothing more was given"
  assert stacks_of(store:, character_id: mine) == []
  account_store_support.stop(store)
}

pub fn a_take_after_a_newer_login_of_the_character_is_not_saved_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let old = login(store:, account:, character_id: mine)
  let _newer = login(store:, account:, character_id: mine)
  let entry = added(store:, account:, account_item_id: 180)
  assert take(
      store:,
      account:,
      character_id: mine,
      epoch: old,
      entry_id: entry,
      keeps_entry: False,
      grant: one_stack(0),
    )
    == AccountItemNotSaved
    as "the old login saves nothing"
  assert account_store_support.account_items_of(store:, account:)
    == [HeldAccountItem(entry, 180)]
  assert stacks_of(store:, character_id: mine) == []
  assert take(
      store:,
      account:,
      character_id: mine,
      epoch: old,
      entry_id: entry + 1,
      keeps_entry: False,
      grant: one_stack(0),
    )
    == AccountItemNotSaved
    as "nor is it told that an entry the account does not hold is gone"
  account_store_support.stop(store)
}

pub fn the_migration_moves_held_daily_login_rewards_into_the_account_items_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_empty_database(on: shared, options: "")
  let #(before, from) =
    list.partition(database_support.migration_files(), fn(file) {
      string.compare(file.0, "0101") == order.Lt
    })
  let assert Ok(_) =
    database_support.migrate_over(shared:, database:, extra: before)
    as "the migrations before 0101 applied"
  let assert Ok(_) =
    database_support.psql(with: shared.settings, database:, arguments: [
      "-c",
      "insert into account (login_name, srp_salt, srp_verifier, game_account_id) values ('login-1', '\\x01', '\\x02', '01234567-89ab-cdef-0123-456789abcdef'), ('login-2', '\\x01', '\\x02', '01234567-89ab-cdef-0123-456789abcdee'); insert into account_daily_login_held (account_id, login_day, account_item_id) select account_id, login_day, account_item_id from account, (values ('login-1', 14, 607), ('login-1', 7, 612), ('login-2', 3, 607)) as held(name, login_day, account_item_id) where login_name = name;",
    ])
    as "the held rewards were inserted"
  let assert [migration] =
    list.filter(from, fn(file) { string.starts_with(file.0, "0101_") })
    as "migration 0101 is a file of priv/migrations"
  let assert Ok(_) =
    database_support.migrate_over(shared:, database:, extra: [migration])
    as "migration 0101 applied over the held rewards"
  assert database_support.printed(
      shared:,
      database:,
      query: "select string_agg(login_name || ':' || account_item_id, ' ' order by account_item_row_id) from account_item join account using (account_id)",
    )
    == "login-1:612 login-1:607 login-2:607"
    as "one entry for each held day, in day order"
  assert database_support.printed(
      shared:,
      database:,
      query: "select count(*) from information_schema.tables where table_name = 'account_daily_login_held'",
    )
    == "0"
    as "the old table is gone"
}
