//// The character rule's mail with credits and items: the price of a send, the mailbox it needs,
//// the items the client would not send, the take of an item and of the credits, the delete and the
//// listing of a mail that holds goods, and the answers of the store that never come. Expected
//// values come from these places.
//// - `0x1403e0630`: the price is the `dataint0` of the GameFormula row the items and the speed
////   pick (860 with no item, else 861, 862 and 863), plus for each item `dataint01` and its
////   credit sell price times `datafloat01` cut down; `0x14040d160.sell_cleared`: an item that
////   cannot be sold has no sell price.
//// - `GameFormula` rows 861 (1000, 0, 0.0625), 862 (100, 200, 0), 863 (50, 50, 0), 237 (20 m) and
////   1115 (the most credits, 500,000), and the Item2 rows the tests name.
//// - `0x14062b670`: a mailbox is in reach when the gap between the edges of the two bodies is at
////   most the range; a player's hit radius is 1.2.
//// - `opcode.0x168.attachment_refusals`, `0x14056a2b0`: what the client does not let be sent.
//// - `GameLib.CodeEnumGenericError` and `.mail_results`: the numbers of the results.
//// - `opcode.0x5a8`: a result of 0 removes the attachment at the position and moves the later
////   ones down by one.
//// - `opcode.0x5a3`: the client ignores a mail whose id it holds.
//// - `opcode.0x7ea`, `0x1403a71f0`: a click on a mailbox sends kind 68.

import bots/item_bot
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{Answered, NoAnswerInTime}
import genesis_prime/character/character_rule.{
  type Out, type Rules, Ask, Chatted,
}
import genesis_prime/character/chat/chat
import genesis_prime/character/mail/mail
import genesis_prime/character/message as character_message
import genesis_prime/data/message/item_added
import genesis_prime/data/message/mail_attachment.{MailAttachment}
import genesis_prime/data/message/mail_delete.{MailDelete}
import genesis_prime/data/message/mail_entry.{MailEntry}
import genesis_prime/data/message/mail_item_result
import genesis_prime/data/message/mail_send.{MailSend}
import genesis_prime/data/message/mail_take_credits.{MailTakeCredits}
import genesis_prime/data/message/mail_take_item.{MailTakeItem}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{HeldItem, ItemWords, MailedItem}
import genesis_prime/shared/chat/chat_tell
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/mail_support as support
import support/trainer_support
import tools/owned_test

/// The result numbers the rule sends.
const inventory_full = 27

const mailbox_out_of_range = 65

const no_attachment = 66

const insufficient_funds = 67

const invalid_inventory_slot = 68

const cannot_delete = 70

const does_not_exist = 71

const cannot_transfer = 91

const cannot_send_attachments = 158

/// The action a 0x05A2 of taken credits carries: a marked guess, since the client treats 2 and 3
/// alike (`opcode.0x5a2`).
const taken_action = 2

/// The reason of the frames that add and remove a mailed item (`CodeEnumItemUpdateReason` Mail).
const mail_reason = 20

/// Item2 14974, 14975 and 14978: stacks of up to 250 that sell for 178, 208 and 178 credits and
/// bind to nobody.
const tonic = 14_974

const salve = 14_975

const balm = 14_978

/// Item2 49969: bound to the account.
const account_bound = 49_969

/// The account of the sender is 7 in these tests' rules; another one.
const own_account = 7

const other_account = 8

/// The faction of the sender, Dominion, and the other one, Exile (`faction_level`).
const own_faction = 166

const other_faction = 167

// ---- the parts the tests share ----

fn item(guid: Int, item2_id: Int, bag_index: Int) -> store.HeldItem {
  HeldItem(
    item_guid: guid,
    item2_id: Item2Id(item2_id),
    location: 1,
    bag_index:,
    stack_count: 1,
    words: store.plain_words,
  )
}

fn mailed(guid: Int, item2_id: Int) -> store.MailedItem {
  MailedItem(
    item_guid: guid,
    item2_id: Item2Id(item2_id),
    stack_count: 1,
    words: store.plain_words,
  )
}

