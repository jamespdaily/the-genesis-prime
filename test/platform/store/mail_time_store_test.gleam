//// Delivery, expiry, the inbox cap and the deletion of a character on the real store, against a
//// migrated database of the test's own. Expected values come from these places.
//// - The store's contract in the doc comments of `MailRequest` and `MailAnswer`
////   (`genesis_prime/platform/store/store`).
//// - The server's rules: a mail runs out 30 days after it is made and one with goods then goes
////   home to its sender; a paid mail, a payment and a returned mail never run out (Jim's
////   decision), and each of these ends with its owner when that character is deleted, as its bags
////   do; a character holds 200 mails that have not run out (bezgelor's value), which
////   returns and payments pass.

import genesis_prime/platform/store/store
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support
import pog
import support/character_support
import support/mail_store_support.{type Cast} as db
import support/table_lock_support
import tools/open_wait
import tools/owned_test

/// What a sender asks for its goods.
const price = 500

const day_ms = 86_400_000

/// The mail's delivery moved into the past, as the passing of its delay would.
fn arrived(cast cast: Cast, mail_id mail_id: Int) -> Nil {
  db.change_mail(
    store: cast.store,
    sql: "update \"character\".character_mail set sent_at = now() - interval '2 days', deliver_at = now() - interval '1 second' where mail_id = $1",
    mail_id:,
  )
}

fn guids(items items: List(store.MailedItem)) -> List(Int) {
  list.map(items, fn(item) { item.item_guid })
}

pub fn a_mail_not_yet_due_can_not_be_taken_paid_or_returned_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let item = db.stack(cast:, bag_index: 0)
  let cod = db.posted(cast:, gift: 0, cod: price, items: [item], after: 3600)
  let gift = db.posted(cast:, gift: 100, cod: 0, items: [], after: 3600)
  let waiting = db.theirs_settles(cast:)
  assert waiting.mails == []
  let assert Some(next) = waiting.next_in_ms
    as "the settle says when it arrives"
  assert next > 3_500_000 && next <= 3_600_000
  let ask = fn(request) { db.ask(store: cast.store, request:) }
  assert ask(db.their_take_request(cast:, mail_id: cod, item:))
    == store.MailNotHeld
  assert ask(db.take_credits_request(
      account: cast.account,
      character_id: cast.theirs,
      epoch: cast.their_epoch,
      mail_id: gift,
      gift: 100,
      credits_held: db.cast_credits,
    ))
    == store.MailNotHeld
  assert ask(db.pay_request(cast:, mail_id: cod, cod: price))
    == store.MailNotHeld
  assert ask(db.return_request(cast:, mail_id: cod)) == store.MailNotHeld
  assert db.credits_of(store: cast.store, character_id: cast.theirs)
    == db.cast_credits
  arrived(cast:, mail_id: cod)
  let assert store.MailPaid(..) =
    ask(db.pay_request(cast:, mail_id: cod, cod: price))
    as "a mail that is due is paid"
  account_store_support.stop(cast.store)
}

pub fn an_expired_mail_with_goods_comes_home_and_an_empty_one_is_gone_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let goods_item = db.stack(cast:, bag_index: 0)
  let part_item = db.stack(cast:, bag_index: 1)
  let goods =
    db.posted(cast:, gift: 0, cod: price, items: [goods_item], after: 0)
  let empty = db.posted(cast:, gift: 0, cod: 0, items: [], after: 0)
  let partly = db.posted(cast:, gift: 100, cod: 0, items: [part_item], after: 0)
  let assert store.MailCreditsTaken(..) =
    db.ask(
      store: cast.store,
      request: db.take_credits_request(
        account: cast.account,
        character_id: cast.theirs,
        epoch: cast.their_epoch,
        mail_id: partly,
        gift: 100,
        credits_held: db.cast_credits,
      ),
    )
  list.each([goods, empty, partly], db.run_out(store: cast.store, mail_id: _))
  let theirs = db.theirs_settles(cast:)
  assert theirs.mails == [] && theirs.destroyed == []
    as "the receiver lists none of them, and nothing is destroyed"
  assert list.map(db.rows(store: cast.store), fn(row) { row.mail_id })
    == [goods, partly]
    as "the empty mail is gone"
  let assert [home, rest] = db.mine_settles(cast:).mails
  assert home.mail_id == goods
    && home.sender_id == Some(cast.theirs)
    && home.cod_credits == 0
    && !home.returnable
    && !home.read
    && home.expires_in_ms == None
    && guids(home.items) == [goods_item.item_guid]
  assert rest.mail_id == partly
    && rest.gift_credits == 0
    && guids(rest.items) == [part_item.item_guid]
    as "what was not taken goes home"
  // The sender's own settle finds the mail it sent that ran out.
  let own_item = db.stack(cast:, bag_index: 2)
  let own = db.posted(cast:, gift: 0, cod: 0, items: [own_item], after: 0)
  db.run_out(store: cast.store, mail_id: own)
  assert list.map(db.mine_settles(cast:).mails, fn(mail) { mail.mail_id })
    == [goods, partly, own]
  account_store_support.stop(cast.store)
  // With its sender gone nothing can go home: the mail and its item are deleted and named.
  let cast = db.cast()
  let lost = db.stack(cast:, bag_index: 0)
  let mail_id = db.posted(cast:, gift: 0, cod: 0, items: [lost], after: 0)
  db.delete_character(cast:, character_id: cast.mine)
  db.run_out(store: cast.store, mail_id:)
  let settled = db.theirs_settles(cast:)
  assert settled.mails == [] && settled.destroyed == [lost.item_guid]
  assert db.rows(store: cast.store) == []
  assert db.mailed_items(store: cast.store) == []
  account_store_support.stop(cast.store)
}

