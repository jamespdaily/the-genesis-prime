//// The requests of the plain mail on the real store, against a migrated database of the test's
//// own (`test/support/database_support.gleam`): the send that takes the cost and writes one row
//// in one transaction, the open, and the delete. Expected values come from these places.
//// - `priv/migrations/0091_character_mail.sql`: one row for each mail, its recipient deleted with
////   the mail, its sender cleared when the sender goes, and the checks named below.
//// - The store's contract in the doc comments of `MailRequest` and `MailAnswer`
////   (`genesis_prime/platform/store/store`): a send runs only while the character's epoch is the
////   request's and the character holds exactly the credits the request names, and at least the
////   cost; it then lowers the credits by the cost and inserts one row, all or none; a refusing
////   check or foreign key is answered by its name.
//// - `buy_from_vendor.sql`: the same fence and the same exact-total compare of the credits.
//// - `GameLib.CodeEnumGenericError.mail_results`: the numbers the rule gives the answers (53 for
////   a recipient that is gone, 54 for a send not held).
//// A write does not raise the epoch, a load does, so the rows are read straight from the table.

import genesis_prime/character/mail/mail
import genesis_prime/data/message/mail_delete.{MailDelete}
import genesis_prime/platform/service/service.{ToWorker}
import genesis_prime/platform/store/store
import genesis_prime/platform/store/worker
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import load/load_wait_lock
import platform/store/account_store_support.{type Store}
import pog
import support/event_wait
import support/mail_store_support as db
import support/mail_support
import support/table_lock_support
import tools/open_wait
import tools/owned_test

const subject_fits = "character_mail_subject_fits"

const recipient_exists = "character_mail_recipient_exists"

/// The characters of the test: two of the account the store holds, and the epoch of a login of
/// the first.
type Cast {
  Cast(
    store: Store,
    account: store.AccountId,
    mine: Int,
    theirs: Int,
    epoch: store.SessionEpoch,
  )
}

/// An account with two characters (Zed Qu, Abe Cd) on a store of its own, the first holding 500
/// credits and logged in.
fn cast() -> Cast {
  cast_with(pool_size: 2)
}

/// `cast` on a pool of `pool_size` connections.
fn cast_with(pool_size pool_size: Int) -> Cast {
  let store = account_store_support.start_store(pool_size:)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  db.set_credits(store:, character_id: mine, amount: 500)
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  Cast(store:, account:, mine:, theirs:, epoch:)
}

pub fn mail_store_failed_send_takes_no_money_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, epoch:) = cast()
  // A send that passes the fence and the cost, with a subject the table's check refuses: the
  // insert fails after the cost was taken, so the whole statement changes nothing.
  assert db.send(
      store:,
      account:,
      sender: mine,
      epoch:,
      recipient: theirs,
      credits_held: 500,
      cost: 50,
      subject: string.repeat("a", 50),
      body: "Body",
    )
    == store.MailRefused(constraint: subject_fits)
    as "a subject over 49 units breaks the table's check, which the answer names"
  assert db.rows(store:) == [] as "no row is written"
  assert db.credits_of(store:, character_id: mine) == 500
    as "the purse is as it was"
  // A purse that moved since the login is not the one the request names: not held, no row, no
  // money taken.
  assert db.send(
      store:,
      account:,
      sender: mine,
      epoch:,
      recipient: theirs,
      credits_held: 600,
      cost: 50,
      subject: "Hello",
      body: "Body",
    )
    == store.MailNotHeld
    as "credits other than the request names are not held"
  // Credits held below the cost are not held either.
  assert db.send(
      store:,
      account:,
      sender: mine,
      epoch:,
      recipient: theirs,
      credits_held: 500,
      cost: 501,
      subject: "Hello",
      body: "Body",
    )
    == store.MailNotHeld
    as "credits below the cost are not held"
  assert db.rows(store:) == [] as "no row is written by either"
  assert db.credits_of(store:, character_id: mine) == 500
    as "the purse is as it was after both"
  // The rule gives the answer 54 and keeps the purse.
  let #(state, rules) = mail_support.a_player(credits: 500)
  let message = mail_support.plain(subject: "Hello", body: "Body", speed: 0)
  let held =
    mail_support.saving(
      state:,
      rules:,
      message:,
      recipient_id: mail_support.recipient_number,
    )
  let #(done, outs) =
    mail_support.mail_answered(state: held, rules:, answer: store.MailNotHeld)
  assert mail_support.results_of(outs:) == [#(mail_support.send_action, 0, 54)]
    as "a send not held is Mail_FailedToCreate, 54"
  assert mail_support.credits(state: done) == 500 as "the purse is as it was"
  // A send that is held writes one row and takes the cost.
  let assert store.MailSent(mail_id:, credits:) =
    db.send(
      store:,
      account:,
      sender: mine,
      epoch:,
      recipient: theirs,
      credits_held: 500,
      cost: 50,
      subject: "Hello",
      body: "Body",
    )
    as "a send that passes everything is stored"
  assert credits == 450 as "the answer holds the credits after the cost"
  assert db.credits_of(store:, character_id: mine) == 450
    as "the purse lost the cost"
  assert db.rows(store:)
    == [
      db.Row(
        mail_id:,
        recipient_id: theirs,
        sender_id: Some(mine),
        subject: "Hello",
        body: "Body",
        read: False,
        due: True,
      ),
    ]
    as "one row, for the recipient, due at once and unread"
  account_store_support.stop(store)
}

