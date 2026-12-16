//// The player's plain mail: the client's send (0x0168), open (0x0122) and delete (0x011E) are
//// checked, then the store is asked to find the recipient, to save the mail and take its cost,
//// to mark it read or to remove it, and the answers become the client's frames (0x05A3 the
//// inbox, 0x05A7 a mail deleted, 0x05A2 a refusal, 0x0919 the credits held). A pure rule: the
//// character's rule asks the store and carries the effects out.
////
//// ```
//// 0x0168 ─▶ plan ─▶ Settled(effects)             a refusal or a log, no ask
////                └▶ Find(draft) ─ the store finds the name ─▶ found ─▶ Refused(effects)
////                                                                  └▶ Deliver ─ the store saves ─▶ sent
//// 0x0122 ─▶ plan ─▶ MarkRead(ids) ─ the store marks the rows ─▶ no frame
//// 0x011E ─▶ plan ─▶ Remove(ids)   ─ the store removes the rows ─▶ deleted
//// play begins ─ the store lists the due rows ─▶ listed ─▶ 0x05A3 in frames of at most 20
//// ```

import genesis_prime/character/chat/chat
import genesis_prime/data/gap
import genesis_prime/data/message/mail_delete.{type MailDelete}
import genesis_prime/data/message/mail_entry.{type MailEntry}
import genesis_prime/data/message/mail_open.{type MailOpen}
import genesis_prime/data/message/mail_send.{type MailSend}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel}
import genesis_prime/platform/store/store

/// The number of the watch a notice to an online recipient is told through: above the
/// connection's own watches (1 and 2) and below the whispers' (100 and up), a server choice.
pub const arrival_watch = step.WatchId(50)

/// What the plain mail leaves of the client's rules.
pub fn gaps() -> List(gap.Entry) {
  []
}

/// What the tables must hold at load for the mail: the GameFormula row of the cost of a send.
pub fn requirements() -> List(table_store.Requirement) {
  []
}

/// What the client asked of its mail.
pub type Asked {
  /// The client's 0x0168: send a mail.
  Sends(message: MailSend)
  /// The client's 0x0122: the mails with these ids were opened.
  Opens(message: MailOpen)
  /// The client's 0x011E: delete the mails with these ids.
  Deletes(message: MailDelete)
}

/// A send the rule checked and the store is asked to carry out.
pub type Draft {
  Draft(
    recipient_name: String,
    subject: String,
    body: String,
    delivery_speed: Int,
    own_realm: Int,
  )
}

/// The results of the client's mail result list (`GameLib.CodeEnumGenericError`) the server uses.
pub type Refusal {
  CannotFindPlayer
  FailedToCreate
  Busy
  MailBoxOutOfRange
  NoAttachment
  InsufficientFunds
  InvalidInventorySlot
  UniqueExists
  CannotDelete
  DoesNotExist
  CannotTransferItem
  InvalidText
  CanNotHaveCoDAndGift
  InvalidDeliverySpeed
  CannotReturn
  CannotMailSelf
  CannotMailTrialAccount
  Squelched
  CannotSendAttachments
  LevelRequirement
}

/// The number of the client's result list that `refusal` is.
pub fn result_number(refusal _refusal: Refusal) -> Int {
  0
}

/// What the rule carries out, in order.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
  Chat(effect: chat.Effect)
}

/// What the rule does with the client's request before it asks the store anything.
pub type Plan {
  /// The request is answered or logged here: nothing is asked.
  Settled(effects: List(Effect))
  /// The store is asked to find the recipient named in the draft.
  Find(draft: Draft)
  /// The store is asked to mark the mails read.
  MarkRead(mail_ids: List(Int))
  /// The store is asked to remove the mails.
  Remove(mail_ids: List(Int))
}

/// What the rule does with the answer to the find of the recipient.
pub type Found {
  Refused(effects: List(Effect))
  Deliver(recipient: store.CharacterId)
}

/// What a saved send leads to.
pub type Delivered {
  Delivered(credits: Int, effects: List(Effect))
}

/// The credits one send costs.
pub fn cost(tables _tables: table_store.Tables) -> Int {
  0
}

/// What the rule does with the client's request.
pub fn plan(
  asked _asked: Asked,
  own_realm _own_realm: Int,
  realm_name _realm_name: String,
  credits _credits: Int,
  cost _cost: Int,
) -> Plan {
  Settled(effects: [])
}

/// The ask that finds the recipient.
pub fn find_request(draft _draft: Draft) -> store.Request {
  panic as "the plain mail is not written"
}

/// What the rule does with the answer to the find of the recipient.
pub fn found(
  draft _draft: Draft,
  own _own: store.CharacterId,
  answer _answer: store.FriendshipsAnswer,
) -> Result(Found, Nil) {
  Error(Nil)
}

/// The ask that saves the mail and takes its cost.
pub fn send_request(
  draft _draft: Draft,
  recipient _recipient: store.CharacterId,
  account_id _account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch _session_epoch: store.SessionEpoch,
  credits_held _credits_held: Int,
  cost _cost: Int,
) -> store.Request {
  store.Mail(request: store.ListDueMail(character_id:))
}

/// What the rule does with the answer to the save of a send.
pub fn sent(
  draft _draft: Draft,
  sender_id _sender_id: Int,
  answer _answer: store.MailAnswer,
) -> Result(Delivered, Nil) {
  Error(Nil)
}

/// The ask for the rows due for the character.
pub fn inbox_request(
  character_id character_id: store.CharacterId,
) -> store.Request {
  store.Mail(request: store.ListDueMail(character_id:))
}

/// The frames of the inbox the answer lists.
pub fn listed(
  own_realm _own_realm: Int,
  answer _answer: store.MailAnswer,
) -> Result(List(Effect), Nil) {
  Error(Nil)
}

/// The ask that marks the mails read.
pub fn open_request(
  mail_ids _mail_ids: List(Int),
  account_id _account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch _session_epoch: store.SessionEpoch,
) -> store.Request {
  store.Mail(request: store.ListDueMail(character_id:))
}

/// The ask that removes the mails.
pub fn delete_request(
  mail_ids _mail_ids: List(Int),
  account_id _account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch _session_epoch: store.SessionEpoch,
) -> store.Request {
  store.Mail(request: store.ListDueMail(character_id:))
}

/// The frames the answer to a removal leads to.
pub fn deleted(
  mail_ids _mail_ids: List(Int),
  answer _answer: store.MailAnswer,
) -> Result(List(Effect), Nil) {
  Error(Nil)
}

/// The one inbox frame, new-mail flag set, a mail saved for the player is told in.
pub fn arrived(mail _mail: MailEntry) -> List(Effect) {
  []
}

/// The mail of a stored row, as the client's inbox lists it.
pub fn entry_of(
  stored _stored: store.StoredMail,
  own_realm _own_realm: Int,
) -> MailEntry {
  panic as "the plain mail is not written"
}