pub fn a_paid_cod_a_payment_and_a_returned_mail_never_expire_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let paid =
    db.posted(
      cast:,
      gift: 0,
      cod: price,
      items: [db.stack(cast:, bag_index: 0)],
      after: 0,
    )
  let returned =
    db.posted(
      cast:,
      gift: 0,
      cod: 0,
      items: [db.stack(cast:, bag_index: 1)],
      after: 0,
    )
  let plain = db.posted(cast:, gift: 100, cod: 0, items: [], after: 0)
  let assert store.MailPaid(..) =
    db.ask(
      store: cast.store,
      request: db.pay_request(cast:, mail_id: paid, cod: price),
    )
  let assert store.MailReturned(..) =
    db.ask(
      store: cast.store,
      request: db.return_request(cast:, mail_id: returned),
    )
  let assert [bought, ordinary] = db.theirs_settles(cast:).mails
  assert bought.mail_id == paid && bought.expires_in_ms == None
  assert ordinary.mail_id == plain
  let assert Some(left) = ordinary.expires_in_ms as "any other mail runs out"
  assert left > 29 * day_ms && left <= 30 * day_ms
  let home = db.mine_settles(cast:).mails
  assert list.length(home) == 2
  assert list.all(home, fn(mail) { mail.expires_in_ms == None })
    as "the payment and the returned mail"
  account_store_support.stop(cast.store)
}

pub fn a_take_and_an_expiry_at_once_leave_one_owner_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast_with(pool_size: 4)
  let item = db.stack(cast:, bag_index: 0)
  let mail_id = db.posted(cast:, gift: 100, cod: 0, items: [item], after: 0)
  db.run_out(store: cast.store, mail_id:)
  let gate =
    db.holding_rows(
      store: cast.store,
      query: "select 1 from \"character\".character_mail where mail_id = $1 for update",
      id: mail_id,
    )
  let taken = process.new_subject()
  db.asked(
    store: cast.store,
    request: store.Mail(request: db.their_take_request(cast:, mail_id:, item:)),
    replies: taken,
  )
  let settled = process.new_subject()
  db.asked(
    store: cast.store,
    request: store.Mail(
      request: store.SettleMail(
        account_id: cast.account,
        character_id: store.character_id(cast.mine),
        session_epoch: cast.epoch,
        held: [],
      ),
    ),
    replies: settled,
  )
  db.waiting_for(store: cast.store, count: 2, what: "both to wait for the mail")
  table_lock_support.release_lock(gate)
  assert open_wait.received(from: taken, what: "the take's answer")
    == store.ForMail(store.MailNotHeld)
  let assert store.ForMail(store.DueMail(mails: [home], ..)) =
    open_wait.received(from: settled, what: "the settle's answer")
  assert home.gift_credits == 100 && guids(home.items) == [item.item_guid]
  assert db.bags_of(store: cast.store, character_id: cast.theirs) == []
  account_store_support.stop(cast.store)
}

/// `count` text mails from `sender` waiting for `recipient`, none due yet.
fn fill(
  cast cast: Cast,
  recipient recipient: Int,
  sender sender: Int,
  count count: Int,
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "insert into \"character\".character_mail (recipient_id, sender_id, subject, body, deliver_at) select $1, $2, 's', 'b', now() + interval '1 day' from generate_series(1, $3)",
    )
    |> pog.parameter(pog.int(recipient))
    |> pog.parameter(pog.int(sender))
    |> pog.parameter(pog.int(count))
    |> pog.execute(cast.store.pool)
    as "the inbox was filled"
  Nil
}

