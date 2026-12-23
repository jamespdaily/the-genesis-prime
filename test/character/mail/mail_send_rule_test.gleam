//// The character rule's send of a plain mail, the client's 0x0168: the checks the rule makes
//// before it asks, the find of the recipient, the save that takes the cost and writes one row,
//// and what each answer of the store leaves in the purse and sends. Expected values come from
//// these places.
//// - `opcode.0x168`, `0x14062a4c0`: the client sends the recipient's name, a realm name, the
////   texts, two amounts, a speed, a mailbox unit and item ids; it refuses a name that breaks
////   text rule 0 before it sends.
//// - `0x1403e0370`, `GameFormula.860`: the cost of a send is GameFormula row 860 `dataint0`, for
////   every speed; the tests read it from the real tables.
//// - `GameLib.CodeEnumGenericError.mail_results`: the numbers of the results.
//// - `opcode.0x5a2`, `opcode.0x919`: a refusal is one 0x05A2, a send saved is one 0x0919 and
////   no 0x05A2.
//// The choices the client cannot settle are named in each test: the action number a refusal
//// carries, the realm rule, the faction rule, the speeds that are due at once and the cash on
//// delivery the server does not carry. A send with a gift or an item is in
//// `mail_goods_rule_test`.

import genesis_prime/character/character_rule.{Ask, Chatted}
import genesis_prime/character/chat/chat
import genesis_prime/character/mail/mail
import genesis_prime/data/message/mail_send.{MailSend}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/string
import support/friendship_support
import support/mail_support as support
import tools/owned_test
import unitest

/// The credits the tests' sender holds: more than one send costs.
const purse = 500

/// The result numbers the rule sends, from `GameLib.CodeEnumGenericError.mail_results`.
const cannot_find_player = 53

const mailbox_out_of_range = 65

const invalid_inventory_slot = 68

const insufficient_funds = 67

const invalid_delivery_speed = 101

const cannot_mail_self = 120

const cannot_send_attachments = 158

const subject = "Hello"

const body = "A line for you."

// ---- 1. the find ----

pub fn mail_rule_send_asks_for_the_recipient_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  // The name is sent in a spelling that differs in case from the one the store holds, so a find
  // by the unfolded name shows.
  let message =
    support.message(
      recipient: "zed QU",
      realm_name: "",
      subject:,
      body:,
      gift: 0,
      speed: 0,
    )
  // `finding` asserts the whole ask: the folded name, the draft as sent and nothing else.
  let held = support.finding(state:, rules:, message:)
  assert support.credits(state: held) == purse
    as "no money is taken until the store has saved the mail"
  assert held.saves == state.saves as "the place save is as it was"
}

// ---- 2. a recipient that cannot be found ----

pub fn mail_rule_unknown_recipient_gives_53_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  let message = support.plain(subject:, body:, speed: 0)
  let held = support.finding(state:, rules:, message:)
  // The store found no character of that name.
  let #(done, outs) =
    support.found_answered(state: held, rules:, answer: store.CharacterNotFound)
  assert support.results_of(outs:)
    == [#(support.send_action, 0, cannot_find_player)]
    as "a name no character has is result 53, on the action of a send, for no mail"
  assert support.asks_nothing(outs:) as "nothing more is asked"
  assert done.asking == None as "the find is answered"
  assert support.credits(state: done) == purse as "no money is taken"
  // A name that breaks text rule 0 (letters, exactly one space not at either end, 5 to 30
  // units) is refused before any ask, as the client's own send refuses it.
  let broken = [
    #("empty", ""),
    #("no space", "Zedqu"),
    #("two spaces", "Zed  Qu"),
    #("a leading space", " Zed Qu"),
    #("a trailing space", "Zed Qu "),
    #("a digit", "Zed Q1"),
    #(
      "a control character",
      friendship_support.text(units: [0x5a, 0x65, 0x64, 0x20, 0x51, 0x01]),
    ),
    #("under 5 units", "Z Qu"),
    #("over 30 units", string.repeat("a", 15) <> " " <> string.repeat("b", 16)),
  ]
  list.each(broken, fn(row) {
    let #(what, name) = row
    let message =
      support.message(
        recipient: name,
        realm_name: "",
        subject:,
        body:,
        gift: 0,
        speed: 0,
      )
    let #(held, outs) = support.sent(state:, rules:, message:)
    assert support.results_of(outs:)
      == [#(support.send_action, 0, cannot_find_player)]
      as { "a name with " <> what <> " is result 53" }
    assert support.asks_nothing(outs:)
      as { "a name with " <> what <> " asks nothing" }
    assert held == state
      as { "a name with " <> what <> " leaves the character as it was" }
  })
}

