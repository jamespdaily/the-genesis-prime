//// The player's mail, with credits and items: the client's send (0x0168), open (0x0122), delete
//// (0x011E), take of an item (0x0126) and take of the credits (0x0127) are checked, then the store
//// is asked, and its answers become the client's frames. A pure rule: the character's rule asks
//// the store, ends every item change in its `items_left` and carries the effects out.
////
//// ```
//// play begins, or a tell MailWaiting ─▶ SettleMail ─▶ listed ─▶ 0x05A3 of what the client lacks;
////                                                    the mails listed are the ones held here
//// 0x0168 ─▶ plan ─▶ Settled(effects)          a refusal, no ask
////                └▶ Find(draft) ─ the name ─▶ found ─▶ Refused(effects)
////                                                   └▶ Deliver(parcel) ─ SendMail ─▶ sent
////                                    ─▶ 0x0919, a 0x0148 for each item, MailWaiting to the recipient
//// 0x0126 ─▶ plan ─▶ TakeItem    ─ TakeMailItem    ─▶ taken ─▶ 0x0111, then 0x05A8
//// 0x0127 ─▶ plan ─▶ TakeCredits ─ TakeMailCredits ─▶ taken ─▶ 0x0919, then 0x05A2
//// 0x0122 ─▶ plan ─▶ MarkRead    ─ MarkMailRead    ─▶ no frame
//// 0x011E ─▶ plan ─▶ Remove      ─ DeleteMail      ─▶ 0x05A7; a mail that holds goods is refused here
//// ```
////
//// - **One owner at every moment.** An item or a credit is in the sender's rows, in the mail or in
////   the receiver's rows, and each move is one transaction of the store. Nothing here is told to
////   the client, or taken into the state, before the store's answer.
//// - **An answer that never comes** (the store away, late or ended) ends the connection with reason
////   8 and nothing is asked again: the write may have committed, and the next login reads the truth
////   (genesis_prime/character/character_ask `Lost`).
//// - **A lost MailWaiting loses no goods**: the recipient's next listing shows the mail.
//// - **The mails held** are the ones the client was listed, with their goods in the client's order:
////   a position the client names is the item there after the takes before it
////   (`opcode.0x5a8`). They change only by an answer of the store.
//// - **Every mail message comes through the unit**, so a delete never passes the take sent before it
////   and each is judged against the mailboxes the player sees.

import genesis_prime/character/character_name
import genesis_prime/character/chat/chat
import genesis_prime/character/item/currency
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/mail_delete.{type MailDelete}
import genesis_prime/data/message/mail_deleted.{MailDeleted}
import genesis_prime/data/message/mail_entry.{type MailEntry, MailEntry}
import genesis_prime/data/message/mail_inbox.{MailInbox}
import genesis_prime/data/message/mail_open.{type MailOpen}
import genesis_prime/data/message/mail_result.{MailResult}
import genesis_prime/data/message/mail_send.{type MailSend}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/text_rule
import gleam/bit_array
import gleam/bool
import gleam/list
import gleam/option.{None, Some}

/// The number of the watch a notice to an online recipient is told through: above the
/// connection's own watches (1 and 2) and below the whispers' (100 and up), a server choice.
pub const arrival_watch = step.WatchId(50)

/// The action number the 0x05A2 of a refused send carries. The client's result is read by its
/// action and its mail id (`opcode.0x5a2`) and no recorded retail packet shows the action of a
/// send, so 1 is the server's guess.
pub const send_action = 1

/// The action number the 0x05A2 of a delete that found no mail carries: bezgelor's value, a lead
/// the client's code does not confirm.
pub const delete_action = 5

/// The GameFormula row whose `dataint0` is the credits one send costs, at every speed
/// (`0x1403e0370`).
const send_cost_formula = 860

/// The most mails one 0x05A3 holds: a marked guess. The client's reader sets no count of its own
/// (`0x1406b33f0.inbox_fields`); the limit is that of the whole frame, `frame.size_limit` (the
/// client's `MessageSizeLimit`, 0x140335ec0). A full mail with no attachment is about 1.2 KB, so
/// 20 mails are about 23 KB and a frame holds about 100.
const mails_to_a_frame = 20

