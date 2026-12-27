//// The player's buy from the open vendor, the client's 0x00BE, and buy back of an entry of
//// their buyback list, the client's 0x00BB: features of the game connection's rule
//// (genesis_prime/connection/connection) taken from inside 0x038C with the player in the world.
//// The sequence is genesis_prime/character/character_rule's.
////
//// ```
//// 0x00BE {unique id, quantity} ─▶ take(body, items, currencies, opened, ...)
////                                 ├─ refused ─▶ Refused([Refuse(code), Log])   nothing asked, nothing changed
////                                 └─ accepted ─▶ Asks(purchase) ─▶ the connection asks the store (request(..))
//// the store's answer ─▶ answered(purchase, items, currencies, answer)
////                       Bought(amount, made): items and the currency spent updated, 0x919 then 0x111 / 0x17F
////                       ItemsNotSaved:       Warning, 0x106 5, nothing changed
////                       SaveRefused(c):      Warning naming c, 0x106 5, nothing changed
//// a development command's items ─▶ given(item2_id, count, items, currencies) ─▶ the same ask at cost 0 (Kind.Given)
////                                   ├─ no room ─▶ Refused([one system line])
////                                   └─ Bought(amount, made): 0x17F / 0x111 with the reason 4, then one system line, no 0x919
////                                      ItemsNotSaved, SaveRefused: the log and one system line, no 0x106
//// a quest's accept ─▶ pushed(item2_id, count, items, currencies) ─▶ the same ask at cost 0 (Kind.Pushed)
////                                   ├─ no room ─▶ Refused([Refuse(27)]): the quest is not accepted
////                                   └─ Bought(amount, made): 0x17F / 0x111 with the reason 8, nothing else
////                                      ItemsNotSaved, SaveRefused: one log line
//// a creature's drop ─▶ looted(item2_id, count, items, currencies) ─▶ the same ask at cost 0 (Kind.Looted)
////                                   ├─ no room ─▶ Refused([one log line]): the drop is lost
////                                   └─ Bought(amount, made): 0x17F / 0x111 with the reason 15, nothing else
////                                      ItemsNotSaved, SaveRefused: one log line, no 0x106, no system line
//// a held drop the player takes ─▶ taking(loot_id, item2_id, count, items, currencies) ─▶ the same ask at cost 0 (Kind.Taking)
////                                   ├─ no room ─▶ Refused([one log line]): the drop stays held
////                                   └─ Bought(amount, made): as a looted drop; the rule then removes the drop and answers 0x8A5
//// ```
////
//// - **A crafting material of a drop, a take or a gift goes to the supply satchel first**
////   (`genesis_prime/character/item/supply_satchel`): up to the satchel's limit, the rest to the
////   bags by the choice below, and the whole item is refused when the bags cannot take the rest
////   (the server's marked guess, 2026-12-16: no client record says what a split drop does, so
////   nothing is half-taken).
////   A buy and a buy back never route. The purchase then carries the satchel's changes
////   (`Purchase.satchel`), which the store saves with the items; the answer `Bought` sends a
////   0x199 per changed material before the item frames, and a drop the satchel took whole sends
////   no 0x17F, as the client raises its own toast for the satchel's rise (`opcode.0x199`).
//// - **The client checks neither stock nor cash in code** (`opcode.0xbe`): only the addon
////   does, so every check here is the server's, and each answers with the code the addon
////   shows. The sender sends nothing for a dead player or with no vendor interaction open.
//// - **The checks, in order**, each a 0x106 with its code (`GameLib.CodeEnumGenericError`):
////   1. no vendor window is open on the connection: 16 Vendor_NotAVendor, logged
////   2. the player is under a crowd control state that takes its actions away: 60, logged
////   3. the player is dead: 57 Player_CantDoWhileDead, logged
////   4. the open vendor's unit is gone from the picture, not a creature or dead, too far or
////      Hostile: 59, 16, 17 or 62, logged; the vendor-open checks, called again
////      (`interaction.vendor_opened`)
////   5. the vendor is under such a state: 61, logged; a guess, as the client's buy senders test
////      the player's states and not the vendor's (`vendor_trade`)
////   6. the unique id is not in the open vendor's stock: 14 Vendor_UnknownItem
////   7. the quantity is 0: 24 Vendor_NoQuantity
////   8. the held and the bought items together pass a unique item's limit
////      (`item_property.unique_limit`), counted over what is worn, in the bags and in the bank:
////      30 Item_Unique (`0x140672150`)
////   9. the price times the item's stack count times the quantity is over what is held of
////      the price's currency (credits for a stocked item, the entry's currency for a buy
////      back): 20 Vendor_NotEnoughCash
////   10. the items do not fit the usable inventory (`inventory.size`): 27 Item_InventoryFull
////   A deprecated item (`item_property.is_deprecated`) is refused before the cash check, as
////   an item the stock does not hold (14) for a buy or a buy back: the load leaves it out of
////   every stock, so only a changed table reaches this.
////   Cases 1 to 5 are a modified or stale client, answered and logged once for each reason
////   on the connection (a warning the first time, a debug line after): the picture can be
////   one news message stale, so the connection goes on.
//// - **The quantity counts lots.** Each lot is the Item2's buyFromVendorStackCount items
////   (Vendor.lua l.437 to 452): the player gets quantity times that many items and pays the
////   price the client's window shows for it (`item_price`), in that price's currency,
////   times that count times the quantity. The vendor load refuses a stocked item whose lot is 0
////   (`vendor`), so a stocked item's lot is at least 1.
//// - **Where the items go** is a server choice, as no client code decides it: stacks of the
////   same Item2 in the usable inventory (location 1, bag index below `inventory.size`) that
////   are below `item_property.stack_limit` are filled lowest bag index first, then empty
////   slots lowest first, at most the stack limit each. An item that is not stackable has a
////   limit of 1. Items left over are check 10, before the store is asked.
//// - **The store's answer** decides the reply, so storage and the client agree after it:
////   `ItemsNotSaved` (a stale epoch, a total that moved, a stack that changed or too few
////   of the currency) and `SaveRefused` leave the items and the currency as they were and answer 0x106
////   code 5 DbFailure. A store that is unavailable, not running or past its deadline ends the
////   connection with reason 8, which the connection decides.
//// - **The answer's frames**: 0x919 with the currency's kind (type - 1) and the new total,
////   then 0x111 for each new stack
////   and 0x17F for each grown stack, with the reason 7 (Vendor), which makes the client show
////   "Bought <item>" (Vendor.lua OnItemAdded l.733, `ktVendorRespondEvent`).
//// - **The buy back, 0x00BB {buyback id}**, is taken under the conditions of 0xBE
////   (`opcode.0xbb`), so checks 1 to 4, 7 and 8 and their codes are the buy's. The entry is
////   one of the player's buyback list (`buyback.Buyback`), not of a vendor's stock: an id
////   the list does not hold is 14 Vendor_UnknownItem, and the entry's Item2 is returned for
////   the amount the sale paid, in the currency it paid, at whichever vendor is open. The
////   answer is the buy's, with
////   the reason 16 (Item.CodeEnumItemUpdateReason Buyback) and then a 0xBD naming the entry,
////   which leaves the list; an answer that saved nothing leaves the list as it was. An item
////   that does not stack is made again under the id it was sold with, since what it is sent
////   with comes from that id (genesis_prime/shared/item/sent_words).
//// - **Given items** are a purchase of no cost in credits with no vendor: the checks of the
////   inventory (8 above), the roll and the placement are the buy's, the reason is 4 (Cheat),
////   which the client shows as a loot-channel notice (`opcode.0x111.reason_cheat`), and no
////   credit frame is written since the credits do not change. A chat command shows no 0x106,
////   so a full bag and a failed save are each one system line.
//// - **Looted items** are the same purchase of no cost for the items a creature's death drops
////   (genesis_prime/character/character_rule, `looted`): the reason is 15 (Loot, which the client
////   shows as "You receive [item]" in the loot channel), no credit frame and no system line is
////   written, and a bag with no room, a store that saved nothing or one that refused the row is
////   one log line with no 0x106: the drop is lost.
//// - **Taken items** are the same purchase for a drop the player took from the holder (`taking`):
////   the same reason and frames, but a bag with no room is one log line and the drop stays held,
////   and so does one a store did not save or refused; the rule that asked removes the drop only
////   on `Bought` (genesis_prime/character/character_rule).
//// - **The roll.** A bought item with random stat entries is made with a word rolled when
////   the store is asked (`entropy_needed`, `rolled`, `genesis_prime/character/item/random_stat`), one
////   roll for each made stack. A buy back makes no roll: the entry's word returns with the item.
//// - **Not checked**: the prerequisites (15) and sold out (13): no stock row has a
////   prerequisite or a stock limit (0x90B sends 0 for both).
////
//// | Point | What happens |
//// |---|---|
//// | the held items' Item2 row is missing from the tables | the connection ends (`NoItemRow`) |
//// | the store changes nothing or refuses a place | 0x106 5, a warning, items and credits as before |
//// | the connection ends while the store works | the store finishes or rolls back; the next login loads whichever |