/// A medic holding `credits` and `items`.
fn a_sender(
  credits credits: Int,
  items items: List(store.HeldItem),
) -> #(State, Rules) {
  let #(state, rules) = support.a_player(credits:)
  #(character.State(..state, items:), rules)
}

/// A medic holding `credits` and `items` whose client was listed the mails `mails`.
fn a_receiver(
  credits credits: Int,
  items items: List(store.HeldItem),
  mails mails: List(mail.Held),
) -> #(State, Rules) {
  let #(state, rules) = a_sender(credits:, items:)
  #(
    character.State(
      ..state,
      mail: mail.Listed(own_realm: support.realm(), mails:),
    ),
    rules,
  )
}

fn sent_at_mailbox(
  state state: State,
  rules rules: Rules,
  message message: mail_send.MailSend,
) -> #(State, List(Out)) {
  support.taken_seeing(
    state:,
    rules:,
    facts: support.at_mailbox(),
    asked: mail.Sends(message:),
  )
}

/// Whether the step asked the store to find the recipient.
fn finds(state state: State) -> Bool {
  case state.asking {
    Some(character_ask.FindingMailRecipient(..)) -> True
    _ -> False
  }
}

/// The answer of a find that found another character, of the account `account` and the faction
/// `faction`.
fn recipient_of(
  account account: Int,
  faction faction: Int,
) -> store.FriendshipsAnswer {
  store.CharacterFound(
    character_id: store.character_id(number: support.recipient_number),
    account_id: store.AccountId(account),
    name: support.recipient,
    faction_id: faction,
  )
}

/// The send `message` at a mailbox as far as the rule carries it before the store's write: the
/// state and outs of the step that decided it, the take itself or the answer of the find.
fn decided(
  state state: State,
  rules rules: Rules,
  message message: mail_send.MailSend,
  account account: Int,
) -> #(State, List(Out)) {
  decided_for(state:, rules:, message:, account:, faction: own_faction)
}

/// `decided` for a recipient of the faction `faction`.
fn decided_for(
  state state: State,
  rules rules: Rules,
  message message: mail_send.MailSend,
  account account: Int,
  faction faction: Int,
) -> #(State, List(Out)) {
  let #(held, outs) = sent_at_mailbox(state:, rules:, message:)
  case finds(state: held) {
    False -> #(held, outs)
    True ->
      support.found_answered(
        state: held,
        rules:,
        answer: recipient_of(account:, faction:),
      )
  }
}

/// Whether the outs ask the store to save a mail.
fn saves(outs outs: List(Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      Ask(request: store.Mail(request: store.SendMail(..)), ..) -> True
      _ -> False
    }
  })
}

/// Each 0x05A8 the outs write, as the mail, the result and the position, in order.
fn item_results(outs outs: List(Out)) -> List(#(Int, Int, Int)) {
  support.written(outs:)
  |> list.filter_map(fn(frame) {
    case frame.message_id == mail_item_result.message_id {
      False -> Error(Nil)
      True -> {
        let assert Ok(sent) = mail_item_result.decode(frame.body)
        Ok(#(sent.mail_id, sent.result, sent.position))
      }
    }
  })
}

/// Takes the item at `position` of the mail 1 at a mailbox.
fn take_item(
  state state: State,
  rules rules: Rules,
  position position: Int,
) -> #(State, List(Out)) {
  support.taken_seeing(
    state:,
    rules:,
    facts: support.at_mailbox(),
    asked: mail.TakesItem(message: MailTakeItem(
      mail_id: 1,
      position:,
      mailbox_unit_id: support.mailbox_unit,
    )),
  )
}

/// Takes the credits of the mail 1 at a mailbox.
fn take_credits(state state: State, rules rules: Rules) -> #(State, List(Out)) {
  support.taken_seeing(
    state:,
    rules:,
    facts: support.at_mailbox(),
    asked: mail.TakesCredits(message: MailTakeCredits(
      mail_id: 1,
      mailbox_unit_id: support.mailbox_unit,
    )),
  )
}

/// The guid and the bag index the outs ask the store to move out of the mail 1.
fn asked_item(outs outs: List(Out)) -> #(Int, Int) {
  let assert [
    Ask(
      request: store.Mail(request: store.TakeMailItem(
        mail_id: 1,
        item_guid:,
        bag_index:,
        ..,
      )),
      ..,
    ),
  ] = outs
    as "the take asks the store to move one item, and nothing else"
  #(item_guid, bag_index)
}

