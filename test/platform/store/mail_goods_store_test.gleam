//// Mail with credits and items on the real store, against a migrated database of the test's own:
//// the send that moves the goods, the takes that move them out, and what a deletion of either
//// character leaves. Expected values come from these places.
//// - The store's contract in the doc comments of `MailRequest` and `MailAnswer`
////   (`genesis_prime/platform/store/store`): a send or a take changes all it names or nothing,
////   for the login that holds the character, and an item keeps its guid as it moves.
//// - `priv/migrations/0108_mail_goods.sql`: an item in a mail keeps its mail from being deleted,
////   a mail outlives its recipient, and a mail made before the file runs out 30 days after it
////   was sent.
//// - The server's rules: a mail with goods runs out 30 days after it is made, and a deleted
////   recipient's goods go back to the sender at its next listing.
//// - `item_refund`: the end of a refund window sets bit 3 of an item's flags in memory alone, by
////   the item timer and by a load after the end, and the stored row keeps the bit clear. The
////   client shows a refund only for an item sent with a window left (`0x140569d30`).

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_rule
import genesis_prime/character/mail/mail
import genesis_prime/character/message as character_message
import genesis_prime/data/table/id
import genesis_prime/platform/service/service.{ToWorker}
import genesis_prime/platform/store/store
import genesis_prime/platform/store/worker
import genesis_prime/shared/item/item_refund
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import load/load_wait_lock
import platform/store/account_store_support.{type Store}
import pog
import qcheck
import support/already_there
import support/character_rule_driver_support as driver
import support/database_support
import support/event_wait
import support/facts_support
import support/item_builder
import support/mail_store_support as db
import support/mail_support
import support/table_lock_support
import tools/open_wait
import tools/owned_test
import unitest

/// Item2 14974 and 14975, stacks a player mails.
const tonic = 14_974

const salve = 14_975

const credits = 5000

/// Two characters of one account on a store of its own, each with 5000 credits and logged in.
type Cast {
  Cast(
    store: Store,
    account: store.AccountId,
    mine: Int,
    theirs: Int,
    epoch: store.SessionEpoch,
    their_epoch: store.SessionEpoch,
  )
}

fn cast() -> Cast {
  cast_with(pool_size: 2)
}

fn cast_with(pool_size pool_size: Int) -> Cast {
  let store = account_store_support.start_store(pool_size:)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  db.set_credits(store:, character_id: mine, amount: credits)
  db.set_credits(store:, character_id: theirs, amount: credits)
  Cast(
    store:,
    account:,
    mine:,
    theirs:,
    epoch: account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    ),
    their_epoch: account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(theirs),
    ),
  )
}

fn delete_character(cast cast: Cast, character_id character_id: Int) -> Nil {
  assert account_store_support.ask(
      store: cast.store,
      request: deletion(account: cast.account, character_id:),
    )
    == deleted()
    as "the store deletes the character"
}

/// The request of the account's deletion of the character.
fn deletion(
  account account: store.AccountId,
  character_id character_id: Int,
) -> store.Request {
  store.Select(store.DeleteCharacter(account, store.character_id(character_id)))
}

/// The answer to a deletion that deleted its character.
fn deleted() -> store.Answer {
  store.ForSelect(store.Deleted(store.CharacterDeleted))
}

/// Asks the store and does not wait, so the test goes on while the request waits for a lock:
/// its answer comes to `replies`. The time it is given cannot run out.
fn asked(
  store store: Store,
  request request: store.Request,
  replies replies: process.Subject(store.Answer),
) -> Nil {
  let assert Ok(ToWorker(_)) =
    worker.ask(
      store.name,
      request,
      account_store_support.ends_in(within_ms: 600_000),
      fn(answer) { process.send(replies, answer) },
    )
    as "the store started a worker"
  Nil
}

/// Holds the rows `query` takes for `id`, in a transaction of the test's own, until the lock is
/// released.
fn holding_rows(
  store store: Store,
  query query: String,
  id id: Int,
) -> table_lock_support.Lock {
  table_lock_support.hold_open(pool: store.pool, work: fn(connection) {
    let assert Ok(_) =
      pog.query(query)
      |> pog.parameter(pog.int(id))
      |> pog.execute(connection)
      as "the rows were taken"
    Nil
  })
}

/// Waits until `count` statements of the store wait for a lock.
fn waiting_for(store store: Store, count count: Int, what what: String) -> Nil {
  event_wait.until(what, fn() {
    load_wait_lock.waiting(pool: store.pool) >= count
  })
}