/// The most UTF-16 units a subject holds (`0x1403e0b60.rule_8`).
const subject_units = 49

/// The most UTF-16 units a body holds (`0x1403e0b60.rule_9`).
const body_units = 499

/// The constraint the store names when the recipient is gone (`store.MailRefused`).
const recipient_gone = "character_mail_recipient_exists"

/// The flags of a mail the client lists: 0x8 not returnable and 0x20 no expiry, which hold for
/// every mail the server lists, and 0x2 once the mail was opened (`opcode.0x5a3`).
const base_flags = 0x28

const read_flag = 0x2

/// What the plain mail leaves of the client's rules.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Mail gift, cash on delivery and attachments",
      missing: "money in the gift box, cash on delivery, an item attachment and a mailbox unit: the rule refuses a send that holds one (a gift with result 54, the other three with result 158), so no mail holds money or an item and the client's take and return of an attachment is never asked",
    ),
    gap.Entry(
      area: "Mail expiry, return and timed delivery",
      missing: "the expiry of a mail, the return of a mail to its sender and a timed delivery: a mail lists with no days to expiry and as not returnable, the server never deletes one, and the speeds 1 and 2 are due at once as the speed 0 is, at the same cost (a marked guess)",
    ),
    gap.Entry(
      area: "Mail inbox",
      missing: "a cap on the mails a character holds and the sort of the list the client shows: the server lists every due mail in the order of its id, in frames of 20 mails (a marked guess; a frame's limit is the client's 131070 bytes, `frame.size_limit`), and the client sorts what it receives",
    ),
    gap.Entry(
      area: "Mail recipients",
      missing: "the recipient's ignore list, the squelch, the level and trial-account results, and the faction of the recipient: a mail to a character of the other faction is saved, and a recipient of another realm is result 53 (marked guesses; the client's code holds no rule for either)",
    ),
  ]
}

/// What the tables must hold at load for the mail: the GameFormula row of the cost of a send.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the server's mail send cost",
      id: send_cost_formula,
    ),
  ]
}

/// What the character holds of its mail.
pub type State {
  /// The play has not begun: a tell asks nothing, because the entry's listing shows every mail.
  NotListed
  /// The mails the client was listed, on a server of the realm `own_realm`.
  Listed(own_realm: Int, mails: List(Held))
}

/// A mail the client holds: its credits and its items, in the order the client shows them.
pub type Held {
  Held(mail_id: Int, gift_credits: Int, items: List(store.MailedItem))
}

/// What the client asked of its mail.
pub type Asked {
  /// The client's 0x0168: send a mail.
  Sends(message: MailSend)
  /// The client's 0x0122: the mails with these ids were opened.
  Opens(message: MailOpen)
  /// The client's 0x011E: delete the mails with these ids.
  Deletes(message: MailDelete)
  /// The client's 0x0126: take the item at a position of a mail.
  TakesItem(message: MailTakeItem)
  /// The client's 0x0127: take the credits of a mail.
  TakesCredits(message: MailTakeCredits)
}

/// What the rule reads of the player for one request.
pub type Player {
  Player(
    character_id: store.CharacterId,
    account_id: store.AccountId,
    items: List(store.HeldItem),
    credits: Int,
    /// The usable slots of the bags.
    bag_size: Int,
    allowed: reward_property.ItemAllowances,
    /// The mailboxes within reach that are not hostile, by unit id (`mailboxes_in_reach`).
    mailboxes: List(Int),
  )
}

/// A send the rule checked, before its recipient is known: `items` are the ones the message names,
/// as they are held.
pub type Draft {
  Draft(
    recipient_name: String,
    subject: String,
    body: String,
    delivery_speed: Int,
    gift_credits: Int,
    items: List(store.HeldItem),
  )
}

/// A send the store is asked for: the draft, whom it is for and what it costs.
pub type Parcel {
  Parcel(draft: Draft, recipient: store.CharacterId, cost: Int)
}