import genesis_prime/character/character_frame
import genesis_prime/character/chat/chat
import genesis_prime/character/interaction
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/inventory
import genesis_prime/character/item/random_stat
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/vendor/vendor.{type Vendors}
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/character/vendor/vendor_trade.{
  type Effect, type Refusal, Log, NoItemRow, Refuse, Send,
}
import genesis_prime/data/gap
import genesis_prime/data/message/vendor_buyback.{type VendorBuyback}
import genesis_prime/data/message/vendor_purchase.{type VendorPurchase} as vendor_purchase_message
import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step.{LogInfo}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type ItemsAnswer,
  type SessionEpoch, ItemsNotSaved, SaveRefused,
}
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/buyback.{type Buyback, Buyback}
import genesis_prime/shared/item/item_expiry
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/item_refund
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/unit_facts.{type Facts, type OwnLife}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// The id of the message this rule takes.
pub const message_id = vendor_purchase_message.message_id

/// The id of the buy back's message.
pub const buy_back_message_id = vendor_buyback.message_id

/// What a purchase is: an item of the open vendor's stock (0x00BE), an entry of the
/// player's buyback list, by the id it was added with (0x00BB) and the id its sold stack
/// had, or items a development command gives. The store is asked the same for all three;
/// they differ in the price, the item id the made stack takes, the reason the client shows,
/// the entry that leaves the list and the words of the reply.
pub type Kind {
  Bought
  BoughtBack(buyback_id: Int, item_guid: Int)
  /// Items a development command gives: a purchase of no cost with no vendor, shown with
  /// the Cheat reason, whose answer writes no credit frame and ends in a system line.
  Given
  /// Items a quest pushes when it is accepted: a purchase of no cost with no vendor, shown with
  /// the Quest reason, whose refusal for a bag with no room is the client's Item_InventoryFull
  /// and whose failure to save is a log line.
  Pushed
  /// Items a use of a creature gives into the player's bags: a purchase of no cost with no vendor, shown with the Loot reason, whose answer
  /// writes no credit frame and no system line, and whose failures are log lines only.
  Looted
  /// A drop the player took from the holder (genesis_prime/character/loot_holder), by its loot
  /// id: the same purchase of no cost as `Looted`, but the drop stays held until the store
  /// has saved it, and a bag with no room refuses with a log line and keeps it.
  Taking(loot_id: Int)
}

