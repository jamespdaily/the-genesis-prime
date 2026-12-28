//// The player's mail, with credits and items: the client's send (0x0168), open (0x0122), delete
//// (0x011E), take of an item (0x0126), take of the credits (0x0127), payment of a cash on
//// delivery (0x0123), return (0x0124) and take of everything (0x0125) are checked, then the store
//// is asked, and its answers become the client's frames. A pure rule: the character's rule asks
//// the store, ends every item change in its `items_left` and carries the effects out.
////
//// ```
//// play begins, a tell MailWaiting or the mail timer ─▶ SettleMail (the ids held) ─▶ listed
////    ─▶ 0x05A7 of each mail gone, 0x05A3 of each new one, the timer set for the next moment
//// 0x0168 ─▶ plan ─▶ Settled(effects)          a refusal, no ask
////                └▶ Find(draft) ─ the name ─▶ found ─▶ Refused(effects)
////                                                   └▶ Deliver(parcel) ─ SendMail ─▶ sent
////                                    ─▶ 0x0919, a 0x0148 for each item, MailWaiting to the recipient
//// 0x0126 ─▶ plan ─▶ Taking(ItemTake)    ─ TakeMailItem    ─▶ taken ─▶ 0x0111, then 0x05A8
//// 0x0127 ─▶ plan ─▶ Taking(CreditsTake) ─ TakeMailCredits ─▶ taken ─▶ 0x0919, then 0x05A2
//// 0x0125 ─▶ plan ─▶ Taking(Everything)  ─ TakeAllMail     ─▶ taken ─▶ the frames of each take
//// 0x0123 ─▶ plan ─▶ Taking(CodPayment)  ─ PayMail         ─▶ taken ─▶ 0x0919, 0x05A2, MailWaiting
//// 0x0124 ─▶ plan ─▶ Taking(Return)      ─ ReturnMail      ─▶ taken ─▶ 0x05A7, MailWaiting
//// 0x0122 ─▶ plan ─▶ MarkRead    ─ MarkMailRead    ─▶ no frame
//// 0x011E ─▶ plan ─▶ Remove      ─ DeleteMail      ─▶ 0x05A7; a mail that holds goods is refused here
//// ```
////
//// - **One owner at every moment.** An item or a credit is in the sender's rows, in the mail or in
////   the receiver's rows, and each move is one transaction of the store. Nothing here is told to
////   the client, or taken into the state, before the store's answer.
//// - **An answer that never comes** (the store away, late or ended) ends the connection with reason
////   8 and nothing is asked again: the write may have committed, and the next login reads the truth
////   (genesis_prime/character/character_ask `Lost`). A listing after the entry's is the exception:
////   it is warned of and the mail timer asks again (`unlisted`).
//// - **A lost MailWaiting loses no goods**: the recipient's next listing shows the mail.
//// - **The mails held** are the ones the client was listed, with their goods in the client's order:
////   a position the client names is the item there after the takes before it
////   (`opcode.0x5a8`). They change only by an answer of the store.
//// - **Time passes in the store**: whether a mail is due or has run out is read from the
////   database's clock. The one mail timer only asks again, so a timer that is late, early or lost
////   moves no goods. An expired mail is ended by the settle of either of its two characters.
//// - **Every mail message comes through the unit**, so a delete never passes the take sent before it
////   and each is judged against the mailboxes the player sees.

import genesis_prime/character/character_name
import genesis_prime/character/chat/chat
import genesis_prime/character/interaction
import genesis_prime/character/item/currency
import genesis_prime/character/item/giving
import genesis_prime/character/item/inventory
import genesis_prime/character/vendor/item_price
import genesis_prime/data/gap
import genesis_prime/data/kind/creation_type
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/mail_attachment.{
  type MailAttachment, MailAttachment,
}
import genesis_prime/data/message/mail_delete.{type MailDelete}
import genesis_prime/data/message/mail_deleted.{MailDeleted}
import genesis_prime/data/message/mail_entry.{type MailEntry, MailEntry}
import genesis_prime/data/message/mail_inbox.{MailInbox}
import genesis_prime/data/message/mail_item_result.{MailItemResult}
import genesis_prime/data/message/mail_open.{type MailOpen}
import genesis_prime/data/message/mail_pay_cod.{type MailPayCod}
import genesis_prime/data/message/mail_result.{MailResult}
import genesis_prime/data/message/mail_return.{type MailReturn}
import genesis_prime/data/message/mail_send.{type MailSend}
import genesis_prime/data/message/mail_take_all.{type MailTakeAll}
import genesis_prime/data/message/mail_take_credits.{type MailTakeCredits}
import genesis_prime/data/message/mail_take_item.{type MailTakeItem}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{type Creature2Id, GameFormulaId, Item2Id}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/text_rule
import genesis_prime/platform/market/auction
import genesis_prime/platform/market/order_book
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogInfo, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/item/sent_words
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/unit_facts
import gleam/bit_array
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string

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

/// The action number the 0x05A2 of a take of the credits carries: a marked guess, as the client
/// treats 2 and 3 alike (`opcode.0x5a2`).
const take_credits_action = 2

/// The GameFormula row of the price of a send with no item, at every speed (`0x1403e0370`):
/// `dataint0` is the credits.
const send_cost_formula = 860

/// The action number the 0x05A2 of a payment carries: bezgelor's value, a lead, as the client
/// treats 2 and 3 alike (`opcode.0x5a2`).
const pay_action = 3

/// The action number the 0x05A2 of a refused return carries: a marked guess, as the client shows
/// any result that is not 0 whatever the action.
const return_action = 4

/// The GameFormula rows of the price of a send with items, by delivery speed 0, 1 and 2
/// (`0x1403e0370`): `dataint0` for the mail, `dataint01` for each item, `datafloat01` of each
/// item's sell price (`0x1403e0630`) and `datafloat0` for the days it is on its way.
const instant_cost_formula = 861

const hour_cost_formula = 862

const day_cost_formula = 863

/// The GameFormula row whose `datafloat0` is how far a mailbox is in reach (`GameFormula.237`).
const mailbox_range_formula = 237

/// The days a mail lasts: a server choice.
const expire_after_days = 30

const seconds_in_a_day = 86_400.0

const ms_in_a_day = 86_400_000.0

/// The soonest the mail timer fires: a server choice, so a difference between the server's and
/// the database's clock makes no tight loop.
const soonest_wake_ms = 1000

/// The latest the mail timer fires, also when no next moment is known: a server choice, which
/// finds a mail whose tell was lost or that the other character's settle brought home.
const latest_wake_ms = 60_000

/// The client's texts of the mail that brings a cash on delivery payment to its seller
/// (LocalizedText 175766 the subject, 175768 the body).
const payment_subject_text_id = 175_766

const payment_body_text_id = 175_768

/// `MailSystemLib.EmailType`: a letter of the commodity exchange.
const exchange_sender_type = 4

/// The creature a letter of the exchange shows as its sender: a commodity broker. A guess of the
/// server's.
const exchange_sender_creature = 25_209

/// `MailSystemLib.EmailType`: a letter of the auction house.
const auction_sender_type = 5

/// The creature a letter of the auction house shows as its sender: an auctioneer. A guess of the
/// server's.
const auction_sender_creature = 40_537

/// `MailSystemLib.EmailType`: a letter a creature sends.
const creature_sender_type = 1

/// The creature the letter of a disbanded guild's bank shows as its sender: Creature2 34619 is
/// described as the "sender of mail with bank items after disband". Its name is a text the
/// client does not have (LocalizedText 309641), so the letter's sender is blank.
const guild_bank_sender_creature = 34_619