/// A take the store is asked for.
pub type Take {
  /// The item at `position` of the mail, into the free bag slot `bag_index`.
  ItemTake(mail_id: Int, position: Int, item: store.MailedItem, bag_index: Int)
  /// All the credits of the mail.
  CreditsTake(mail_id: Int, gift_credits: Int)
}

/// Why the mail is listed: it says whether the 0x05A3 raises the client's new-mail event and which
/// of the mails it carries.
pub type Listing {
  /// The play begins: every due mail is told, since the client ignores one it holds.
  PlayBegins(own_realm: Int)
  /// A mail was saved for the player: only what the client lacks is told, as new.
  MailCame
}

/// The results of the client's mail result list (`GameLib.CodeEnumGenericError.mail_results`) the
/// server uses.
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

/// The number of the client's result list that `refusal` is
/// (`GameLib.CodeEnumGenericError.mail_results`).
pub fn result_number(refusal refusal: Refusal) -> Int {
  case refusal {
    CannotFindPlayer -> 53
    FailedToCreate -> 54
    Busy -> 64
    MailBoxOutOfRange -> 65
    NoAttachment -> 66
    InsufficientFunds -> 67
    InvalidInventorySlot -> 68
    UniqueExists -> 69
    CannotDelete -> 70
    DoesNotExist -> 71
    CannotTransferItem -> 91
    InvalidText -> 92
    CanNotHaveCoDAndGift -> 93
    InvalidDeliverySpeed -> 101
    CannotReturn -> 119
    CannotMailSelf -> 120
    CannotMailTrialAccount -> 125
    Squelched -> 134
    CannotSendAttachments -> 158
    LevelRequirement -> 161
  }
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
  /// The store is asked for the take.
  Taking(take: Take)
  /// The store is asked to mark the mails read.
  MarkRead(mail_ids: List(Int))
  /// The store is asked to remove the mails.
  Remove(mail_ids: List(Int))
}

/// What the rule does with the answer to the find of the recipient.
pub type Found {
  Refused(effects: List(Effect))
  Deliver(parcel: Parcel)
}

/// What the answer to a write that moves goods leaves, which the character's rule puts in its
/// state together: the items and the credits held, the mails held and the client's frames. A write
/// that changed nothing leaves them as they were.
pub type Moved {
  Moved(
    state: State,
    items: List(store.HeldItem),
    credits: Int,
    effects: List(Effect),
  )
}

/// The credits one send costs: GameFormula row 860 `dataint0` (`0x1403e0370`), the same at every
/// speed. The load checks that the row is present.
pub fn cost(tables tables: table_store.Tables) -> Int {
  case game_formula.get(tables:, id: GameFormulaId(send_cost_formula)) {
    Ok(row) -> row.dataint0
    Error(Nil) -> panic as "the table load checks the row of the cost of a send"
  }
}

/// What the rule does with the client's request, on a server of the realm `own_realm` named
/// `realm_name`. A send is checked in this order: the name, the realm, the speed, the gift, the
/// cash on delivery, item ids and mailbox unit, then the texts; one that passes asks the store to
/// find the recipient, and the funds are checked once the recipient is found (`found`).
pub fn plan(
  asked asked: Asked,
  own_realm own_realm: Int,
  realm_name realm_name: String,
) -> Plan {
  case asked {
    Sends(message:) -> plan_send(message:, own_realm:, realm_name:)
    Opens(message:) ->
      case message.mail_ids {
        [] -> Settled(effects: [])
        mail_ids -> MarkRead(mail_ids:)
      }
    Deletes(message:) ->
      case message.mail_ids {
        [] -> Settled(effects: [])
        mail_ids -> Remove(mail_ids:)
      }
  }
}