/// A buy the rule accepted and the store is asked for: its kind, the unit it was made at, the
/// Item2 bought and how many items, what is paid and in which currency, what is held of that
/// currency when it was taken (which fences the store's statement), the stacks that grow and
/// the stacks that are made.
pub type Purchase {
  Purchase(
    kind: Kind,
    unit_id: Int,
    item2_id: Item2Id,
    items_bought: Int,
    cost: Int,
    currency_type_id: Int,
    held: Int,
    grow: List(store.StackGrowth),
    make: List(store.NewStack),
    satchel: List(store.MaterialChange),
    reuse_item_guid: Option(Int),
  )
}

/// What the rule makes of a buy the client sent, with the log keys met so far.
pub type Taken {
  /// The buy breaks a check: the effects answer it and nothing is asked or changed.
  Refused(effects: List(Effect), logged: Set(String))
  /// The buy passes every check: the store is asked for it.
  Asks(purchase: Purchase, logged: Set(String))
}

/// Whether the buy was refused with effects, so nothing is asked of the store.
pub fn is_refused(taken taken: Taken) -> Bool {
  case taken {
    Refused(..) -> True
    Asks(..) -> False
  }
}

/// How the buy words and codes the refusals of its window and player: a dead player is 57
/// and a dead vendor 16, and the window's reach applies (`opcode.0xbe`).
const trade =
  vendor_trade.Trade(
    key: "buy",
    verb: "buys from",
    refused: "the interaction",
    dead_player_code: 57,
    dead_vendor_code: 16,
    reach: interaction.CheckReach,
    control: vendor_trade.CheckControl,
  )

/// How the buy back words and codes the refusals of its window and player: the client sends
/// 0xBB under the conditions of 0xBE (`opcode.0xbb`), so the codes and the reach are the buy's.
const buy_back_trade =
  vendor_trade.Trade(
    key: "buyback",
    verb: "buys back from",
    refused: "the interaction",
    dead_player_code: 57,
    dead_vendor_code: 16,
    reach: interaction.CheckReach,
    control: vendor_trade.CheckControl,
  )

/// The client's code for a buy of an id the vendor does not sell, or a buy back of an id the
/// player's list does not hold (Vendor_UnknownItem).
const unknown_item = 14

/// The client's code for a buy of a quantity of 0 (Vendor_NoQuantity).
const no_quantity = 24

/// The client's code for a buy over the credits held (Vendor_NotEnoughCash).
const not_enough_cash = 20

/// Item_Unique.
const item_unique = 30

/// The reason a vendor purchase's items are shown for (Item.CodeEnumItemUpdateReason 7,
/// Vendor): the client shows "Bought <item>".
const vendor_reason = 7

/// The reason a bought-back item is shown for (Item.CodeEnumItemUpdateReason 16, Buyback).
const buyback_reason = 16

/// The reason a quest's pushed item is added with (Item.CodeEnumItemUpdateReason 8, Quest),
/// which writes no loot line. A marked guess: no client code names the reason of a pushed item.
const quest_reason = 8

/// The reason a given item is shown for (Item.CodeEnumItemUpdateReason 4, Cheat): the
/// client raises one loot-channel notice for it (`opcode.0x111.reason_cheat`).
const cheat_reason = 4

