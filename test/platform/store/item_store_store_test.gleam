//// The item store's purchases and history on the real store, against a migrated database of the
//// test's own (`test/support/database_support.gleam`). Expected values come from the store's
//// contract in the doc comments of `AccountItemsRequest` and `AccountItemsAnswer`
//// (`genesis_prime/platform/store/store`) and from migration 0134. The history's times are
//// FILETIMEs (`0x1400a14c0`): 100 ns units from 1601, 116,444,736,000,000,000 of them before
//// 1970. The store is told what a purchase adds and costs, so the offers here are made up.

import genesis_prime/platform/store/store.{
  type AccountId, type AccountItemsAnswer, AccountId, AccountItemNotSaved,
  AccountItemSaveRefused, AccountItems, BuyOffer, ForAccountItems,
  HeldAccountCurrency, HeldPurchase, ListPurchases, OfferBought, OfferTooDear,
  PurchasesListed,
}
import gleam/dynamic/decode
import gleam/int
import gleam/list
import platform/store/account_store_support.{type Store}
import pog
import support/account_race_support
import tools/owned_test

const omnibits = 6

const protobucks = 14

const filetime_of_1970 = 116_444_736_000_000_000

fn buy(
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  price price: Int,
  things things: List(Int),
) -> store.Request {
  AccountItems(BuyOffer(
    account_id: account,
    character_id: store.character_id(character_id),
    session_epoch: epoch,
    offer_id: 10,
    offer_name: "Made-up offer",
    account_currency_type_id: omnibits,
    price:,
    account_item_ids: things,
  ))
}

fn asked(
  store store: Store,
  request request: store.Request,
) -> AccountItemsAnswer {
  let assert ForAccountItems(answer) =
    account_store_support.ask(store:, request:)
    as "the store answers the account's items"
  answer
}

/// A store with one account, one character of it that is logged in, and `omni` OmniBits.
fn buyer(omni omni: Int) -> #(Store, AccountId, Int, store.SessionEpoch) {
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let AccountId(number) = account
  account_race_support.insert_total(
    store:,
    account: number,
    kind: omnibits,
    amount: omni,
  )
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  #(store, account, mine, epoch)
}

fn history(
  store store: Store,
  account account: AccountId,
) -> List(store.HeldPurchase) {
  let assert PurchasesListed(purchases:) =
    asked(store:, request: AccountItems(ListPurchases(account_id: account)))
    as "the history was listed"
  purchases
}

/// What a purchase that changed nothing leaves: `omni` OmniBits, no entry and no history row.
fn unchanged(
  store store: Store,
  account account: AccountId,
  omni omni: Int,
) -> Nil {
  assert account_race_support.totals_of(store:, account:) == [#(omnibits, omni)]
  assert account_store_support.account_items_of(store:, account:) == []
  assert history(store:, account:) == []
}

/// Seconds since 1970 by the database's clock.
fn database_seconds(store store: Store) -> Int {
  let assert Ok(returned) =
    pog.query("select floor(extract(epoch from now()))::bigint")
    |> pog.returning({
      use seconds <- decode.field(0, decode.int)
      decode.success(seconds)
    })
    |> pog.execute(store.pool)
    as "the clock was read"
  let assert [seconds] = returned.rows
  seconds
}

pub fn a_purchase_pays_delivers_and_records_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(store, account, mine, epoch) = buyer(omni: 100)
  let AccountId(number) = account
  account_race_support.insert_total(
    store:,
    account: number,
    kind: protobucks,
    amount: 5,
  )
  let before = database_seconds(store:)
  let assert OfferBought(entries:, account_currencies:) =
    asked(
      store:,
      request: buy(account:, character_id: mine, epoch:, price: 30, things: [
        180,
        180,
        28,
      ]),
    )
    as "the offer was bought"
  assert account_currencies
    == [HeldAccountCurrency(omnibits, 70), HeldAccountCurrency(protobucks, 5)]
  assert entries == account_store_support.account_items_of(store:, account:)
    as "each new entry's id is answered with its AccountItem id"
  assert list.map(entries, fn(one) { one.account_item_id }) == [180, 180, 28]
  assert account_race_support.totals_of(store:, account:)
    == [#(omnibits, 70), #(protobucks, 5)]
  let assert [
    HeldPurchase(
      offer_name: "Made-up offer",
      account_currency_type_id: 6,
      price: 30,
      purchased_at_filetime: made,
      purchase_id: _,
    ),
  ] = history(store:, account:)
    as "one purchase was recorded"
  let seconds = { made - filetime_of_1970 } / 10_000_000
  assert seconds >= before && seconds <= database_seconds(store:)
  account_store_support.stop(store)
}

pub fn a_purchase_above_the_balance_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(store, account, mine, epoch) = buyer(omni: 29)
  let purchase = fn(price) {
    asked(
      store:,
      request: buy(account:, character_id: mine, epoch:, price:, things: [180]),
    )
  }
  assert purchase(30)
    == OfferTooDear(account_currencies: [HeldAccountCurrency(omnibits, 29)])
  unchanged(store:, account:, omni: 29)

  // The balance the purchase before spent is gone for the next one.
  let assert OfferBought(..) = purchase(29)
  assert purchase(1)
    == OfferTooDear(account_currencies: [HeldAccountCurrency(omnibits, 0)])
  assert list.length(account_store_support.account_items_of(store:, account:))
    == 1
  assert list.length(history(store:, account:)) == 1
  account_store_support.stop(store)
}