// ---- 3. the realm ----

pub fn mail_rule_foreign_realm_gives_53_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  // The client has no rule on the realm of a mail's recipient: this realm's name and an empty
  // name are the server's, any other is another realm, which the server does not reach, so
  // result 53 (a marked guess; the whisper's and the friends' rule is the same).
  let at = fn(realm_name) {
    support.message(
      recipient: support.recipient,
      realm_name:,
      subject:,
      body:,
      gift: 0,
      speed: 0,
    )
  }
  let #(held, outs) = support.sent(state:, rules:, message: at("Elsewhere"))
  assert support.results_of(outs:)
    == [#(support.send_action, 0, cannot_find_player)]
    as "another realm's name is result 53"
  assert support.asks_nothing(outs:) as "another realm asks nothing"
  assert held == state as "another realm leaves the character as it was"
  // This realm's own name, as the realm is named, and the empty name ask the find.
  support.finding(state:, rules:, message: at(support.realm_name()))
  support.finding(state:, rules:, message: at(""))
  Nil
}

// ---- 4. the sender ----

pub fn mail_rule_send_to_self_gives_120_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  let message = support.plain(subject:, body:, speed: 0)
  let held = support.finding(state:, rules:, message:)
  // The find answers the sender's own character.
  let #(done, outs) =
    support.found_answered(
      state: held,
      rules:,
      answer: support.found(number: support.own_number(state:)),
    )
  assert support.results_of(outs:)
    == [#(support.send_action, 0, cannot_mail_self)]
    as "a send to the sender's own character is Mail_CannotMailSelf, 120"
  assert support.asks_nothing(outs:) as "no save is asked"
  assert support.credits(state: done) == purse as "no money is taken"
}

pub fn mail_rule_send_to_the_other_faction_is_allowed_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let #(state, rules) = support.a_player(credits: purse)
  let message = support.plain(subject:, body:, speed: 0)
  // The client has no result for a faction, and the find's answer carries none, so the rule
  // cannot see it: a recipient found is saved for whatever its faction is (a marked guess,
  // listed in `gaps()`; bezgelor refuses, a lead).
  // `saving` asserts the ask that saves.
  support.saving(
    state:,
    rules:,
    message:,
    recipient_id: support.recipient_number,
  )
  let text =
    string.join(list.map(mail.gaps(), fn(entry) { entry.missing }), "\n")
  assert string.contains(text, "faction")
    as "the gaps name the faction rule the server does not hold"
}

// ---- 5. the save ----

pub fn mail_rule_send_takes_the_cost_and_writes_one_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  let message = support.plain(subject:, body:, speed: 0)
  // `saving` asserts the ask: the account, the character and the session epoch of the state, the
  // recipient the find gave, the credits held, the cost of GameFormula 860 and the texts.
  let held =
    support.saving(
      state:,
      rules:,
      message:,
      recipient_id: support.recipient_number,
    )
  assert support.cost() == 50 as "GameFormula 860 dataint0 is 50"
  assert support.credits(state: held) == purse
    as "the purse is as it was until the store has saved the mail"
  // The store saved one row and took the cost: the purse is the answer's.
  let #(done, outs) =
    support.mail_answered(
      state: held,
      rules:,
      answer: store.MailSent(mail_id: 9, credits: purse - support.cost()),
    )
  assert support.credits(state: done) == purse - support.cost()
    as "the purse holds what the store left"
  assert done.asking == None as "the save is answered"
  assert support.credit_totals_of(outs:) == [purse - support.cost()]
    as "one 0x0919 tells the client the credits left"
  assert support.results_of(outs:) == []
    as "a send saved sends no 0x05A2: the client's window closes on its own"
  assert support.asks_nothing(outs:) as "nothing more is asked"
}