/// The client's two texts for that letter. It has them twice, one word apart (396541 and 396542
/// are the others), and names neither pair, nor the sender type, nor a text value of 0: a guess.
const guild_bank_subject_text_id = 309_651

const guild_bank_body_text_id = 309_653

/// The most mails that have not run out a character holds, the ones not yet due among them:
/// bezgelor's value.
const inbox_cap = 200

/// The most mails one 0x05A3 holds: a marked guess. The client's reader sets no count of its own
/// (`0x1406b33f0.inbox_fields`); the limit is that of the whole frame, `frame.size_limit` (the
/// client's `MessageSizeLimit`, 0x140335ec0). A full mail with ten attachments is about 2 KB, so
/// 20 mails are about 40 KB and a frame holds about 60.
const mails_to_a_frame = 20

/// The most UTF-16 units a subject holds (`0x1403e0b60.rule_8`).
const subject_units = 49

/// The most UTF-16 units a body holds (`0x1403e0b60.rule_9`).
const body_units = 499

/// The constraint the store names when the recipient is gone (`store.MailRefused`).
const recipient_gone = "character_mail_recipient_exists"

/// The flags of 0x05A3 (`opcode.0x5a3.flags`).
const read_flag = 0x2

const not_returnable_flag = 0x8

const no_expiry_flag = 0x20

/// What the mail leaves of the client's rules.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Mail expiry",
      missing: "nothing fires the expiry of a mail while both its characters are away: it is ended at the next settle of either, so its goods reach a sender who is away at the next login",
    ),
    gap.Entry(
      area: "Mail inbox",
      missing: "the sort of the list the client shows: the server lists every due mail in the order of its id, in frames of 20 mails (a marked guess; a frame's limit is the client's 131070 bytes, `frame.size_limit`), and the client sorts what it receives",
    ),
    gap.Entry(
      area: "Mail recipients",
      missing: "the recipient's ignore list, the squelch, and the level result; two rules are marked guesses, since the client's code holds none: items and credits to a character of the other faction are refused (result 158) while a mail of text passes, and a recipient of another realm is result 53",
    ),
    gap.Entry(
      area: "Mail items with a time limit",
      missing: "the send of an item with a time limit: the server refuses it (result 158), so no mail holds one",
    ),
  ]
}

/// What the tables must hold at load for the mail: the GameFormula rows of the price of a send and
/// of the reach of a mailbox.
pub fn requirements() -> List(table_store.Requirement) {
  list.append(
    list.map(
      [
        send_cost_formula,
        instant_cost_formula,
        hour_cost_formula,
        day_cost_formula,
      ],
      fn(id) {
        formula_requirement.row_present(
          from_table: "the server's mail send cost",
          id:,
        )
      },
    ),
    [
      formula_requirement.row_present(
        from_table: "the server's mailbox range",
        id: mailbox_range_formula,
      ),
    ],
  )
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
  Held(
    mail_id: Int,
    gift_credits: Int,
    cod_credits: Int,
    returnable: Bool,
    items: List(store.MailedItem),
  )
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
  /// The client's 0x0123: pay the cash on delivery of a mail.
  Pays(message: MailPayCod)
  /// The client's 0x0124: return a mail to its sender.
  Returns(message: MailReturn)
  /// The client's 0x0125: take everything from the mails named.
  TakesAll(message: MailTakeAll)
}

/// What the rule reads of the player for one request.
pub type Player {
  Player(
    character_id: store.CharacterId,
    account_id: store.AccountId,
    /// The Faction2 id of the player.
    faction_id: Int,
    items: List(store.HeldItem),
    /// The guids of the stacks offered in an open trade, which no mail takes.
    offered: Set(Int),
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
    cod_credits: Int,
    items: List(store.HeldItem),
  )
}

/// A send the store is asked for: the draft, whom it is for, what it costs and how long it is on
/// its way.
pub type Parcel {
  Parcel(
    draft: Draft,
    recipient: store.CharacterId,
    cost: Int,
    delay_seconds: Int,
  )
}

/// An item a take of several mails moves, into the free bag slot `bag_index`.
pub type Slotted {
  Slotted(mail_id: Int, item: store.MailedItem, bag_index: Int)
}

/// A take the store is asked for.
pub type Take {
  /// The item at `position` of the mail, into the free bag slot `bag_index`.
  ItemTake(mail_id: Int, position: Int, item: store.MailedItem, bag_index: Int)
  /// All the credits of the mail.
  CreditsTake(mail_id: Int, gift_credits: Int)
  /// The cash on delivery of the mail, paid.
  CodPayment(mail_id: Int, cod_credits: Int)
  /// The mail, back to its sender.
  Return(mail_id: Int)
  /// Everything that fits of several mails; `refused` is told with what was taken.
  Everything(
    items: List(Slotted),
    gifts: List(store.MailGift),
    refused: List(Effect),
  )
}

