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
//// 0x0126 ─▶ plan ─▶ Taking(ItemTake)    ─ TakeMailItem    ─▶ taken ─▶ 0x0111, then 0x05A8
//// 0x0127 ─▶ plan ─▶ Taking(CreditsTake) ─ TakeMailCredits ─▶ taken ─▶ 0x0919, then 0x05A2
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
import genesis_prime/character/interaction
import genesis_prime/character/item/currency
import genesis_prime/character/item/giving
import genesis_prime/character/item/inventory
import genesis_prime/character/vendor/item_price
import genesis_prime/data/gap
import genesis_prime/data/kind/creation_type
import genesis_prime/data/message/bit_stream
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
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/item/sent_words
import genesis_prime/shared/text_rule
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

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

/// The GameFormula rows of the price of a send with items, by delivery speed 0, 1 and 2
/// (`0x1403e0370`): `dataint0` for the mail, `dataint01` for each item and `datafloat01` of each
/// item's sell price (`0x1403e0630`).
const instant_cost_formula = 861

const hour_cost_formula = 862

const day_cost_formula = 863

/// The GameFormula row whose `datafloat0` is how far a mailbox is in reach (`GameFormula.237`).
const mailbox_range_formula = 237

/// The days a mail lasts: a server choice.
const expire_after_days = 30

/// The most mails a character holds, the ones not yet due among them: bezgelor's value.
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

/// The flags of a mail the client lists: 0x8 not returnable and 0x20 no expiry, which hold for
/// every mail the server lists, and 0x2 once the mail was opened (`opcode.0x5a3`).
const base_flags = 0x28

const read_flag = 0x2

/// What the mail leaves of the client's rules.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Mail cash on delivery",
      missing: "cash on delivery and its payment: the rule refuses a send that asks one (result 158), so no mail is paid for",
    ),
    gap.Entry(
      area: "Mail expiry, return and timed delivery",
      missing: "what fires the expiry of a mail, the return of a mail to its sender, the take of every attachment at once (0x0125) and a timed delivery: a mail lists with no days to expiry and as not returnable, its end date is stored and nothing deletes it, and the speeds 1 and 2 are due at once as the speed 0 is, at the client's price for each speed (a marked guess); the goods of a deleted recipient come home only at the sender's next listing (its next world entry or the next mail it gets), and an online sender is told nothing at the deletion",
    ),
    gap.Entry(
      area: "Mail inbox",
      missing: "a cap on the mails a character holds and the sort of the list the client shows: the server lists every due mail in the order of its id, in frames of 20 mails (a marked guess; a frame's limit is the client's 131070 bytes, `frame.size_limit`), and the client sorts what it receives",
    ),
    gap.Entry(
      area: "Mail recipients",
      missing: "the recipient's ignore list, the squelch, and the level and trial-account results; two rules are marked guesses, since the client's code holds none: items and credits to a character of the other faction are refused (result 158) while a mail of text passes, and a recipient of another realm is result 53",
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
  let row_id = case items, delivery_speed {
    [], _ -> send_cost_formula
    _, 1 -> hour_cost_formula
    _, 2 -> day_cost_formula
    _, _ -> instant_cost_formula
  }
  use row <- result.try(
    game_formula.get(tables:, id: GameFormulaId(row_id))
    |> result.replace_error(item_price.MissingRow(
      table: "GameFormula",
      id: row_id,
    )),
  )
  use prices <- result.map(
    list.try_map(items, fn(item) { item_cost(tables:, row:, item:) }),
  )
  list.fold(prices, row.dataint0, int.add)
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
    Sends(message:) -> ReadsPlayer(plan_send(message:, player: _, realm_name:))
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
    Pays(..) | Returns(..) | TakesAll(..) -> Planned(Settled(effects: []))
  }
}