fn inbox_count(cast cast: Cast, recipient recipient: Int) -> Int {
  list.count(db.rows(store: cast.store), fn(row) {
    row.recipient_id == recipient
  })
}

pub fn a_full_inbox_refuses_a_send_and_takes_a_return_or_a_payment_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast_with(pool_size: 4)
  let third =
    character_support.insert(
      pool: cast.store.pool,
      account: cast.account,
      name: "Cy Dee",
      class_id: 1,
      path: 2,
    )
  db.set_credits(
    store: cast.store,
    character_id: third,
    amount: db.cast_credits,
  )
  let third_epoch =
    account_store_support.login_epoch(
      store: cast.store,
      account: cast.account,
      character_id: store.character_id(third),
    )
  let back = db.posted(cast:, gift: 100, cod: 0, items: [], after: 0)
  let cod =
    db.posted(
      cast:,
      gift: 0,
      cod: price,
      items: [db.stack(cast:, bag_index: 0)],
      after: 0,
    )
  fill(cast:, recipient: cast.theirs, sender: third, count: 197)
  // Two senders meet the last place: each send is held after it has counted.
  db.gate_inserts(store: cast.store)
  let gate =
    db.holding_rows(
      store: cast.store,
      query: "select 1 from (select pg_advisory_xact_lock($1)) as held",
      id: db.gate_key,
    )
  let replies = process.new_subject()
  let from_mine = db.mail_request(cast:, gift: 0, cod: 0, items: [], after: 0)
  let from_third =
    db.mail_request(
      cast: db.Cast(..cast, mine: third, epoch: third_epoch),
      gift: 0,
      cod: 0,
      items: [],
      after: 0,
    )
  list.each([from_mine, from_third], fn(request) {
    db.asked(store: cast.store, request: store.Mail(request:), replies:)
  })
  db.waiting_for(store: cast.store, count: 2, what: "both sends to wait")
  table_lock_support.release_lock(gate)
  let answers =
    list.map([1, 2], fn(_) {
      let assert store.ForMail(answer) =
        open_wait.received(from: replies, what: "a send's answer")
      answer
    })
  assert list.count(answers, fn(answer) { answer == store.MailNotHeld }) == 1
    as "one of the two takes the last place"
  assert inbox_count(cast:, recipient: cast.theirs) == 200
  assert db.ask(
      store: cast.store,
      request: db.mail_request(cast:, gift: 0, cod: 0, items: [], after: 0),
    )
    == store.MailNotHeld
  // A return and a payment pass the cap of the inbox they go to.
  fill(cast:, recipient: cast.mine, sender: third, count: 200)
  let assert store.MailReturned(..) =
    db.ask(store: cast.store, request: db.return_request(cast:, mail_id: back))
  let assert store.MailPaid(..) =
    db.ask(
      store: cast.store,
      request: db.pay_request(cast:, mail_id: cod, cod: price),
    )
  assert inbox_count(cast:, recipient: cast.mine) == 202
  account_store_support.stop(cast.store)
}

pub fn mail_that_ran_out_leaves_room_in_a_full_inbox_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  fill(cast:, recipient: cast.theirs, sender: cast.mine, count: 200)
  // Both characters were away as they ran out, so no settle has ended them.
  let assert Ok(_) =
    pog.query(
      "update \"character\".character_mail set sent_at = now() - interval '40 days', deliver_at = now() - interval '40 days', expires_at = now() - interval '10 days' where recipient_id = $1",
    )
    |> pog.parameter(pog.int(cast.theirs))
    |> pog.execute(cast.store.pool)
    as "the inbox's mail ran out"
  let assert store.MailSent(..) =
    db.ask(
      store: cast.store,
      request: db.mail_request(cast:, gift: 0, cod: 0, items: [], after: 0),
    )
  account_store_support.stop(cast.store)
}

pub fn goods_sent_to_a_deleted_character_come_home_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let item = db.stack(cast:, bag_index: 0)
  let mail_id =
    db.posted(cast:, gift: 0, cod: price, items: [item], after: 3600)
  arrived(cast:, mail_id:)
  let assert [asking] = db.theirs_settles(cast:).mails
  assert asking.cod_credits == price
  db.delete_character(cast:, character_id: cast.theirs)
  let assert [home] = db.mine_settles(cast:).mails
  assert home.mail_id == mail_id
    && home.sender_id == None
    && home.cod_credits == 0
    && !home.returnable
    && home.expires_in_ms == None
    && guids(home.items) == [item.item_guid]
  account_store_support.stop(cast.store)
}