// ---- 1. the price ----

pub fn a_mail_costs_what_the_client_shows_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let one = [item(1, tonic, 0)]
  let three = [item(1, tonic, 0), item(2, salve, 1), item(3, balm, 2)]
  // 14974 sells for 178, a sixteenth of it cut down is 11; 14975 for 208, 13.
  let rows = [
    #("no item, at once", 0, [], 50),
    #("no item, an hour", 1, [], 50),
    #("no item, a day", 2, [], 50),
    #("one item, at once", 0, one, 1011),
    #("one item, an hour", 1, one, 300),
    #("one item, a day", 2, one, 100),
    #("three items, at once", 0, three, 1035),
    #("three items, an hour", 1, three, 700),
    #("three items, a day", 2, three, 200),
    // 13176 has no sell price of its own, and the client's window shows it sells for 78.
    #("a computed sell price", 0, [item(1, 13_176, 0)], 1004),
    // 84626 has an amount of 4000 but cannot be sold, and 34058 is a quest item with 500.
    #("an item that cannot be sold", 0, [item(1, 84_626, 0)], 1000),
    #("a quest item", 0, [item(1, 34_058, 0)], 1000),
    #(
      "a stack of 20",
      0,
      [HeldItem(..item(1, tonic, 0), stack_count: 20)],
      1011,
    ),
    // 16053 sells for 60 of currency 7, which the price does not count.
    #("sold for another currency", 0, [item(1, 16_053, 0)], 1000),
  ]
  list.each(rows, fn(row) {
    let #(what, delivery_speed, items, price) = row
    assert mail.cost(tables:, delivery_speed:, items:) == Ok(price) as what
  })
}

// ---- 2. the mailbox ----

pub fn goods_are_mailed_only_within_reach_of_a_mailbox_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_sender(credits: 5000, items: [item(501, tonic, 0)])
  let with_item = support.goods(gift: 0, guids: [501], mailbox: _)
  let money = support.goods(gift: 10, guids: [], mailbox: 0)
  let mailbox = fn(distance, hostile) {
    support.seeing(support.object_at(
      creature_id: support.mailbox_creature,
      distance:,
      hostile:,
    ))
  }
  // The edges are 20 m apart at 22 m: the player's radius is 1.2 and the object's 0.8. Creature2
  // 74812 is of creation type 0, so no mailbox.
  let vendor =
    support.seeing(support.object_at(
      creature_id: 74_812,
      distance: 5.0,
      hostile: False,
    ))
  let unit = support.mailbox_unit
  let rows = [
    #("20 m away", mailbox(22.0, False), with_item(unit), True),
    #("just past 20 m", mailbox(22.01, False), with_item(unit), False),
    #("a hostile mailbox", mailbox(5.0, True), with_item(unit), False),
    #("an object that is no mailbox", vendor, with_item(unit), False),
    #("a unit not in sight", support.at_mailbox(), with_item(77), False),
    #("an item and no unit", support.at_mailbox(), with_item(0), False),
    #("money and no unit beside a mailbox", support.at_mailbox(), money, True),
    #("money and no mailbox about", facts_support.none(), money, False),
  ]
  list.each(rows, fn(row) {
    let #(what, facts, message, reached) = row
    let #(held, outs) =
      support.taken_seeing(state:, rules:, facts:, asked: mail.Sends(message:))
    case reached {
      True -> {
        assert finds(state: held) as what
        assert support.results_of(outs:) == [] as what
      }
      False -> {
        assert support.results_of(outs:)
          == [#(support.send_action, 0, mailbox_out_of_range)]
          as what
        assert support.asks_nothing(outs:) as what
        assert support.settled(outs:) == [1] as what
      }
    }
  })
}

// ---- 3. what the client would not send ----