/// The cast with its two characters the other way round.
fn swapped(cast: Cast) -> Cast {
  Cast(
    ..cast,
    mine: cast.theirs,
    theirs: cast.mine,
    epoch: cast.their_epoch,
    their_epoch: cast.epoch,
  )
}

/// The mail the send of `gift` and `items` from `mine` to `theirs` makes.
fn mailed(
  cast cast: Cast,
  gift gift: Int,
  items items: List(store.HeldItem),
) -> Int {
  let assert store.MailSent(mail_id:, ..) =
    db.send_goods(
      store: cast.store,
      account: cast.account,
      sender: cast.mine,
      epoch: cast.epoch,
      recipient: cast.theirs,
      credits_held: db.credits_of(store: cast.store, character_id: cast.mine),
      cost: 50,
      gift:,
      items:,
    )
    as "the mail is sent"
  mail_id
}

// ---- 10. all or none ----

pub fn a_send_moves_every_item_and_coin_or_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = cast()
  let Cast(store:, account:, mine:, theirs:, epoch:, ..) = cast
  let first =
    db.give_item(
      store:,
      character_id: mine,
      item2_id: tonic,
      bag_index: 0,
      stack_count: 20,
    )
  let second =
    db.give_item(
      store:,
      character_id: mine,
      item2_id: salve,
      bag_index: 1,
      stack_count: 1,
    )
  let send = fn(credits_held, epoch, second) {
    db.send_goods(
      store:,
      account:,
      sender: mine,
      epoch:,
      recipient: theirs,
      credits_held:,
      cost: 1011,
      gift: 100,
      items: [first, second],
    )
  }
  let unchanged = fn(what, purse) {
    assert db.rows(store:) == [] as what
    assert db.mailed_items(store:) == [] as what
    assert db.credits_of(store:, character_id: mine) == purse as what
    assert list.map(db.bags_of(store:, character_id: mine), fn(row) { row.0 })
      == [first.item_guid, second.item_guid]
      as what
  }
  // A coin spent since the login.
  db.set_credits(store:, character_id: mine, amount: 4999)
  assert send(credits, epoch, second) == store.MailNotHeld
  unchanged("a spent coin", 4999)
  db.set_credits(store:, character_id: mine, amount: credits)
  // The second item is not where the request holds it: the first does not move alone.
  assert send(credits, epoch, store.HeldItem(..second, bag_index: 5))
    == store.MailNotHeld
  unchanged("a moved item", credits)
  // A later login holds the character.
  let later =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert send(credits, epoch, second) == store.MailNotHeld
  unchanged("a newer login", credits)
  // All of it together: the price and the gift leave the purse, the items the bags.
  let assert store.MailSent(mail_id:, credits: left) =
    send(credits, later, second)
  assert left == credits - 1011 - 100
  assert db.credits_of(store:, character_id: mine) == left
  assert db.bags_of(store:, character_id: mine) == []
  assert db.mailed_items(store:)
    == [#(mail_id, first.item_guid), #(mail_id, second.item_guid)]
    as "each item is in the mail under its guid"
  assert db.gifts(store:) == [#(mail_id, 100)]
  account_store_support.stop(store)
  // The recipient is gone: nothing leaves the sender.
  let cast = cast_with(pool_size: 2)
  let item =
    db.give_item(
      store: cast.store,
      character_id: cast.mine,
      item2_id: tonic,
      bag_index: 0,
      stack_count: 1,
    )
  delete_character(cast:, character_id: cast.theirs)
  assert db.send_goods(
      store: cast.store,
      account: cast.account,
      sender: cast.mine,
      epoch: cast.epoch,
      recipient: cast.theirs,
      credits_held: credits,
      cost: 1011,
      gift: 100,
      items: [item],
    )
    == store.MailRefused(constraint: "character_mail_recipient_exists")
  assert db.rows(store: cast.store) == []
  assert db.credits_of(store: cast.store, character_id: cast.mine) == credits
  assert db.bags_of(store: cast.store, character_id: cast.mine)
    == [#(item.item_guid, 0)]
  account_store_support.stop(cast.store)
}

// ---- 11. nothing is made or lost ----

/// One thing a character does: `by` is 0 for the first and 1 for the second.
type Step {
  Step(kind: Int, by: Int, pick: Int, amount: Int)
}

fn steps() -> qcheck.Generator(List(Step)) {
  qcheck.generic_list(
    elements_from: qcheck.map(
      qcheck.tuple2(
        qcheck.tuple2(
          qcheck.bounded_int(from: 0, to: 2),
          qcheck.bounded_int(from: 0, to: 1),
        ),
        qcheck.tuple2(
          qcheck.bounded_int(from: 0, to: 5),
          qcheck.bounded_int(from: 0, to: 300),
        ),
      ),
      fn(drawn) {
        let #(#(kind, by), #(pick, amount)) = drawn
        Step(kind:, by:, pick:, amount:)
      },
    ),
    length_from: qcheck.bounded_int(from: 1, to: 12),
  )
}

/// The `pick`th of the list, round it, when it holds any.
fn picked(from from: List(a), pick pick: Int) -> Result(a, Nil) {
  case from {
    [] -> Error(Nil)
    _ -> list.first(list.drop(from, pick % list.length(from)))
  }
}

/// The mails the character may take from.
fn mails_of(cast cast: Cast, character_id character_id: Int) -> List(Int) {
  db.rows(store: cast.store)
  |> list.filter(fn(row) { row.recipient_id == character_id })
  |> list.map(fn(row) { row.mail_id })
}

/// Carries out the step and gives the price it paid.
fn carried_out(cast cast: Cast, step step: Step) -> Int {
  let Cast(store:, account:, mine:, theirs:, epoch:, their_epoch:) = cast
  let #(own, other, epoch) = case step.by {
    0 -> #(mine, theirs, epoch)
    _ -> #(theirs, mine, their_epoch)
  }
  let purse = db.credits_of(store:, character_id: own)
  case step.kind {
    0 -> {
      let items =
        db.bags_of(store:, character_id: own)
        |> list.drop(step.pick % 3)
        |> list.take(2)
        |> list.map(fn(row) {
          let #(item_guid, bag_index) = row
          held(store:, item_guid:, bag_index:)
        })
      case
        db.send_goods(
          store:,
          account:,
          sender: own,
          epoch:,
          recipient: other,
          credits_held: purse,
          cost: 50,
          gift: step.amount,
          items:,
        )
      {
        store.MailSent(..) -> 50
        store.MailNotHeld -> 0
        _ -> panic as "a send is sent or not held"
      }
    }
    1 -> {
      let mails = mails_of(cast:, character_id: own)
      let items =
        list.filter(db.mailed_items(store:), fn(row) {
          list.contains(mails, row.0)
        })
      let taken =
        list.map(db.bags_of(store:, character_id: own), fn(row) { row.1 })
      let assert Ok(free) =
        list.find(int_range(16), fn(index) { !list.contains(taken, index) })
      case picked(from: items, pick: step.pick) {
        Error(Nil) -> 0
        Ok(#(mail_id, item_guid)) -> {
          assert db.ask(
              store:,
              request: db.take_item_request(
                account:,
                character_id: own,
                epoch:,
                mail_id:,
                item_guid:,
                bag_index: free,
              ),
            )
            == store.MailItemTaken
          0
        }
      }
    }
    _ -> {
      let mails = mails_of(cast:, character_id: own)
      let gifts =
        list.filter(db.gifts(store:), fn(row) { list.contains(mails, row.0) })
      case picked(from: gifts, pick: step.pick) {
        Error(Nil) -> 0
        Ok(#(mail_id, gift)) -> {
          assert db.ask(
              store:,
              request: db.take_credits_request(
                account:,
                character_id: own,
                epoch:,
                mail_id:,
                gift:,
                credits_held: purse,
              ),
            )
            == store.MailCreditsTaken(credits: purse + gift)
          0
        }
      }
    }
  }
}

/// The numbers from 0 up to `count`, the last left out.
fn int_range(count: Int) -> List(Int) {
  list.index_map(list.repeat(Nil, count), fn(_, index) { index })
}

/// The item of the guid as its character holds it.
fn held(
  store store: Store,
  item_guid item_guid: Int,
  bag_index bag_index: Int,
) -> store.HeldItem {
  let assert Ok(returned) =
    pog.query(
      "select item2_id, stack_count from character_item where item_guid = $1",
    )
    |> pog.parameter(pog.int(item_guid))
    |> pog.returning({
      use item2_id <- decode.field(0, decode.int)
      use stack_count <- decode.field(1, decode.int)
      decode.success(#(item2_id, stack_count))
    })
    |> pog.execute(store.pool)
    as "the item was read"
  let assert [#(item2_id, stack_count)] = returned.rows
  item_builder.made(
    item_guid:,
    item2_id: id.Item2Id(item2_id),
    stack: store.NewStack(
      location: 1,
      bag_index:,
      stack_count:,
      words: store.plain_words,
    ),
  )
}

pub fn sends_and_takes_keep_the_sum_of_items_and_credits_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = cast()
  let Cast(store:, mine:, theirs:, ..) = cast
  let made =
    list.map(int_range(6), fn(index) {
      let owner = case index % 2 {
        0 -> mine
        _ -> theirs
      }
      db.give_item(
        store:,
        character_id: owner,
        item2_id: tonic,
        bag_index: index / 2,
        stack_count: index + 1,
      ).item_guid
    })
    |> list.sort(int.compare)
  // What the prices took, kept beside the database's own rows from one drawn list to the next.
  let paid = process.new_subject()
  process.send(paid, 0)
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(8),
    steps(),
    fn(drawn) {
      list.each(drawn, fn(step) {
        let price = carried_out(cast:, step:)
        let before =
          already_there.message(
            from: paid,
            because: "this process sent the total before this step",
          )
        let spent = before + price
        process.send(paid, spent)
        let items =
          [
            db.bags_of(store:, character_id: mine),
            db.bags_of(store:, character_id: theirs),
          ]
          |> list.flatten
          |> list.map(fn(row) { row.0 })
          |> list.append(list.map(db.mailed_items(store:), fn(row) { row.1 }))
          |> list.sort(int.compare)
        assert items == made as "each item is in one place"
        let mailed =
          list.fold(db.gifts(store:), 0, fn(sum, row) { sum + row.1 })
        assert db.credits_of(store:, character_id: mine)
          + db.credits_of(store:, character_id: theirs)
          + mailed
          + spent
          == 2 * credits
          as "each credit is in a purse, in a mail or paid as a price"
      })
    },
  )
  account_store_support.stop(store)
}

// ---- 12. one item, two takes ----

pub fn two_takes_of_one_item_at_once_give_it_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // Two workers, the test's lock and the test's count of waiting statements hold four
  // connections.
  let cast = cast_with(pool_size: 4)
  let Cast(store:, account:, mine:, theirs:, their_epoch:, ..) = cast
  let item =
    db.give_item(
      store:,
      character_id: mine,
      item2_id: tonic,
      bag_index: 0,
      stack_count: 1,
    )
  let mail_id = mailed(cast:, gift: 0, items: [item])
  // The test holds the taker's row, so both takes are under way before either reads the mail.
  let gate =
    holding_rows(
      store:,
      query: "select 1 from character where character_id = $1 for update",
      id: theirs,
    )
  let replies = process.new_subject()
  list.each([0, 1], fn(bag_index) {
    asked(
      store:,
      request: store.Mail(request: db.take_item_request(
        account:,
        character_id: theirs,
        epoch: their_epoch,
        mail_id:,
        item_guid: item.item_guid,
        bag_index:,
      )),
      replies:,
    )
  })
  waiting_for(
    store:,
    count: 2,
    what: "both takes to wait for the character's row",
  )
  table_lock_support.release_lock(gate)
  let selector = process.new_selector() |> process.select(replies)
  let answers =
    list.map([1, 2], fn(_) {
      open_wait.selected(selector:, what: "a take's answer")
    })
  assert list.count(answers, fn(answer) {
      answer == store.ForMail(store.MailItemTaken)
    })
    == 1
    as "one take gets the item"
  assert list.count(answers, fn(answer) {
      answer == store.ForMail(store.MailNotHeld)
    })
    == 1
    as "the other finds it gone"
  assert list.length(db.bags_of(store:, character_id: theirs)) == 1
  assert db.mailed_items(store:) == []
  account_store_support.stop(store)
}