/// Why the mail is listed: it says whether the 0x05A3 raises the client's new-mail event and which
/// of the mails it carries.
pub type Listing {
  /// The play begins: every due mail is told, since the client ignores one it holds.
  PlayBegins(own_realm: Int)
  /// A mail was saved for the player, or the mail timer fired: only what the client lacks is
  /// told, as new.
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
  /// A move of the mail timer.
  Timer(move: deadline_timer.DeadlineTimer)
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

/// A request's plan, or what makes it once the player is read: an open and a delete read nothing
/// of the player.
pub type Judged {
  Planned(plan: Plan)
  ReadsPlayer(plan: fn(Player) -> Plan)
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

/// The mailboxes `player` sees that are within reach and not hostile to them, by unit id: a
/// static object of creation type 12 (`0x1406b4cf0`), measured edge to edge (`0x14062b670`).
pub fn mailboxes_in_reach(
  facts facts: unit_facts.Facts,
  player player: interaction_player.Player,
  tables tables: table_store.Tables,
) -> List(Int) {
  let range = case
    game_formula.get(tables:, id: GameFormulaId(mailbox_range_formula))
  {
    Ok(row) -> row.datafloat0
    Error(Nil) ->
      panic as "requirements() fails the load without the mailbox range"
  }
  dict.to_list(facts.units)
  |> list.filter_map(fn(unit) {
    let #(unit_id, fact) = unit
    case fact {
      unit_facts.Object(talkable:) ->
        case
          is_mailbox(tables:, creature_id: talkable.creature_id)
          && !interaction_player.hostile_to(
            player:,
            hostile_to: talkable.hostile_to,
          )
          && interaction.within(
            player:,
            tables:,
            place: talkable.place,
            unit_radius: talkable.hit_radius,
            range:,
          )
        {
          True -> Ok(unit_id)
          False -> Error(Nil)
        }
      unit_facts.Creature(..) | unit_facts.AnotherPlayer(..) -> Error(Nil)
    }
  })
}

fn is_mailbox(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> Bool {
  case creature2.get(tables:, id: creature_id) {
    Ok(row) ->
      creation_type.kind_of(row.creation_type_enum) == creation_type.Mailbox
    Error(Nil) -> False
  }
}

/// The credits a send of `items` costs at the delivery speed, the gift left out
/// (`0x1403e0630`): the row's price, and for each item its price and its share of each of the
/// item's sell amounts in credits, cut to a whole number. A stack counts as one item. The error
/// is a row the price needs and the tables lack.
pub fn cost(
  tables tables: table_store.Tables,
  delivery_speed delivery_speed: Int,
  items items: List(store.HeldItem),
) -> Result(Int, item_price.PriceError) {
  use row <- result.try(send_row(tables:, delivery_speed:, items:))
  use prices <- result.map(
    list.try_map(items, fn(item) { item_cost(tables:, row:, item:) }),
  )
  list.fold(prices, row.dataint0, int.add)
}

/// The seconds a send of `items` at the delivery speed is on its way: its row's `datafloat0`
/// days, which row 860, of a send with no item, leaves 0.
fn delay_seconds(
  tables tables: table_store.Tables,
  delivery_speed delivery_speed: Int,
  items items: List(store.HeldItem),
) -> Result(Int, item_price.PriceError) {
  use row <- result.map(send_row(tables:, delivery_speed:, items:))
  float.round(row.datafloat0 *. seconds_in_a_day)
}

/// The GameFormula row of a send of `items` at the delivery speed (`0x1403e0370`).
fn send_row(
  tables tables: table_store.Tables,
  delivery_speed delivery_speed: Int,
  items items: List(store.HeldItem),
) -> Result(game_formula.GameFormula, item_price.PriceError) {
  let row_id = case items, delivery_speed {
    [], _ -> send_cost_formula
    _, 1 -> hour_cost_formula
    _, 2 -> day_cost_formula
    _, _ -> instant_cost_formula
  }
  game_formula.get(tables:, id: GameFormulaId(row_id))
  |> result.replace_error(item_price.MissingRow(
    table: "GameFormula",
    id: row_id,
  ))
}

/// What one item adds to the price of its mail. An item that cannot be sold has no sell price
/// (`0x14040d160.sell_cleared`).
fn item_cost(
  tables tables: table_store.Tables,
  row row: game_formula.GameFormula,
  item item: store.HeldItem,
) -> Result(Int, item_price.PriceError) {
  use <- bool.guard(row.datafloat01 == 0.0, Ok(row.dataint01))
  let Item2Id(number) = item.item2_id
  use sellable <- result.try(
    item_property.sellable(tables:, item2_id: number)
    |> result.replace_error(item_price.MissingRow(table: "Item2", id: number)),
  )
  use <- bool.guard(!sellable, Ok(row.dataint01))
  use #(first, second) <- result.map(item_price.sell_amounts(
    tables:,
    item2_id: item.item2_id,
    crafted: item.words.crafted,
  ))
  [first, second]
  |> list.filter(item_price.is_credit_price)
  |> list.fold(row.dataint01, fn(total, price) {
    total + item_price.shown(base: price.amount, multiplier: row.datafloat01)
  })
}

/// What the rule does with the client's request.
pub fn plan(
  asked asked: Asked,
  state state: State,
  tables tables: table_store.Tables,
  realm_name realm_name: String,
) -> Judged {
  case asked {
    Sends(message:) ->
      ReadsPlayer(plan_send(message:, player: _, tables:, realm_name:))
    Opens(message:) ->
      case message.mail_ids {
        [] -> Planned(Settled(effects: []))
        mail_ids -> Planned(MarkRead(mail_ids:))
      }
    Deletes(message:) ->
      Planned(plan_delete(mail_ids: message.mail_ids, state:))
    TakesItem(message:) ->
      ReadsPlayer(plan_take_item(message:, state:, player: _))
    TakesCredits(message:) ->
      ReadsPlayer(plan_take_credits(message:, state:, player: _, tables:))
    Pays(message:) -> ReadsPlayer(plan_pay(message:, state:, player: _))
    Returns(message:) -> Planned(plan_return(mail_id: message.mail_id, state:))
    TakesAll(message:) ->
      ReadsPlayer(plan_take_all(message:, state:, player: _, tables:))
  }
}

fn plan_send(
  message message: MailSend,
  player player: Player,
  tables tables: table_store.Tables,
  realm_name realm_name: String,
) -> Plan {
  case checked_draft(message:, player:, tables:, realm_name:) {
    Ok(draft) -> Find(draft:)
    Error(refusal) -> Settled(effects: [send_refused(refusal:)])
  }
}

/// The draft of a send the client's own checks would have made, or why it is refused: what is
/// known before the recipient is. Goods are sent within reach of a mailbox: items at the one the
/// message names, credits alone (unit 0) at any.
fn checked_draft(
  message message: MailSend,
  player player: Player,
  tables tables: table_store.Tables,
  realm_name realm_name: String,
) -> Result(Draft, Refusal) {
  use <- bool.guard(
    when: !character_name.follows_rule_0(name: message.recipient_name),
    return: Error(CannotFindPlayer),
  )
  // The client has no rule on the realm of a recipient: this realm's name and an empty name are
  // the server's, any other is a realm the server does not reach (a marked guess).
  use <- bool.guard(
    when: !chat.is_this_realm(
      named: message.recipient_realm_name,
      own: realm_name,
    ),
    return: Error(CannotFindPlayer),
  )
  use <- bool.guard(
    when: message.delivery_speed > 2,
    return: Error(InvalidDeliverySpeed),
  )
  use items <- result.try(named_items(
    guids: item_guids(message.item_ids),
    held: player.items,
    offered: player.offered,
  ))
  use <- bool.guard(
    when: message.cash_on_delivery_amount > 0 && message.gift_amount > 0,
    return: Error(CanNotHaveCoDAndGift),
  )
  use <- bool.guard(
    when: message.cash_on_delivery_amount > 0 && items == [],
    return: Error(NoAttachment),
  )
  // More than a character can hold, nobody could pay.
  use <- bool.guard(
    when: passes_cap(tables:, credits: message.cash_on_delivery_amount),
    return: Error(FailedToCreate),
  )
  let in_reach = case items, message.gift_amount {
    [], 0 -> True
    [], _ -> player.mailboxes != []
    _, _ -> list.contains(player.mailboxes, message.mailbox_unit_id)
  }
  use <- bool.guard(when: !in_reach, return: Error(MailBoxOutOfRange))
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
    return: Error(InvalidText),
  )
  Ok(Draft(
    recipient_name: message.recipient_name,
    subject: message.subject,
    body: message.body,
    delivery_speed: message.delivery_speed,
    gift_credits: message.gift_amount,
    cod_credits: message.cash_on_delivery_amount,
    items:,
  ))
}

/// The item ids of the client's send that are not 0, in its order: ten 64-bit ids, the unused
/// ones 0 (`opcode.0x168`).
fn item_guids(item_ids item_ids: BitArray) -> List(Int) {
  case item_ids {
    <<0:size(64), rest:bytes>> -> item_guids(rest)
    <<guid:size(64)-little, rest:bytes>> -> [guid, ..item_guids(rest)]
    _ -> []
  }
}

/// The bag items the send names, as they are held. An item named twice or not in the bags is
/// refused, and so are one with a time limit and one offered in an open trade.
fn named_items(
  guids guids: List(Int),
  held held: List(store.HeldItem),
  offered offered: Set(Int),
) -> Result(List(store.HeldItem), Refusal) {
  use <- bool.guard(
    when: list.unique(guids) != guids,
    return: Error(InvalidInventorySlot),
  )
  use <- bool.guard(
    when: list.any(guids, set.contains(offered, _)),
    return: Error(Busy),
  )
  list.try_map(guids, fn(guid) {
    let found =
      list.find(held, fn(item) {
        item.item_guid == guid && item.location == inventory.in_bags
      })
    case found {
      Error(Nil) -> Error(InvalidInventorySlot)
      Ok(item) ->
        case item.words.expires_at_unix_ms {
          Some(_) -> Error(CannotSendAttachments)
          None -> Ok(item)
        }
    }
  })
}

/// A delete of mails that all hold goods is refused here; any other is asked, and the store keeps
/// the mails that hold goods.
fn plan_delete(mail_ids mail_ids: List(Int), state state: State) -> Plan {
  use <- bool.guard(when: mail_ids == [], return: Settled(effects: []))
  case list.all(mail_ids, holds_goods(state:, mail_id: _)) {
    True -> Settled(effects: list.map(mail_ids, kept_frame(state:, mail_id: _)))
    False -> Remove(mail_ids:)
  }
}

