//// Cash on delivery and the return of mail on the real store, against a migrated database of the
//// test's own. Expected values come from these places.
//// - The store's contract in the doc comments of `MailRequest` and `MailAnswer`
////   (`genesis_prime/platform/store/store`): a payment or a return changes all it names or
////   nothing, and one of two that meet wins.
//// - `opcode.0x123`, `opcode.0x124`: the client pays a cash on delivery and returns a mail, and
////   leaves every check of the store's to the server.
//// - The server's rules: the price goes to the seller in a mail of its own; a seller who was
////   deleted is owed nothing (a marked guess); a returned mail asks nothing for its goods.

import genesis_prime/platform/store/store
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support
import support/mail_store_support.{type Cast} as db
import support/table_lock_support
import tools/open_wait
import tools/owned_test

/// What the sender asks for its goods.
const price = 500

/// The mail's row, held by a transaction of the test's own, so what is asked next waits for it.
fn holding_mails(cast cast: Cast) -> table_lock_support.Lock {
  db.holding_rows(
    store: cast.store,
    query: "select 1 from \"character\".character_mail where $1 > 0 for update",
    id: 1,
  )
}

/// Asks both requests while the mails are held, and gives their answers once each waits.
fn at_once(
  cast cast: Cast,
  first first: store.MailRequest,
  second second: store.MailRequest,
) -> #(store.MailAnswer, store.MailAnswer) {
  let gate = holding_mails(cast:)
  let ask = fn(request) {
    let replies = process.new_subject()
    db.asked(store: cast.store, request: store.Mail(request:), replies:)
    replies
  }
  let one = ask(first)
  let two = ask(second)
  db.waiting_for(store: cast.store, count: 2, what: "both to wait for the mail")
  table_lock_support.release_lock(gate)
  let assert store.ForMail(one) =
    open_wait.received(from: one, what: "the first answer")
  let assert store.ForMail(two) =
    open_wait.received(from: two, what: "the second answer")
  #(one, two)
}

pub fn a_paid_cod_moves_the_price_to_the_sellers_mail_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast_with(pool_size: 4)
  let item = db.stack(cast:, bag_index: 0)
  let mail_id = db.posted(cast:, gift: 0, cod: price, items: [item], after: 0)
  let assert [asking] = db.theirs_settles(cast:).mails
  assert asking.cod_credits == price && asking.returnable
  let purse = db.credits_of(store: cast.store, character_id: cast.theirs)
  let pay = db.pay_request(cast:, mail_id:, cod: price)
  let #(first, second) = at_once(cast:, first: pay, second: pay)
  let paid =
    store.MailPaid(
      credits: purse - price,
      seller_name: Some(db.name_of(store: cast.store, character_id: cast.mine)),
    )
  assert [first, second] == [paid, store.MailNotHeld]
    || [first, second] == [store.MailNotHeld, paid]
    as "one payment of two is made"
  assert db.credits_of(store: cast.store, character_id: cast.theirs)
    == purse - price
  let assert [bought] = db.theirs_settles(cast:).mails
  assert bought.cod_credits == 0
    && !bought.returnable
    && bought.expires_in_ms == None
    && list.length(bought.items) == 1
  let assert [payment] = db.mine_settles(cast:).mails
    as "the seller has one mail"
  assert payment.kind == store.Payment
    && payment.gift_credits == price
    && payment.cod_credits == 0
    && payment.sender_id == Some(cast.theirs)
    && !payment.returnable
    && payment.expires_in_ms == None
    && payment.subject == ""
    && payment.body == ""
  account_store_support.stop(cast.store)
}

pub fn a_cod_whose_seller_is_gone_costs_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let item = db.stack(cast:, bag_index: 0)
  let mail_id = db.posted(cast:, gift: 0, cod: price, items: [item], after: 0)
  let assert [asking] = db.theirs_settles(cast:).mails
  assert asking.cod_credits == price
  db.delete_character(cast:, character_id: cast.mine)
  let assert [free] = db.theirs_settles(cast:).mails
  assert free.cod_credits == 0 && !free.returnable && free.sender_id == None
  // The client still shows the price it was listed.
  let purse = db.credits_of(store: cast.store, character_id: cast.theirs)
  assert db.ask(
      store: cast.store,
      request: db.pay_request(cast:, mail_id:, cod: price),
    )
    == store.MailPaid(credits: purse, seller_name: None)
  assert db.credits_of(store: cast.store, character_id: cast.theirs) == purse
  assert list.length(db.rows(store: cast.store)) == 1 as "no payment mail"
  assert db.ask(
      store: cast.store,
      request: db.their_take_request(cast:, mail_id:, item:),
    )
    == store.MailItemTaken
  account_store_support.stop(cast.store)
}