pub fn a_send_the_client_would_not_make_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let soulbound =
    HeldItem(
      ..item(502, tonic, 1),
      words: ItemWords(..store.plain_words, item_flags: 1),
    )
  let worn = HeldItem(..item(504, tonic, 0), location: 0)
  let items = [
    item(501, tonic, 0),
    soulbound,
    item(503, account_bound, 2),
    worn,
  ]
  let #(state, rules) = a_sender(credits: 5000, items:)
  let box = support.mailbox_unit
  let with = fn(guids) { support.goods(gift: 0, guids:, mailbox: box) }
  let rows = [
    #("a soulbound item", with([502]), other_account, cannot_send_attachments),
    #(
      "an account-bound item to another account",
      with([503]),
      other_account,
      cannot_send_attachments,
    ),
    #("a worn item", with([504]), other_account, invalid_inventory_slot),
    #(
      "an item named twice",
      with([501, 501]),
      other_account,
      invalid_inventory_slot,
    ),
    #(
      "an item that is gone",
      with([999]),
      other_account,
      invalid_inventory_slot,
    ),
    #(
      "money above the purse",
      support.goods(gift: 5000, guids: [], mailbox: box),
      other_account,
      insufficient_funds,
    ),
    #(
      "cash on delivery",
      MailSend(..with([501]), cash_on_delivery_amount: 5),
      other_account,
      cannot_send_attachments,
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, message, account, result) = row
    let #(held, outs) = decided(state:, rules:, message:, account:)
    assert support.results_of(outs:) == [#(support.send_action, 0, result)]
      as what
    assert !saves(outs:) as what
    assert support.settled(outs:) == [1] as what
    assert held.items == state.items as what
    assert held.currencies == state.currencies as what
  })
  // Goods stay in the sender's faction, on the same account too, and a mail of text passes: the
  // server's own rule (a marked guess), as the client holds none.
  list.each([own_account, other_account], fn(account) {
    list.each(
      [
        #("an item", with([501])),
        #("credits", support.goods(gift: 1, guids: [], mailbox: box)),
      ],
      fn(row) {
        let #(what, message) = row
        let what = what <> " to the other faction"
        let #(held, outs) =
          decided_for(
            state:,
            rules:,
            message:,
            account:,
            faction: other_faction,
          )
        assert support.results_of(outs:)
          == [#(support.send_action, 0, cannot_send_attachments)]
          as what
        assert !saves(outs:) as what
        assert support.settled(outs:) == [1] as what
        assert held.items == state.items as what
        assert held.currencies == state.currencies as what
      },
    )
    let #(_, outs) =
      decided_for(
        state:,
        rules:,
        message: support.goods(gift: 0, guids: [], mailbox: 0),
        account:,
        faction: other_faction,
      )
    assert saves(outs:) as "a mail of text to the other faction"
  })
  // An item bound to the account goes to a character of the sender's own account.
  let #(_, outs) =
    decided(state:, rules:, message: with([503]), account: own_account)
  assert saves(outs:) as "an account-bound item to one's own character"
}

// ---- 4. the send ----