/// The 0x05A2 of a mail a delete keeps: result 70 when it holds goods and 71 otherwise.
fn kept_frame(state state: State, mail_id mail_id: Int) -> Effect {
  let refusal = case holds_goods(state:, mail_id:) {
    True -> CannotDelete
    False -> DoesNotExist
  }
  refused_frame(action: delete_action, mail_id:, refusal:)
}

fn held_mail(state state: State, mail_id mail_id: Int) -> Result(Held, Nil) {
  case state {
    NotListed -> Error(Nil)
    Listed(mails:, ..) -> list.find(mails, fn(mail) { mail.mail_id == mail_id })
  }
}

fn holds_goods(state state: State, mail_id mail_id: Int) -> Bool {
  case held_mail(state:, mail_id:) {
    Ok(mail) -> mail.gift_credits > 0 || mail.items != []
    Error(Nil) -> False
  }
}

/// The mail a take names and the mailbox it names, checked in that order.
fn taken_from(
  state state: State,
  player player: Player,
  mail_id mail_id: Int,
  mailbox_unit_id mailbox_unit_id: Int,
) -> Result(Held, Refusal) {
  use mail <- result.try(
    held_mail(state:, mail_id:) |> result.replace_error(DoesNotExist),
  )
  case list.contains(player.mailboxes, mailbox_unit_id) {
    True -> Ok(mail)
    False -> Error(MailBoxOutOfRange)
  }
}

fn plan_take_item(
  message message: MailTakeItem,
  state state: State,
  player player: Player,
) -> Plan {
  let mail_id = message.mail_id
  let position = message.position
  let checked = {
    use mail <- result.try(taken_from(
      state:,
      player:,
      mail_id:,
      mailbox_unit_id: message.mailbox_unit_id,
    ))
    use <- bool.guard(
      when: mail.cod_credits > 0,
      return: Error(InsufficientFunds),
    )
    use item <- result.try(
      list.drop(mail.items, position)
      |> list.first
      |> result.replace_error(NoAttachment),
    )
    use bag_index <- result.map(
      free_slot(player:, item:) |> result.replace_error(InventoryFull),
    )
    ItemTake(mail_id:, position:, item:, bag_index:)
  }
  case checked {
    Ok(take) -> Taking(take:)
    Error(refusal) ->
      Settled(effects: [item_result(mail_id:, position:, result: Some(refusal))])
  }
}