// ---- a refund that ended ----

/// The items with the refund windows that ended closed, as the item timer's firing leaves them.
fn closed_by_the_timer(
  state: character.State,
  rules: character_rule.Rules,
) -> character.State {
  driver.steps(state:, rules:, messages: [
    character_message.Expiring(facts: facts_support.none()),
  ]).0
}

/// The items with the refund windows that ended closed, as world entry holds the loaded ones.
fn closed_by_a_load(
  state: character.State,
  _rules: character_rule.Rules,
) -> character.State {
  let now_unix_ms = world_entry_support.saved_at_entry()
  character.State(
    ..state,
    items: item_refund.marked_at_load(items: state.items, now_unix_ms:),
  )
}

pub fn a_bought_item_is_mailed_whatever_became_of_its_refund_test() -> Nil {
  use <- owned_test.run(60_000)
  let now_unix_ms = world_entry_support.saved_at_entry()
  // The end of the refund from now, what the connection made of it, and whether it holds bit 3.
  let rows = [
    #("ended, by the timer", -1000, closed_by_the_timer, True),
    #("ended, by a load", -1000, closed_by_a_load, True),
    #("still open", 3_600_000, closed_by_a_load, False),
  ]
  list.each(rows, fn(row) {
    let #(why, ends_in_ms, closed, marked) = row
    let cast = cast()
    let Cast(store:, account:, mine:, theirs:, epoch:, their_epoch:) = cast
    let assert store.ForItems(store.Bought(made: [bought], ..)) =
      account_store_support.ask(
        store:,
        request: store.Items(store.BuyFromVendor(
          account_id: account,
          character_id: store.character_id(mine),
          session_epoch: epoch,
          currency_type_id: 1,
          held: credits,
          cost: 0,
          grow: [],
          make: [
            store.NewStack(
              location: 1,
              bag_index: 0,
              stack_count: 5,
              words: store.ItemWords(
                ..store.plain_words,
                refund: Some(store.Refund(
                  until_unix_ms: now_unix_ms + ends_in_ms,
                  unit_price: 67,
                  currency_type_id: 1,
                )),
              ),
            ),
          ],
          satchel: [],
          item2_id: id.Item2Id(tonic),
          reuse_item_guid: None,
        )),
      )
      as why
    // The item is mailed by the character's rule, whose ask the store answers.
    let #(state, rules) = mail_support.a_player(credits:)
    let state =
      closed(
        character.State(
          ..state,
          character_id: store.character_id(mine),
          items: [bought],
          saves: character.Saves(..state.saves, session_epoch: epoch),
        ),
        rules,
      )
    let assert [held] = state.items as why
    assert item_refund.forfeited(words: held.words) == marked as why
    let rules = character_rule.Rules(..rules, account_id: account)
    let #(state, _) =
      mail_support.taken_seeing(
        state:,
        rules:,
        facts: mail_support.at_mailbox(),
        asked: mail.Sends(message: mail_support.goods(
          gift: 0,
          guids: [bought.item_guid],
          mailbox: mail_support.mailbox_unit,
        )),
      )
    let #(_, outs) =
      mail_support.found_answered(
        state:,
        rules:,
        answer: mail_support.found(number: theirs),
      )
    let assert [character_rule.Ask(request:, ..)] = outs as why
    let assert store.ForMail(store.MailSent(mail_id:, ..)) =
      account_store_support.ask(store:, request:)
      as { why <> ": the item is mailed" }
    // The receiver holds the stack with no refund, now and after its next login.
    let assert [listed] =
      db.settle(store:, account:, character_id: theirs, epoch: their_epoch)
      as why
    let assert [attached] = listed.items as why
    assert attached.words.refund == None as why
    assert db.ask(
        store:,
        request: db.take_item_request(
          account:,
          character_id: theirs,
          epoch: their_epoch,
          mail_id:,
          item_guid: bought.item_guid,
          bag_index: 0,
        ),
      )
      == store.MailItemTaken
      as why
    let #(_, items) =
      account_store_support.login(
        store:,
        account:,
        character_id: store.character_id(theirs),
      )
    let given = account_store_support.item_in_bag(items:, index: 0)
    assert given.item_guid == bought.item_guid && given.stack_count == 5 as why
    assert item_refund.offer(words: given.words, now_unix_ms:) == None
      as { why <> ": the receiver is offered no refund" }
    assert item_refund.ends_at(words: given.words) == None as why
    account_store_support.stop(store)
  })
}