fn plan_send(
  message message: MailSend,
  own_realm own_realm: Int,
  realm_name realm_name: String,
) -> Plan {
  let refuse = fn(refusal) {
    Settled(effects: [refused_frame(action: send_action, mail_id: 0, refusal:)])
  }
  use <- bool.guard(
    when: !character_name.follows_rule_0(name: message.recipient_name),
    return: refuse(CannotFindPlayer),
  )
  // The client has no rule on the realm of a recipient: this realm's name and an empty name are
  // the server's, any other is a realm the server does not reach (a marked guess).
  use <- bool.guard(
    when: !chat.is_this_realm(
      named: message.recipient_realm_name,
      own: realm_name,
    ),
    return: refuse(CannotFindPlayer),
  )
  use <- bool.guard(
    when: message.delivery_speed > 2,
    return: refuse(InvalidDeliverySpeed),
  )
  use <- bool.guard(
    when: message.gift_amount != 0,
    return: refuse(FailedToCreate),
  )
  use <- bool.guard(
    when: message.cash_on_delivery_amount != 0
      || message.mailbox_unit_id != 0
      || has_item_id(item_ids: message.item_ids),
    return: refuse(CannotSendAttachments),
  )
  // Text rule 8 for the subject (1 to 49 units, no line break, `0x1403e0b60.rule_8`) and text
  // rule 9 for the body (up to 499 units, the two line breaks allowed, `.rule_9`); an empty body
  // is refused as well, which rule 9 allows: the server's choice, because the client's compose
  // window requires a body.
  use <- bool.guard(
    when: !text_rule.fits(
      text: message.subject,
      least: 1,
      most: subject_units,
      line_breaks_allowed: False,
    )
      || !text_rule.fits(
      text: message.body,
      least: 1,
      most: body_units,
      line_breaks_allowed: True,
    ),
    return: refuse(InvalidText),
  )
  Find(draft: Draft(
    recipient_name: message.recipient_name,
    subject: message.subject,
    body: message.body,
    own_realm:,
  ))
}

/// Whether any of the ten item ids of the client's send is not 0.
fn has_item_id(item_ids item_ids: BitArray) -> Bool {
  item_ids != <<0:size(bit_array.bit_size(item_ids))>>
}

/// The ask that finds the recipient: the name folded as the store folds it.
pub fn find_request(draft draft: Draft) -> store.Request {
  store.Friendships(
    request: store.FindCharacterByName(folded_name: character_name.fold(
      name: draft.recipient_name,
    )),
  )
}

/// What the rule does with the answer to the find of the recipient, for the character `own`
/// holding `credits` when a send costs `cost`: a name no character has is result 53, the
/// sender's own character 120, and too few credits 67, in that order.
pub fn found(
  own own: store.CharacterId,
  credits credits: Int,
  cost cost: Int,
  answer answer: store.FriendshipsAnswer,
) -> Result(Found, Nil) {
  let refuse = fn(refusal) {
    Ok(
      Refused(effects: [
        refused_frame(action: send_action, mail_id: 0, refusal:),
      ]),
    )
  }
  case answer {
    store.CharacterNotFound -> refuse(CannotFindPlayer)
    store.CharacterFound(character_id:, ..) ->
      case character_id == own, credits < cost {
        True, _ -> refuse(CannotMailSelf)
        False, True -> refuse(InsufficientFunds)
        False, False -> Ok(Deliver(recipient: character_id))
      }
    store.FriendshipSaved(..)
    | store.FriendshipAlreadyStored(..)
    | store.FriendshipMissing
    | store.FriendshipNotHeld
    | store.FriendshipRefused(..)
    | store.FriendshipsAccepted(..)
    | store.FriendshipAcceptRefused(..) -> Error(Nil)
  }
}

/// The ask that saves the mail and takes its cost. Every speed is due at once (a marked guess,
/// listed in `gaps`).
pub fn send_request(
  draft draft: Draft,
  recipient recipient: store.CharacterId,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  credits_held credits_held: Int,
  cost cost: Int,
) -> store.Request {
  store.Mail(request: store.SendMail(
    account_id:,
    character_id:,
    session_epoch:,
    recipient_id: recipient,
    credits_held:,
    cost:,
    subject: draft.subject,
    body: draft.body,
    deliver_after_seconds: 0,
  ))
}