/// The reason a dropped item is shown for (Item.CodeEnumItemUpdateReason 15, Loot): the client
/// raises one loot-channel notice for it ("You receive [item]").
pub const loot_reason = 15

/// What the client's 0x00BE is answered with: a refusal with the code of the first check it
/// breaks, or the store's ask.
pub fn take(
  buy buy: VendorPurchase,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  materials materials: List(store.HeldMaterial),
  opened opened: Option(vendor.Opened),
  life life: OwnLife,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  vendors vendors: Vendors,
  now_unix_ms now_unix_ms: Int,
  refund_window_ms refund_window_ms: Int,
  logged logged: Set(String),
) -> Result(Taken, Refusal) {
  case
    vendor_trade.opened(
      trade:,
      label: "0x00BE",
      opened:,
      life:,
      player:,
      facts:,
      tables:,
      vendors:,
      logged:,
    )
  {
    Error(vendor_trade.Declined(effects:, logged:)) ->
      Ok(Refused(effects:, logged:))
    Ok(window) ->
      buy_from(
        buy:,
        window:,
        items:,
        currencies:,
        materials:,
        tables:,
        now_unix_ms:,
        refund_window_ms:,
        logged:,
      )
  }
}

/// What the client's 0x00BB is answered with: the checks of a buy that apply to an entry
/// (the window, the currency, the inventory) with the entry's items for the entry's amount of
/// its currency,
/// or 14 for an id the list does not hold.
pub fn take_back(
  back back: VendorBuyback,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  materials materials: List(store.HeldMaterial),
  opened opened: Option(vendor.Opened),
  buyback buyback: Buyback,
  life life: OwnLife,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  vendors vendors: Vendors,
  now_unix_ms now_unix_ms: Int,
  logged logged: Set(String),
) -> Result(Taken, Refusal) {
  case
    vendor_trade.opened(
      trade: buy_back_trade,
      label: "0x00BB",
      opened:,
      life:,
      player:,
      facts:,
      tables:,
      vendors:,
      logged:,
    )
  {
    Error(vendor_trade.Declined(effects:, logged:)) ->
      Ok(Refused(effects:, logged:))
    Ok(window) ->
      case
        list.find(buyback.entries, fn(entry) {
          entry.buyback_id == back.buyback_id
        })
      {
        Error(Nil) -> {
          let vendor_trade.Declined(effects:, logged:) =
            vendor_trade.refused_logged(
              trade: buy_back_trade,
              reason: "unknown id",
              text: "0x00BB buys back entry "
                <> int.to_string(back.buyback_id)
                <> " that the buyback list does not hold: the client names only the entries it was sent, so the server answers "
                <> int.to_string(unknown_item),
              code: unknown_item,
              logged:,
            )
          Ok(Refused(effects:, logged:))
        }
        Ok(entry) -> {
          use unique <- result.try(exceeds_unique_limit(
            item2_id: entry.item2_id,
            bought: entry.quantity,
            items:,
            tables:,
          ))
          use <- bool.guard(
            when: unique,
            return: Ok(refused(code: item_unique, logged:)),
          )
          asked(
            kind: BoughtBack(
              buyback_id: entry.buyback_id,
              item_guid: entry.item_guid,
            ),
            unit_id: window.unit_id,
            item2_id: entry.item2_id,
            items_bought: entry.quantity,
            cost: entry.amount,
            currency_type_id: entry.currency_type_id,
            words: entry.words,
            materials:,
            items:,
            currencies:,
            tables:,
            now_unix_ms:,
            logged:,
          )
        }
      }
  }
}

/// Whether `bought` more of the Item2 would take what the player holds of it, worn, in the
/// bags and in the bank, past the client's unique limit (`item_property.unique_limit`); an
/// item that is not unique has none.
fn exceeds_unique_limit(
  item2_id item2_id: Item2Id,
  bought bought: Int,
  items items: List(HeldItem),
  tables tables: table_store.Tables,
) -> Result(Bool, Refusal) {
  use limit <- result.map(
    item_property.unique_limit(tables:, item2_id: item2_id.value)
    |> result.replace_error(NoItemRow(item2_id:)),
  )
  case limit {
    None -> False
    Some(limit) -> {
      let held =
        list.fold(items, 0, fn(total, item) {
          case
            item.item2_id == item2_id
            && list.contains(
              [
                bank_place.worn_location,
                bank_place.inventory_location,
                bank_place.bank_location,
              ],
              item.location,
            )
          {
            True -> total + item.stack_count
            False -> total
          }
        })
      held + bought > limit
    }
  }
}

