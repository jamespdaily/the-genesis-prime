//// The mail messages against the client's own readers and writers, and the fact records that name
//// them: the send 0x0168, the open 0x0122, the delete 0x011E, the inbox 0x05A3, the delete notice
//// 0x05A7 and the result 0x05A2. Expected values come from these places.
//// - `opcode.0x168`, writer 0x140089b50: the recipient's name and realm name, the subject and the
////   message (wide texts), the gift amount and the cash on delivery amount (64 bits each), the
////   delivery speed in 2 bits, the unit id of the mailbox in 32 bits and ten 64-bit item ids (80
////   raw bytes). The plain path passes the gift (`MailComposeSend` 0x1406cc110) and a second
////   amount of 0.
//// - `opcode.0x122` and `opcode.0x11e`, writer 0x14008a070: a 32-bit count, then the ids in 64
////   bits each.
//// - `opcode.0x5a3`, `0x1406b33f0.inbox_fields`, reader 0x1400a9f60 with the record reader
////   0x1400a9900: a 1-bit new-mail flag, a 32-bit count, then per mail the fields in the order
////   the fact lists them. `opcode.0x5a7`, reader 0x1400806f0: the mail id in 64 bits.
////   `opcode.0x5a2`, its reader: a 32-bit action, a 64-bit id, an 8-bit result.
//// - `GameLib.CodeEnumGenericError.mail_results`: the number of each of the 20 results the mail
////   code names.
//// - `0x1403e0b60.rule_8` and `0x1403e0b60.rule_9`: the subject holds 1 to 49 UTF-16 units and the
////   message 0 to 499, so a longer text still decodes and the rule refuses it.
//// None of the messages has a vector in the fact file, the repository or the recordings of this
//// server, so the bodies below are the widths of the client's code in its order
//// (`message_support.packed`), and their bytes owe nothing to the codec under test.
//// - CLAUDE.md, Every change: a whole frame the server does not know is logged as unhandled and the
////   connection goes on.

import genesis_prime/character/mail/mail
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/mail_delete.{MailDelete}
import genesis_prime/data/message/mail_deleted.{MailDeleted}
import genesis_prime/data/message/mail_entry.{type MailEntry, MailEntry}
import genesis_prime/data/message/mail_inbox.{MailInbox}
import genesis_prime/data/message/mail_item_result.{MailItemResult}
import genesis_prime/data/message/mail_open.{MailOpen}
import genesis_prime/data/message/mail_pay_cod.{MailPayCod}
import genesis_prime/data/message/mail_result.{MailResult}
import genesis_prime/data/message/mail_return.{MailReturn}
import genesis_prime/data/message/mail_send.{MailSend}
import genesis_prime/data/message/mail_take_all.{MailTakeAll}
import genesis_prime/data/message/mail_take_credits.{MailTakeCredits}
import genesis_prime/data/message/mail_take_item.{MailTakeItem}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_tables
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/message_support
import tools/coverage/sent_message
import tools/owned_test

/// The ten item ids of a send: 80 raw bytes, all 0 for a plain mail.
const no_items = <<0:size(640)>>