/// What the rule does with the answer to the save of a send by the character `sender_id`: a mail
/// stored sets the credits, tells the client the total (0x0919) and tells the recipient's
/// connection, when it is online, through a watch of its name (the whisper's way). A send not
/// held is result 54 and a recipient gone is result 53; no 0x05A2 follows a send stored, as the
/// client closes its window itself.
pub fn sent(
  draft draft: Draft,
  sender_id sender_id: Int,
  answer answer: store.MailAnswer,
) -> Result(Delivered, Nil) {
  let refuse = fn(refusal) {
    Ok(
      NotSaved(effects: [
        refused_frame(action: send_action, mail_id: 0, refusal:),
      ]),
    )
  }
  case answer {
    store.MailSent(mail_id:, credits:) -> {
      let entry =
        entry_of(
          stored: store.StoredMail(
            mail_id:,
            sender_id: Some(sender_id),
            subject: draft.subject,
            body: draft.body,
            read: False,
          ),
          own_realm: draft.own_realm,
        )
      let target =
        step.CharacterNamed(folded_name: character_name.fold(
          name: draft.recipient_name,
        ))
      Ok(
        Saved(credits:, effects: [
          Send(frame: currency.changed_frame(
            currency_type_id: currency.credits_type,
            total: credits,
          )),
          ..arrival(target:, entry:)
        ]),
      )
    }
    store.MailNotHeld -> refuse(FailedToCreate)
    store.MailRefused(constraint:) if constraint == recipient_gone ->
      refuse(CannotFindPlayer)
    store.MailRefused(..)
    | store.DueMail(..)
    | store.MailMarked(..)
    | store.MailRemoved(..) -> Error(Nil)
  }
}

/// The notice to a recipient that may be online: a watch of its name, one tell through the
/// watch and the end of the watch, the way a whisper reaches a character.
fn arrival(
  target target: step.Address,
  entry entry: MailEntry,
) -> List(Effect) {
  [
    Chat(effect: chat.Watch(watch: arrival_watch, target:)),
    Chat(effect: chat.TellWatched(
      watch: arrival_watch,
      tell: chat_tell.MailArrived(mail: entry),
    )),
    Chat(effect: chat.Unwatch(watch: arrival_watch)),
  ]
}

/// The ask for the rows due for the character.
pub fn inbox_request(
  character_id character_id: store.CharacterId,
) -> store.Request {
  store.Mail(request: store.ListDueMail(character_id:))
}

/// The frames of the inbox the answer lists: the mails in the order the store gave them, in
/// frames of at most 20, the new-mail flag clear. No mail is no frame.
pub fn listed(
  own_realm own_realm: Int,
  answer answer: store.MailAnswer,
) -> Result(List(Effect), Nil) {
  case answer {
    store.DueMail(mails:) ->
      Ok(
        list.map(list.sized_chunk(mails, mails_to_a_frame), fn(chunk) {
          Send(frame: inbox_frame(
            new_mail: 0,
            mails: list.map(chunk, entry_of(_, own_realm:)),
          ))
        }),
      )
    store.MailSent(..)
    | store.MailNotHeld
    | store.MailRefused(..)
    | store.MailMarked(..)
    | store.MailRemoved(..) -> Error(Nil)
  }
}

/// The ask that marks the mails read.
pub fn open_request(
  mail_ids mail_ids: List(Int),
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
) -> store.Request {
  store.Mail(request: store.MarkMailRead(
    account_id:,
    character_id:,
    session_epoch:,
    mail_ids:,
  ))
}

/// What the answer to an open leads to: nothing, as the client expects no answer to an open
/// (`0x14062b0b0`); a character a later login holds is logged.
pub fn opened(answer answer: store.MailAnswer) -> Result(List(Effect), Nil) {
  case answer {
    store.MailMarked(..) -> Ok([])
    store.MailNotHeld ->
      Ok([
        Log(
          level: LogWarning,
          text: "the open of a mail changed nothing: a later login holds the character",
        ),
      ])
    store.MailSent(..)
    | store.MailRefused(..)
    | store.DueMail(..)
    | store.MailRemoved(..) -> Error(Nil)
  }
}

