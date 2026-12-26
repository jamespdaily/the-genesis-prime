//// The mail actions of a scripted client: each encodes its message with the codec, sends
//// it as a world message, reads what the server wrote in answer and gives that decoded. The
//// answer to every action is all the server wrote up to its pong, which is all it wrote before
//// it took the ping (`game_client.read_until_pong`); the open has no answer of its own, so its
//// frames are what the server wrote while it took the open. The `post` forms send and read
//// nothing.

import bots/bot_frames
import bots/game_client.{type Game}
import genesis_prime/data/message/mail_delete.{MailDelete}
import genesis_prime/data/message/mail_deleted
import genesis_prime/data/message/mail_inbox.{type MailInbox}
import genesis_prime/data/message/mail_item_result.{type MailItemResult}
import genesis_prime/data/message/mail_open.{MailOpen}
import genesis_prime/data/message/mail_pay_cod.{MailPayCod}
import genesis_prime/data/message/mail_result.{type MailResult}
import genesis_prime/data/message/mail_return.{MailReturn}
import genesis_prime/data/message/mail_send.{type MailSend, MailSend}
import genesis_prime/data/message/mail_take_all.{MailTakeAll}
import genesis_prime/data/message/mail_take_credits.{MailTakeCredits}
import genesis_prime/data/message/mail_take_item.{MailTakeItem}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import gleam/result

/// The ten item ids of a send as the client writes them (0x0168): each 64 bits, the low byte
/// first, these guids and then zeros.
pub fn item_ids(guids guids: List(Int)) -> BitArray {
  list.append(guids, list.repeat(0, 10 - list.length(guids)))
  |> list.fold(<<>>, fn(ids, guid) { <<ids:bits, guid:size(64)-little>> })
}

/// What the server wrote in answer to an action, each message kind decoded in the order it came,
/// and every frame as it came.
pub type Answer {
  Answer(
    frames: List(Frame),
    /// 0x5A3: the mails the client's list now holds, with the new-mail flag of each frame.
    inboxes: List(MailInbox),
    /// 0x5A7: the mail id of a mail that is gone.
    deleted: List(Int),
    /// 0x5A2: a result, with the action, the mail id and the result number.
    results: List(MailResult),
    /// 0x5A8: the result of a take of an item, with the mail id and the position.
    item_results: List(MailItemResult),
  )
}

/// The answer the frames make, each message decoded as the client's reader reads it.
pub fn answer_in(frames frames: List(Frame)) -> Answer {
  Answer(
    frames:,
    inboxes: bot_frames.decoded(
      frames,
      mail_inbox.message_id,
      mail_inbox.decode,
    ),
    deleted: bot_frames.decoded(frames, mail_deleted.message_id, fn(body) {
      mail_deleted.decode(body) |> result.map(fn(message) { message.mail_id })
    }),
    results: bot_frames.decoded(
      frames,
      mail_result.message_id,
      mail_result.decode,
    ),
    item_results: bot_frames.decoded(
      frames,
      mail_item_result.message_id,
      mail_item_result.decode,
    ),
  )
}

/// Sends a plain mail to the character `recipient` of the realm named `realm_name`, with the
/// delivery speed 0, no money and no item, as the mail window sends it away from a mailbox, and
/// reads what the server wrote up to its pong.
pub fn send(
  game game: Game,
  have have: BitArray,
  recipient recipient: String,
  realm_name realm_name: String,
  subject subject: String,
  body body: String,
) -> #(Answer, BitArray) {
  send_message(
    game:,
    have:,
    message: MailSend(
      recipient_name: recipient,
      recipient_realm_name: realm_name,
      subject:,
      body:,
      gift_amount: 0,
      cash_on_delivery_amount: 0,
      delivery_speed: 0,
      mailbox_unit_id: 0,
      item_ids: <<0:size(640)>>,
    ),
  )
}

/// Sends the mail `message` as the mail window wrote it: what the server wrote up to its pong.
pub fn send_message(
  game game: Game,
  have have: BitArray,
  message message: MailSend,
) -> #(Answer, BitArray) {
  post(game:, message:)
  read_answer(game:, have:)
}