pub fn mail_rule_send_without_the_money_gives_67_test() -> Nil {
  use <- owned_test.run(10_000)
  let message = support.plain(subject:, body:, speed: 0)
  let cost = support.cost()
  // One credit short, none, and exactly the cost: the first two are refused with no ask after
  // the find, the last is saved.
  list.each([cost - 1, 0], fn(credits) {
    let #(state, rules) = support.a_player(credits:)
    let held = support.finding(state:, rules:, message:)
    let #(done, outs) =
      support.found_answered(
        state: held,
        rules:,
        answer: support.found(number: support.recipient_number),
      )
    assert support.results_of(outs:)
      == [#(support.send_action, 0, insufficient_funds)]
      as "credits below the cost are Mail_InsufficientFunds, 67"
    assert support.asks_nothing(outs:) as "no save is asked"
    assert support.credits(state: done) == credits as "no money is taken"
  })
  let #(state, rules) = support.a_player(credits: cost)
  support.saving(
    state:,
    rules:,
    message:,
    recipient_id: support.recipient_number,
  )
  Nil
}

// ---- 6. the speeds ----

pub fn mail_rule_every_speed_of_plain_mail_is_due_at_once_and_costs_50_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  // The client's three speeds carry the same cost (GameFormula 860); the server delivers each
  // at once (a marked guess), so each save asks for no delay.
  list.each([0, 1, 2], fn(speed) {
    let message = support.plain(subject:, body:, speed:)
    support.saving(
      state:,
      rules:,
      message:,
      recipient_id: support.recipient_number,
    )
    let held = support.finding(state:, rules:, message:)
    let #(_, outs) =
      support.found_answered(
        state: held,
        rules:,
        answer: support.found(number: support.recipient_number),
      )
    let assert [
      Ask(
        request: store.Mail(request: store.SendMail(
          deliver_after_seconds:,
          cost:,
          ..,
        )),
        ..,
      ),
    ] = outs
    assert deliver_after_seconds == 0 as "every speed is due at once"
    assert cost == 50 as "every speed costs the same"
  })
}

pub fn mail_rule_speed_3_gives_101_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  let message = support.plain(subject:, body:, speed: 3)
  let #(held, outs) = support.sent(state:, rules:, message:)
  assert support.results_of(outs:)
    == [#(support.send_action, 0, invalid_delivery_speed)]
    as "the 2-bit speed 3 is Mail_InvalidDeliverySpeed, 101"
  assert support.asks_nothing(outs:) as "no ask is made"
  assert held == state as "the character is as it was"
}

// ---- 7. what a plain send may not hold ----

pub fn mail_rule_gift_or_attachment_value_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  let plain = support.plain(subject:, body:, speed: 0)
  let refused = fn(what, message, result) {
    let #(held, outs) = support.sent(state:, rules:, message:)
    assert support.results_of(outs:) == [#(support.send_action, 0, result)]
      as { what <> " is result " <> int.to_string(result) }
    assert support.asks_nothing(outs:) as { what <> " asks nothing" }
    assert held == state as { what <> " takes no money" }
  }
  // Money and an item need a mailbox in reach, and the facts hold no unit; an item id names an
  // item in the bags, and this one names none.
  refused("a gift", MailSend(..plain, gift_amount: 1), mailbox_out_of_range)
  refused(
    "a large gift",
    MailSend(..plain, gift_amount: 1_000_000),
    mailbox_out_of_range,
  )
  refused(
    "an item id",
    MailSend(..plain, item_ids: <<7:size(64)-little, 0:size(576)>>),
    invalid_inventory_slot,
  )
  // Cash on delivery: the server carries none (listed in `gaps()`).
  refused(
    "cash on delivery",
    MailSend(..plain, cash_on_delivery_amount: 5),
    cannot_send_attachments,
  )
  // A mailbox unit on a mail with neither is not read.
  support.finding(
    state:,
    rules:,
    message: MailSend(..plain, mailbox_unit_id: 3),
  )
  Nil
}

// ---- 8. the notice ----

pub fn mail_rule_notice_is_watch_tell_unwatch_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: purse)
  let message = support.plain(subject:, body:, speed: 0)
  let held =
    support.saving(
      state:,
      rules:,
      message:,
      recipient_id: support.recipient_number,
    )
  let #(_, outs) =
    support.mail_answered(
      state: held,
      rules:,
      answer: store.MailSent(mail_id: 9, credits: purse - support.cost()),
    )
  let watch = mail.arrival_watch
  let target = step.CharacterNamed(folded_name: "zed qu")
  let told =
    list.filter_map(outs, fn(out) {
      case out {
        Chatted(effect:) -> Ok(effect)
        _ -> Error(Nil)
      }
    })
  assert told
    == [
      chat.Watch(watch:, target:),
      chat.TellWatched(watch:, tell: chat_tell.MailWaiting),
      chat.Unwatch(watch:),
    ]
    as "the notice is a watch of the recipient's name, one tell through it and the end of the watch"
  // The watch number is the server's own range: not the connection's watches (1 and 2) and
  // below the whispers' (100 and up).
  let step.WatchId(number) = watch
  assert number > 2 && number < 100
    as "the watch number is above the connection's own and below the whispers'"
}
