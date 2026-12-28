//// The character rule's delivery delay, mail timer, expiry of a held mail and what 0x05A3 tells
//// of a mail's end. Expected values come from these places.
//// - `GameFormula` rows 861 to 863 `datafloat0`: the days a mail with items is on its way at the
////   speeds 0, 1 and 2 (0, 1/24 and 1); a mail without items has no delay at any speed
////   (row 860).
//// - `opcode.0x5a7`: the only message that takes a mail out of the client's inbox, and an id the
////   client does not hold changes nothing.
//// - `opcode.0x5a3.flags`: 2 read, 8 not returnable, 32 no expiry; `opcode.0x5a3`: the days
////   left are a float.
//// - LocalizedText 175766 and 175768: the client's texts of the mail that brings a cash on
////   delivery payment.
//// - Creature2 34619 (its description names it the sender of the mail after a disband) and
////   LocalizedText 309651 and 309653: the letter of a disbanded guild's bank, a marked guess.
//// - The server's choices: the timer fires at the next moment the store names, at least 1,000 ms
////   and at most 60,000 ms ahead.
//// - A listing that the timer or a tell asked may be asked again, as a settle can be repeated and
////   nothing of the bags or the purse waits on it; a take may have been stored, so it is not.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Ask, MovesDeadline, OfMail,
}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/mail/mail
import genesis_prime/character/message as character_message
import genesis_prime/data/message/float32
import genesis_prime/data/message/mail_send.{type MailSend, MailSend}
import genesis_prime/data/message/mail_take_credits.{MailTakeCredits}
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/deadline_timer.{
  CancelDeadlineTimer, StartDeadlineTimer,
}
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/character_tables
import support/mail_support as support
import tools/owned_test

const tonic = 14_974

const day_ms = 86_400_000

pub fn a_mail_arrives_after_the_delay_of_its_speed_test() -> Nil {
  use <- owned_test.run(10_000)
  let sent = support.item(501, tonic, 0)
  list.each(
    [
      #("an item at once", 0, [501], 0),
      #("an item in an hour", 1, [501], 3600),
      #("an item in a day", 2, [501], 86_400),
      #("money at once", 0, [], 0),
      #("money at the hour speed", 1, [], 0),
      #("money at the day speed", 2, [], 0),
    ],
    fn(row) {
      let #(what, speed, guids, delay) = row
      let #(state, rules) = support.a_sender(credits: 5000, items: [sent])
      let message = mail_send_at(speed:, guids:)
      let #(_, outs) = support.decided(state:, rules:, message:, account: 8)
      let assert [
        Ask(
          request: store.Mail(request: store.SendMail(
            deliver_after_seconds:,
            ..,
          )),
          ..,
        ),
      ] = outs
      assert deliver_after_seconds == delay as what
    },
  )
}

fn mail_send_at(speed speed: Int, guids guids: List(Int)) -> MailSend {
  MailSend(
    ..support.goods(gift: 100, guids:, mailbox: support.mailbox_unit),
    delivery_speed: speed,
  )
}

/// The character's step on `message`.
fn step(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  character_rule.step(state:, rules:, now: world_entry_support.now(), message:)
}

/// Each move of the mail timer the outs make.
fn timer_moves(outs outs: List(Out)) -> List(deadline_timer.DeadlineTimer) {
  list.filter_map(outs, fn(out) {
    case out {
      MovesDeadline(timer: OfMail, move:) -> Ok(move)
      _ -> Error(Nil)
    }
  })
}

pub fn the_mail_timer_follows_the_next_moment_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #("earlier than the ceiling", Some(5000), 5000),
      #("later than the ceiling", Some(day_ms), 60_000),
      #("none", None, 60_000),
      #("past", Some(0), 1000),
    ],
    fn(row) {
      let #(what, next_in_ms, after_ms) = row
      let #(state, rules) = support.a_receiver(credits: 0, items: [], mails: [])
      let #(asking, _) =
        step(
          state:,
          rules:,
          message: character_message.Told(tell: chat_tell.MailWaiting),
        )
      let #(_, outs) =
        support.mail_answered(
          state: asking,
          rules:,
          answer: store.DueMail(mails: [], gone: [], next_in_ms:, destroyed: []),
        )
      assert timer_moves(outs:)
        == [CancelDeadlineTimer, StartDeadlineTimer(after_ms:)]
        as what
    },
  )
  // The timer reads the inbox again.
  let #(state, rules) =
    support.a_receiver(credits: 0, items: [], mails: [
      support.held(mail_id: 4, gift_credits: 0, items: []),
    ])
  let #(_, outs) =
    step(
      state:,
      rules:,
      message: character_message.Timer(timer: character_message.MailTimer),
    )
  assert outs
    == [
      Ask(
        request: store.Mail(
          request: store.SettleMail(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            held: [4],
          ),
        ),
        kind: character_ask.ListingMail(listing: mail.MailCame),
      ),
    ]
}

pub fn a_listing_with_no_answer_lets_the_player_play_on_test() -> Nil {
  use <- owned_test.run(10_000)
  let triggers = [
    #("the timer", character_message.Timer(timer: character_message.MailTimer)),
    #("a tell", character_message.Told(tell: chat_tell.MailWaiting)),
  ]
  list.each(triggers, fn(trigger) {
    let #(which, message) = trigger
    list.each(driver.no_answers(), fn(row) {
      let #(how, outcome) = row
      let what = which <> ", " <> how
      let #(state, rules) = support.a_receiver(credits: 0, items: [], mails: [])
      let #(asking, asked) = step(state:, rules:, message:)
      let #(freed, outs) =
        step(
          state: asking,
          rules:,
          message: character_message.Answered(outcome:),
        )
      let assert [character_out.Log(level: LogWarning, ..), ..] = outs as what
      assert timer_moves(outs:)
        == [CancelDeadlineTimer, StartDeadlineTimer(after_ms: 60_000)]
        as what
      assert list.length(outs) == 3 as { what <> ": and nothing else" }
      // The ask is free, so the next firing asks the same again.
      let #(_, again) =
        step(
          state: freed,
          rules:,
          message: character_message.Timer(timer: character_message.MailTimer),
        )
      assert again == asked as what
    })
  })
}