pub fn a_sent_item_leaves_the_bags_and_the_purse_pays_price_and_gift_test() -> Nil {
  use <- owned_test.run(10_000)
  let sent = HeldItem(..item(501, tonic, 0), stack_count: 20)
  let kept = item(502, salve, 1)
  let #(state, rules) = a_sender(credits: 5000, items: [sent, kept])
  let message =
    support.goods(gift: 100, guids: [501], mailbox: support.mailbox_unit)
  let #(held, outs) = decided(state:, rules:, message:, account: other_account)
  let recipient = store.character_id(number: support.recipient_number)
  let assert [
    Ask(
      request: store.Mail(request:),
      kind: character_ask.SendingMail(seq: 1, ..),
    ),
  ] = outs
  assert request
    == store.SendMail(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      recipient_id: recipient,
      credits_held: 5000,
      cost: 1011,
      gift_credits: 100,
      items: [sent],
      subject: "Hello",
      body: "A line",
      deliver_after_seconds: 0,
      expire_after_days: 30,
    )
    as "one write names the price, the gift and the item as it is held"
  assert held.items == state.items && support.credits(state: held) == 5000
    as "nothing moves before the store's answer"
  let #(done, outs) =
    support.mail_answered(
      state: held,
      rules:,
      answer: store.MailSent(mail_id: 9, credits: 3889),
    )
  assert done.items == [kept] as "the sent item has left the bags"
  assert support.credits(state: done) == 3889
  let removed = item_bot.answer_in(frames: support.written(outs:)).removed
  assert list.map(removed, fn(gone) { #(gone.item_guid, gone.reason) })
    == [#(501, mail_reason)]
    as "0x0148 takes the item from the client"
  assert support.credit_totals_of(outs:) == [3889]
  assert support.results_of(outs:) == []
  let told =
    list.filter_map(outs, fn(out) {
      case out {
        Chatted(effect:) -> Ok(effect)
        _ -> Error(Nil)
      }
    })
  assert told
    == [
      chat.Watch(
        watch: mail.arrival_watch,
        target: step.CharacterNamed(folded_name: "zed qu"),
      ),
      chat.TellWatched(watch: mail.arrival_watch, tell: chat_tell.MailWaiting),
      chat.Unwatch(watch: mail.arrival_watch),
    ]
    as "the recipient is told that a mail waits"
}

// ---- 5. positions ----

pub fn a_position_names_the_item_the_client_shows_there_test() -> Nil {
  use <- owned_test.run(10_000)
  let held =
    mail.Held(mail_id: 1, gift_credits: 0, items: [
      mailed(601, tonic),
      mailed(602, salve),
      mailed(603, balm),
    ])
  let #(state, rules) = a_receiver(credits: 0, items: [], mails: [held])
  // The client takes the second, then the first, then the first again, and after each it holds
  // the list with the later ones moved down.
  let takes = [
    #(1, 602, 0),
    #(0, 601, 1),
    #(0, 603, 2),
  ]
  let done =
    list.fold(takes, state, fn(state, row) {
      let #(position, guid, bag_index) = row
      let #(asking, outs) = take_item(state:, rules:, position:)
      assert asked_item(outs:) == #(guid, bag_index)
      let #(taken, outs) =
        support.mail_answered(
          state: asking,
          rules:,
          answer: store.MailItemTaken,
        )
      assert item_results(outs:) == [#(1, 0, position)]
        as "0x05A8 names the position the client asked for"
      let added = item_bot.answer_in(frames: support.written(outs:)).added
      assert list.map(added, fn(added) { added.item.item_guid }) == [guid]
        as "0x0111 adds the item under its guid"
      assert list.map(support.written(outs:), fn(frame) { frame.message_id })
        == [item_added.message_id, mail_item_result.message_id]
      taken
    })
  assert list.map(done.items, fn(item) {
      #(item.item_guid, item.location, item.bag_index)
    })
    == [#(602, 1, 0), #(601, 1, 1), #(603, 1, 2)]
  assert done.mail
    == mail.Listed(own_realm: support.realm(), mails: [
      mail.Held(mail_id: 1, gift_credits: 0, items: []),
    ])
}

// ---- 6. takes that cannot be done ----

pub fn a_take_that_cannot_be_done_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = mail.Held(mail_id: 1, gift_credits: 0, items: [mailed(601, tonic)])
  let money = mail.Held(mail_id: 1, gift_credits: 10, items: [])
  // The backpack's 16 slots, each with an item.
  let full =
    list.index_map(list.repeat(Nil, 16), fn(_, index) {
      item(700 + index, salve, index)
    })
  let item_at = fn(mail_id, position) {
    mail.TakesItem(message: MailTakeItem(
      mail_id:,
      position:,
      mailbox_unit_id: support.mailbox_unit,
    ))
  }
  let credits_of = fn(mail_id) {
    mail.TakesCredits(message: MailTakeCredits(
      mail_id:,
      mailbox_unit_id: support.mailbox_unit,
    ))
  }
  let item_refused = fn(mail_id, result, position) {
    #([#(mail_id, result, position)], [])
  }
  let credits_refused = fn(mail_id, result) {
    #([], [#(taken_action, mail_id, result)])
  }
  let near = support.at_mailbox()
  let none = facts_support.none()
  let rows = [
    #(
      "a full bag",
      full,
      0,
      held,
      near,
      item_at(1, 0),
      item_refused(1, inventory_full, 0),
    ),
    #(
      "no item at the position",
      [],
      0,
      held,
      near,
      item_at(1, 5),
      item_refused(1, no_attachment, 5),
    ),
    #(
      "no money in the mail",
      [],
      0,
      held,
      near,
      credits_of(1),
      credits_refused(1, no_attachment),
    ),
    #(
      "a mail not held",
      [],
      0,
      held,
      near,
      item_at(9, 0),
      item_refused(9, does_not_exist, 0),
    ),
    #(
      "credits of a mail not held",
      [],
      0,
      money,
      near,
      credits_of(9),
      credits_refused(9, does_not_exist),
    ),
    #(
      "no mailbox in reach of an item",
      [],
      0,
      held,
      none,
      item_at(1, 0),
      item_refused(1, mailbox_out_of_range, 0),
    ),
    #(
      "no mailbox in reach of the credits",
      [],
      0,
      money,
      none,
      credits_of(1),
      credits_refused(1, mailbox_out_of_range),
    ),
    #(
      "credits past the most a character holds",
      [],
      499_995,
      money,
      near,
      credits_of(1),
      credits_refused(1, cannot_transfer),
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, items, credits, kept, facts, asked, expected) = row
    let #(state, rules) = a_receiver(credits:, items:, mails: [kept])
    let #(after, outs) = support.taken_seeing(state:, rules:, facts:, asked:)
    assert #(item_results(outs:), support.results_of(outs:)) == expected as what
    assert support.asks_nothing(outs:) as what
    assert support.settled(outs:) == [1] as what
    assert after.items == state.items as what
    assert after.currencies == state.currencies as what
    assert after.mail == state.mail as what
  })
}