/// The empty bag slot the whole stack of `item` goes to: no held stack grows, so the item keeps
/// its guid.
fn free_slot(
  player player: Player,
  item item: store.MailedItem,
) -> Result(Int, Nil) {
  let placed =
    inventory.placed(
      items: player.items,
      item2_id: item.item2_id,
      size: player.bag_size,
      limit: item.stack_count,
      wanted: item.stack_count,
      words: item.words,
      // Read only for a stack that joins another.
      now_unix_ms: 0,
      joins: False,
    )
  case placed {
    Ok(#(_, [stack])) -> Ok(stack.bag_index)
    Ok(_) | Error(Nil) -> Error(Nil)
  }
}

fn plan_take_credits(
  message message: MailTakeCredits,
  state state: State,
  player player: Player,
  tables tables: table_store.Tables,
) -> Plan {
  let mail_id = message.mail_id
  let checked = {
    use mail <- result.try(taken_from(
      state:,
      player:,
      mail_id:,
      mailbox_unit_id: message.mailbox_unit_id,
    ))
    use <- bool.guard(
      when: mail.cod_credits > 0,
      return: Error(InsufficientFunds),
    )
    use <- bool.guard(when: mail.gift_credits == 0, return: Error(NoAttachment))
    use <- bool.guard(
      when: passes_cap(tables:, credits: player.credits + mail.gift_credits),
      return: Error(CannotTransferItem),
    )
    Ok(CreditsTake(mail_id:, gift_credits: mail.gift_credits))
  }
  take_or_refusal(checked:, action: take_credits_action, mail_id:)
}

/// The take the checks leave, or the 0x05A2 of the action `action` that refuses it.
fn take_or_refusal(
  checked checked: Result(Take, Refusal),
  action action: Int,
  mail_id mail_id: Int,
) -> Plan {
  case checked {
    Ok(take) -> Taking(take:)
    Error(refusal) ->
      Settled(effects: [refused_frame(action:, mail_id:, refusal:)])
  }
}

/// Whether a character cannot hold that many credits.
fn passes_cap(tables tables: table_store.Tables, credits credits: Int) -> Bool {
  credits > currency.credits_cap(tables:)
}

/// A payment of a cash on delivery: the client checks nothing of it (`opcode.0x123`).
fn plan_pay(
  message message: MailPayCod,
  state state: State,
  player player: Player,
) -> Plan {
  let mail_id = message.mail_id
  let checked = {
    use mail <- result.try(taken_from(
      state:,
      player:,
      mail_id:,
      mailbox_unit_id: message.mailbox_unit_id,
    ))
    use <- bool.guard(when: mail.cod_credits == 0, return: Error(NoAttachment))
    use <- bool.guard(
      when: player.credits < mail.cod_credits,
      return: Error(InsufficientFunds),
    )
    Ok(CodPayment(mail_id:, cod_credits: mail.cod_credits))
  }
  take_or_refusal(checked:, action: pay_action, mail_id:)
}

/// A return, which needs no mailbox: a mail taken from, paid, returned or from nobody is not
/// returnable (`0x1407806d0`, `opcode.0x5a2`).
fn plan_return(mail_id mail_id: Int, state state: State) -> Plan {
  let checked = case held_mail(state:, mail_id:) {
    Error(Nil) -> Error(DoesNotExist)
    Ok(Held(returnable: False, ..)) -> Error(CannotReturn)
    Ok(_) -> Ok(Return(mail_id:))
  }
  take_or_refusal(checked:, action: return_action, mail_id:)
}

/// What a take of everything has gathered so far, the newest of each list first: `bags` are the
/// items held once it is made.
type Gathered {
  Gathered(
    items: List(Slotted),
    bags: List(store.HeldItem),
    gifts: List(store.MailGift),
    credits: Int,
    full: Bool,
    refused: List(Effect),
  )
}

/// A take of everything from the mails named: each mail held that asks for no payment gives its
/// items while a bag slot is free and its credits while the character can hold them. Ids not held
/// are passed over, as the client drops them (`opcode.0x125`).
fn plan_take_all(
  message message: MailTakeAll,
  state state: State,
  player player: Player,
  tables tables: table_store.Tables,
) -> Plan {
  case message.mail_ids {
    [] -> Settled(effects: [])
    [first, ..] as mail_ids -> {
      use <- bool.guard(
        when: !list.contains(player.mailboxes, message.mailbox_unit_id),
        return: Settled(effects: [
          refused_frame(
            action: take_credits_action,
            mail_id: first,
            refusal: MailBoxOutOfRange,
          ),
        ]),
      )
      let gathered =
        list.unique(mail_ids)
        |> list.filter_map(held_mail(state:, mail_id: _))
        |> list.filter(fn(mail) { mail.cod_credits == 0 })
        |> list.fold(
          Gathered(
            items: [],
            bags: player.items,
            gifts: [],
            credits: player.credits,
            full: False,
            refused: [],
          ),
          fn(gathered, mail) {
            list.fold(mail.items, gathered, fn(gathered, item) {
              gather_item(gathered:, player:, mail_id: mail.mail_id, item:)
            })
            |> gather_gift(tables:, mail:)
          },
        )
      let refused = list.reverse(gathered.refused)
      case gathered.items, gathered.gifts {
        [], [] -> Settled(effects: refused)
        items, gifts ->
          Taking(take: Everything(
            items: list.reverse(items),
            gifts: list.reverse(gifts),
            refused:,
          ))
      }
    }
  }
}

/// The item into a free bag slot. The first that finds none is told at position 0, where it is
/// once those before it are gone, and no later item is tried.
fn gather_item(
  gathered gathered: Gathered,
  player player: Player,
  mail_id mail_id: Int,
  item item: store.MailedItem,
) -> Gathered {
  use <- bool.guard(when: gathered.full, return: gathered)
  case free_slot(player: Player(..player, items: gathered.bags), item:) {
    Ok(bag_index) ->
      Gathered(
        ..gathered,
        items: [Slotted(mail_id:, item:, bag_index:), ..gathered.items],
        bags: [bag_item(item:, bag_index:), ..gathered.bags],
      )
    Error(Nil) ->
      Gathered(..gathered, full: True, refused: [
        item_result(mail_id:, position: 0, result: Some(InventoryFull)),
        ..gathered.refused
      ])
  }
}

fn gather_gift(
  gathered gathered: Gathered,
  tables tables: table_store.Tables,
  mail mail: Held,
) -> Gathered {
  use <- bool.guard(when: mail.gift_credits == 0, return: gathered)
  let credits = gathered.credits + mail.gift_credits
  case passes_cap(tables:, credits:) {
    True ->
      Gathered(..gathered, refused: [
        refused_frame(
          action: take_credits_action,
          mail_id: mail.mail_id,
          refusal: CannotTransferItem,
        ),
        ..gathered.refused
      ])
    False ->
      Gathered(..gathered, credits:, gifts: [
        store.MailGift(mail_id: mail.mail_id, gift_credits: mail.gift_credits),
        ..gathered.gifts
      ])
  }
}

/// An item of a mail as it is held in the bag slot it is taken into.
fn bag_item(
  item item: store.MailedItem,
  bag_index bag_index: Int,
) -> store.HeldItem {
  store.HeldItem(
    item_guid: item.item_guid,
    item2_id: item.item2_id,
    location: inventory.in_bags,
    bag_index:,
    stack_count: item.stack_count,
    words: item.words,
  )
}

/// The ask that finds the recipient: the name folded as the store folds it.
pub fn find_request(draft draft: Draft) -> store.Request {
  store.Friendships(
    request: store.FindCharacterByName(folded_name: character_name.fold(
      name: draft.recipient_name,
    )),
  )
}

/// What the rule does with the answer to the find of the recipient: a name no character has is
/// result 53, the sender's own character 120, items or credits to a character of the other faction
/// 158, an item that may not be given to that character 158 (bound to the account, it goes to a
/// character of the sender's own) and too few credits for the price and the gift 67, in that
/// order.
pub fn found(
  draft draft: Draft,
  player player: Player,
  tables tables: table_store.Tables,
  answer answer: store.FriendshipsAnswer,
) -> Result(Found, Nil) {
  let refuse = fn(refusal) { Ok(Refused(effects: [send_refused(refusal:)])) }
  case answer {
    store.CharacterNotFound -> refuse(CannotFindPlayer)
    store.CharacterFound(character_id:, account_id:, faction_id:, ..) -> {
      use <- bool.lazy_guard(
        when: character_id == player.character_id,
        return: fn() { refuse(CannotMailSelf) },
      )
      // A mail of text passes between factions (listed in `gaps`).
      let carries_goods = draft.items != [] || draft.gift_credits > 0
      use <- bool.lazy_guard(
        when: carries_goods
          && !giving.goods_may_pass(
          from_faction_id: player.faction_id,
          to_faction_id: faction_id,
        ),
        return: fn() { refuse(CannotSendAttachments) },
      )
      let given =
        list.all(draft.items, fn(item) {
          giving.may_give(
            tables:,
            allowed: player.allowed,
            item2_id: item.item2_id,
            item_flags: item.words.item_flags,
            worn_bag: False,
            same_account: account_id == player.account_id,
          )
          == Ok(True)
        })
      use <- bool.lazy_guard(when: !given, return: fn() {
        refuse(CannotSendAttachments)
      })
      let priced = {
        use cost <- result.try(cost(
          tables:,
          delivery_speed: draft.delivery_speed,
          items: draft.items,
        ))
        use delay_seconds <- result.map(delay_seconds(
          tables:,
          delivery_speed: draft.delivery_speed,
          items: draft.items,
        ))
        Parcel(draft:, recipient: character_id, cost:, delay_seconds:)
      }
      case priced {
        Error(error) ->
          Ok(
            Refused(effects: [
              Log(level: LogWarning, text: item_price.describe(error:)),
              send_refused(refusal: FailedToCreate),
            ]),
          )
        Ok(parcel) ->
          case player.credits < parcel.cost + draft.gift_credits {
            True -> refuse(InsufficientFunds)
            False -> Ok(Deliver(parcel:))
          }
      }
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

/// The ask that saves the mail, takes its price and gift and moves its items.
pub fn send_request(
  parcel parcel: Parcel,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  credits_held credits_held: Int,
) -> store.Request {
  store.Mail(request: store.SendMail(
    account_id:,
    character_id:,
    session_epoch:,
    recipient_id: parcel.recipient,
    credits_held:,
    cost: parcel.cost,
    gift_credits: parcel.draft.gift_credits,
    cod_credits: parcel.draft.cod_credits,
    items: parcel.draft.items,
    subject: parcel.draft.subject,
    body: parcel.draft.body,
    deliver_after_seconds: parcel.delay_seconds,
    expire_after_days:,
    inbox_cap:,
  ))
}

/// What the answer to the save of a send leaves. A mail stored takes its items and credits from
/// the sender, tells the client the total (0x0919) and each item gone (0x0148), and tells the
/// recipient's connection, when it is online, through a watch of its name (the whisper's way).
/// A send not held is result 54 and a recipient gone is result 53; no 0x05A2 follows a send
/// stored, as the client closes its window itself.
pub fn sent(
  parcel parcel: Parcel,
  state state: State,
  items items: List(store.HeldItem),
  credits_held credits_held: Int,
  answer answer: store.MailAnswer,
) -> Result(Moved, Nil) {
  let refuse = fn(refusal) {
    let effects = [send_refused(refusal:)]
    Ok(Moved(state:, items:, credits: credits_held, effects:))
  }
  case answer {
    store.MailSent(credits:, ..) -> {
      let gone = list.map(parcel.draft.items, fn(item) { item.item_guid })
      let removals =
        list.map(gone, fn(guid) {
          Send(frame: item_frame.item_removed_frame(
            guid:,
            reason: item_frame.mail,
          ))
        })
      Ok(Moved(
        state:,
        items: list.fold(gone, items, inventory.without),
        credits:,
        effects: list.flatten([
          [credits_frame(total: credits)],
          removals,
          arrival(name: parcel.draft.recipient_name),
        ]),
      ))
    }
    store.MailNotHeld -> refuse(FailedToCreate)
    store.MailRefused(constraint:) if constraint == recipient_gone ->
      refuse(CannotFindPlayer)
    store.MailRefused(..)
    | store.MailItemTaken
    | store.MailCreditsTaken(..)
    | store.MailPaid(..)
    | store.MailReturned(..)
    | store.MailAllTaken(..)
    | store.DueMail(..)
    | store.MailMarked(..)
    | store.MailRemoved(..) -> Error(Nil)
  }
}

/// The notice to a character that may be online that a mail waits.
fn arrival(name name: String) -> List(Effect) {
  arrival_effects(name:, tells: [chat_tell.MailWaiting]) |> list.map(Chat)
}

/// What reaches a character that may be online: a watch of its name, the tells through the watch
/// and the end of the watch, the way a whisper reaches a character. The commodity exchange tells
/// the owners of the orders a post traded with through it.
pub fn arrival_effects(
  name name: String,
  tells tells: List(chat_tell.Tell),
) -> List(chat.Effect) {
  let target = step.CharacterNamed(folded_name: character_name.fold(name:))
  list.flatten([
    [chat.Watch(watch: arrival_watch, target:)],
    list.map(tells, fn(tell) { chat.TellWatched(watch: arrival_watch, tell:) }),
    [chat.Unwatch(watch: arrival_watch)],
  ])
}

/// The ask that moves the item or the credits of a take.
pub fn take_request(
  take take: Take,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  credits_held credits_held: Int,
) -> store.Request {
  store.Mail(request: case take {
    ItemTake(mail_id:, item:, bag_index:, ..) ->
      store.TakeMailItem(
        account_id:,
        character_id:,
        session_epoch:,
        mail_id:,
        item_guid: item.item_guid,
        bag_index:,
      )
    CreditsTake(mail_id:, gift_credits:) ->
      store.TakeMailCredits(
        account_id:,
        character_id:,
        session_epoch:,
        mail_id:,
        gift_credits:,
        credits_held:,
      )
    CodPayment(mail_id:, cod_credits:) ->
      store.PayMail(
        account_id:,
        character_id:,
        session_epoch:,
        mail_id:,
        cod_credits:,
        credits_held:,
      )
    Return(mail_id:) ->
      store.ReturnMail(account_id:, character_id:, session_epoch:, mail_id:)
    Everything(items:, gifts:, ..) ->
      store.TakeAllMail(
        account_id:,
        character_id:,
        session_epoch:,
        items: list.map(items, fn(slotted) {
          store.MailSlot(
            mail_id: slotted.mail_id,
            item_guid: slotted.item.item_guid,
            bag_index: slotted.bag_index,
          )
        }),
        gifts:,
        credits_held:,
      )
  })
}

/// What the answer to a take, a payment or a return leaves: what left the mail and the client
/// told. A take or a payment the store did not make is result 66, a return 119.
pub fn taken(
  take take: Take,
  state state: State,
  items items: List(store.HeldItem),
  credits_held credits_held: Int,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  answer answer: store.MailAnswer,
) -> Result(Moved, Nil) {
  let added = fn(held) {
    Send(frame: item_frame.held_item_frame(
      tables:,
      item: held,
      now_unix_ms:,
      reason: item_frame.mail,
    ))
  }
  let totals = fn(total) {
    currency.total_frames(
      currency_type_id: currency.credits_type,
      before: credits_held,
      total:,
    )
    |> list.map(Send)
  }
  let done = fn(mail_id, action) {
    Send(frame: result_frame(action:, mail_id:, result: 0))
  }
  case answer, take {
    store.MailItemTaken, ItemTake(mail_id:, position:, item:, bag_index:) -> {
      let held = bag_item(item:, bag_index:)
      Ok(
        Moved(
          state: with_mail(state:, mail_id:, changed: fn(mail) {
            Held(
              ..mail,
              items: without_position(mail.items, position),
              returnable: False,
            )
          }),
          items: list.append(items, [held]),
          credits: credits_held,
          effects: [added(held), item_result(mail_id:, position:, result: None)],
        ),
      )
    }
    store.MailCreditsTaken(credits:), CreditsTake(mail_id:, ..) ->
      Ok(Moved(
        state: with_mail(state:, mail_id:, changed: fn(mail) {
          Held(..mail, gift_credits: 0, returnable: False)
        }),
        items:,
        credits:,
        effects: list.append(totals(credits), [
          done(mail_id, take_credits_action),
        ]),
      ))
    store.MailAllTaken(credits:), Everything(items: slots, gifts:, refused:) -> {
      let moved =
        list.map(slots, fn(slot) {
          #(slot.mail_id, bag_item(item: slot.item, bag_index: slot.bag_index))
        })
      // Each item is at position 0 when it goes: those before it went first (`opcode.0x5a8`).
      let item_effects =
        list.flat_map(moved, fn(one) {
          let #(mail_id, held) = one
          [added(held), item_result(mail_id:, position: 0, result: None)]
        })
      let credit_effects =
        list.append(
          totals(credits),
          list.map(gifts, fn(gift) { done(gift.mail_id, take_credits_action) }),
        )
      let after =
        with_mails(
          state:,
          changed: list.map(_, emptied(mail: _, slots:, gifts:)),
        )
      Ok(Moved(
        state: after,
        items: list.append(items, list.map(moved, fn(one) { one.1 })),
        credits:,
        effects: list.flatten([item_effects, credit_effects, refused]),
      ))
    }
    store.MailPaid(credits:, seller_name:), CodPayment(mail_id:, ..) ->
      Ok(Moved(
        state: with_mail(state:, mail_id:, changed: fn(mail) {
          Held(..mail, cod_credits: 0, returnable: False)
        }),
        items:,
        credits:,
        effects: list.flatten([
          totals(credits),
          [done(mail_id, pay_action)],
          option.map(seller_name, arrival) |> option.unwrap([]),
        ]),
      ))
    store.MailReturned(sender_name:), Return(mail_id:) ->
      Ok(
        Moved(
          state: with_mails(state:, changed: without_ids(_, [mail_id])),
          items:,
          credits: credits_held,
          effects: [deleted_frame(mail_id:), ..arrival(name: sender_name)],
        ),
      )
    store.MailNotHeld, _ -> {
      let refused = case take {
        ItemTake(mail_id:, position:, ..) -> [
          item_result(mail_id:, position:, result: Some(NoAttachment)),
        ]
        CreditsTake(mail_id:, ..) -> [
          refused_frame(
            action: take_credits_action,
            mail_id:,
            refusal: NoAttachment,
          ),
        ]
        CodPayment(mail_id:, ..) -> [
          refused_frame(action: pay_action, mail_id:, refusal: NoAttachment),
        ]
        Return(mail_id:) -> [
          refused_frame(action: return_action, mail_id:, refusal: CannotReturn),
        ]
        Everything(items: slots, gifts:, ..) ->
          list.append(
            list.map(slots, fn(slot) { slot.mail_id }),
            list.map(gifts, fn(gift) { gift.mail_id }),
          )
          |> list.take(1)
          |> list.map(refused_frame(
            action: take_credits_action,
            mail_id: _,
            refusal: NoAttachment,
          ))
      }
      Ok(Moved(state:, items:, credits: credits_held, effects: refused))
    }
    store.MailSent(..), _
    | store.MailItemTaken, _
    | store.MailCreditsTaken(..), _
    | store.MailPaid(..), _
    | store.MailReturned(..), _
    | store.MailAllTaken(..), _
    | store.MailRefused(..), _
    | store.DueMail(..), _
    | store.MailMarked(..), _
    | store.MailRemoved(..), _
    -> Error(Nil)
  }
}

/// The mail less what a take of everything moved out of it: its first items, and its credits.
fn emptied(
  mail mail: Held,
  slots slots: List(Slotted),
  gifts gifts: List(store.MailGift),
) -> Held {
  let gone = list.count(slots, fn(slot) { slot.mail_id == mail.mail_id })
  let credited = list.any(gifts, fn(gift) { gift.mail_id == mail.mail_id })
  use <- bool.guard(when: gone == 0 && !credited, return: mail)
  Held(
    ..mail,
    items: list.drop(mail.items, gone),
    gift_credits: case credited {
      True -> 0
      False -> mail.gift_credits
    },
    returnable: False,
  )
}

/// `items` less the one at `position`: the later ones move down, as the client's list does
/// (`opcode.0x5a8`).
fn without_position(items: List(a), position: Int) -> List(a) {
  let #(before, after) = list.split(items, position)
  list.append(before, list.drop(after, 1))
}

/// The mails but the ones of `ids`.
fn without_ids(mails: List(Held), ids: List(Int)) -> List(Held) {
  list.filter(mails, fn(mail) { !list.contains(ids, mail.mail_id) })
}

/// The state with the mail `mail_id` it holds changed.
fn with_mail(
  state state: State,
  mail_id mail_id: Int,
  changed changed: fn(Held) -> Held,
) -> State {
  use mails <- with_mails(state:)
  use mail <- list.map(mails)
  case mail.mail_id == mail_id {
    True -> changed(mail)
    False -> mail
  }
}

/// The state with the mails it holds changed; before a listing it holds none.
fn with_mails(
  state state: State,
  changed changed: fn(List(Held)) -> List(Held),
) -> State {
  case state {
    NotListed -> NotListed
    Listed(mails:, ..) as listed -> Listed(..listed, mails: changed(mails))
  }
}

/// The ask that puts the character's mail in order and reads what the client lacks of its due
/// mail: all of it as play begins, and otherwise what the held mails do not name.
pub fn listing_request(
  listing listing: Listing,
  state state: State,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
) -> store.Request {
  let held = case listing, state {
    MailCame, Listed(mails:, ..) -> list.map(mails, fn(mail) { mail.mail_id })
    MailCame, NotListed | PlayBegins(..), _ -> []
  }
  store.Mail(request: store.SettleMail(
    account_id:,
    character_id:,
    session_epoch:,
    held:,
  ))
}

/// What the answer to a listing leaves: the mails held, a 0x05A7 for each that is gone (as play
/// begins, each held before that the listing does not have), the new ones in frames of at most
/// `mails_to_a_frame`, and the mail timer set for the next moment.
pub fn listed(
  listing listing: Listing,
  state state: State,
  tables tables: table_store.Tables,
  answer answer: store.MailAnswer,
) -> Result(#(State, List(Effect)), Nil) {
  case answer {
    store.DueMail(mails:, gone:, next_in_ms:, destroyed:) -> {
      use #(own_realm, kept, gone, new_mail) <- result.map(case listing, state {
        PlayBegins(own_realm:), NotListed -> Ok(#(own_realm, [], [], 0))
        // A change of world: the client still lists what was held, and one of those may have run
        // out on the way.
        PlayBegins(own_realm:), Listed(mails: before, ..) -> {
          let listed_ids = list.map(mails, fn(stored) { stored.mail_id })
          let lapsed =
            list.map(without_ids(before, listed_ids), fn(mail) { mail.mail_id })
          Ok(#(own_realm, [], lapsed, 0))
        }
        MailCame, Listed(own_realm:, mails: known) ->
          Ok(#(own_realm, without_ids(known, gone), gone, 1))
        MailCame, NotListed -> Error(Nil)
      })
      let new =
        list.filter(mails, fn(stored) {
          !list.any(kept, fn(mail) { mail.mail_id == stored.mail_id })
        })
      let lost = case destroyed {
        [] -> []
        guids -> [
          Log(
            level: LogInfo,
            text: "mail that ran out with no sender to go home to was deleted with the items "
              <> string.join(list.map(guids, int.to_string), ", "),
          ),
        ]
      }
      #(
        Listed(own_realm:, mails: list.append(kept, list.map(new, held))),
        list.flatten([
          lost,
          list.map(gone, deleted_frame),
          inbox_frames(tables:, new_mail:, mails: new, own_realm:),
          wake(next_in_ms:),
        ]),
      )
    }
    store.MailNotHeld ->
      Ok(
        #(state, [
          Log(
            level: LogWarning,
            text: "the listing of the mail changed nothing: a later login holds the character",
          ),
        ]),
      )
    store.MailSent(..)
    | store.MailItemTaken
    | store.MailCreditsTaken(..)
    | store.MailPaid(..)
    | store.MailReturned(..)
    | store.MailAllTaken(..)
    | store.MailRefused(..)
    | store.MailMarked(..)
    | store.MailRemoved(..) -> Error(Nil)
  }
}

/// What a listing after the entry's that got no answer leaves: the warning `text`, and the mail
/// timer set for `latest_wake_ms`, so the inbox is asked again.
pub fn unlisted(text text: String) -> List(Effect) {
  [Log(level: LogWarning, text:), ..wake(next_in_ms: None)]
}

/// The mail timer set again for the next moment the store named, within `soonest_wake_ms` and
/// `latest_wake_ms`.
fn wake(next_in_ms next_in_ms: Option(Int)) -> List(Effect) {
  let after_ms =
    option.unwrap(next_in_ms, latest_wake_ms)
    |> int.clamp(min: soonest_wake_ms, max: latest_wake_ms)
  [
    Timer(move: deadline_timer.CancelDeadlineTimer),
    Timer(move: deadline_timer.StartDeadlineTimer(after_ms:)),
  ]
}

/// The moves that start the mail timer of a player whose timers were cancelled, when its mail
/// was listed: the listing it fires sets it for the next moment.
pub fn timer_started(state state: State) -> List(deadline_timer.DeadlineTimer) {
  case state {
    NotListed -> []
    Listed(..) -> [deadline_timer.StartDeadlineTimer(after_ms: latest_wake_ms)]
  }
}

fn held(stored: store.StoredMail) -> Held {
  Held(
    mail_id: stored.mail_id,
    gift_credits: stored.gift_credits,
    cod_credits: stored.cod_credits,
    returnable: stored.returnable,
    items: stored.items,
  )
}

/// The 0x05A3 frames of `mails`, the new-mail flag `new_mail`: the client raises its new-mail
/// event for a frame with the flag that adds a mail (`opcode.0x5a3`).
fn inbox_frames(
  tables tables: table_store.Tables,
  new_mail new_mail: Int,
  mails mails: List(store.StoredMail),
  own_realm own_realm: Int,
) -> List(Effect) {
  list.map(list.sized_chunk(mails, mails_to_a_frame), fn(chunk) {
    Send(frame: Frame(
      message_id: mail_inbox.message_id,
      body: bit_stream.must(
        MailInbox(
          new_mail:,
          mails: list.map(chunk, entry_of(tables:, stored: _, own_realm:)),
        ),
        mail_inbox.encode,
      ),
    ))
  })
}

/// What a mail's kind sets of the client's entry.
type Shown {
  Shown(
    sender_type: Int,
    text_value: Int,
    creature_id: Int,
    subject_text_id: Int,
    body_text_id: Int,
  )
}

fn shown_of(kind kind: store.MailKind) -> Shown {
  let written = Shown(0, 0, 0, 0, 0)
  case kind {
    store.Written -> written
    store.GuildBankDisbanded ->
      Shown(
        sender_type: creature_sender_type,
        text_value: 0,
        creature_id: guild_bank_sender_creature,
        subject_text_id: guild_bank_subject_text_id,
        body_text_id: guild_bank_body_text_id,
      )
    store.Payment ->
      Shown(
        ..written,
        subject_text_id: payment_subject_text_id,
        body_text_id: payment_body_text_id,
      )
    store.Exchange(letter:) -> {
      let #(text_value, subject_text_id, body_text_id) = case letter {
        order_book.Bought -> #(1, 396_520, 396_521)
        order_book.BuyCancelled -> #(2, 396_524, 396_525)
        order_book.BuyExpired -> #(3, 396_526, 396_527)
        order_book.Sold -> #(27, 543_644, 543_646)
        order_book.SellCancelled -> #(28, 543_649, 543_650)
        order_book.SellExpired -> #(29, 543_655, 543_656)
      }
      Shown(
        sender_type: exchange_sender_type,
        text_value:,
        creature_id: exchange_sender_creature,
        subject_text_id:,
        body_text_id:,
      )
    }
    store.Auctioned(letter:) -> {
      let #(text_value, subject_text_id, body_text_id) = case letter {
        auction.Sold -> #(4, 396_528, 396_529)
        auction.Won -> #(5, 396_530, 396_531)
        auction.Outbid -> #(6, 396_532, 396_533)
        // The client names no text value for these two: a guess, the two after the last.
        auction.Expired -> #(7, 396_534, 396_535)
        auction.Cancelled -> #(8, 396_537, 396_538)
      }
      Shown(
        sender_type: auction_sender_type,
        text_value:,
        creature_id: auction_sender_creature,
        subject_text_id:,
        body_text_id:,
      )
    }
  }
}