/// The ask that removes the mails.
pub fn delete_request(
  mail_ids mail_ids: List(Int),
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
) -> store.Request {
  store.Mail(request: store.DeleteMail(
    account_id:,
    character_id:,
    session_epoch:,
    mail_ids:,
  ))
}

/// The frames the answer to a removal leads to: a 0x05A7 for each id removed, in the store's
/// order, then result 71 for each asked id the store did not remove (`0x14062ad80`).
pub fn deleted(
  mail_ids mail_ids: List(Int),
  answer answer: store.MailAnswer,
) -> Result(List(Effect), Nil) {
  case answer {
    store.MailRemoved(mail_ids: removed) -> {
      let told =
        list.map(removed, fn(mail_id) {
          Send(frame: Frame(
            message_id: mail_deleted.message_id,
            body: bit_stream.must(MailDeleted(mail_id:), mail_deleted.encode),
          ))
        })
      let missing =
        list.filter(mail_ids, fn(mail_id) { !list.contains(removed, mail_id) })
      Ok(list.append(
        told,
        list.map(missing, fn(mail_id) {
          refused_frame(action: delete_action, mail_id:, refusal: DoesNotExist)
        }),
      ))
    }
    store.MailNotHeld ->
      Ok([
        Log(
          level: LogWarning,
          text: "the delete of a mail changed nothing: a later login holds the character",
        ),
      ])
    store.MailSent(..)
    | store.MailRefused(..)
    | store.DueMail(..)
    | store.MailMarked(..) -> Error(Nil)
  }
}

/// The one inbox frame, new-mail flag set, a mail saved for the player is told in
/// (`opcode.0x5a3`: the client raises its new-mail event for a frame that adds a mail).
pub fn arrived(mail mail: MailEntry) -> List(Effect) {
  [Send(frame: inbox_frame(new_mail: 1, mails: [mail]))]
}

/// The mail of a stored row, as the client's inbox lists it: a character's mail (sender type 0,
/// no text ids, no creature), a gift of currency type 1 and amount 0, no cash on delivery, no days
/// to expiry and no attachment, the sender's realm the server's own. The flags are 0x8 and 0x20,
/// and 0x2 when the mail was opened.
pub fn entry_of(
  stored stored: store.StoredMail,
  own_realm own_realm: Int,
) -> MailEntry {
  MailEntry(
    mail_id: stored.mail_id,
    sender_type: 0,
    text_value: 0,
    subject: stored.subject,
    body: stored.body,
    subject_text_id: 0,
    body_text_id: 0,
    creature_id: 0,
    gift_currency_type: 1,
    gift_amount: 0,
    cash_on_delivery_amount: 0,
    expiry_days: 0,
    flags: case stored.read {
      True -> base_flags + read_flag
      False -> base_flags
    },
    // A sender who is gone (the account's character was deleted) is no identity at all: 0 in
    // both fields, a marked guess, since the client's reader takes any value.
    sender_realm_id: case stored.sender_id {
      Some(_) -> own_realm
      None -> 0
    },
    sender_character_id: case stored.sender_id {
      Some(sender_id) -> sender_id
      None -> 0
    },
    attachments: [],
  )
}

/// The 0x05A3 of `mails`, the new-mail flag `new_mail`.
fn inbox_frame(new_mail new_mail: Int, mails mails: List(MailEntry)) -> Frame {
  Frame(
    message_id: mail_inbox.message_id,
    body: bit_stream.must(MailInbox(new_mail:, mails:), mail_inbox.encode),
  )
}

/// The 0x05A2 of a refusal of the action `action` on the mail `mail_id`.
fn refused_frame(
  action action: Int,
  mail_id mail_id: Int,
  refusal refusal: Refusal,
) -> Effect {
  Send(frame: Frame(
    message_id: mail_result.message_id,
    body: bit_stream.must(
      MailResult(action:, mail_id:, result: result_number(refusal:)),
      mail_result.encode,
    ),
  ))
}