pub fn a_returned_mail_is_the_senders_with_its_goods_and_no_cod_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let item = db.stack(cast:, bag_index: 0)
  let mail_id = db.posted(cast:, gift: 0, cod: price, items: [item], after: 0)
  assert db.ask(store: cast.store, request: db.return_request(cast:, mail_id:))
    == store.MailReturned(sender_name: db.name_of(
      store: cast.store,
      character_id: cast.mine,
    ))
  let assert [home] = db.mine_settles(cast:).mails
  assert home.mail_id == mail_id
    && home.sender_id == Some(cast.theirs)
    && home.cod_credits == 0
    && !home.returnable
    && !home.read
    && home.expires_in_ms == None
    && list.map(home.items, fn(held) { held.item_guid }) == [item.item_guid]
  assert db.theirs_settles(cast:).mails == []
  assert db.ask(store: cast.store, request: db.return_request(cast:, mail_id:))
    == store.MailNotHeld
    as "a second return finds nothing"
  assert db.ask(
      store: cast.store,
      request: db.take_item_request(
        account: cast.account,
        character_id: cast.mine,
        epoch: cast.epoch,
        mail_id:,
        item_guid: item.item_guid,
        bag_index: 0,
      ),
    )
    == store.MailItemTaken
    as "the sender pays nothing for its own goods"
  account_store_support.stop(cast.store)
}

pub fn a_return_and_a_take_at_once_leave_one_owner_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast_with(pool_size: 4)
  let item = db.stack(cast:, bag_index: 0)
  let mail_id = db.posted(cast:, gift: 100, cod: 0, items: [item], after: 0)
  let #(returned, taken) =
    at_once(
      cast:,
      first: db.return_request(cast:, mail_id:),
      second: db.their_take_request(cast:, mail_id:, item:),
    )
  let in_bags =
    db.bags_of(store: cast.store, character_id: cast.theirs)
    |> list.map(fn(row) { row.0 })
  let in_mail = list.map(db.mailed_items(store: cast.store), fn(row) { row.1 })
  case returned, taken {
    store.MailReturned(..), store.MailNotHeld -> {
      assert in_bags == [] && in_mail == [item.item_guid]
      let assert [home] = db.mine_settles(cast:).mails
      assert home.gift_credits == 100
    }
    store.MailNotHeld, store.MailItemTaken -> {
      assert in_bags == [item.item_guid] && in_mail == []
      assert db.mine_settles(cast:).mails == []
    }
    _, _ -> panic as "one of the return and the take wins"
  }
  account_store_support.stop(cast.store)
}

pub fn two_crossing_returns_do_not_deadlock_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast_with(pool_size: 5)
  let back = db.swapped(cast)
  let theirs_in =
    db.posted(
      cast:,
      gift: 0,
      cod: price,
      items: [db.stack(cast:, bag_index: 0)],
      after: 0,
    )
  let mine_in =
    db.posted(
      cast: back,
      gift: 0,
      cod: price,
      items: [db.stack(cast: back, bag_index: 0)],
      after: 0,
    )
  let #(first, second) =
    at_once(
      cast:,
      first: db.return_request(cast:, mail_id: theirs_in),
      second: db.return_request(cast: back, mail_id: mine_in),
    )
  let assert store.MailReturned(..) = first
  let assert store.MailReturned(..) = second
  // A return that meets the deletion of the character it goes back to: the return takes that
  // character's row before the mail's, as the deletion does, so neither waits in a circle.
  let third =
    db.posted(
      cast:,
      gift: 100,
      cod: 0,
      items: [db.stack(cast:, bag_index: 1)],
      after: 0,
    )
  let gate = holding_mails(cast:)
  let returned = process.new_subject()
  db.asked(
    store: cast.store,
    request: store.Mail(request: db.return_request(cast:, mail_id: third)),
    replies: returned,
  )
  db.waiting_for(store: cast.store, count: 1, what: "the return to wait")
  let gone = process.new_subject()
  db.asked(
    store: cast.store,
    request: db.deletion(account: cast.account, character_id: cast.mine),
    replies: gone,
  )
  db.waiting_for(store: cast.store, count: 2, what: "the deletion to wait")
  table_lock_support.release_lock(gate)
  let assert store.ForMail(store.MailReturned(..)) =
    open_wait.received(from: returned, what: "the return's answer")
  assert open_wait.received(from: gone, what: "the deletion's answer")
    == db.deleted()
  account_store_support.stop(cast.store)
}
