//// The character rule's cash on delivery, return and take of everything. Expected values come
//// from these places.
//// - `GameLib.CodeEnumGenericError.mail_results`: the numbers of the results.
//// - `opcode.0x123`: the client refuses nothing of a payment, so the server checks the mail,
////   what it asks, the money and the mailbox.
//// - `opcode.0x124`, `0x1407806d0`, `opcode.0x5a2`: a mail that was taken from, paid or returned
////   is not returnable, 119; a returned mail leaves the inbox by 0x05A7.
//// - `opcode.0x125`, `opcode.0x5a8`: one 0x05A8 removes one item and the later ones move down,
////   so each item of a take of everything is at position 0 when it goes.
//// - `0x1403b59f0`: the most credits a character with entitlement 14 holds is
////   9,223,372,036,854,775,807.
//// - The action numbers 2 (credits taken), 3 (payment, bezgelor's value) and 4 (return) of the
////   0x05A2 are the server's guesses: the client reads any result that is not 0.

import bots/bot_frames
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out, Ask}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/chat/chat
import genesis_prime/character/item/currency
import genesis_prime/character/item/inventory
import genesis_prime/character/mail/mail
import genesis_prime/data/message/item_added
import genesis_prime/data/message/mail_pay_cod.{MailPayCod}
import genesis_prime/data/message/mail_return.{MailReturn}
import genesis_prime/data/message/mail_send.{type MailSend, MailSend}
import genesis_prime/data/message/mail_take_all.{MailTakeAll}
import genesis_prime/data/message/mail_take_credits.{MailTakeCredits}
import genesis_prime/data/message/mail_take_item.{MailTakeItem}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import gleam/list
import gleam/option.{Some}
import support/character_tables
import support/mail_support as support
import tools/owned_test

const tonic = 14_974

const refused_no_attachment = 66

const insufficient_funds = 67

const mailbox_out_of_range = 65

const does_not_exist = 71

const cannot_return = 119

const taken_action = 2

const pay_action = 3

const return_action = 4

/// A mail of one item that asks `cod` for it.
fn cod_mail(mail_id mail_id: Int, cod cod: Int) -> mail.Held {
  mail.Held(
    ..support.held(mail_id:, gift_credits: 0, items: [
      support.mailed(600 + mail_id, tonic),
    ]),
    cod_credits: cod,
  )
}

/// What the client asks, sent beside a mailbox.
fn asked(
  state state: State,
  rules rules: Rules,
  asked asked: mail.Asked,
) -> #(State, List(Out)) {
  support.taken_seeing(state:, rules:, facts: support.at_mailbox(), asked:)
}

fn pays(mail_id mail_id: Int, mailbox mailbox: Int) -> mail.Asked {
  mail.Pays(message: MailPayCod(mail_id:, mailbox_unit_id: mailbox))
}

fn returns(mail_id mail_id: Int) -> mail.Asked {
  mail.Returns(message: MailReturn(mail_id:))
}

fn takes_all(mail_ids mail_ids: List(Int), mailbox mailbox: Int) -> mail.Asked {
  mail.TakesAll(message: MailTakeAll(mail_ids:, mailbox_unit_id: mailbox))
}

/// Each request of the mail the outs ask of the store.
fn requests(outs outs: List(Out)) -> List(store.MailRequest) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(request: store.Mail(request:), ..) -> Ok(request)
      _ -> Error(Nil)
    }
  })
}

/// Whether the outs tell the character of a name that a mail waits.
fn tells(outs outs: List(Out)) -> Bool {
  list.contains(
    outs,
    character_out.Chatted(effect: chat.TellWatched(
      watch: mail.arrival_watch,
      tell: chat_tell.MailWaiting,
    )),
  )
}