/// The widths of the client's writer 0x140089b50, in its order. The ten item ids are 640 bits,
/// the first byte the lowest.
fn send_bits(
  recipient recipient: String,
  realm realm: String,
  subject subject: List(#(Int, Int)),
  body body: List(#(Int, Int)),
  gift gift: Int,
  speed speed: Int,
  unit unit: Int,
  items items: Int,
) -> List(#(Int, Int)) {
  list.flatten([
    message_support.basic_text_bits(text: recipient),
    message_support.basic_text_bits(text: realm),
    subject,
    body,
    [#(64, gift), #(64, 0), #(2, speed), #(32, unit), #(640, items)],
  ])
}

pub fn mail_codec_send_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_codec(
    name: "0x168 of a plain mail",
    body: message_support.packed(send_bits(
      recipient: "Ab Cd",
      realm: "Realm",
      subject: message_support.basic_text_bits(text: "Hi"),
      body: message_support.basic_text_bits(text: "Hello there"),
      gift: 0,
      speed: 1,
      unit: 0,
      items: 0,
    )),
    value: MailSend(
      recipient_name: "Ab Cd",
      recipient_realm_name: "Realm",
      subject: "Hi",
      body: "Hello there",
      gift_amount: 0,
      cash_on_delivery_amount: 0,
      delivery_speed: 1,
      mailbox_unit_id: 0,
      item_ids: no_items,
    ),
    encode: mail_send.encode,
    decode: mail_send.decode,
  )
  // A mail of every value the client's fields hold: the gift, the speed 3 (a 2-bit value the
  // reader takes like any other), a mailbox unit and the first item id.
  let first_item = 281_474_976_710_657
  let items = <<first_item:size(64)-little, 0:size(576)>>
  message_support.assert_codec(
    name: "0x168 with the gift, speed 3, a mailbox and an item",
    body: message_support.packed(send_bits(
      recipient: "Zed",
      realm: "",
      subject: message_support.basic_text_bits(text: "S"),
      body: message_support.basic_text_bits(text: ""),
      gift: 18_446_744_073_709_551_615,
      speed: 3,
      unit: 4_294_967_295,
      items: first_item,
    )),
    value: MailSend(
      recipient_name: "Zed",
      recipient_realm_name: "",
      subject: "S",
      body: "",
      gift_amount: 18_446_744_073_709_551_615,
      cash_on_delivery_amount: 0,
      delivery_speed: 3,
      mailbox_unit_id: 4_294_967_295,
      item_ids: items,
    ),
    encode: mail_send.encode,
    decode: mail_send.decode,
  )
}

pub fn mail_codec_overlong_text_decodes_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client's reader holds no length limit of rules 8 and 9, so a subject of 50 units and a
  // body of 500 (the first needing the 15-bit count of a wide text, 128 units, below) decode as
  // sent, and the character's rule refuses them.
  let subject = string.repeat("s", times: 50)
  let body = string.repeat("b", times: 500)
  let long = string.repeat("x", times: 128)
  list.each(
    [
      #("a subject of 50 units", subject, "ok"),
      #("a body of 500 units", "ok", body),
      #("a subject of 128 units, the first with the long count", long, "ok"),
    ],
    fn(row) {
      let #(what, subject, body) = row
      message_support.assert_codec(
        name: "0x168 with " <> what,
        body: message_support.packed(send_bits(
          recipient: "Zed",
          realm: "",
          subject: message_support.basic_text_bits(text: subject),
          body: message_support.basic_text_bits(text: body),
          gift: 0,
          speed: 0,
          unit: 0,
          items: 0,
        )),
        value: MailSend(
          recipient_name: "Zed",
          recipient_realm_name: "",
          subject:,
          body:,
          gift_amount: 0,
          cash_on_delivery_amount: 0,
          delivery_speed: 0,
          mailbox_unit_id: 0,
          item_ids: no_items,
        ),
        encode: mail_send.encode,
        decode: mail_send.decode,
      )
    },
  )
}

/// The widths of the client's record reader 0x1400a9900 for one mail without an attachment, in
/// its order.
fn entry_bits(entry entry: MailEntry) -> List(#(Int, Int)) {
  list.flatten([
    [
      #(64, entry.mail_id),
      #(32, entry.sender_type),
      #(14, entry.text_value),
    ],
    message_support.basic_text_bits(text: entry.subject),
    message_support.basic_text_bits(text: entry.body),
    [
      #(21, entry.subject_text_id),
      #(21, entry.body_text_id),
      #(18, entry.creature_id),
      #(4, entry.gift_currency_type),
      #(64, entry.gift_amount),
      #(64, entry.cash_on_delivery_amount),
      #(32, entry.expiry_days),
      #(32, entry.flags),
      #(14, entry.sender_realm_id),
      #(64, entry.sender_character_id),
      #(32, 0),
    ],
  ])
}

/// The plain mail of these values as the server builds it
/// (`0x1406b33f0.inbox_fields`, the server's choices marked in `mail.entry_of`).
fn plain(
  mail_id mail_id: Int,
  subject subject: String,
  body body: String,
  flags flags: Int,
) -> MailEntry {
  MailEntry(
    mail_id:,
    sender_type: 0,
    text_value: 0,
    subject:,
    body:,
    subject_text_id: 0,
    body_text_id: 0,
    creature_id: 0,
    gift_currency_type: 1,
    gift_amount: 0,
    cash_on_delivery_amount: 0,
    expiry_days: 0,
    flags:,
    sender_realm_id: 1,
    sender_character_id: 77,
    attachments: [],
  )
}

pub fn mail_codec_inbox_open_delete_vectors_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x5A3 with no mail and the flag clear, then with two mails and the flag set.
  message_support.assert_codec(
    name: "0x5a3 with no mail",
    body: message_support.packed([#(1, 0), #(32, 0)]),
    value: MailInbox(new_mail: 0, mails: []),
    encode: mail_inbox.encode,
    decode: mail_inbox.decode,
  )
  let first = plain(mail_id: 1, subject: "Hi", body: "Hello", flags: 0x28)
  let second =
    MailEntry(
      ..plain(mail_id: 4_294_967_296, subject: "S", body: "", flags: 0x2a),
      gift_amount: 7,
      cash_on_delivery_amount: 9,
      sender_realm_id: 16_383,
      sender_character_id: 18_446_744_073_709_551_615,
    )
  message_support.assert_codec(
    name: "0x5a3 with two mails",
    body: message_support.packed(
      list.flatten([
        [#(1, 1), #(32, 2)],
        entry_bits(entry: first),
        entry_bits(entry: second),
      ]),
    ),
    value: MailInbox(new_mail: 1, mails: [first, second]),
    encode: mail_inbox.encode,
    decode: mail_inbox.decode,
  )
  // 0x122 and 0x11E: a 32-bit count, then the ids in 64 bits.
  list.each([[], [5], [1, 18_446_744_073_709_551_615]], fn(ids) {
    let body =
      message_support.packed([
        #(32, list.length(ids)),
        ..list.map(ids, fn(id) { #(64, id) })
      ])
    message_support.assert_codec(
      name: "0x122 of " <> int.to_string(list.length(ids)) <> " ids",
      body:,
      value: MailOpen(mail_ids: ids),
      encode: mail_open.encode,
      decode: mail_open.decode,
    )
    message_support.assert_codec(
      name: "0x11e of " <> int.to_string(list.length(ids)) <> " ids",
      body:,
      value: MailDelete(mail_ids: ids),
      encode: mail_delete.encode,
      decode: mail_delete.decode,
    )
  })
  message_support.assert_codec(
    name: "0x5a7",
    body: message_support.packed([#(64, 18_446_744_073_709_551_615)]),
    value: MailDeleted(mail_id: 18_446_744_073_709_551_615),
    encode: mail_deleted.encode,
    decode: mail_deleted.decode,
  )
  message_support.assert_codec(
    name: "0x5a2",
    body: message_support.packed([#(32, 5), #(64, 12), #(8, 71)]),
    value: MailResult(action: 5, mail_id: 12, result: 71),
    encode: mail_result.encode,
    decode: mail_result.decode,
  )
}

pub fn mail_codec_take_values_test() -> Nil {
  use <- owned_test.run(10_000)
  // The two takes: the writers put the mail id, then the position of the item when one is taken,
  // then the mailbox's unit id (`0x140089cb0`, `0x140082d90`).
  message_support.assert_codec(
    name: "0x126",
    body: message_support.packed([#(64, 12), #(32, 3), #(32, 4001)]),
    value: MailTakeItem(mail_id: 12, position: 3, mailbox_unit_id: 4001),
    encode: mail_take_item.encode,
    decode: mail_take_item.decode,
  )
  message_support.assert_codec(
    name: "0x127",
    body: message_support.packed([#(64, 12), #(32, 4001)]),
    value: MailTakeCredits(mail_id: 12, mailbox_unit_id: 4001),
    encode: mail_take_credits.encode,
    decode: mail_take_credits.decode,
  )
  // The payment: the mail id and the mailbox's unit id (`0x140082d90`). The return: the mail
  // id alone (`0x14007d840`). The take of several: a count, the ids and the mailbox's unit id
  // (`0x140089ed0`).
  message_support.assert_codec(
    name: "0x123",
    body: message_support.packed([#(64, 12), #(32, 4001)]),
    value: MailPayCod(mail_id: 12, mailbox_unit_id: 4001),
    encode: mail_pay_cod.encode,
    decode: mail_pay_cod.decode,
  )
  message_support.assert_codec(
    name: "0x124",
    body: message_support.packed([#(64, 12)]),
    value: MailReturn(mail_id: 12),
    encode: mail_return.encode,
    decode: mail_return.decode,
  )
  message_support.assert_codec(
    name: "0x125",
    body: message_support.packed([#(32, 2), #(64, 12), #(64, 13), #(32, 4001)]),
    value: MailTakeAll(mail_ids: [12, 13], mailbox_unit_id: 4001),
    encode: mail_take_all.encode,
    decode: mail_take_all.decode,
  )
  // The result of an item take: the id, 8 bits of result, the position (`0x14008e890`).
  message_support.assert_codec(
    name: "0x5a8",
    body: message_support.packed([#(64, 12), #(8, 27), #(32, 3)]),
    value: MailItemResult(mail_id: 12, result: 27, position: 3),
    encode: mail_item_result.encode,
    decode: mail_item_result.decode,
  )
}

pub fn mail_codec_inbox_record_values_test() -> Nil {
  use <- owned_test.run(10_000)
  // The record the server builds for a plain mail (`mail.entry_of`): the fields the client
  // reads and the values the server gives them. The sender type, the 14-bit value, the text ids,
  // the creature id, the cash on delivery amount, the gift and the expiry are 0, the cash on
  // delivery type is 1; the flags are 0x20 (no expiry) and 0x8 (not returnable, while return is
  // unbuilt), and 0x2 when the mail was read.
  let sent =
    store.StoredMail(
      mail_id: 9,
      sender_id: Some(77),
      subject: "Hi",
      body: "Hello",
      read: False,
      gift_credits: 0,
      cod_credits: 0,
      returnable: False,
      payment: False,
      expires_in_ms: None,
      items: [],
    )
  let tables = character_tables.shared()
  let unread = mail.entry_of(tables:, stored: sent, own_realm: 1)
  assert unread
    == MailEntry(
      mail_id: 9,
      sender_type: 0,
      text_value: 0,
      subject: "Hi",
      body: "Hello",
      subject_text_id: 0,
      body_text_id: 0,
      creature_id: 0,
      gift_currency_type: 1,
      cash_on_delivery_amount: 0,
      gift_amount: 0,
      expiry_days: 0,
      flags: 0x28,
      sender_realm_id: 1,
      sender_character_id: 77,
      attachments: [],
    )
    as "an unread plain mail"
  let read =
    mail.entry_of(
      tables:,
      stored: store.StoredMail(..sent, read: True),
      own_realm: 1,
    )
  assert read == MailEntry(..unread, flags: 0x2a)
    as "a read plain mail adds 0x2"
  // A sender who is gone: the identity is 0 and the mail still shows.
  let gone =
    mail.entry_of(
      tables:,
      stored: store.StoredMail(..sent, sender_id: None),
      own_realm: 1,
    )
  assert gone.sender_character_id == 0 && gone.sender_realm_id == 0
    as "a deleted sender is 0 in both"
  // The record goes through the codec as the widths above lay it out.
  message_support.assert_codec(
    name: "0x5a3 of the record the server builds",
    body: message_support.packed(
      list.flatten([[#(1, 0), #(32, 1)], entry_bits(entry: unread)]),
    ),
    value: MailInbox(new_mail: 0, mails: [unread]),
    encode: mail_inbox.encode,
    decode: mail_inbox.decode,
  )
}

pub fn mail_codec_result_values_test() -> Nil {
  use <- owned_test.run(10_000)
  // `GameLib.CodeEnumGenericError.mail_results`: each name and its number.
  let rows = [
    #(mail.CannotFindPlayer, 53),
    #(mail.FailedToCreate, 54),
    #(mail.Busy, 64),
    #(mail.MailBoxOutOfRange, 65),
    #(mail.NoAttachment, 66),
    #(mail.InsufficientFunds, 67),
    #(mail.InvalidInventorySlot, 68),
    #(mail.UniqueExists, 69),
    #(mail.CannotDelete, 70),
    #(mail.DoesNotExist, 71),
    #(mail.CannotTransferItem, 91),
    #(mail.InvalidText, 92),
    #(mail.CanNotHaveCoDAndGift, 93),
    #(mail.InvalidDeliverySpeed, 101),
    #(mail.CannotReturn, 119),
    #(mail.CannotMailSelf, 120),
    #(mail.CannotMailTrialAccount, 125),
    #(mail.Squelched, 134),
    #(mail.CannotSendAttachments, 158),
    #(mail.LevelRequirement, 161),
  ]
  assert list.length(rows) == 20 as "the client names 20 results"
  list.each(rows, fn(row) {
    let #(refusal, number) = row
    assert mail.result_number(refusal) == number
      as { "the number of the result " <> string.inspect(refusal) }
    // The number is one the 8-bit field of 0x5A2 holds and the codec carries.
    message_support.assert_codec(
      name: "0x5a2 with result " <> int.to_string(number),
      body: message_support.packed([#(32, 2), #(64, 3), #(8, number)]),
      value: MailResult(action: 2, mail_id: 3, result: number),
      encode: mail_result.encode,
      decode: mail_result.decode,
    )
  })
}

pub fn mail_codec_unknown_mail_frame_is_unhandled_test() -> Nil {
  use <- owned_test.run(60_000)
  // The control: a whole 0x168 is taken, not unhandled.
  let whole =
    message_support.packed(send_bits(
      recipient: "Zed Ash",
      realm: "",
      subject: message_support.basic_text_bits(text: "S"),
      body: message_support.basic_text_bits(text: "B"),
      gift: 0,
      speed: 0,
      unit: 0,
      items: 0,
    ))
  let #(_, taken) =
    support.read(
      state: support.in_world(),
      bytes: support.keyed_world_message(
        message_id: mail_send.message_id,
        body: whole,
      ),
    )
  assert rule_support.unhandled_ids(taken) == []
    && !rule_support.stops(taken)
    && support.ask_request(taken)
    != support.save_asked(sequence: 1, place: support.entry_place())
    as "a whole 0x168 is a message the server takes: no unhandled line, and the frame is no bad read"
  // 0x124 is the client's mail return: the client sends it and the server takes no row of it,
  // since a mail it sends is never returnable (`mail.entry_of` sets 0x8).
  let unknown = 0x0124
  assert list.contains(sent_message.all(), unknown)
    && !list.contains(game_connection.taken_message_ids(), unknown)
    as "0x0124 is a message the client sends and the server takes no row of"
  let #(state, ignored) =
    support.read(
      state: support.in_world(),
      bytes: support.keyed_message(message_id: unknown, body: <<>>),
    )
  assert rule_support.unhandled_ids(ignored) == [Some(#("unhandled", unknown))]
    as "the frame is logged as unhandled"
  assert rule_support.asked(ignored) == None
    && rule_support.writes(ignored) == []
    && !rule_support.stops(ignored)
    as "nothing is asked or written, and the connection goes on"
  let #(_, pinged) = support.read(state:, bytes: rule_support.ping(0))
  assert rule_support.writes(pinged) == [rule_support.pong(0)]
    as "the connection still answers a ping"
}