// ---- a take by an older login ----

pub fn a_take_by_an_older_login_moves_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = cast()
  let Cast(store:, account:, mine:, theirs:, their_epoch: older, ..) = cast
  let item =
    db.give_item(
      store:,
      character_id: mine,
      item2_id: tonic,
      bag_index: 0,
      stack_count: 3,
    )
  let mail_id = mailed(cast:, gift: 70, items: [item])
  let current =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(theirs),
    )
  let take_both = fn(epoch) {
    let item_answer =
      db.ask(
        store:,
        request: db.take_item_request(
          account:,
          character_id: theirs,
          epoch:,
          mail_id:,
          item_guid: item.item_guid,
          bag_index: 0,
        ),
      )
    let credits_answer =
      db.ask(
        store:,
        request: db.take_credits_request(
          account:,
          character_id: theirs,
          epoch:,
          mail_id:,
          gift: 70,
          credits_held: credits,
        ),
      )
    #(item_answer, credits_answer)
  }
  assert take_both(older) == #(store.MailNotHeld, store.MailNotHeld)
  assert db.bags_of(store:, character_id: theirs) == []
  assert db.mailed_items(store:) == [#(mail_id, item.item_guid)]
    as "the item is still in the mail"
  assert db.gifts(store:) == [#(mail_id, 70)] as "and so are the credits"
  assert db.credits_of(store:, character_id: theirs) == credits
  assert take_both(current)
    == #(store.MailItemTaken, store.MailCreditsTaken(credits: credits + 70))
    as "the current login takes both"
  account_store_support.stop(store)
}

// ---- 13. no cascade ----

pub fn the_database_refuses_to_delete_a_mail_that_holds_an_item_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = cast()
  let Cast(store:, account:, mine:, theirs:, their_epoch:, ..) = cast
  let item =
    db.give_item(
      store:,
      character_id: mine,
      item2_id: tonic,
      bag_index: 0,
      stack_count: 1,
    )
  let mail_id = mailed(cast:, gift: 0, items: [item])
  let deleted =
    pog.query("delete from \"character\".character_mail where mail_id = $1")
    |> pog.parameter(pog.int(mail_id))
    |> pog.execute(store.pool)
  let assert Error(pog.ConstraintViolated(constraint:, ..)) = deleted
  assert constraint == "mail_item_mail_exists"
  assert db.delete(
      store:,
      account:,
      character_id: store.character_id(theirs),
      epoch: their_epoch,
      mail_ids: [mail_id],
    )
    == store.MailRemoved(mail_ids: [])
    as "nor does the recipient's delete remove it"
  assert db.mailed_items(store:) == [#(mail_id, item.item_guid)]
  account_store_support.stop(store)
}

// ---- 16. a deleted recipient ----

pub fn a_deleted_recipients_gift_and_items_come_home_to_the_sender_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = cast()
  let Cast(store:, account:, mine:, theirs:, epoch:, ..) = cast
  let item =
    db.give_item(
      store:,
      character_id: mine,
      item2_id: tonic,
      bag_index: 0,
      stack_count: 20,
    )
  let goods = mailed(cast:, gift: 300, items: [item])
  let _text_only = mailed(cast:, gift: 0, items: [])
  delete_character(cast:, character_id: theirs)
  let assert [home] = db.settle(store:, account:, character_id: mine, epoch:)
    as "the mail with goods is the sender's, and the one without went with its recipient"
  assert home.mail_id == goods
  assert home.sender_id == None
  assert home.read == False
  assert home.gift_credits == 300
  assert home.items
    == [
      store.MailedItem(
        item_guid: item.item_guid,
        item2_id: item.item2_id,
        stack_count: 20,
        words: item.words,
      ),
    ]
  assert home_columns(store:, mail_id: goods) == #(False, True)
    as "it is not returnable and never runs out"
  let purse = db.credits_of(store:, character_id: mine)
  assert db.ask(
      store:,
      request: db.take_credits_request(
        account:,
        character_id: mine,
        epoch:,
        mail_id: goods,
        gift: 300,
        credits_held: purse,
      ),
    )
    == store.MailCreditsTaken(credits: purse + 300)
  assert db.ask(
      store:,
      request: db.take_item_request(
        account:,
        character_id: mine,
        epoch:,
        mail_id: goods,
        item_guid: item.item_guid,
        bag_index: 0,
      ),
    )
    == store.MailItemTaken
  assert db.bags_of(store:, character_id: mine) == [#(item.item_guid, 0)]
  account_store_support.stop(store)
}

/// Whether the mail is returnable, and whether it has no date it runs out.
fn home_columns(store store: Store, mail_id mail_id: Int) -> #(Bool, Bool) {
  let assert Ok(returned) =
    pog.query(
      "select returnable, expires_at is null from \"character\".character_mail where mail_id = $1",
    )
    |> pog.parameter(pog.int(mail_id))
    |> pog.returning({
      use returnable <- decode.field(0, decode.bool)
      use never <- decode.field(1, decode.bool)
      decode.success(#(returnable, never))
    })
    |> pog.execute(store.pool)
    as "the mail was read"
  let assert [row] = returned.rows
  row
}

// ---- 17. a deleted sender ----

pub fn a_deleted_senders_mail_stays_takeable_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = cast()
  let Cast(store:, account:, mine:, theirs:, their_epoch:, ..) = cast
  let item =
    db.give_item(
      store:,
      character_id: mine,
      item2_id: salve,
      bag_index: 0,
      stack_count: 1,
    )
  let mail_id = mailed(cast:, gift: 300, items: [item])
  delete_character(cast:, character_id: mine)
  let assert [kept] =
    db.settle(store:, account:, character_id: theirs, epoch: their_epoch)
  assert kept.sender_id == None
  assert kept.gift_credits == 300
  assert db.ask(
      store:,
      request: db.take_item_request(
        account:,
        character_id: theirs,
        epoch: their_epoch,
        mail_id:,
        item_guid: item.item_guid,
        bag_index: 0,
      ),
    )
    == store.MailItemTaken
  assert db.ask(
      store:,
      request: db.take_credits_request(
        account:,
        character_id: theirs,
        epoch: their_epoch,
        mail_id:,
        gift: 300,
        credits_held: credits,
      ),
    )
    == store.MailCreditsTaken(credits: credits + 300)
  account_store_support.stop(store)
}