/// A buy the player may make from the window's stock: the checks of the stock, the quantity,
/// the credits and the inventory.
fn buy_from(
  buy buy: VendorPurchase,
  window window: vendor.Opened,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  materials materials: List(store.HeldMaterial),
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  refund_window_ms refund_window_ms: Int,
  logged logged: Set(String),
) -> Result(Taken, Refusal) {
  let stocked =
    list.find(window.vendor.items, fn(stocked) {
      stocked.position == buy.unique_id
    })
  use <- bool.guard(
    when: result.is_error(stocked),
    return: Ok(refused(code: unknown_item, logged:)),
  )
  use <- bool.guard(
    when: buy.quantity == 0,
    return: Ok(refused(code: no_quantity, logged:)),
  )
  let assert Ok(stocked) = stocked
    as "the guard above returned for an id the stock does not hold"
  let item2_id = stocked.item_id
  use lot <- result.try(
    item2.get(tables:, id: item2_id)
    |> result.map(fn(row) { row.buy_from_vendor_stack_count })
    |> result.replace_error(NoItemRow(item2_id:)),
  )
  let items_bought = buy.quantity * lot
  use unique <- result.try(exceeds_unique_limit(
    item2_id:,
    bought: items_bought,
    items:,
    tables:,
  ))
  use <- bool.guard(
    when: unique,
    return: Ok(refused(code: item_unique, logged:)),
  )
  use charges <- result.try(
    item_property.max_charges(tables:, item2_id: item2_id.value)
    |> result.replace_error(NoItemRow(item2_id:)),
  )
  asked(
    kind: Bought,
    unit_id: window.unit_id,
    item2_id:,
    items_bought:,
    cost: stocked.price.amount * items_bought,
    currency_type_id: stocked.price.currency_type_id,
    words: store.ItemWords(
      ..store.plain_words,
      charges:,
      refund: item_refund.stamped(
        now_unix_ms:,
        window_ms: refund_window_ms,
        unit_price: stocked.price.amount,
        currency_type_id: stocked.price.currency_type_id,
      ),
    ),
    materials:,
    items:,
    currencies:,
    tables:,
    now_unix_ms:,
    logged:,
  )
}

/// Items a development command gives: `count` of an Item2 into the inventory as a purchase of
/// no cost in credits, with the checks of the inventory and no vendor. A bag that cannot hold
/// them is one system line and nothing is asked.
pub fn given(
  item2_id item2_id: Item2Id,
  count count: Int,
  materials materials: List(store.HeldMaterial),
  items items: List(HeldItem),
  currencies currencies: Currencies,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  logged logged: Set(String),
) -> Result(Taken, Refusal) {
  free(
    kind: Given,
    item2_id:,
    count:,
    materials:,
    items:,
    currencies:,
    tables:,
    now_unix_ms:,
    logged:,
  )
}

/// The items a quest pushes at its accept: `count` of an Item2 into the inventory, a crafting
/// material to the supply satchel first, as a purchase of no cost. A bag that cannot hold them is
/// refused with Item_InventoryFull and nothing is asked.
pub fn pushed(
  item2_id item2_id: Item2Id,
  count count: Int,
  materials materials: List(store.HeldMaterial),
  items items: List(HeldItem),
  currencies currencies: Currencies,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  logged logged: Set(String),
) -> Result(Taken, Refusal) {
  free(
    kind: Pushed,
    item2_id:,
    count:,
    materials:,
    items:,
    currencies:,
    tables:,
    now_unix_ms:,
    logged:,
  )
}

/// `count` of an Item2 as a purchase of no cost in credits and no vendor, of the kind `kind`
/// (`Given`, `Pushed`, `Looted` or `Taking`): the checks of the inventory, shared by the items a command gives and
/// the items a death drops.
fn free(
  kind kind: Kind,
  item2_id item2_id: Item2Id,
  count count: Int,
  materials materials: List(store.HeldMaterial),
  items items: List(HeldItem),
  currencies currencies: Currencies,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  logged logged: Set(String),
) -> Result(Taken, Refusal) {
  use charges <- result.try(
    item_property.max_charges(tables:, item2_id: item2_id.value)
    |> result.replace_error(NoItemRow(item2_id:)),
  )
  asked(
    kind:,
    unit_id: 0,
    item2_id:,
    items_bought: count,
    cost: 0,
    currency_type_id: currency.credits_type,
    words: store.ItemWords(..store.plain_words, charges:),
    materials:,
    items:,
    currencies:,
    tables:,
    now_unix_ms:,
    logged:,
  )
}

/// Items a creature's death drops: `count` of an Item2 into the inventory as a purchase of no
/// cost in credits, with the checks of the inventory and no vendor. A bag that cannot hold them
/// is one log line and nothing is asked: the drop is lost.
pub fn looted(
  item2_id item2_id: Item2Id,
  count count: Int,
  materials materials: List(store.HeldMaterial),
  items items: List(HeldItem),
  currencies currencies: Currencies,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  logged logged: Set(String),
) -> Result(Taken, Refusal) {
  free(
    kind: Looted,
    item2_id:,
    count:,
    materials:,
    items:,
    currencies:,
    tables:,
    now_unix_ms:,
    logged:,
  )
}