pub fn mail_store_double_delete_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, epoch:) = cast()
  let id =
    db.insert(
      store:,
      recipient: mine,
      sender: theirs,
      subject: "S",
      body: "B",
      due_in_seconds: -5,
    )
  // The first delete removes the row, the second finds none: it answers no id removed.
  let delete = fn() {
    db.delete(
      store:,
      account:,
      character_id: store.character_id(mine),
      epoch:,
      mail_ids: [id],
    )
  }
  assert delete() == store.MailRemoved(mail_ids: [id])
    as "the first delete removes the mail"
  assert db.rows(store:) == [] as "the row is gone"
  assert delete() == store.MailRemoved(mail_ids: [])
    as "the second delete removes none"
  // A mail of another character is not the character's to delete.
  let theirs_mail =
    db.insert(
      store:,
      recipient: theirs,
      sender: mine,
      subject: "S",
      body: "B",
      due_in_seconds: -5,
    )
  assert db.delete(
      store:,
      account:,
      character_id: store.character_id(mine),
      epoch:,
      mail_ids: [theirs_mail],
    )
    == store.MailRemoved(mail_ids: [])
    as "another character's mail is not removed by this character"
  assert list_ids(db.rows(store:)) == [theirs_mail]
    as "the other character's row stays"
  // The rule tells the first delete's id with a 0x05A7 and the second's with result 71.
  let #(state, rules) = mail_support.a_player(credits: 0)
  let #(held, _) =
    mail_support.taken(
      state:,
      rules:,
      asked: mail.Deletes(message: MailDelete(mail_ids: [id])),
    )
  let #(_, outs) =
    mail_support.mail_answered(
      state: held,
      rules:,
      answer: store.MailRemoved(mail_ids: []),
    )
  assert mail_support.result_numbers(outs:) == [71]
    as "an id not removed is result 71"
  account_store_support.stop(store)
}

fn list_ids(rows rows: List(db.Row)) -> List(Int) {
  list.map(rows, fn(row) { row.mail_id })
}