/// The mail of a stored row, as the client's inbox lists it: a character's mail (sender type 0,
/// no creature), its gift in credits, what it asks for its goods, the days left as a float and its
/// items in their order, the sender's realm the server's own. A payment's mail names the client's
/// two texts in place of its own. A letter of the commodity exchange is of sender type 4, its
/// creature the broker's, and one of the auction house of sender type 5, its creature the
/// auctioneer's; each has a letter number as its text value and the client's two texts for it
/// (`0x1406b1300`). The letter of a disbanded guild's bank is a creature's, with its two texts.
/// The flags are 0x8 when it cannot go back (a mail from nobody cannot), 0x20 when it never runs
/// out and 0x2 when it was opened.
pub fn entry_of(
  tables tables: table_store.Tables,
  stored stored: store.StoredMail,
  own_realm own_realm: Int,
) -> MailEntry {
  let shown = shown_of(kind: stored.kind)
  let flag = fn(set, bit) {
    case set {
      True -> bit
      False -> 0
    }
  }
  let days_left = case stored.expires_in_ms {
    Some(ms) -> int.to_float(ms) /. ms_in_a_day
    None -> 0.0
  }
  MailEntry(
    mail_id: stored.mail_id,
    sender_type: shown.sender_type,
    text_value: shown.text_value,
    subject: stored.subject,
    body: stored.body,
    subject_text_id: shown.subject_text_id,
    body_text_id: shown.body_text_id,
    creature_id: shown.creature_id,
    gift_currency_type: currency.credits_type,
    gift_amount: stored.gift_credits,
    cash_on_delivery_amount: stored.cod_credits,
    expiry_days: float32.to_bits(value: days_left),
    flags: flag(stored.read, read_flag)
      + flag(
      !stored.returnable || stored.sender_id == None,
      not_returnable_flag,
    )
      + flag(stored.expires_in_ms == None, no_expiry_flag),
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
    attachments: list.map(stored.items, attachment_of(tables:, item: _)),
  )
}