/// The take of a held drop of `count` of an Item2: a purchase of no cost with the checks of the
/// inventory, whose refusal for a bag with no room is a log line that leaves the drop held.
pub fn taking(
  loot_id loot_id: Int,
  item2_id item2_id: Item2Id,
  count count: Int,
  materials materials: List(store.HeldMaterial),
  items items: List(HeldItem),
  currencies currencies: Currencies,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  logged logged: Set(String),
) -> Result(Taken, Refusal) {
  free(
    kind: Taking(loot_id:),
    item2_id:,
    count:,
    materials:,
    items:,
    currencies:,
    tables:,
    now_unix_ms:,
    logged:,
  )
}

/// A buy of `items_bought` of an Item2 for `cost` of a currency that the player may make: the
/// checks of the currency and the inventory, shared by the buy, the buy back and the items a
/// command gives.
fn asked(
  kind kind: Kind,
  unit_id unit_id: Int,
  item2_id item2_id: Item2Id,
  items_bought items_bought: Int,
  cost cost: Int,
  currency_type_id currency_type_id: Int,
  words words: store.ItemWords,
  materials materials: List(store.HeldMaterial),
  items items: List(HeldItem),
  currencies currencies: Currencies,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  logged logged: Set(String),
) -> Result(Taken, Refusal) {
  use <- bool.guard(
    when: item_property.is_deprecated(tables:, item: item2_id),
    return: Ok(not_placed(
      kind:,
      items_bought:,
      item2_id:,
      logged:,
      code: unknown_item,
      said: "deprecated item, not given: ",
      lost: "it is a deprecated item",
    )),
  )
  let held = currency.held(currencies:, currency_type_id:)
  use <- bool.guard(
    when: cost > held,
    return: Ok(refused(code: not_enough_cash, logged:)),
  )
  use limit <- result.try(
    item_property.stack_limit(tables:, item2_id: item2_id.value)
    |> result.map(option.unwrap(_, 1))
    |> result.replace_error(NoItemRow(item2_id:)),
  )
  use size <- result.try(
    inventory.size(items:, tables:) |> result.map_error(inventory_row),
  )
  use expires_at_unix_ms <- result.try(
    item_expiry.made_at(
      tables:,
      item2_id:,
      kept: words.expires_at_unix_ms,
      now_unix_ms:,
    )
    |> result.replace_error(NoItemRow(item2_id:)),
  )
  let routed =
    routed(kind:, tables:, materials:, item2_id:, count: items_bought)
  let placed = case routed.returned {
    0 -> Ok(#([], []))
    returned ->
      inventory.placed(
        items:,
        item2_id:,
        size:,
        limit:,
        wanted: returned,
        words: store.ItemWords(..words, expires_at_unix_ms:),
        now_unix_ms:,
        joins: kind != Bought,
      )
  }
  case placed {
    Error(Nil) ->
      Ok(not_placed(
        kind:,
        items_bought:,
        item2_id:,
        logged:,
        code: inventory.inventory_full,
        said: "bag full: no room for ",
        lost: "the bags have no room for it",
      ))
    Ok(#(grow, make)) -> {
      Ok(Asks(
        purchase: Purchase(
          kind:,
          unit_id:,
          item2_id:,
          items_bought:,
          cost:,
          currency_type_id:,
          held:,
          grow:,
          make:,
          satchel: routed.changes,
          // An item that does not stack is sold whole, so its row is gone and its id is
          // free; a sale from a stack may leave the id in use.
          reuse_item_guid: case kind {
            BoughtBack(item_guid:, ..) if limit == 1 -> Some(item_guid)
            BoughtBack(..) | Bought | Given | Pushed | Looted | Taking(..) ->
              None
          },
        ),
        logged:,
      ))
    }
  }
}

/// Where `count` of an item goes in the satchel: a drop or a given item of a crafting material
/// goes to the satchel first, up to its limit, and the rest to the bags. A bought or bought back
/// item goes to the bags whole.
fn routed(
  kind kind: Kind,
  tables tables: table_store.Tables,
  materials materials: List(store.HeldMaterial),
  item2_id item2_id: Item2Id,
  count count: Int,
) -> supply_satchel.Routed {
  case kind {
    Looted | Taking(..) | Given | Pushed ->
      supply_satchel.route(tables:, held: materials, item2_id:, count:)
    Bought | BoughtBack(..) ->
      supply_satchel.Routed(changes: [], returned: count)
  }
}

/// The bytes of entropy the purchase needs to roll the stats of the items it makes: the roll
/// of each made stack, 0 for a buy back (the item returns with the word it was sold with)
/// and for an item with no random stat entry. Given items roll as bought ones do.
pub fn entropy_needed(
  purchase purchase: Purchase,
  tables tables: table_store.Tables,
) -> Int {
  case purchase.kind {
    BoughtBack(..) -> 0
    Bought | Given | Pushed | Looted | Taking(..) ->
      random_stat.stacks_bytes(
        tables:,
        item2_id: { purchase.item2_id }.value,
        stacks: purchase.make,
      )
  }
}

/// The purchase with each made stack rolled from `entropy`, which is `entropy_needed` long.
pub fn rolled(
  purchase purchase: Purchase,
  tables tables: table_store.Tables,
  entropy entropy: BitArray,
) -> Purchase {
  case purchase.kind {
    BoughtBack(..) -> purchase
    Bought | Given | Pushed | Looted | Taking(..) -> {
      let #(make, _) =
        random_stat.roll_stacks(
          tables:,
          item2_id: { purchase.item2_id }.value,
          stacks: purchase.make,
          entropy:,
        )
      Purchase(..purchase, make:)
    }
  }
}

/// A refusal of a buy by the client's code, with nothing to log.
fn refused(code code: Int, logged logged: Set(String)) -> Taken {
  Refused(effects: [Refuse(code:)], logged:)
}

/// The refusal of items that are not placed: the client's `code` for a buy, and for items a
/// command gives one system line, `said` before the items, as no 0x106 is a chat command's
/// answer; a drop is logged as lost, with `lost` as its reason.
fn not_placed(
  kind kind: Kind,
  items_bought items_bought: Int,
  item2_id item2_id: Item2Id,
  logged logged: Set(String),
  code code: Int,
  said said: String,
  lost lost: String,
) -> Taken {
  case kind {
    Bought | BoughtBack(..) | Pushed -> refused(code:, logged:)
    Given ->
      Refused(
        effects: [
          Send(chat.system_line_frame(
            text: said <> quantity_text(items_bought:, item2_id:),
          )),
        ],
        logged:,
      )
    Looted ->
      Refused(
        effects: [
          Log(
            level: LogInfo,
            text: "the drop of "
              <> quantity_text(items_bought:, item2_id:)
              <> " was lost: "
              <> lost,
          ),
        ],
        logged:,
      )
    Taking(..) ->
      Refused(
        effects: [
          Log(
            level: LogInfo,
            text: "the take of "
              <> quantity_text(items_bought:, item2_id:)
              <> " was refused and the item stays held: "
              <> lost,
          ),
        ],
        logged:,
      )
  }
}

/// The items as a system line names them: `3 x Item2 14838`.
fn quantity_text(
  items_bought items_bought: Int,
  item2_id item2_id: Item2Id,
) -> String {
  int.to_string(items_bought) <> " x Item2 " <> int.to_string(item2_id.value)
}

/// The row a held item lacks, which only the inventory's size reads.
fn inventory_row(refusal refusal: inventory.Refusal) -> Refusal {
  case refusal {
    inventory.NoItemRow(item2_id:) -> NoItemRow(item2_id:)
    inventory.EquipCheckBroken(..) ->
      panic as "the inventory's size reads only the rows of the held bags"
  }
}

/// The store's request for the buy.
pub fn request(
  purchase purchase: Purchase,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: SessionEpoch,
) -> store.Request {
  store.Items(store.BuyFromVendor(
    account_id:,
    character_id:,
    session_epoch:,
    currency_type_id: purchase.currency_type_id,
    held: purchase.held,
    cost: purchase.cost,
    grow: purchase.grow,
    make: purchase.make,
    satchel: purchase.satchel,
    item2_id: purchase.item2_id,
    reuse_item_guid: purchase.reuse_item_guid,
  ))
}

/// What the store's answer to a purchase leaves: the items, the amounts held, the buyback list,
/// the satchel, the loot id of the drop a saved take took and the effects, in order.
pub type Answered {
  Answered(
    items: List(HeldItem),
    currencies: Currencies,
    buyback: Buyback,
    satchel: List(store.HeldMaterial),
    took: Result(Int, Nil),
    effects: List(Effect),
  )
}

/// What the store's answer leaves, with `materials` the satchel held before it. A buy back takes
/// its entry off the list, after the items it returns. An answer that saved nothing changes
/// no item, amount, entry or satchel count and takes no drop; a saved one applies the changes
/// the purchase carried and, for a take, names the drop it took from the holder.
pub fn answered(
  tables tables: table_store.Tables,
  purchase purchase: Purchase,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  buyback buyback: Buyback,
  materials materials: List(store.HeldMaterial),
  answer answer: ItemsAnswer,
  now_unix_ms now_unix_ms: Int,
) -> Answered {
  case answer {
    store.Bought(amount:, made:) -> {
      let reason = case purchase.kind {
        Bought -> vendor_reason
        BoughtBack(..) -> buyback_reason
        Given -> cheat_reason
        Pushed -> quest_reason
        Looted | Taking(..) -> loot_reason
      }
      let #(buyback, removal) = case purchase.kind {
        Bought | Given | Pushed | Looted | Taking(..) -> #(buyback, [])
        BoughtBack(buyback_id:, ..) -> #(
          Buyback(
            ..buyback,
            entries: list.filter(buyback.entries, fn(entry) {
              entry.buyback_id != buyback_id
            }),
          ),
          [Send(vendor_sale.removed_frame(buyback_id:))],
        )
      }
      Answered(
        items: list.append(inventory.grown(items:, grow: purchase.grow), made),
        currencies: currency.with_amount(
          currencies:,
          currency_type_id: purchase.currency_type_id,
          total: amount,
        ),
        buyback:,
        satchel: supply_satchel.after(
          held: materials,
          changes: purchase.satchel,
        ),
        took: case purchase.kind {
          Taking(loot_id:) -> Ok(loot_id)
          Bought | BoughtBack(..) | Given | Pushed | Looted -> Error(Nil)
        },
        effects: list.flatten([
          case purchase.kind {
            Given | Pushed | Looted | Taking(..) -> []
            Bought | BoughtBack(..) -> [
              Send(currency.changed_frame(
                currency_type_id: purchase.currency_type_id,
                total: amount,
              )),
            ]
          },
          list.map(
            character_frame.supply_satchel_frames(changes: purchase.satchel),
            Send,
          ),
          list.map(purchase.grow, fn(growth) {
            Send(item_frame.count_changed_frame(
              guid: growth.item_guid,
              count: growth.new_count,
              reason:,
            ))
          }),
          list.map(made, fn(item) {
            Send(item_frame.held_item_frame(
              tables:,
              item:,
              now_unix_ms:,
              reason:,
            ))
          }),
          removal,
          case purchase.kind {
            Given -> [
              Send(chat.system_line_frame(
                text: "gave "
                <> quantity_text(
                  items_bought: purchase.items_bought,
                  item2_id: purchase.item2_id,
                ),
              )),
            ]
            Bought | BoughtBack(..) | Pushed | Looted | Taking(..) -> []
          },
        ]),
      )
    }
    ItemsNotSaved ->
      unsaved(
        purchase:,
        items:,
        currencies:,
        buyback:,
        materials:,
        log: fn() { vendor_trade.not_saved_log(what: not_bought(purchase:)) },
        reply: fn() { vendor_trade.not_saved(what: not_bought(purchase:)) },
      )
    SaveRefused(constraint:) ->
      unsaved(
        purchase:,
        items:,
        currencies:,
        buyback:,
        materials:,
        log: fn() {
          vendor_trade.save_refused_log(
            what: not_bought(purchase:),
            constraint:,
          )
        },
        reply: fn() {
          vendor_trade.save_refused(what: not_bought(purchase:), constraint:)
        },
      )
    store.ItemsSaved
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.CurrencySet(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..) ->
      panic as "the store answers a purchase with Bought, ItemsNotSaved or SaveRefused"
  }
}