pub fn mail_store_stale_session_send_is_fenced_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, epoch: first_epoch) = cast()
  // A later login of the same character raises the epoch: the first login's send is not held.
  let later_epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert first_epoch != later_epoch as "a later login raised the epoch"
  assert db.send(
      store:,
      account:,
      sender: mine,
      epoch: first_epoch,
      recipient: theirs,
      credits_held: 500,
      cost: 50,
      subject: "Hello",
      body: "Body",
    )
    == store.MailNotHeld
    as "a send under the older epoch is not held"
  assert db.rows(store:) == [] as "no row is written"
  assert db.credits_of(store:, character_id: mine) == 500 as "no money is taken"
  // The same fence holds an open and a delete.
  let id =
    db.insert(
      store:,
      recipient: mine,
      sender: theirs,
      subject: "S",
      body: "B",
      due_in_seconds: -5,
    )
  assert db.open(
      store:,
      account:,
      character_id: store.character_id(mine),
      epoch: first_epoch,
      mail_ids: [id],
    )
    == store.MailNotHeld
    as "an open under the older epoch is not held"
  assert db.delete(
      store:,
      account:,
      character_id: store.character_id(mine),
      epoch: first_epoch,
      mail_ids: [id],
    )
    == store.MailNotHeld
    as "a delete under the older epoch is not held"
  assert list_ids(db.rows(store:)) == [id] as "the row stays"
  assert db.read_at(store:, mail_id: id) == "" as "and stays unread"
  // The newer login's send is held.
  let assert store.MailSent(..) =
    db.send(
      store:,
      account:,
      sender: mine,
      epoch: later_epoch,
      recipient: theirs,
      credits_held: 500,
      cost: 50,
      subject: "Hello",
      body: "Body",
    )
    as "the later login's send is stored"
  account_store_support.stop(store)
}

pub fn mail_store_recipient_deleted_between_find_and_send_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, epoch:) = cast()
  // The find saw the character; it was deleted before the send reached the store.
  assert account_store_support.ask(
      store:,
      request: store.Select(store.DeleteCharacter(
        account,
        store.character_id(theirs),
      )),
    )
    == store.ForSelect(store.Deleted(store.CharacterDeleted))
    as "the store deletes the recipient"
  let answer =
    db.send(
      store:,
      account:,
      sender: mine,
      epoch:,
      recipient: theirs,
      credits_held: 500,
      cost: 50,
      subject: "Hello",
      body: "Body",
    )
  assert answer == store.MailRefused(constraint: recipient_exists)
    as "the foreign key to the recipient refuses, and the answer names it"
  assert db.rows(store:) == [] as "no row is written"
  assert db.credits_of(store:, character_id: mine) == 500 as "no money is taken"
  // The rule gives that answer result 53 and keeps the purse.
  let #(state, rules) = mail_support.a_player(credits: 500)
  let message = mail_support.plain(subject: "Hello", body: "Body", speed: 0)
  let held =
    mail_support.saving(
      state:,
      rules:,
      message:,
      recipient_id: mail_support.recipient_number,
    )
  let #(done, outs) = mail_support.mail_answered(state: held, rules:, answer:)
  assert mail_support.results_of(outs:) == [#(mail_support.send_action, 0, 53)]
    as "a recipient that is gone is Mail_CannotFindPlayer, 53"
  assert mail_support.credits(state: done) == 500 as "the purse is as it was"
  assert done.asking == None as "the save is answered"
  account_store_support.stop(store)
}

pub fn mail_store_open_is_idempotent_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, epoch:) = cast()
  let id =
    db.insert(
      store:,
      recipient: mine,
      sender: theirs,
      subject: "S",
      body: "B",
      due_in_seconds: -5,
    )
  let other =
    db.insert(
      store:,
      recipient: theirs,
      sender: mine,
      subject: "S",
      body: "B",
      due_in_seconds: -5,
    )
  let open = fn(ids) {
    db.open(
      store:,
      account:,
      character_id: store.character_id(mine),
      epoch:,
      mail_ids: ids,
    )
  }
  assert db.read_at(store:, mail_id: id) == "" as "the mail starts unread"
  let assert store.MailMarked(..) = open([id, other])
    as "an open of held ids is answered"
  let first = db.read_at(store:, mail_id: id)
  assert first != "" as "the open set the read moment"
  assert db.read_at(store:, mail_id: other) == ""
    as "another character's mail is not marked by this character"
  // Seed an earlier read moment: a second open keeps it as first set.
  db.set_read_long_ago(store:, mail_id: id)
  let seeded = db.read_at(store:, mail_id: id)
  let assert store.MailMarked(..) = open([id]) as "the second open is answered"
  assert db.read_at(store:, mail_id: id) == seeded
    as "a second open leaves read_at as it was first set"
  account_store_support.stop(store)
}