pub fn a_cod_mail_gives_nothing_until_it_is_paid_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) =
    support.a_receiver(credits: 1000, items: [], mails: [
      cod_mail(mail_id: 1, cod: 500),
    ])
  let #(after, outs) =
    asked(
      state:,
      rules:,
      asked: mail.TakesItem(message: MailTakeItem(
        mail_id: 1,
        position: 0,
        mailbox_unit_id: support.mailbox_unit,
      )),
    )
  assert requests(outs:) == []
  assert support.item_results(outs:) == [#(1, insufficient_funds, 0)]
  assert after.mail == state.mail && after.items == []
  let #(_, outs) =
    asked(
      state:,
      rules:,
      asked: mail.TakesCredits(message: MailTakeCredits(
        mail_id: 1,
        mailbox_unit_id: support.mailbox_unit,
      )),
    )
  assert requests(outs:) == []
  assert support.results_of(outs:) == [#(taken_action, 1, insufficient_funds)]
  // Take all passes over it and takes the mail beside it.
  let plain =
    support.held(mail_id: 2, gift_credits: 0, items: [
      support.mailed(602, tonic),
    ])
  let #(state, rules) =
    support.a_receiver(credits: 1000, items: [], mails: [
      cod_mail(mail_id: 1, cod: 500),
      plain,
    ])
  let #(_, outs) =
    asked(
      state:,
      rules:,
      asked: takes_all(mail_ids: [1, 2], mailbox: support.mailbox_unit),
    )
  let assert [store.TakeAllMail(items:, gifts: [], ..)] = requests(outs:)
  assert list.map(items, fn(slot) { #(slot.mail_id, slot.item_guid) })
    == [#(2, 602)]
}

pub fn a_cod_the_client_would_not_send_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let sent = support.item(501, tonic, 0)
  let send = fn(gift, cod, guids) {
    let #(state, rules) = support.a_sender(credits: 5000, items: [sent])
    let message = mail_send_with_cod(gift:, cod:, guids:)
    support.decided(state:, rules:, message:, account: 8)
  }
  list.each(
    [
      #("with a gift", 100, 100, [501], 93),
      #("no item", 0, 100, [], 66),
      #(
        "above what a character can hold",
        0,
        9_223_372_036_854_775_808,
        [501],
        54,
      ),
    ],
    fn(row) {
      let #(what, gift, cod, guids, refusal) = row
      let #(_, outs) = send(gift, cod, guids)
      assert support.results_of(outs:) == [#(support.send_action, 0, refusal)]
        as what
      assert requests(outs:) == [] as what
    },
  )
  let #(_, outs) = send(0, 9_223_372_036_854_775_807, [501])
  let assert [
    store.SendMail(cod_credits: 9_223_372_036_854_775_807, gift_credits: 0, ..),
  ] = requests(outs:)
    as "the most a character can hold is asked"
  Nil
}

fn mail_send_with_cod(
  gift gift: Int,
  cod cod: Int,
  guids guids: List(Int),
) -> MailSend {
  MailSend(
    ..support.goods(gift:, guids:, mailbox: support.mailbox_unit),
    cash_on_delivery_amount: cod,
  )
}

pub fn a_payment_the_player_cannot_make_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = [
    cod_mail(mail_id: 1, cod: 500),
    support.held(mail_id: 2, gift_credits: 10, items: []),
  ]
  list.each(
    [
      #("too little money", 499, 1, support.mailbox_unit, insufficient_funds),
      #(
        "nothing asked for",
        499,
        2,
        support.mailbox_unit,
        refused_no_attachment,
      ),
      #("too far", 1000, 1, 0, mailbox_out_of_range),
      #("a mail not held", 1000, 9, support.mailbox_unit, does_not_exist),
    ],
    fn(row) {
      let #(what, credits, mail_id, mailbox, refusal) = row
      let #(state, rules) = support.a_receiver(credits:, items: [], mails: held)
      let #(after, outs) =
        asked(state:, rules:, asked: pays(mail_id:, mailbox:))
      assert requests(outs:) == [] as what
      assert support.results_of(outs:) == [#(pay_action, mail_id, refusal)]
        as what
      assert after.mail == state.mail as what
    },
  )
  let #(state, rules) = support.a_receiver(credits: 500, items: [], mails: held)
  let #(asking, outs) =
    asked(
      state:,
      rules:,
      asked: pays(mail_id: 1, mailbox: support.mailbox_unit),
    )
  let assert [
    store.PayMail(mail_id: 1, cod_credits: 500, credits_held: 500, ..),
  ] = requests(outs:)
  let #(done, outs) =
    support.mail_answered(
      state: asking,
      rules:,
      answer: store.MailPaid(credits: 0, seller_name: Some("Abe Cd")),
    )
  assert support.credits(state: done) == 0
  assert support.credit_totals_of(outs:) == [0]
  assert support.results_of(outs:) == [#(pay_action, 1, 0)]
  assert tells(outs:) as "the seller is told"
  let assert mail.Listed(mails: [paid, _], ..) = done.mail
  assert paid.cod_credits == 0 && !paid.returnable && paid.items != []
}

pub fn a_mail_that_was_taken_from_paid_or_returned_does_not_go_back_test() -> Nil {
  use <- owned_test.run(10_000)
  let one =
    support.held(mail_id: 1, gift_credits: 10, items: [
      support.mailed(601, tonic),
    ])
  let takes_item =
    mail.TakesItem(message: MailTakeItem(
      mail_id: 1,
      position: 0,
      mailbox_unit_id: support.mailbox_unit,
    ))
  let takes_credits =
    mail.TakesCredits(message: MailTakeCredits(
      mail_id: 1,
      mailbox_unit_id: support.mailbox_unit,
    ))
  let refused = fn(state, rules, what: String) {
    let #(_, outs) = asked(state:, rules:, asked: returns(mail_id: 1))
    assert requests(outs:) == [] as what
    assert support.results_of(outs:) == [#(return_action, 1, cannot_return)]
      as what
  }
  list.each(
    [
      #("an item taken", one, takes_item, store.MailItemTaken),
      #(
        "the money taken",
        one,
        takes_credits,
        store.MailCreditsTaken(credits: 1010),
      ),
      #(
        "paid",
        cod_mail(mail_id: 1, cod: 500),
        pays(mail_id: 1, mailbox: support.mailbox_unit),
        store.MailPaid(credits: 500, seller_name: Some("Abe Cd")),
      ),
    ],
    fn(row) {
      let #(what, held, did, answer) = row
      let #(state, rules) =
        support.a_receiver(credits: 1000, items: [], mails: [held])
      let #(asking, _) = asked(state:, rules:, asked: did)
      let #(done, _) = support.mail_answered(state: asking, rules:, answer:)
      refused(done, rules, what)
    },
  )
  // A mail listed as not returnable: one that came back, or whose sender is gone.
  let #(state, rules) =
    support.a_receiver(credits: 0, items: [], mails: [
      mail.Held(..one, returnable: False),
    ])
  refused(state, rules, "listed as not returnable")
  // A returnable mail goes back and leaves the inbox.
  let #(state, rules) = support.a_receiver(credits: 0, items: [], mails: [one])
  let #(asking, outs) = asked(state:, rules:, asked: returns(mail_id: 1))
  let assert [store.ReturnMail(mail_id: 1, ..)] = requests(outs:)
  let #(done, outs) =
    support.mail_answered(
      state: asking,
      rules:,
      answer: store.MailReturned(sender_name: "Abe Cd"),
    )
  assert support.deleted_of(outs:) == [1]
  assert tells(outs:) as "the sender is told"
  assert done.mail == mail.Listed(own_realm: support.realm(), mails: [])
}

pub fn take_all_takes_what_fits_and_says_the_bag_is_full_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(size) =
    inventory.size(items: [], tables: character_tables.shared())
  // The bags have two free slots, the last two.
  let filled =
    list.index_map(list.repeat(Nil, size - 2), fn(_, index) {
      support.item(900 + index, tonic, index)
    })
  let first =
    support.held(mail_id: 1, gift_credits: 0, items: [
      support.mailed(601, tonic),
      support.mailed(602, tonic),
    ])
  let second = cod_mail(mail_id: 2, cod: 100)
  let third =
    support.held(mail_id: 3, gift_credits: 40, items: [
      support.mailed(603, tonic),
    ])
  let held = [first, second, third]
  let #(state, rules) =
    support.a_receiver(credits: 100, items: filled, mails: held)
  let #(asking, outs) =
    asked(
      state:,
      rules:,
      asked: takes_all(mail_ids: [1, 2, 9, 3], mailbox: support.mailbox_unit),
    )
  let assert [store.TakeAllMail(items:, gifts:, credits_held: 100, ..)] =
    requests(outs:)
  assert items
    == [
      store.MailSlot(mail_id: 1, item_guid: 601, bag_index: size - 2),
      store.MailSlot(mail_id: 1, item_guid: 602, bag_index: size - 1),
    ]
  assert gifts == [store.MailGift(mail_id: 3, gift_credits: 40)]
  assert support.item_results(outs:) == [] as "nothing is told before the store"
  let #(done, outs) =
    support.mail_answered(
      state: asking,
      rules:,
      answer: store.MailAllTaken(credits: 140),
    )
  assert list.map(
      bot_frames.decoded(
        support.written(outs:),
        item_added.message_id,
        item_added.decode,
      ),
      fn(sent) { sent.held_item.item.item_guid },
    )
    == [601, 602]
  assert support.item_results(outs:) == [#(1, 0, 0), #(1, 0, 0), #(3, 27, 0)]
  assert support.results_of(outs:) == [#(taken_action, 3, 0)]
  assert support.credit_totals_of(outs:) == [140]
  assert list.length(done.items) == size
  let assert mail.Listed(mails: [emptied, untouched, rest], ..) = done.mail
  assert emptied.items == [] && !emptied.returnable
  assert untouched == second
  assert rest.gift_credits == 0 && rest.items == third.items
  // Money that would pass what a character can hold stays in its mail.
  let #(state, rules) =
    support.a_receiver(credits: currency.no_cap - 10, items: [], mails: [
      support.held(mail_id: 1, gift_credits: 40, items: []),
      support.held(mail_id: 2, gift_credits: 10, items: []),
    ])
  let #(_, outs) =
    asked(
      state:,
      rules:,
      asked: takes_all(mail_ids: [1, 2], mailbox: support.mailbox_unit),
    )
  let assert [store.TakeAllMail(items: [], gifts:, ..)] = requests(outs:)
  assert gifts == [store.MailGift(mail_id: 2, gift_credits: 10)]
  // Away from a mailbox nothing is asked.
  let #(_, outs) =
    asked(state:, rules:, asked: takes_all(mail_ids: [1], mailbox: 0))
  assert requests(outs:) == []
  assert support.results_of(outs:) == [#(taken_action, 1, mailbox_out_of_range)]
}