// ---- 7. the delete ----

pub fn a_mail_that_still_holds_goods_is_not_deleted_test() -> Nil {
  use <- owned_test.run(10_000)
  let money = mail.Held(mail_id: 1, gift_credits: 5, items: [])
  let goods =
    mail.Held(mail_id: 2, gift_credits: 0, items: [mailed(601, tonic)])
  let empty = mail.Held(mail_id: 3, gift_credits: 0, items: [])
  let #(state, rules) =
    a_receiver(credits: 0, items: [], mails: [money, goods, empty])
  let delete = fn(mail_ids) {
    support.taken(
      state:,
      rules:,
      asked: mail.Deletes(message: MailDelete(mail_ids:)),
    )
  }
  list.each([1, 2], fn(mail_id) {
    let #(after, outs) = delete([mail_id])
    assert support.results_of(outs:)
      == [#(support.delete_action, mail_id, cannot_delete)]
    assert support.asks_nothing(outs:)
    assert support.deleted_of(outs:) == []
    assert support.settled(outs:) == [1]
    assert after.mail == state.mail
  })
  // With a mail that holds nothing beside one that does, the store removes the empty one.
  let #(asking, outs) = delete([1, 3])
  assert outs == [support.delete_ask(state:, rules:, mail_ids: [1, 3])]
  let #(after, outs) =
    support.mail_answered(
      state: asking,
      rules:,
      answer: store.MailRemoved(mail_ids: [3]),
    )
  assert support.deleted_of(outs:) == [3]
  assert support.results_of(outs:)
    == [#(support.delete_action, 1, cannot_delete)]
  assert after.mail
    == mail.Listed(own_realm: support.realm(), mails: [money, goods])
}

// ---- 8. the listing ----

pub fn a_listing_tells_only_what_the_client_lacks_test() -> Nil {
  use <- owned_test.run(10_000)
  let first = mail.Held(mail_id: 1, gift_credits: 0, items: [])
  let #(state, rules) = a_receiver(credits: 0, items: [], mails: [first])
  let stored_first =
    support.stored(mail_id: 1, sender: 77, subject: "A", body: "B", read: False)
  let goods = HeldItem(..item(601, tonic, 0), stack_count: 20)
  let held_item =
    MailedItem(
      item_guid: goods.item_guid,
      item2_id: goods.item2_id,
      stack_count: goods.stack_count,
      words: goods.words,
    )
  let stored_second =
    store.StoredMail(
      ..support.stored(
        mail_id: 2,
        sender: 77,
        subject: "C",
        body: "D",
        read: False,
      ),
      gift_credits: 7,
      items: [held_item],
    )
  // Five multipliers of 1.0 and no list B leave the item's stats as they are
  // (`opcode.0x5a3.attachment_properties`).
  let one = <<1.0:float-size(32)-little>>
  let second_entry =
    MailEntry(
      ..support.entry(
        mail_id: 2,
        sender: 77,
        subject: "C",
        body: "D",
        read: False,
      ),
      gift_amount: 7,
      attachments: [
        MailAttachment(
          item_id: tonic,
          stack_count: 20,
          field_3: 0,
          random_stat_word: 0,
          rune_slots: 0,
          rune_value: 0,
          category_id: 0,
          multipliers: <<
            one:bits,
            one:bits,
            one:bits,
            one:bits,
            one:bits,
          >>,
          list_b: <<0:size(256)>>,
        ),
      ],
    )
  let tell = character_message.Told(tell: chat_tell.MailWaiting)
  let step = fn(state, message) {
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message:,
    )
  }
  let answer = store.DueMail(mails: [stored_first, stored_second])
  let held_second = mail.Held(mail_id: 2, gift_credits: 7, items: [held_item])
  // A tell reads the inbox again and tells the mail the client lacks, as new.
  let #(asking, outs) = step(state, tell)
  assert outs
    == [
      Ask(
        request: store.Mail(request: store.SettleMail(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        )),
        kind: character_ask.ListingMail(listing: mail.MailCame),
      ),
    ]
  let #(after, outs) = support.mail_answered(state: asking, rules:, answer:)
  let assert [inbox] = support.inboxes_of(outs:)
  assert inbox.new_mail == 1
  assert inbox.mails == [second_entry]
  assert after.mail
    == mail.Listed(own_realm: support.realm(), mails: [first, held_second])
  // The play's listing tells every due mail, as not new.
  let #(state, rules) = support.a_player(credits: 0)
  let #(before, outs) = step(state, tell)
  assert outs == [] && before == state
    as "a tell before the play's listing asks nothing: that listing shows the mail"
  let #(asking, _) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.MailEntered(own_realm: support.realm()),
    )
  let #(after, outs) = support.mail_answered(state: asking, rules:, answer:)
  let assert [inbox] = support.inboxes_of(outs:)
  assert inbox.new_mail == 0
  assert list.map(inbox.mails, fn(entry) { entry.mail_id }) == [1, 2]
  assert after.mail
    == mail.Listed(own_realm: support.realm(), mails: [first, held_second])
}