fn plan_send(
  message message: MailSend,
  player player: Player,
  realm_name realm_name: String,
) -> Plan {
  case checked_draft(message:, player:, realm_name:) {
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
  use <- bool.guard(
    when: message.cash_on_delivery_amount != 0,
    return: Error(CannotSendAttachments),
  )
  use items <- result.try(named_items(
    guids: item_guids(message.item_ids),
    held: player.items,
    offered: player.offered,
  ))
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
    cod_credits: 0,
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
    use <- bool.guard(when: mail.gift_credits == 0, return: Error(NoAttachment))
    let over = case
      currency.cap(tables:, currency_type_id: currency.credits_type)
    {
      Some(cap) -> player.credits + mail.gift_credits > cap
      None -> False
    }
    use <- bool.guard(when: over, return: Error(CannotTransferItem))
    Ok(CreditsTake(mail_id:, gift_credits: mail.gift_credits))
  }
  case checked {
    Ok(take) -> Taking(take:)
    Error(refusal) ->
      Settled(effects: [
        refused_frame(action: take_credits_action, mail_id:, refusal:),
      ])
  }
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
      case
        cost(tables:, delivery_speed: draft.delivery_speed, items: draft.items)
      {
        Error(error) ->
          Ok(
            Refused(effects: [
              Log(level: LogWarning, text: item_price.describe(error:)),
              send_refused(refusal: FailedToCreate),
            ]),
          )
        Ok(cost) ->
          case player.credits < cost + draft.gift_credits {
            True -> refuse(InsufficientFunds)
            False ->
              Ok(
                Deliver(parcel: Parcel(
                  draft:,
                  recipient: character_id,
                  cost:,
                  delay_seconds: 0,
                )),
              )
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

/// The ask that saves the mail, takes its price and gift and moves its items. Every speed is due
/// at once (a marked guess, listed in `gaps`).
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
    cod_credits: 0,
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
      let target =
        step.CharacterNamed(folded_name: character_name.fold(
          name: parcel.draft.recipient_name,
        ))
      Ok(Moved(
        state:,
        items: list.fold(gone, items, inventory.without),
        credits:,
        effects: list.flatten([
          [credits_frame(total: credits)],
          removals,
          arrival(target:),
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

/// The notice to a recipient that may be online: a watch of its name, one tell through the
/// watch and the end of the watch, the way a whisper reaches a character.
fn arrival(target target: step.Address) -> List(Effect) {
  [
    Chat(effect: chat.Watch(watch: arrival_watch, target:)),
    Chat(effect: chat.TellWatched(
      watch: arrival_watch,
      tell: chat_tell.MailWaiting,
    )),
    Chat(effect: chat.Unwatch(watch: arrival_watch)),
  ]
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

/// What the answer to a take leaves: the item or the credits, gone from the mail, and the
/// client told. A take the store did not make is result 66.
pub fn taken(
  take take: Take,
  state state: State,
  items items: List(store.HeldItem),
  credits_held credits_held: Int,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  answer answer: store.MailAnswer,
) -> Result(Moved, Nil) {
  case answer {
    store.MailItemTaken ->
      case take {
        ItemTake(mail_id:, position:, item:, bag_index:) -> {
          let held =
            store.HeldItem(
              item_guid: item.item_guid,
              item2_id: item.item2_id,
              location: inventory.in_bags,
              bag_index:,
              stack_count: item.stack_count,
              words: item.words,
            )
          Ok(
            Moved(
              state: with_mail(state:, mail_id:, changed: fn(mail) {
                Held(..mail, items: without_position(mail.items, position))
              }),
              items: list.append(items, [held]),
              credits: credits_held,
              effects: [
                Send(frame: item_frame.held_item_frame(
                  tables:,
                  item: held,
                  now_unix_ms:,
                  reason: item_frame.mail,
                )),
                item_result(mail_id:, position:, result: None),
              ],
            ),
          )
        }
        CreditsTake(..) | CodPayment(..) | Return(..) | Everything(..) ->
          Error(Nil)
      }
    store.MailCreditsTaken(credits:) ->
      case take {
        CreditsTake(mail_id:, ..) ->
          Ok(Moved(
            state: with_mail(state:, mail_id:, changed: fn(mail) {
              Held(..mail, gift_credits: 0)
            }),
            items:,
            credits:,
            effects: list.append(
              currency.total_frames(
                currency_type_id: currency.credits_type,
                before: credits_held,
                total: credits,
              )
                |> list.map(Send),
              [
                Send(frame: result_frame(
                  action: take_credits_action,
                  mail_id:,
                  result: 0,
                )),
              ],
            ),
          ))
        ItemTake(..) | CodPayment(..) | Return(..) | Everything(..) ->
          Error(Nil)
      }
    store.MailNotHeld -> {
      let refused = case take {
        ItemTake(mail_id:, position:, ..) ->
          item_result(mail_id:, position:, result: Some(NoAttachment))
        CreditsTake(mail_id:, ..) ->
          refused_frame(
            action: take_credits_action,
            mail_id:,
            refusal: NoAttachment,
          )
        CodPayment(..) | Return(..) | Everything(..) ->
          Log(level: LogWarning, text: "a mail take changed nothing")
      }
      Ok(Moved(state:, items:, credits: credits_held, effects: [refused]))
    }
    store.MailSent(..)
    | store.MailRefused(..)
    | store.MailPaid(..)
    | store.MailReturned(..)
    | store.MailAllTaken(..)
    | store.DueMail(..)
    | store.MailMarked(..)
    | store.MailRemoved(..) -> Error(Nil)
  }
}

/// `items` less the one at `position`: the later ones move down, as the client's list does
/// (`opcode.0x5a8`).
fn without_position(items: List(a), position: Int) -> List(a) {
  let #(before, after) = list.split(items, position)
  list.append(before, list.drop(after, 1))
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

/// The ask that brings home the mail nobody can receive and lists the mails due.
pub fn listing_request(
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
) -> store.Request {
  store.Mail(
    request: store.SettleMail(
      account_id:,
      character_id:,
      session_epoch:,
      held: [],
    ),
  )
}

/// What the answer to a listing leaves: the mails held and the client's frames, the mails in the
/// order the store gave them, in frames of at most `mails_to_a_frame`. No mail is no frame.
pub fn listed(
  listing listing: Listing,
  state state: State,
  tables tables: table_store.Tables,
  answer answer: store.MailAnswer,
) -> Result(#(State, List(Effect)), Nil) {
  case answer {
    store.DueMail(mails:, ..) ->
      case listing, state {
        PlayBegins(own_realm:), _ ->
          Ok(#(
            Listed(own_realm:, mails: list.map(mails, held)),
            inbox_frames(tables:, new_mail: 0, mails:, own_realm:),
          ))
        MailCame, Listed(own_realm:, mails: known) -> {
          let new =
            list.filter(mails, fn(stored) {
              !list.any(known, fn(mail) { mail.mail_id == stored.mail_id })
            })
          Ok(#(
            Listed(own_realm:, mails: list.append(known, list.map(new, held))),
            inbox_frames(tables:, new_mail: 1, mails: new, own_realm:),
          ))
        }
        MailCame, NotListed -> Error(Nil)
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

/// The mail of a stored row, as the client's inbox lists it: a character's mail (sender type 0,
/// no text ids, no creature), its gift in credits, no cash on delivery, no days to expiry and its
/// items in their order, the sender's realm the server's own. The flags are 0x8 and 0x20, and
/// 0x2 when the mail was opened.
pub fn entry_of(
  tables tables: table_store.Tables,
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
    gift_currency_type: currency.credits_type,
    gift_amount: stored.gift_credits,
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
    attachments: list.map(stored.items, attachment_of(tables:, item: _)),
  )
}

/// An item of a mail as 0x05A3 carries it: its words as the client's other item messages have
/// them, and five stat multipliers of 1.0 with no list B, which leave the item's stats as its
/// row gives them (`opcode.0x5a3.attachment_properties`).
fn attachment_of(
  tables tables: table_store.Tables,
  item item: store.MailedItem,
) -> MailAttachment {
  let sent =
    sent_words.of(
      tables:,
      item2_id: item.item2_id,
      item_guid: item.item_guid,
      random_stats: item.words.random_stats,
    )
  let one = <<1.0:float-size(32)-little>>
  MailAttachment(
    item_id: item.item2_id.value,
    stack_count: item.stack_count,
    field_3: 0,
    random_stat_word: sent.random_stats,
    rune_slots: sent.rune_slots,
    rune_value: 0,
    category_id: 0,
    multipliers: <<one:bits, one:bits, one:bits, one:bits, one:bits>>,
    list_b: <<0:size(256)>>,
  )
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
      let told =
        list.map(removed, fn(mail_id) {
          Send(frame: Frame(
            message_id: mail_deleted.message_id,
            body: bit_stream.must(MailDeleted(mail_id:), mail_deleted.encode),
          ))
        })
      let kept =
        list.filter(mail_ids, fn(mail_id) { !list.contains(removed, mail_id) })
      let refused = list.map(kept, kept_frame(state:, mail_id: _))
      let after =
        with_mails(
          state:,
          changed: list.filter(_, fn(mail) {
            !list.contains(removed, mail.mail_id)
          }),
        )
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