/// What a purchase the store did not save leaves: everything as it was. A drop or a take is one
/// log line; a gift is that line and a system line; a buy or a buy back is the vendor's refusal.
fn unsaved(
  purchase purchase: Purchase,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  buyback buyback: Buyback,
  materials materials: List(store.HeldMaterial),
  log log: fn() -> Effect,
  reply reply: fn() -> List(Effect),
) -> Answered {
  Answered(
    items:,
    currencies:,
    buyback:,
    satchel: materials,
    took: Error(Nil),
    effects: case purchase.kind {
      Pushed | Looted | Taking(..) -> [log()]
      Given -> [log(), not_given(purchase:)]
      Bought | BoughtBack(..) -> reply()
    },
  )
}

/// The system line that says the items a command gave were not saved.
fn not_given(purchase purchase: Purchase) -> Effect {
  Send(chat.system_line_frame(
    text: "not given: "
    <> quantity_text(
      items_bought: purchase.items_bought,
      item2_id: purchase.item2_id,
    ),
  ))
}

/// What a buy that was not saved did not do, for the log.
pub fn not_bought(purchase purchase: Purchase) -> String {
  let priced =
    " for "
    <> int.to_string(purchase.cost)
    <> " of currency type "
    <> int.to_string(purchase.currency_type_id)
  let what =
    int.to_string(purchase.items_bought)
    <> " of Item2 "
    <> int.to_string({ purchase.item2_id }.value)
  case purchase.kind {
    Bought -> "the purchase of " <> what <> priced
    BoughtBack(buyback_id:, ..) ->
      "the buy back of entry "
      <> int.to_string(buyback_id)
      <> ", "
      <> what
      <> priced
    Given -> "the gift of " <> what
    Pushed -> "the quest's pushed item, " <> what <> ","
    Looted -> "the drop of " <> what
    Taking(..) -> "the take of " <> what
  }
  <> " was not saved"
}

/// The refusals of a buy the client's checks give and this code does not.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Vendor purchases",
      missing: "the refusals of a stock row's prerequisite (15) and of sold out (13): no source gives any vendor item a prerequisite or a stock limit, so no row has one to check",
    ),
    gap.Entry(
      area: "Vendor purchases",
      missing: "a crafting material bought from a vendor or given as a quest reward goes to the bags, not the supply satchel: only a drop, a take and a gift route to the satchel, and no client code that chooses the place for a bought or rewarded item was found",
    ),
  ]
}