// ---- 9. the click ----

pub fn a_mailbox_click_is_answered_with_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player(credits: 0)
  let assert character_message.Forwarded(intent:, ..) =
    trainer_support.forwarded(
      unit_id: support.mailbox_unit,
      kind: 68,
      picture: dict.new(),
    )
  let #(_, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 1,
        intent:,
        facts: support.at_mailbox(),
      ),
    )
  assert support.written(outs:) == [] as "no frame answers the click"
  assert driver.logs(outs:) == [] as "and the click is no request refused"
  assert support.asks_nothing(outs:)
  assert support.settled(outs:) == [1]
}

// ---- 14. answers that never come ----

pub fn a_lost_answer_to_a_send_or_a_take_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let held =
    mail.Held(mail_id: 1, gift_credits: 10, items: [mailed(601, tonic)])
  let #(state, rules) =
    a_receiver(credits: 5000, items: [item(501, tonic, 0)], mails: [held])
  let message =
    support.goods(gift: 0, guids: [501], mailbox: support.mailbox_unit)
  let #(sending, _) = decided(state:, rules:, message:, account: other_account)
  let #(taking_item, _) = take_item(state:, rules:, position: 0)
  let #(taking_credits, _) = take_credits(state:, rules:)
  let rows = [
    #("a send", sending),
    #("a take of an item", taking_item),
    #("a take of the credits", taking_credits),
  ]
  list.each(rows, fn(row) {
    let #(what, asking) = row
    assert asking.asking != None as what
    let #(after, outs) =
      character_rule.step(
        state: asking,
        rules:,
        now: world_entry_support.now(),
        message: character_message.Answered(outcome: NoAnswerInTime),
      )
    assert driver.ends(outs:) as what
    assert support.written(outs:) == [] as what
    assert support.asks_nothing(outs:) as what
    assert after.items == state.items as what
    assert after.currencies == state.currencies as what
    assert after.mail == state.mail as what
  })
  // An answer of the store unavailable says no more than none at all.
  let #(_, outs) =
    character_rule.step(
      state: sending,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Answered(outcome: Answered(
        answer: store.Unavailable,
      )),
    )
  assert driver.ends(outs:)
}