// ---- a deletion that meets a send ----

pub fn a_recipients_deletion_waits_for_a_send_that_has_not_committed_test() -> Nil {
  use <- owned_test.run(60_000)
  // The send, the deletion, the test's lock and the test's own statements hold four connections.
  let cast = cast_with(pool_size: 4)
  let Cast(store:, account:, mine:, theirs:, epoch:, ..) = cast
  let item =
    db.give_item(
      store:,
      character_id: mine,
      item2_id: tonic,
      bag_index: 0,
      stack_count: 20,
    )
  // The test holds the item's row, so the send has written its mail and cannot commit.
  let gate =
    holding_rows(
      store:,
      query: "select 1 from character_item where item_guid = $1 for update",
      id: item.item_guid,
    )
  let sent = process.new_subject()
  asked(
    store:,
    request: store.Mail(
      request: db.send_goods_request(
        account:,
        sender: mine,
        epoch:,
        recipient: theirs,
        credits_held: credits,
        cost: 50,
        gift: 300,
        items: [item],
      ),
    ),
    replies: sent,
  )
  waiting_for(store:, count: 1, what: "the send to wait for the item's row")
  let gone = process.new_subject()
  asked(
    store:,
    request: deletion(account:, character_id: theirs),
    replies: gone,
  )
  waiting_for(store:, count: 2, what: "the deletion to wait for the send")
  // It waits for the recipient's row and holds none of it, so it has read no mail yet.
  let assert Ok(_) =
    pog.query(
      "select 1 from character where character_id = $1 for no key update nowait",
    )
    |> pog.parameter(pog.int(theirs))
    |> pog.execute(store.pool)
    as "the waiting deletion holds nothing of the recipient's row"
  table_lock_support.release_lock(gate)
  let assert store.ForMail(store.MailSent(mail_id:, credits: left)) =
    open_wait.received(from: sent, what: "the send's answer")
  assert open_wait.received(from: gone, what: "the deletion's answer")
    == deleted()
  let assert [home] = db.settle(store:, account:, character_id: mine, epoch:)
    as "the mail is the sender's"
  assert home.mail_id == mail_id
  assert home.gift_credits == 300
  assert list.map(home.items, fn(attached) { attached.item_guid })
    == [item.item_guid]
  assert db.mailed_items(store:) == [#(mail_id, item.item_guid)]
  assert db.bags_of(store:, character_id: mine) == []
  assert db.credits_of(store:, character_id: mine) == left
  assert left == credits - 50 - 300
  account_store_support.stop(store)
}

pub fn two_characters_who_mailed_each_other_are_deleted_at_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // The two deletions, the test's lock and the test's count hold four connections.
  let cast = cast_with(pool_size: 4)
  let Cast(store:, account:, mine:, theirs:, ..) = cast
  list.each([cast, swapped(cast)], fn(cast) {
    let item =
      db.give_item(
        store:,
        character_id: cast.mine,
        item2_id: tonic,
        bag_index: 0,
        stack_count: 1,
      )
    mailed(cast:, gift: 100, items: [item])
  })
  // The test holds both mails, so each deletion has its character before either goes on.
  let gate =
    holding_rows(
      store:,
      query: "select 1 from \"character\".character_mail where recipient_id = $1 or sender_id = $1 for update",
      id: mine,
    )
  let replies = process.new_subject()
  list.each([mine, theirs], fn(character_id) {
    asked(store:, request: deletion(account:, character_id:), replies:)
  })
  waiting_for(store:, count: 2, what: "both deletions to wait for the mails")
  table_lock_support.release_lock(gate)
  list.each([mine, theirs], fn(_) {
    assert open_wait.received(from: replies, what: "a deletion's answer")
      == deleted()
  })
  assert db.rows(store:) == []
  assert db.mailed_items(store:) == []
  account_store_support.stop(store)
}