/// An item of a mail as 0x05A3 carries it: its words, core and five stat multipliers as the
/// client's other item messages have them (1.0 each for an item no one crafted), and as list B
/// the eight rune ids of its slots, 0 for an empty one and past them
/// (`opcode.0x5a3.attachment_properties`).
fn attachment_of(
  tables tables: table_store.Tables,
  item item: store.MailedItem,
) -> MailAttachment {
  let sent =
    sent_words.of(
      tables:,
      item2_id: item.item2_id,
      item_guid: item.item_guid,
      words: item.words,
    )
  let #(first, second, third, fourth, fifth) =
    sent_words.five_multipliers(sent:)
  MailAttachment(
    item_id: item.item2_id.value,
    stack_count: item.stack_count,
    field_3: 0,
    random_stat_word: sent.random_stats,
    rune_slots: sent.rune_slots,
    rune_value: 0,
    category_id: sent.core_item2_id,
    multipliers: <<
      first:size(32)-little,
      second:size(32)-little,
      third:size(32)-little,
      fourth:size(32)-little,
      fifth:size(32)-little,
    >>,
    list_b: eight_words(sent.rune_item_ids),
  )
}

/// The first eight of `ids` as 32-bit words, 0 for each place past them.
fn eight_words(ids: List(Int)) -> BitArray {
  list.append(ids, list.repeat(0, 8))
  |> list.take(8)
  |> list.map(fn(id) { <<id:size(32)-little>> })
  |> bit_array.concat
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
    | store.MailPaid(..)
    | store.MailReturned(..)
    | store.MailAllTaken(..)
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

/// What the answer to a removal leaves: the mails held and the client's frames, a 0x05A7 for
/// each id removed, in the store's order, then for each asked id the store kept result 70 when
/// the mail holds goods and 71 otherwise (`0x14062ad80`).
pub fn deleted(
  mail_ids mail_ids: List(Int),
  state state: State,
  answer answer: store.MailAnswer,
) -> Result(#(State, List(Effect)), Nil) {
  case answer {
    store.MailRemoved(mail_ids: removed) -> {
      let told = list.map(removed, deleted_frame)
      let kept =
        list.filter(mail_ids, fn(mail_id) { !list.contains(removed, mail_id) })
      let refused = list.map(kept, kept_frame(state:, mail_id: _))
      let after = with_mails(state:, changed: without_ids(_, removed))
      Ok(#(after, list.append(told, refused)))
    }
    store.MailNotHeld ->
      Ok(
        #(state, [
          Log(
            level: LogWarning,
            text: "the delete of a mail changed nothing: a later login holds the character",
          ),
        ]),
      )
    store.MailSent(..)
    | store.MailItemTaken
    | store.MailCreditsTaken(..)
    | store.MailPaid(..)
    | store.MailReturned(..)
    | store.MailAllTaken(..)
    | store.MailRefused(..)
    | store.DueMail(..)
    | store.MailMarked(..) -> Error(Nil)
  }
}