pub fn a_mail_that_never_runs_out_ends_with_its_deleted_owner_test() -> Nil {
  use <- owned_test.run(60_000)
  let paid = fn(cast: Cast, mail_id: Int) {
    let assert store.MailPaid(..) =
      db.ask(
        store: cast.store,
        request: db.pay_request(cast:, mail_id:, cod: price),
      )
    Nil
  }
  let returned = fn(cast: Cast, mail_id: Int) {
    let assert store.MailReturned(..) =
      db.ask(store: cast.store, request: db.return_request(cast:, mail_id:))
    Nil
  }
  let ran_out = fn(cast: Cast, mail_id: Int) {
    db.run_out(store: cast.store, mail_id:)
    let assert [_] = db.mine_settles(cast:).mails as "the goods came home"
    Nil
  }
  // What was done with goods sent for a price, whether their buyer or their seller is then
  // deleted, and the mails and the items in them that are left to the other one.
  list.each(
    [
      #("the payment of a deleted seller", paid, False, 1, 1),
      #("the paid goods of a deleted buyer", paid, True, 1, 0),
      #("the returned goods of a deleted sender", returned, False, 0, 0),
      #("the goods that came home to a deleted sender", ran_out, False, 0, 0),
    ],
    fn(row) {
      let #(what, done, buyer_deleted, mails_left, items_left) = row
      let cast = db.cast()
      let item = db.stack(cast:, bag_index: 0)
      let mail_id =
        db.posted(cast:, gift: 0, cod: price, items: [item], after: 0)
      done(cast, mail_id)
      let #(character_id, survivors) = case buyer_deleted {
        True -> #(cast.theirs, db.mine_settles)
        False -> #(cast.mine, db.theirs_settles)
      }
      db.delete_character(cast:, character_id:)
      let mails = survivors(cast).mails
      assert list.length(mails) == mails_left as what
      assert list.length(list.flat_map(mails, fn(mail) { mail.items }))
        == items_left
        as { what <> ": the items" }
      assert list.length(db.mailed_items(store: cast.store)) == items_left
        as { what <> ": no item is left in a mail of nobody" }
      account_store_support.stop(cast.store)
    },
  )
}

pub fn two_deleted_characters_who_mailed_each_other_do_not_deadlock_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast_with(pool_size: 4)
  list.each([cast, db.swapped(cast)], fn(cast) {
    let item = db.stack(cast:, bag_index: 0)
    db.posted(cast:, gift: 0, cod: price, items: [item], after: 0)
  })
  let assert [asking] = db.theirs_settles(cast:).mails
  assert asking.cod_credits == price
  let gate =
    db.holding_rows(
      store: cast.store,
      query: "select 1 from \"character\".character_mail where recipient_id = $1 or sender_id = $1 for update",
      id: cast.mine,
    )
  let replies = process.new_subject()
  list.each([cast.mine, cast.theirs], fn(character_id) {
    db.asked(
      store: cast.store,
      request: db.deletion(account: cast.account, character_id:),
      replies:,
    )
  })
  db.waiting_for(store: cast.store, count: 2, what: "both deletions to wait")
  table_lock_support.release_lock(gate)
  list.each([1, 2], fn(_) {
    assert open_wait.received(from: replies, what: "a deletion's answer")
      == db.deleted()
  })
  assert db.rows(store: cast.store) == []
  assert db.mailed_items(store: cast.store) == []
  account_store_support.stop(cast.store)
}

pub fn a_mail_due_while_the_server_was_down_is_listed_at_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let due = db.posted(cast:, gift: 100, cod: 0, items: [], after: 86_400)
  let _later = db.posted(cast:, gift: 100, cod: 0, items: [], after: 3600)
  arrived(cast:, mail_id: due)
  let epoch =
    account_store_support.login_epoch(
      store: cast.store,
      account: cast.account,
      character_id: store.character_id(cast.theirs),
    )
  let cast = db.Cast(..cast, their_epoch: epoch)
  let listed = db.theirs_settles(cast:)
  assert list.map(listed.mails, fn(mail) { mail.mail_id }) == [due]
  let assert Some(next) = listed.next_in_ms
  assert next > 3_500_000 && next <= 3_600_000
  // A settle that holds mails reads only the others, and names the ones that are gone.
  assert db.ask(
      store: cast.store,
      request: store.SettleMail(
        account_id: cast.account,
        character_id: store.character_id(cast.theirs),
        session_epoch: epoch,
        held: [due, 999],
      ),
    )
    |> fn(answer) {
      let assert store.DueMail(mails:, gone:, ..) = answer
      #(mails, gone)
    }
    == #([], [999])
  account_store_support.stop(cast.store)
}