// ---- 19. a time limit ----

pub fn an_item_with_a_time_limit_is_not_mailed_test() -> Nil {
  use <- owned_test.run(10_000)
  let timed =
    HeldItem(
      ..item(501, tonic, 0),
      words: ItemWords(
        ..store.plain_words,
        expires_at_unix_ms: Some(4_000_000_000_000),
      ),
    )
  let #(state, rules) = a_sender(credits: 5000, items: [timed])
  let message =
    support.goods(gift: 0, guids: [501], mailbox: support.mailbox_unit)
  let #(held, outs) = sent_at_mailbox(state:, rules:, message:)
  assert support.results_of(outs:)
    == [#(support.send_action, 0, cannot_send_attachments)]
  assert support.asks_nothing(outs:)
  assert support.settled(outs:) == [1]
  assert held.items == state.items
}

// ---- 20. what a take names ----

pub fn a_take_names_only_what_was_committed_test() -> Nil {
  use <- owned_test.run(10_000)
  let held =
    mail.Held(mail_id: 1, gift_credits: 10, items: [
      mailed(601, tonic),
      mailed(602, salve),
    ])
  let commits = fn(state, rules, answer) {
    let #(after, outs) = support.mail_answered(state:, rules:, answer:)
    #(after, item_results(outs:), support.results_of(outs:), outs)
  }
  let silent = fn(outs) {
    assert support.written(outs:) == []
      as "nothing is told before the store's answer"
  }
  // Every take commits.
  let #(state, rules) = a_receiver(credits: 100, items: [], mails: [held])
  let #(asking, outs) = take_item(state:, rules:, position: 0)
  silent(outs)
  let #(state, items, money, _) = commits(asking, rules, store.MailItemTaken)
  assert items == [#(1, 0, 0)] && money == []
  let #(asking, outs) = take_credits(state:, rules:)
  silent(outs)
  let assert [
    Ask(
      request: store.Mail(request: store.TakeMailCredits(
        mail_id: 1,
        gift_credits: 10,
        credits_held: 100,
        ..,
      )),
      ..,
    ),
  ] = outs
  let #(state, items, money, outs) =
    commits(asking, rules, store.MailCreditsTaken(credits: 110))
  assert items == [] && money == [#(taken_action, 1, 0)]
  assert support.credit_totals_of(outs:) == [110]
  assert support.credits(state:) == 110
  let #(asking, _) = take_item(state:, rules:, position: 0)
  let #(state, items, _, _) = commits(asking, rules, store.MailItemTaken)
  assert items == [#(1, 0, 0)]
  assert list.map(state.items, fn(item) { item.item_guid }) == [601, 602]
  // The most a character holds stops the credits, which stay in the mail; the items are taken.
  let #(state, rules) = a_receiver(credits: 499_995, items: [], mails: [held])
  let #(asking, _) = take_item(state:, rules:, position: 0)
  let #(state, items, _, _) = commits(asking, rules, store.MailItemTaken)
  assert items == [#(1, 0, 0)]
  let #(state, outs) = take_credits(state:, rules:)
  assert support.results_of(outs:) == [#(taken_action, 1, cannot_transfer)]
  assert support.asks_nothing(outs:)
  assert support.credits(state:) == 499_995
  let #(asking, outs) = take_item(state:, rules:, position: 0)
  assert asked_item(outs:) == #(602, 1)
  // A take the store did not make is a refusal, and nothing moves.
  let #(after, items, _, _) = commits(asking, rules, store.MailNotHeld)
  assert items == [#(1, no_attachment, 0)]
  assert after.items == state.items && after.mail == state.mail
}