/// What a send of the crossing pair came to: its answer, or the end of its worker before one.
type Outcome {
  Answered(store.MailAnswer)
  WorkerEnded
}

pub fn mail_store_crossing_sends_both_commit_test() -> Nil {
  use <- owned_test.run(60_000)
  // Two workers, the test's lock and the test's count of waiting statements hold four connections.
  let Cast(store:, account:, mine:, theirs:, epoch:) = cast_with(pool_size: 4)
  db.set_credits(store:, character_id: theirs, amount: 500)
  let their_epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(theirs),
    )
  db.gate_inserts(store:)
  // The test holds the gate, so both sends wait inside their transaction, each holding its own
  // sender's character row, before either checks the foreign key to the other's row.
  let gate =
    table_lock_support.hold_open(pool: store.pool, work: fn(connection) {
      let assert Ok(_) =
        pog.query(
          "select count(*) from (select pg_advisory_xact_lock("
          <> int.to_string(db.gate_key)
          <> ")) as taken",
        )
        |> pog.execute(connection)
        as "the gate was taken"
      Nil
    })
  let started =
    list.map([#(mine, theirs, epoch), #(theirs, mine, their_epoch)], fn(pair) {
      let #(sender, recipient, epoch) = pair
      let replies = process.new_subject()
      let assert Ok(ToWorker(pid)) =
        worker.ask(
          store.name,
          store.Mail(request: store.SendMail(
            account_id: account,
            character_id: store.character_id(sender),
            session_epoch: epoch,
            recipient_id: store.character_id(recipient),
            credits_held: 500,
            cost: 50,
            subject: "Hello",
            body: "Body",
            deliver_after_seconds: 0,
          )),
          account_store_support.ask_deadline(),
          fn(answer) { process.send(replies, answer) },
        )
        as "the store started a worker"
      let selector =
        process.new_selector()
        |> process.select_map(replies, fn(answer) {
          let assert store.ForMail(answer) = answer
            as "a mail request is answered with the answer of the mail"
          Answered(answer)
        })
        |> process.select_specific_monitor(process.monitor(pid), fn(_down) {
          WorkerEnded
        })
      selector
    })
  event_wait.until("both sends to wait at the gate", fn() {
    load_wait_lock.waiting(pool: store.pool) >= 2
  })
  table_lock_support.release_lock(gate)
  let outcomes =
    list.map(started, fn(selector) {
      open_wait.selected(
        selector:,
        what: "a send's answer or the end of its worker",
      )
    })
  let sent = fn(outcome) {
    case outcome {
      Answered(store.MailSent(..)) -> True
      Answered(_) | WorkerEnded -> False
    }
  }
  assert list.all(outcomes, sent)
    as "two players who mail each other at once are both sent: their character locks do not wait for each other's foreign key"
  assert list.length(db.rows(store:)) == 2 as "both rows are written"
  account_store_support.stop(store)
}

pub fn mail_store_delete_keeps_a_mail_not_yet_due_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, epoch:) = cast()
  let due =
    db.insert(
      store:,
      recipient: mine,
      sender: theirs,
      subject: "S",
      body: "B",
      due_in_seconds: -5,
    )
  let timed =
    db.insert(
      store:,
      recipient: mine,
      sender: theirs,
      subject: "S",
      body: "B",
      due_in_seconds: 3600,
    )
  // The client lists only the due mail, so an id it names that is not due is one it was never
  // shown: the delete leaves it, as the open does.
  assert db.delete(
      store:,
      account:,
      character_id: store.character_id(mine),
      epoch:,
      mail_ids: [due, timed],
    )
    == store.MailRemoved(mail_ids: [due])
    as "only the due mail is removed"
  assert list_ids(db.rows(store:)) == [timed] as "the mail not yet due stays"
  account_store_support.stop(store)
}