/// The 0x05A7 that takes the mail out of the client's inbox.
fn deleted_frame(mail_id mail_id: Int) -> Effect {
  Send(frame: Frame(
    message_id: mail_deleted.message_id,
    body: bit_stream.must(MailDeleted(mail_id:), mail_deleted.encode),
  ))
}

/// The client's total of the credits (0x0919).
fn credits_frame(total total: Int) -> Effect {
  Send(frame: currency.changed_frame(
    currency_type_id: currency.credits_type,
    total:,
  ))
}

/// The 0x05A2 of a refused send, which names no mail.
fn send_refused(refusal refusal: Refusal) -> Effect {
  refused_frame(action: send_action, mail_id: 0, refusal:)
}

/// The 0x05A8 of the take of the item at `position`: result 0 when it was taken.
fn item_result(
  mail_id mail_id: Int,
  position position: Int,
  result result: Option(Refusal),
) -> Effect {
  let result =
    option.map(result, fn(refusal) { result_number(refusal:) })
    |> option.unwrap(0)
  Send(frame: Frame(
    message_id: mail_item_result.message_id,
    body: bit_stream.must(
      MailItemResult(mail_id:, result:, position:),
      mail_item_result.encode,
    ),
  ))
}

/// The 0x05A2 of a refusal of the action `action` on the mail `mail_id`.
fn refused_frame(
  action action: Int,
  mail_id mail_id: Int,
  refusal refusal: Refusal,
) -> Effect {
  Send(frame: result_frame(action:, mail_id:, result: result_number(refusal:)))
}

fn result_frame(
  action action: Int,
  mail_id mail_id: Int,
  result result: Int,
) -> Frame {
  Frame(
    message_id: mail_result.message_id,
    body: bit_stream.must(
      MailResult(action:, mail_id:, result:),
      mail_result.encode,
    ),
  )
}