pub fn a_take_with_no_answer_still_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(driver.no_answers(), fn(row) {
    let #(how, outcome) = row
    let #(state, rules) =
      support.a_receiver(credits: 0, items: [], mails: [
        support.held(mail_id: 1, gift_credits: 5, items: []),
      ])
    let #(asking, _) =
      support.taken_seeing(
        state:,
        rules:,
        facts: support.at_mailbox(),
        asked: mail.TakesCredits(message: MailTakeCredits(
          mail_id: 1,
          mailbox_unit_id: support.mailbox_unit,
        )),
      )
    let #(_, outs) =
      step(state: asking, rules:, message: character_message.Answered(outcome:))
    let assert [character_out.Ends(level: LogError, ..)] = outs as how
  })
}

pub fn an_expired_mail_leaves_the_open_inbox_test() -> Nil {
  use <- owned_test.run(10_000)
  let first = support.held(mail_id: 1, gift_credits: 5, items: [])
  let second = support.held(mail_id: 2, gift_credits: 0, items: [])
  let #(state, rules) =
    support.a_receiver(credits: 0, items: [], mails: [first, second])
  let #(asking, outs) =
    step(
      state:,
      rules:,
      message: character_message.Timer(timer: character_message.MailTimer),
    )
  let assert [
    Ask(request: store.Mail(request: store.SettleMail(held:, ..)), ..),
  ] = outs
  assert held == [1, 2]
  let #(done, outs) =
    support.mail_answered(
      state: asking,
      rules:,
      answer: store.DueMail(mails: [], gone: [1], next_in_ms: None, destroyed: [
        601,
      ]),
    )
  assert support.deleted_of(outs:) == [1]
  assert support.inboxes_of(outs:) == []
  assert done.mail == mail.Listed(own_realm: support.realm(), mails: [second])
  assert list.any(outs, fn(out) {
    case out {
      character_out.Log(..) -> True
      _ -> False
    }
  })
    as "the items deleted with the mail are named in a log line"
}

pub fn a_mail_that_ran_out_during_a_world_change_leaves_the_inbox_test() -> Nil {
  use <- owned_test.run(10_000)
  let first = support.held(mail_id: 1, gift_credits: 5, items: [])
  let second = support.held(mail_id: 2, gift_credits: 0, items: [])
  let listed = fn(id) {
    support.stored(
      mail_id: id,
      sender: 77,
      subject: "S",
      body: "B",
      read: False,
    )
  }
  list.each(
    [
      #("one ran out", [first, second], [2], [1]),
      #("all ran out", [first, second], [], [1, 2]),
      #("none ran out", [first, second], [1, 2], []),
      #("none held", [], [2], []),
    ],
    fn(row) {
      let #(what, mails, due, gone) = row
      let #(state, rules) = support.a_receiver(credits: 0, items: [], mails:)
      let #(asking, _) =
        step(
          state:,
          rules:,
          message: character_message.MailEntered(own_realm: support.realm()),
        )
      let #(done, outs) =
        support.mail_answered(
          state: asking,
          rules:,
          answer: store.DueMail(
            mails: list.map(due, listed),
            gone: [],
            next_in_ms: None,
            destroyed: [],
          ),
        )
      assert support.deleted_of(outs:) == gone as what
      let assert mail.Listed(mails: held, ..) = done.mail as what
      assert list.map(held, fn(mail) { mail.mail_id }) == due as what
    },
  )
}

pub fn the_days_left_and_the_no_expiry_flag_are_told_test() -> Nil {
  use <- owned_test.run(10_000)
  let plain =
    store.StoredMail(
      ..support.stored(
        mail_id: 1,
        sender: 77,
        subject: "S",
        body: "B",
        read: False,
      ),
      returnable: True,
      expires_in_ms: Some(day_ms * 5 / 2),
    )
  let entry = fn(stored) {
    mail.entry_of(tables: character_tables.shared(), stored:, own_realm: 1)
  }
  let told = entry(plain)
  assert told.expiry_days == float32.to_bits(value: 2.5) && told.flags == 0
  let kept = entry(store.StoredMail(..plain, expires_in_ms: None))
  assert kept.expiry_days == 0 && kept.flags == 32
  assert entry(store.StoredMail(..plain, returnable: False)).flags == 8
  assert entry(store.StoredMail(..plain, sender_id: None)).flags == 8
    as "a mail from nobody cannot go back"
  let asking = entry(store.StoredMail(..plain, cod_credits: 500))
  assert asking.cash_on_delivery_amount == 500
  let payment =
    entry(store.StoredMail(..plain, kind: store.Payment, subject: "", body: ""))
  assert #(payment.subject_text_id, payment.body_text_id) == #(175_766, 175_768)
  let bank =
    entry(
      store.StoredMail(
        ..plain,
        kind: store.GuildBankDisbanded,
        sender_id: None,
        returnable: False,
        expires_in_ms: None,
        gift_credits: 700,
      ),
    )
  assert #(bank.sender_type, bank.creature_id, bank.text_value)
    == #(1, 34_619, 0)
  assert #(bank.subject_text_id, bank.body_text_id) == #(309_651, 309_653)
  assert #(bank.gift_amount, bank.flags) == #(700, 40)
    as "never returned and never run out"
}