/// Sends the mail `message` and reads nothing, for a client that goes on reading its socket.
pub fn post(game game: Game, message message: MailSend) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: mail_send.message_id,
    encoded: mail_send.encode(message),
  )
}

/// Takes the item at `position` of the mail, counted from 0, at the mailbox of the unit id
/// `mailbox_unit_id`: what the server wrote up to its pong.
pub fn take_item(
  game game: Game,
  have have: BitArray,
  mail_id mail_id: Int,
  position position: Int,
  mailbox_unit_id mailbox_unit_id: Int,
) -> #(Answer, BitArray) {
  asked(
    game:,
    have:,
    message_id: mail_take_item.message_id,
    encoded: mail_take_item.encode(MailTakeItem(
      mail_id:,
      position:,
      mailbox_unit_id:,
    )),
  )
}

/// Takes the credits of the mail at the mailbox of the unit id `mailbox_unit_id`: what the
/// server wrote up to its pong.
pub fn take_credits(
  game game: Game,
  have have: BitArray,
  mail_id mail_id: Int,
  mailbox_unit_id mailbox_unit_id: Int,
) -> #(Answer, BitArray) {
  asked(
    game:,
    have:,
    message_id: mail_take_credits.message_id,
    encoded: mail_take_credits.encode(MailTakeCredits(
      mail_id:,
      mailbox_unit_id:,
    )),
  )
}

/// Pays the cash on delivery of the mail at the mailbox of the unit id `mailbox_unit_id`: what
/// the server wrote up to its pong.
pub fn pay(
  game game: Game,
  have have: BitArray,
  mail_id mail_id: Int,
  mailbox_unit_id mailbox_unit_id: Int,
) -> #(Answer, BitArray) {
  post_pay(game:, mail_id:, mailbox_unit_id:)
  read_answer(game:, have:)
}

/// Sends the payment of the mail's cash on delivery and reads nothing.
pub fn post_pay(
  game game: Game,
  mail_id mail_id: Int,
  mailbox_unit_id mailbox_unit_id: Int,
) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: mail_pay_cod.message_id,
    encoded: mail_pay_cod.encode(MailPayCod(mail_id:, mailbox_unit_id:)),
  )
}

/// Sends the return of the mail to its sender and reads nothing.
pub fn post_return(game game: Game, mail_id mail_id: Int) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: mail_return.message_id,
    encoded: mail_return.encode(MailReturn(mail_id:)),
  )
}

/// Sends the take of everything the mails hold and reads nothing.
pub fn post_take_all(
  game game: Game,
  mail_ids mail_ids: List(Int),
  mailbox_unit_id mailbox_unit_id: Int,
) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: mail_take_all.message_id,
    encoded: mail_take_all.encode(MailTakeAll(mail_ids:, mailbox_unit_id:)),
  )
}

/// Opens the mails: what the server wrote up to its pong.
pub fn open(
  game game: Game,
  have have: BitArray,
  mail_ids mail_ids: List(Int),
) -> #(Answer, BitArray) {
  asked(
    game:,
    have:,
    message_id: mail_open.message_id,
    encoded: mail_open.encode(MailOpen(mail_ids:)),
  )
}

/// Deletes the mails: what the server wrote up to its pong.
pub fn delete(
  game game: Game,
  have have: BitArray,
  mail_ids mail_ids: List(Int),
) -> #(Answer, BitArray) {
  asked(
    game:,
    have:,
    message_id: mail_delete.message_id,
    encoded: mail_delete.encode(MailDelete(mail_ids:)),
  )
}

/// What the server wrote up to its pong, decoded.
pub fn read_answer(
  game game: Game,
  have have: BitArray,
) -> #(Answer, BitArray) {
  let #(frames, have) = game_client.read_until_pong(game:, have:, number: 1)
  #(answer_in(frames:), have)
}

/// Sends the encoded message as a world message and reads what the server wrote up to its pong.
fn asked(
  game game: Game,
  have have: BitArray,
  message_id message_id: Int,
  encoded encoded: Result(BitArray, error),
) -> #(Answer, BitArray) {
  game_client.send_encoded(game:, message_id:, encoded:)
  read_answer(game:, have:)
}