pub fn another_accounts_deletion_leaves_the_mail_of_a_character_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = cast()
  let Cast(store:, mine:, theirs:, ..) = cast
  let item =
    db.give_item(
      store:,
      character_id: mine,
      item2_id: tonic,
      bag_index: 0,
      stack_count: 1,
    )
  let mail_id = mailed(cast:, gift: 300, items: [item])
  // With its sender gone, the mail ends with its recipient.
  delete_character(cast:, character_id: mine)
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  assert account_store_support.ask(
      store:,
      request: deletion(account: other, character_id: theirs),
    )
    == store.ForSelect(store.Deleted(store.NoSuchCharacter))
  assert list.map(db.rows(store:), fn(row) { row.mail_id }) == [mail_id]
  assert db.gifts(store:) == [#(mail_id, 300)]
  assert db.mailed_items(store:) == [#(mail_id, item.item_guid)]
  delete_character(cast:, character_id: theirs)
  assert db.rows(store:) == []
  assert db.mailed_items(store:) == []
  account_store_support.stop(store)
}

// ---- 18. the end date ----

pub fn a_mail_with_goods_gets_its_end_date_when_it_is_made_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let cast = cast()
  let Cast(store:, mine:, ..) = cast
  let item =
    db.give_item(
      store:,
      character_id: mine,
      item2_id: tonic,
      bag_index: 0,
      stack_count: 1,
    )
  let rows = [
    #("money", 100, []),
    #("an item", 0, [item]),
    #("text only", 0, []),
  ]
  list.each(rows, fn(row) {
    let #(what, gift, items) = row
    let mail_id = mailed(cast:, gift:, items:)
    assert days_to_end(store:, mail_id:) == Some(30) as what
  })
  account_store_support.stop(store)
  // A mail made before the file that adds the date.
  let shared = database_support.shared()
  let database =
    database_support.database_before_migration(on: shared, called: "mail_goods")
  let assert Ok(_) =
    database_support.psql(with: shared.settings, database:, arguments: [
      "-c",
      "insert into account (login_name, srp_salt, srp_verifier, game_account_id) values ('login-1', '\\x01', '\\x02', '01234567-89ab-cdef-0123-456789abcdef'); insert into character (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z, unlocked_paths) select account_id, 'Zed Qu', 0, 1, 1, 166, 1, 0, 51, 2545, 0, 0, 0, 1 from account; insert into character_mail (recipient_id, sender_id, subject, body, sent_at, deliver_at) select character_id, character_id, 'Old', 'Before', timestamptz '2026-01-01 00:00:00+00', timestamptz '2026-01-01 00:00:00+00' from character;",
    ])
    as "a mail was saved"
  let assert Ok(_) =
    database_support.migrate(with: shared.settings, database:, arguments: [])
    as "the rest of the files applied"
  assert database_support.printed(
      shared:,
      database:,
      query: "select (expires_at - sent_at = interval '30 days')::text from \"character\".character_mail",
    )
    == "true"
    as "made before the migration"
}

/// The whole days from the send of the mail to the date it runs out, when it has one.
fn days_to_end(store store: Store, mail_id mail_id: Int) -> Option(Int) {
  let assert Ok(returned) =
    pog.query(
      "select extract(day from expires_at - sent_at)::int from \"character\".character_mail where mail_id = $1",
    )
    |> pog.parameter(pog.int(mail_id))
    |> pog.returning(decode.at([0], decode.optional(decode.int)))
    |> pog.execute(store.pool)
    as "the date was read"
  let assert [days] = returned.rows
  days
}