pub fn a_purchase_that_fails_halfway_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(store, account, mine, epoch) = buyer(omni: 100)
  assert asked(
      store:,
      request: buy(account:, character_id: mine, epoch:, price: 30, things: [
        180,
        0,
      ]),
    )
    == AccountItemSaveRefused(constraint: "account_item_is_positive")
  unchanged(store:, account:, omni: 100)
  account_store_support.stop(store)
}

pub fn two_purchases_at_once_spend_a_balance_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = account_race_support.scene(paths: [0, 1], tokens: 100)
  let account_race_support.Scene(store:, account:, characters:, arrivals: _) =
    scene
  let AccountId(number) = account
  account_race_support.insert_total(
    store:,
    account: number,
    kind: omnibits,
    amount: 30,
  )
  let answers =
    account_race_support.asked_over(
      scene:,
      lock: fn(connection) {
        let assert Ok(_) =
          pog.query(
            "select 1 from account where account_id = $1 for no key update",
          )
          |> pog.parameter(pog.int(number))
          |> pog.execute(connection)
          as "the account's row was locked"
        Nil
      },
      requests: list.map(characters, fn(seated) {
        AccountItems(
          BuyOffer(
            account_id: account,
            character_id: seated.id,
            session_epoch: seated.epoch,
            offer_id: 10,
            offer_name: "Made-up offer",
            account_currency_type_id: omnibits,
            price: 30,
            account_item_ids: [180],
          ),
        )
      }),
    )
  let spent = [
    HeldAccountCurrency(omnibits, 0),
    HeldAccountCurrency(account_race_support.token_type, 100),
  ]
  assert list.count(answers, fn(answer) {
      case answer {
        ForAccountItems(OfferBought(account_currencies:, ..)) ->
          account_currencies == spent
        _ -> False
      }
    })
    == 1
  assert list.count(answers, fn(answer) {
      answer == ForAccountItems(OfferTooDear(account_currencies: spent))
    })
    == 1
  assert list.length(account_store_support.account_items_of(store:, account:))
    == 1
  assert list.length(history(store:, account:)) == 1
  account_store_support.stop(store)
}

pub fn an_older_logins_purchase_is_not_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(store, account, mine, older) = buyer(omni: 100)
  let _newer =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert asked(
      store:,
      request: buy(
        account:,
        character_id: mine,
        epoch: older,
        price: 30,
        things: [180],
      ),
    )
    == AccountItemNotSaved
  unchanged(store:, account:, omni: 100)
  account_store_support.stop(store)
}

pub fn the_history_holds_the_accounts_newest_100_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  // Purchases 1 to 101, made a second apart from 2026-01-01 00:00:00 UTC.
  let record = fn(account: AccountId, first, last) {
    let AccountId(number) = account
    let assert Ok(_) =
      pog.query(
        "insert into account_purchase (account_id, offer_id, offer_name, account_currency_type_id, price, purchased_at)
         select $1, 10, 'Made-up offer ' || n, 6, n, to_timestamp(1767225600 + n)
         from generate_series($2::int, $3::int) as n order by n",
      )
      |> pog.parameter(pog.int(number))
      |> pog.parameter(pog.int(first))
      |> pog.parameter(pog.int(last))
      |> pog.execute(store.pool)
      as "the purchases were inserted"
    Nil
  }
  record(account, 1, 101)
  record(other, 500, 500)
  let listed = history(store:, account:)
  assert list.map(listed, fn(one) { one.price })
    == int.range(from: 2, to: 102, with: [], run: fn(all, n) { [n, ..all] })
  let assert [newest, ..] = listed
  assert newest.offer_name == "Made-up offer 101"
  assert newest.purchased_at_filetime
    == { 1_767_225_600 + 101 } * 10_000_000 + filetime_of_1970
  account_store_support.stop(store)
}
