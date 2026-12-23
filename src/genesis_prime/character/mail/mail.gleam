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
import genesis_prime/character/item/inventory
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/mail_delete.{type MailDelete}
import genesis_prime/data/message/mail_deleted.{MailDeleted}
import genesis_prime/data/message/mail_entry.{type MailEntry, MailEntry}
import genesis_prime/data/message/mail_inbox.{MailInbox}
import genesis_prime/data/message/mail_open.{type MailOpen}
import genesis_prime/data/message/mail_result.{MailResult}
import genesis_prime/data/message/mail_send.{type MailSend}
import genesis_prime/data/message/mail_take_credits.{type MailTakeCredits}
import genesis_prime/data/message/mail_take_item.{type MailTakeItem}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/text_rule
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/unit_facts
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
  InventoryFull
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
    InventoryFull -> inventory.inventory_full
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

/// The mailboxes `player` sees that are within reach and not hostile to them, by unit id.
pub fn mailboxes_in_reach(
  facts facts: unit_facts.Facts,
  player player: interaction_player.Player,
  tables tables: table_store.Tables,
) -> List(Int) {
  todo as "mailboxes_in_reach"
}

/// The credits a send of `items` costs at the delivery speed, the gift left out.
pub fn cost(
  tables tables: table_store.Tables,
  delivery_speed delivery_speed: Int,
  items items: List(store.HeldItem),
) -> Result(Int, String) {
  todo as "cost"
}

/// What the rule does with the client's request.
pub fn plan(
  asked asked: Asked,
  state state: State,
  player player: Player,
  tables tables: table_store.Tables,
  realm_name realm_name: String,
) -> Plan {
  todo as "plan"
}

/// The ask that finds the recipient: the name folded as the store folds it.
pub fn find_request(draft draft: Draft) -> store.Request {
  store.Friendships(
    request: store.FindCharacterByName(folded_name: character_name.fold(
      name: draft.recipient_name,
    )),
  )
}

/// What the rule does with the answer to the find of the recipient.
pub fn found(
  draft draft: Draft,
  player player: Player,
  tables tables: table_store.Tables,
  answer answer: store.FriendshipsAnswer,
) -> Result(Found, Nil) {
  todo as "found"
}

/// The ask that saves the mail, takes its price and gift and moves its items.
pub fn send_request(
  parcel parcel: Parcel,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  credits_held credits_held: Int,
) -> store.Request {
  todo as "send_request"
}

/// What the answer to the save of a send leaves.
pub fn sent(
  parcel parcel: Parcel,
  state state: State,
  player player: Player,
  answer answer: store.MailAnswer,
) -> Result(Moved, Nil) {
  todo as "sent"
}

/// The ask that moves the item or the credits of a take.
pub fn take_request(
  take take: Take,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  credits_held credits_held: Int,
) -> store.Request {
  todo as "take_request"
}

/// What the answer to a take leaves.
pub fn taken(
  take take: Take,
  state state: State,
  player player: Player,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  answer answer: store.MailAnswer,
) -> Result(Moved, Nil) {
  todo as "taken"
}

/// The ask that brings home the mail nobody can receive and lists the mails due.
pub fn listing_request(
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
) -> store.Request {
  todo as "listing_request"
}

/// What the answer to a listing leaves: the mails held and the client's frames.
pub fn listed(
  listing listing: Listing,
  state state: State,
  tables tables: table_store.Tables,
  answer answer: store.MailAnswer,
) -> Result(#(State, List(Effect)), Nil) {
  todo as "listed"
}

/// The mail of a stored row as the client's inbox lists it.
pub fn entry_of(
  tables tables: table_store.Tables,
  stored stored: store.StoredMail,
  own_realm own_realm: Int,
) -> MailEntry {
  todo as "entry_of"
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
    | store.MailItemTaken
    | store.MailCreditsTaken(..)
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

/// What the answer to a removal leaves: the mails held and the client's frames.
pub fn deleted(
  mail_ids mail_ids: List(Int),
  state state: State,
  answer answer: store.MailAnswer,
) -> Result(#(State, List(Effect)), Nil) {
  todo as "deleted"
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
