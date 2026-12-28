//// The player's sale to the open vendor: the client's 0x0166 (one stack, or part of one)
//// and 0x0167 (all junk), a feature of the game connection's rule
//// (genesis_prime/connection/connection) taken from inside 0x038C with the player in the world.
//// The sequence is genesis_prime/character/vendor/vendor_step's.
////
//// ```
//// 0x166 {place, quantity} | 0x167 {} ─▶ take(request, items, currencies, opened, ...)
////                                       ├─ refused ─▶ Refused([Log, Refuse(code)])   nothing asked, nothing changed
////                                       └─ accepted ─▶ Asks(sale) ─▶ the connection asks the store (request(..))
//// the store's answer ─▶ answered(sale, items, currencies, buyback, answer)
////                       Sold(amount, words): items, the currency paid and buyback list updated; a 0xBD per dropped entry the client holds, 0x919, 0xDD, then per stack 0x148 / 0x17F and 0xBA
////                       ItemsNotSaved:   Warning, 0x106 5, nothing changed
////                       SaveRefused(c):  Error naming c, 0x106 5, nothing changed
//// the character then ─▶ the unit's gear copy: a changed worn set sends 0x933, LookChanged and 0x93a
//// ```
////
//// - **The price** is what the client's window shows (`opcode.0x166`, `0x14041bcc0.formula`):
////   per item `item_price.paid(sell_price, vendor sell multiplier)`, and the sale pays that
////   times the quantity, in the price's one currency. The base is the Item2's one SellToVendor
////   amount in its currency when either of its SellToVendor currency type columns is set,
////   else the computed buy price times GameFormula 1026 (0.15) in credits, at least 1
////   (`0x14040d160`; `item_price.sell_price`). A credit price is scaled by the vendor's sell
////   multiplier, a price in another currency is paid as the row gives it. A damaged item's
////   credit price is then lowered by what its repair costs, never below 0
////   (`0x14041bcc0.formula`); the check of whether the vendor buys it reads the price
////   before that (`0x1403d6a10`), so a sale that pays 0 goes through.
//// - **The checks, in the order of the client's CheckVendorSell** (`0x1403d3a60`, with
////   `0x1403d6a10` for the item), each a 0x106 with its code
////   (`GameLib.CodeEnumGenericError`); the first that fails answers:
////   1. no vendor window is open on the connection: 16 Vendor_NotAVendor, logged
////   2. the player holds a crowd control state that takes its actions away: 60, logged
////   3. the player is dead: 2 PlayerBusy, logged
////   4. the window's own checks, the unit gone from the picture, not a creature, without
////      stock, Hostile: 59, 16, 16 or 62, logged (`interaction.vendor_opened` with no
////      window reach: the sale's only range is the last check); the vendor dead is 23; then
////      the vendor holding such a state: 61, logged
////   5. the quantity is 0: 24 Vendor_NoQuantity
////   6. no held item at the place: 18 Vendor_BadItemRec, logged (the client sends nothing then)
////   7. the quantity is over the stack's count, a count of 0 reading as 1: 19
////   8. the item does not stack and the quantity is over 1: 11 Vendor_StackSize
////   9. a bank place (location 2 or 3): 23
////   10. a worn bag, location 0 with the bag's joined flag: 25 Vendor_BagIsNotEmpty, logged
////       (a worn item that is not a bag is sold: `0x1403d6a10` has no check for it)
////   11. the item is not sellable (`item_property.sellable`) or its shown price is 0: 23
////   12. the vendor is beyond 6.0 between the two edges, the sale's own range
////       (`opcode.0x166`): 17 Vendor_TooFar, logged
////   Then the refusal the client has no check for, 23 and logged, runs after all of the
////   above: a location the client has no check for (4 and up). The logged cases
////   are a modified or stale client, or a case this server does not read: each reason is a warning
////   the first time on the connection and a debug line after, and the connection goes on,
////   as the buy's cases do.
//// - **Junk** (0x167) sells every held item of Item2Category 94
////   (`lua.Item.CodeEnumItem2Category.Junk`) in the usable inventory that passes check 11
////   and is priced in credits, whole, in bag-index order, in one statement; the others stay.
////   A body that is not empty ends the connection. With nothing to sell nothing is sent.
////   The window's checks and the quantity's apply to it.
//// - **What the sale and the buy share** is genesis_prime/character/vendor/vendor_trade's: the window
////   open and the player and vendor alive (the codes differ: 2 and 23 here, 57 and 16 in
////   the buy), the logged refusal, and the store's failed answers.
//// - **The cap** is the currency's (`currency.cap`), where it has one: the new total is
////   clamped to it and the excess is lost; a total already at the cap stays there and the sale
////   goes through (`currency.added`). A buyback entry carries the amount the sale paid for its
////   stack, in the sale's currency, before the clamp.
//// - **The store's answer** decides the reply, so storage and the client agree after it:
////   `ItemsNotSaved` and `SaveRefused` leave the items, currencies and buyback list as they were
////   and answer 0x106 code 5 DbFailure. A store that is unavailable, not running or past its
////   deadline ends the connection with reason 8, which the connection decides.
//// - **The answer's frames**: 0x919 with the currency's kind (type - 1) and the new total
////   once, then a 0xDD of the amount gained when the total rose, which prints "You receive X"
////   (`currency.total_frames`, `opcode.0xdd.with_0x919`), then for each stack sold 0x148 (whole) or 0x17F (part) with the reason 7
////   (Vendor), which makes the client show "Sold <item>" (`lua.Vendor.respond_alerts`), and
////   a 0xBA that adds the entry to the buyback list (`opcode.0xba.price`), naming the
////   currency, the entry's id `buyback.next_id` and up. A worn item sold changes the worn
////   set, which the unit's copy of the gear sends on (genesis_prime/unit/player/copy).
//// - **The list** is `character.State.buyback`, oldest first, each entry with the id it was added
////   with: a buy back (genesis_prime/character/vendor/vendor_purchase) takes one off, a vendor window
////   opening sends the whole of it (0xBC), and the Holocrypt's join keeps it
////   (`world_entry.Joining`). It lives in the connection: a play starts it empty.
//// - **The list's cap** is `buyback_cap`, the most entries one 0xBC carries inside a wrapper
////   (the server's guess: the client holds any number, `opcode.0xba.price`). A sale that
////   takes the list over it drops the oldest entries off the front, and the client is
////   sent a 0xBD for each dropped entry it holds (`opcode.0xbd`: the handler 0x1403b88d0 removes
////   the entry of that id and raises BuybackItemsUpdated), before the sale's own frames. A
////   stack of the sale itself that is dropped is never sent: no 0xBA and no 0xBD. A dropped id is
////   never given again, so the client cannot ask to buy it back (`vendor_purchase`
////   refuses an id not on the list).
////
//// | Point | What happens |
//// |---|---|
//// | the held item's Item2 row, or a table row its price reads, is missing | the connection ends (`NoItemRow`) |
//// | GameFormula 1026 has no row | the load fails (`requirements`) |
//// | the item's Item2 row has an amount in both sell slots | the connection ends (`NoItemRow`) |
//// | the store changes nothing or refuses a place | 0x106 5, a log line, items, currencies and buyback as before |
//// | the connection ends while the store works | the store finishes or rolls back; the next login loads whichever |

import genesis_prime/character/interaction
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/inventory
import genesis_prime/character/vendor/item_price
import genesis_prime/character/vendor/vendor
import genesis_prime/character/vendor/vendor_trade.{
  type Effect, type Refusal, Declined, NoItemRow, Refuse, Send,
}
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/buyback_added
import genesis_prime/data/message/buyback_entry
import genesis_prime/data/message/buyback_list.{BuybackList}
import genesis_prime/data/message/buyback_removed
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/message/vendor_sale.{type VendorSale} as vendor_sale_message
import genesis_prime/data/message/vendor_sell_junk.{type VendorSellJunk} as vendor_sell_junk_message
import genesis_prime/data/table/id.{type Item2Id, Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/encrypted_frame
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type ItemsAnswer,
  type SessionEpoch, ItemsNotSaved, SaveRefused, Sold,
}
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/buyback.{
  type Buyback, type BuybackEntry, Buyback, BuybackEntry,
}
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/item_refund
import genesis_prime/shared/item/sent_words
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/unit_facts.{type Facts, type OwnLife}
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

/// The id of the message that sells one stack or part of one.
pub const sale_message_id = vendor_sale_message.message_id

/// The id of the message that sells all junk.
pub const junk_message_id = vendor_sell_junk_message.message_id

/// A sale message of the client, read.
pub type Asked {
  /// 0x0166: `quantity` items of the stack at a place.
  StackAsked(request: VendorSale)
  /// 0x0167: every junk stack.
  JunkAsked(request: VendorSellJunk)
}

/// One stack a sale sells from: the held stack (`item_guid`, its Item2, the location it is
/// held at and the count it is held with), how many of its items are sold, and what the vendor
/// pays for them in the sale's currency, before the cap.
pub type SoldItem {
  SoldItem(
    item_guid: Int,
    item2_id: Item2Id,
    location: Int,
    held_count: Int,
    sold_count: Int,
    paid: Int,
  )
}

/// A sale the rule accepted and the store is asked for: the unit it was made at, each stack
/// sold in bag-index order (at least one, `first` and `rest`), the currency the stacks are
/// paid in, what is held of it when the sale was taken (which fences the store's statement)
/// and what is held of it after the sale, capped.
pub type Sale {
  Sale(
    unit_id: Int,
    first: SoldItem,
    rest: List(SoldItem),
    currency_type_id: Int,
    held: Int,
    after: Int,
  )
}

/// What the rule makes of a sale message the client sent, with the log keys met so far.
pub type Taken {
  /// The sale breaks a check, or has nothing to sell: the effects answer it and nothing is
  /// asked or changed.
  Refused(effects: List(Effect), logged: Set(String))
  /// The sale passes every check: the store is asked for it.
  Asks(sale: Sale, logged: Set(String))
}

/// What a request asks to sell, once its body is read.
type Wanted {
  /// `quantity` of the stack at a place.
  Part(place: ItemPlace, quantity: Int)
  /// Every junk stack.
  Junk
}

/// The stacks a request sells, or the answer that stops it.
type Picked {
  /// The stacks the client's own checks let through, which may be none, and the one
  /// currency they are paid in.
  Picked(currency_type_id: Int, stacks: List(SoldItem))
  /// A sale the client's checks before the range refuse, with their code.
  Stopped(taken: Taken)
  /// A sale at a location the client's checks let through but the server holds no item at:
  /// it is refused with 23 once the range check has passed, since the client's checks come
  /// first.
  Withheld(reason: String, text: String)
}

/// How the sale words and codes the refusals of its window and player: a dead player is 2
/// (PlayerBusy) and a dead vendor 23 (`opcode.0x166`), and the window's reach does not apply,
/// as the sale's own range is checked last.
const trade =
  vendor_trade.Trade(
    key: "sell",
    verb: "sells to",
    refused: "the sale",
    dead_player_code: 2,
    dead_vendor_code: 23,
    reach: interaction.SkipReach,
    control: vendor_trade.CheckControl,
  )

/// The client's code for a place that holds no item (Vendor_BadItemRec).
const bad_item_rec = 18

/// The client's code for a worn bag (Vendor_BagIsNotEmpty).
const bag_is_not_empty = 25

/// The client's code for a sale of a quantity of 0 (Vendor_NoQuantity).
const no_quantity = 24

/// The client's code for a quantity over the stack's count.
const over_the_count = 19

/// The client's code for more than one of an item that does not stack (Vendor_StackSize).
const stack_size = 11

/// The client's code for an item the vendor will not buy, a bank place and a dead vendor,
/// and the server's for a location it holds no item at.
const wont_buy = 23

/// The client's code for a vendor beyond the sale's range (Vendor_TooFar).
const too_far = 17

/// The reason a vendor sale's items are shown for (Item.CodeEnumItemUpdateReason 7,
/// Vendor): the client shows "Sold <item>".
const vendor_reason = 7

/// The bank's second location (`0x1403d6a10`: the bank and this one, 2 and 3, are refused
/// with 23). A stack in the realm bank is refused as they are.
const bank_vault_location = 3

/// Item2Category Junk (`lua.Item.CodeEnumItem2Category`).
const junk_category = 94

/// The distance between the two edges the sale's sender allows (`opcode.0x166`: 0 to 6.0).
const sale_range = 6.0

/// What the client's sale message is answered with: a refusal with the code of the first
/// check it breaks, or the store's ask.
pub fn take(
  asked asked: Asked,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  opened opened: Option(vendor.Opened),
  life life: OwnLife,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  vendors vendors: vendor.Vendors,
  now_unix_ms now_unix_ms: Int,
  logged logged: Set(String),
) -> Result(Taken, Refusal) {
  let wanted = wanted(asked:)
  let label = label(asked:)
  case
    vendor_trade.opened(
      trade:,
      label:,
      opened:,
      life:,
      player:,
      facts:,
      tables:,
      vendors:,
      logged:,
    )
  {
    Error(Declined(effects:, logged:)) -> Ok(Refused(effects:, logged:))
    Ok(window) ->
      sold_to(
        wanted:,
        label:,
        window:,
        items:,
        currencies:,
        player:,
        facts:,
        tables:,
        now_unix_ms:,
        logged:,
      )
  }
}

/// What the request sells.
fn wanted(asked asked: Asked) -> Wanted {
  case asked {
    StackAsked(request:) ->
      Part(place: request.place, quantity: request.quantity)
    JunkAsked(..) -> Junk
  }
}

/// The message a request is, for the log.
fn label(asked asked: Asked) -> String {
  case asked {
    StackAsked(..) -> "0x0166"
    JunkAsked(..) -> "0x0167"
  }
}

/// The sale of the open vendor's window: the stacks the request sells, the vendor in the
/// sale's range and the credits they bring.
fn sold_to(
  wanted wanted: Wanted,
  label label: String,
  window window: vendor.Opened,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  logged logged: Set(String),
) -> Result(Taken, Refusal) {
  use picked <- result.try(case wanted {
    Part(place:, quantity:) ->
      part(
        place:,
        quantity:,
        label:,
        vendor: window.vendor,
        items:,
        tables:,
        now_unix_ms:,
        logged:,
      )
    Junk -> junk(vendor: window.vendor, items:, tables:, now_unix_ms:)
  })
  case picked {
    Stopped(taken:) -> Ok(taken)
    Picked(stacks: [], ..) -> Ok(Refused(effects: [], logged:))
    Picked(currency_type_id:, stacks: [first, ..rest]) ->
      Ok(case in_range(window:, player:, facts:, tables:) {
        False -> beyond_range(label:, unit_id: window.unit_id, logged:)
        True ->
          asked(
            unit_id: window.unit_id,
            currency_type_id:,
            first:,
            rest:,
            currencies:,
            tables:,
            logged:,
          )
      })
    Withheld(reason:, text:) ->
      Ok(case in_range(window:, player:, facts:, tables:) {
        False -> beyond_range(label:, unit_id: window.unit_id, logged:)
        True -> refused_logged(reason:, text:, code: wont_buy, logged:)
      })
  }
}

/// Whether the vendor is within the sale's range of the player, between the two edges: the
/// last check of the client's (`0x1403d3a60`).
fn in_range(
  window window: vendor.Opened,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Bool {
  let assert Ok(unit_facts.Creature(talkable: unit_facts.Talkable(
    place:,
    hit_radius:,
    ..,
  ))) = dict.get(facts.units, window.unit_id)
    as "vendor_trade.opened passed, so the vendor's unit is a shown creature"
  interaction.within(
    player:,
    tables:,
    place:,
    unit_radius: hit_radius,
    range: sale_range,
  )
}

/// The answer for a vendor beyond the sale's range.
fn beyond_range(
  label label: String,
  unit_id unit_id: Int,
  logged logged: Set(String),
) -> Taken {
  refused_logged(
    reason: "beyond the sale's range",
    text: label
      <> " sells to unit "
      <> int.to_string(unit_id)
      <> ", which is more than the sale's "
      <> float.to_string(sale_range)
      <> " from the player between the two edges: the client would refuse the sale with code "
      <> int.to_string(too_far)
      <> ", so the server answers that",
    code: too_far,
    logged:,
  )
}

/// The sale the store is asked for: the stacks picked, the amount held of their currency
/// and the total they come to once the price is paid and the cap applied.
fn asked(
  unit_id unit_id: Int,
  currency_type_id currency_type_id: Int,
  first first: SoldItem,
  rest rest: List(SoldItem),
  currencies currencies: Currencies,
  tables tables: table_store.Tables,
  logged logged: Set(String),
) -> Taken {
  let held = currency.held(currencies:, currency_type_id:)
  let paid =
    list.fold([first, ..rest], 0, fn(total, stack) { total + stack.paid })
  Asks(
    sale: Sale(
      unit_id:,
      first:,
      rest:,
      currency_type_id:,
      held:,
      after: currency.added(
        held:,
        paid:,
        cap: currency.cap(tables:, currency_type_id:),
      ),
    ),
    logged:,
  )
}

/// The stack at a place, sold in part or whole, or the answer for the first check it breaks,
/// in the order of the client's (`0x1403d3a60`, `0x1403d6a10`).
fn part(
  place place: ItemPlace,
  quantity quantity: Int,
  label label: String,
  vendor stock: vendor.Vendor,
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  logged logged: Set(String),
) -> Result(Picked, Refusal) {
  use <- bool.guard(quantity == 0, Ok(stopped(code: no_quantity, logged:)))
  case item_lookup.held_at(items:, place:) {
    Error(Nil) ->
      Ok(stopped_logged(
        reason: "no item",
        text: label
          <> " sells from location "
          <> int.to_string(place.location)
          <> " bag index "
          <> int.to_string(place.bag_index)
          <> ", where the player holds no item: the client sends nothing for an empty place, so the server answers "
          <> int.to_string(bad_item_rec),
        code: bad_item_rec,
        logged:,
      ))
    Ok(item) ->
      checked(
        item:,
        quantity:,
        label:,
        vendor: stock,
        tables:,
        now_unix_ms:,
        logged:,
      )
  }
}

/// The stack at a place, sold for `quantity`, or the answer for the first of the count,
/// stacking, bank, bag, sellable and price checks it breaks. A stack at a location the
/// client's checks let through but the server holds no item at is `Withheld`.
fn checked(
  item item: HeldItem,
  quantity quantity: Int,
  label label: String,
  vendor stock: vendor.Vendor,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  logged logged: Set(String),
) -> Result(Picked, Refusal) {
  let Item2Id(raw_id) = item.item2_id
  let no_row = NoItemRow(item2_id: item.item2_id)
  // A held count of 0 reads as 1 (`0x1403d6a10`).
  use <- bool.guard(
    quantity > int.max(1, item.stack_count),
    Ok(stopped(code: over_the_count, logged:)),
  )
  use limit <- result.try(
    item_property.stack_limit(tables:, item2_id: raw_id)
    |> result.replace_error(no_row),
  )
  use <- bool.guard(
    option.is_none(limit) && quantity > 1,
    Ok(stopped(code: stack_size, logged:)),
  )
  use <- bool.guard(
    item.location == bank_place.bank_location
      || item.location == bank_vault_location
      || item.location == bank_place.realm_bank_location,
    Ok(stopped(code: wont_buy, logged:)),
  )
  use bag <- result.try(
    item_property.bag_size(tables:, item2_id: raw_id)
    |> result.replace_error(no_row),
  )
  use <- bool.guard(
    item.location == bank_place.worn_location && option.is_some(bag),
    Ok(stopped_logged(
      reason: "worn bag",
      text: label
        <> " sells the worn bag Item2 "
        <> int.to_string(raw_id)
        <> ": the client refuses a worn bag with code "
        <> int.to_string(bag_is_not_empty)
        <> ", so the server answers that",
      code: bag_is_not_empty,
      logged:,
    )),
  )
  use paying <- result.try(each_pays(
    item:,
    vendor: stock,
    tables:,
    now_unix_ms:,
  ))
  case paying, item.location {
    None, _ -> Ok(stopped(code: wont_buy, logged:))
    Some(_), location
      if location != bank_place.worn_location
      && location != bank_place.inventory_location
    ->
      Ok(Withheld(
        reason: "unknown location",
        text: label
          <> " sells from location "
          <> int.to_string(location)
          <> ", which the client's checks do not name and the server holds no item at, so the server answers "
          <> int.to_string(wont_buy),
      ))
    Some(price), location ->
      Ok(
        Picked(currency_type_id: price.currency_type_id, stacks: [
          SoldItem(
            item_guid: item.item_guid,
            item2_id: item.item2_id,
            location:,
            held_count: item.stack_count,
            sold_count: quantity,
            paid: price.amount * quantity,
          ),
        ]),
      )
  }
}

/// What the vendor pays for one of the item, in the currency of its price, or `None` when it
/// will not buy it or its price is nothing: an item with an open refund is sold back at its
/// refund's unit price whatever its row says (the client's CheckItemSellable returns before it
/// reads the row's price,
/// `0x1403d6a10`, and `0x14041bcc0` takes the item's own price while bit 3 is clear and the price
/// holds an amount); any other item is bought only when its row is sellable, at the row's price.
fn each_pays(
  item item: HeldItem,
  vendor stock: vendor.Vendor,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
) -> Result(Option(item_price.Price), Refusal) {
  let Item2Id(raw_id) = item.item2_id
  let no_row = NoItemRow(item2_id: item.item2_id)
  use sellable <- result.try(
    item_property.sellable(tables:, item2_id: raw_id)
    |> result.replace_error(no_row),
  )
  use price <- result.try(
    case item_refund.open(words: item.words, now_unix_ms:), sellable {
      Some(refund), _ ->
        Ok(
          Some(item_price.Price(
            currency_type_id: refund.currency_type_id,
            amount: refund.unit_price,
          )),
        )
      None, False -> Ok(None)
      None, True ->
        item_price.sell_price(
          tables:,
          item2_id: item.item2_id,
          crafted: item.words.crafted,
        )
        |> result.map(Some)
        |> result.replace_error(no_row)
    },
  )
  let bought =
    option.then(price, fn(price) {
      let paid = item_price.paid(price:, multiplier: stock.sell_multiplier)
      case paid.amount {
        0 -> None
        _ -> Some(paid)
      }
    })
  case bought {
    Some(paid) ->
      less_repair(paid:, item:, tables:)
      |> result.map(Some)
      |> result.replace_error(no_row)
    None -> Ok(None)
  }
}

/// What the vendor pays for one of a damaged item: a credit price less the item's repair
/// cost, never below 0; a price in another currency is not lowered (`0x14041bcc0.formula`).
fn less_repair(
  paid paid: item_price.Price,
  item item: HeldItem,
  tables tables: table_store.Tables,
) -> Result(item_price.Price, item_price.PriceError) {
  use <- bool.guard(!item_price.is_credit_price(price: paid), Ok(paid))
  use cost <- result.map(item_price.repair_cost(
    tables:,
    item2_id: item.item2_id.value,
    crafted: item.words.crafted,
    lost: item.words.durability_lost,
  ))
  item_price.Price(..paid, amount: int.max(0, paid.amount - cost))
}

/// Every junk stack of the usable inventory the vendor pays for, whole, in bag-index order.
fn junk(
  vendor stock: vendor.Vendor,
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
) -> Result(Picked, Refusal) {
  items
  |> list.filter(fn(item) { item.location == bank_place.inventory_location })
  |> list.sort(fn(a, b) { int.compare(a.bag_index, b.bag_index) })
  |> list.try_map(fn(item) {
    junk_stack(item:, vendor: stock, tables:, now_unix_ms:)
  })
  |> result.map(fn(stacks) {
    Picked(
      currency_type_id: currency.credits_type,
      stacks: option.values(stacks),
    )
  })
}

/// The whole stack as a sold stack when it is junk, sellable and paid for.
fn junk_stack(
  item item: HeldItem,
  vendor stock: vendor.Vendor,
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
) -> Result(Option(SoldItem), Refusal) {
  let no_row = NoItemRow(item2_id: item.item2_id)
  use row <- result.try(
    item2.get(tables:, id: item.item2_id) |> result.replace_error(no_row),
  )
  use <- bool.guard(row.item2_category_id != junk_category, Ok(None))
  use paying <- result.try(each_pays(
    item:,
    vendor: stock,
    tables:,
    now_unix_ms:,
  ))
  let credited =
    option.then(paying, fn(price) {
      case item_price.is_credit_price(price:) {
        True -> Some(price)
        False -> None
      }
    })
  let count = int.max(1, item.stack_count)
  Ok(
    option.map(credited, fn(price) {
      SoldItem(
        item_guid: item.item_guid,
        item2_id: item.item2_id,
        location: item.location,
        held_count: item.stack_count,
        sold_count: count,
        paid: price.amount * count,
      )
    }),
  )
}

/// A refusal of a sale by the client's code, with nothing to log.
fn stopped(code code: Int, logged logged: Set(String)) -> Picked {
  Stopped(taken: Refused(effects: [Refuse(code:)], logged:))
}

/// A refusal of a sale that a client following its own code never sends, or that this
/// server cannot yet make, with a line to log once for each reason on the connection.
fn stopped_logged(
  reason reason: String,
  text text: String,
  code code: Int,
  logged logged: Set(String),
) -> Picked {
  Stopped(taken: refused_logged(reason:, text:, code:, logged:))
}

fn refused_logged(
  reason reason: String,
  text text: String,
  code code: Int,
  logged logged: Set(String),
) -> Taken {
  let Declined(effects:, logged:) =
    vendor_trade.refused_logged(trade:, reason:, text:, code:, logged:)
  Refused(effects:, logged:)
}

/// The store's request for the sale: the character's currency and items in one change.
pub fn request(
  sale sale: Sale,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: SessionEpoch,
) -> store.Request {
  store.Items(store.SellToVendor(
    account_id:,
    character_id:,
    session_epoch:,
    currency_type_id: sale.currency_type_id,
    held: sale.held,
    after: sale.after,
    sold: list_sold(sale:),
  ))
}

/// The most entries the buyback list holds: the most that one 0xBC carries inside a
/// wrapper (`encrypted_frame.largest_inner_body`), whose bits come from the schema's
/// `buyback_entry` (`opcode.0xbc`). The client has no limit (`opcode.0xba.price`) and a
/// 0xBC over the wrapper cannot be sent, so the server holds the oldest sales off the list
/// past it; the number is the server's guess.
pub fn buyback_cap() -> Int {
  let listing = fn(count) {
    bit_array.byte_size(bit_stream.must(
      BuybackList(entries: list.repeat(
        entry_message(entry: sample_entry(), sent: sent_words.none),
        count,
      )),
      buyback_list.encode,
    ))
  }
  // 8 entries are a whole number of bytes, so the bytes they add are one entry's bits.
  let entry_bits = listing(8) - listing(0)
  { encrypted_frame.largest_inner_body() * 8 - listing(0) * 8 } / entry_bits
}

/// An entry to measure the codec's size with.
fn sample_entry() -> BuybackEntry {
  BuybackEntry(
    buyback_id: 0,
    item2_id: Item2Id(0),
    item_guid: 0,
    quantity: 0,
    words: store.plain_words,
    currency_type_id: 0,
    amount: 0,
  )
}

/// What the store's answer leaves: the items, the amounts held, the buyback list and the
/// effects, in order.
pub fn answered(
  tables tables: table_store.Tables,
  sale sale: Sale,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  buyback buyback: Buyback,
  answer answer: ItemsAnswer,
) -> #(List(HeldItem), Currencies, Buyback, List(Effect)) {
  answered_within(
    tables:,
    cap: buyback_cap(),
    sale:,
    items:,
    currencies:,
    buyback:,
    answer:,
  )
}

/// `answered` with the buyback list held to `cap` entries. A sold stack is appended to the
/// list, then the oldest entries drop off the front while the list is over `cap`: the
/// client is sent a 0xBD (`opcode.0xbd`) for each dropped entry it holds, before the sale's
/// other frames, and no 0xBA for a stack of the sale that is itself dropped. An id is never
/// given twice.
pub fn answered_within(
  tables tables: table_store.Tables,
  cap cap: Int,
  sale sale: Sale,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  buyback buyback: Buyback,
  answer answer: ItemsAnswer,
) -> #(List(HeldItem), Currencies, Buyback, List(Effect)) {
  case answer {
    Sold(amount:, words:) -> {
      let stacks = [sale.first, ..sale.rest]
      let entries =
        list.index_map(stacks, fn(stack, position) {
          let assert Ok(word) =
            list.find(words, fn(word) { word.item_guid == stack.item_guid })
            as "the store answers a sale with the word, charges and flags byte of each stack it sold"
          // The row's loss is behind the character's by any wear no place save has written.
          let lost =
            list.find(items, fn(item) { item.item_guid == stack.item_guid })
            |> result.map(fn(item) { item.words.durability_lost })
            |> result.unwrap(word.words.durability_lost)
          BuybackEntry(
            buyback_id: buyback.next_id + position,
            item2_id: stack.item2_id,
            item_guid: stack.item_guid,
            quantity: stack.sold_count,
            words: store.ItemWords(..word.words, durability_lost: lost),
            currency_type_id: sale.currency_type_id,
            amount: stack.paid,
          )
        })
      let held = list.length(buyback.entries)
      let over = int.max(0, held + list.length(entries) - cap)
      let #(dropped, left) =
        list.split(list.append(buyback.entries, entries), over)
      // The first `over - held` entries of the sale are dropped before the client hears of them.
      let unheard = int.max(0, over - held)
      #(
        inventory.lowered(items:, taken: list.map(stacks, sold_stack)),
        currency.with_amount(
          currencies:,
          currency_type_id: sale.currency_type_id,
          total: amount,
        ),
        Buyback(next_id: buyback.next_id + list.length(stacks), entries: left),
        list.flatten([
          list.map(list.take(dropped, held), fn(entry) {
            Send(removed_frame(buyback_id: entry.buyback_id))
          }),
          list.map(
            currency.total_frames(
              currency_type_id: sale.currency_type_id,
              before: sale.held,
              total: amount,
            ),
            Send,
          ),
          list.flat_map(
            list.index_map(list.zip(stacks, entries), fn(pair, position) {
              #(pair.0, pair.1, position >= unheard)
            }),
            fn(heard) {
              let #(stack, entry, listed) = heard
              case listed {
                True -> [
                  Send(stack_frame(stack:)),
                  Send(buyback_frame(tables:, entry:)),
                ]
                False -> [Send(stack_frame(stack:))]
              }
            },
          ),
        ]),
      )
    }
    ItemsNotSaved -> #(
      items,
      currencies,
      buyback,
      vendor_trade.not_saved(what: not_sold(sale:)),
    )
    SaveRefused(constraint:) -> #(
      items,
      currencies,
      buyback,
      vendor_trade.save_refused(what: not_sold(sale:), constraint:),
    )
    store.ItemsSaved
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.TurnedIn(..)
    | store.CurrencySet(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..) ->
      panic as "the store answers a sale with Sold, ItemsNotSaved or SaveRefused"
  }
}

/// The frame that takes a whole stack away, or gives a part-sold stack its count, shown for
/// the reason Vendor.
fn stack_frame(stack stack: SoldItem) -> Frame {
  inventory.lowered_frame(stack: sold_stack(stack:), reason: vendor_reason)
}

/// The 0xBA that adds the entry to the client's Buyback list (`opcode.0xba.price`).
fn buyback_frame(
  tables tables: table_store.Tables,
  entry entry: BuybackEntry,
) -> Frame {
  let body =
    bit_stream.must(
      buyback_added.BuybackAdded(entry: buyback_entry_message(tables:, entry:)),
      buyback_added.encode,
    )
  frame.Frame(message_id: buyback_added.message_id, body:)
}

/// The 0xBD that takes an entry off the client's Buyback list (`opcode.0xbd`).
pub fn removed_frame(buyback_id buyback_id: Int) -> Frame {
  let body =
    bit_stream.must(
      buyback_removed.BuybackRemoved(buyback_id:),
      buyback_removed.encode,
    )
  frame.Frame(message_id: buyback_removed.message_id, body:)
}

/// An entry of the buyback list as the client's 0xBA and 0xBC carry it: the amount paid is
/// its first amount, in its first currency type, the random-stat word, the core and the five
/// multipliers are the sold item's (`opcode.0xba.random_stats`; 1.0 each for an item no one
/// crafted), its eight rune ids are the runes in the sold item's slots, 0 past the last, and
/// every other field the client's code gives no use is 0 (`opcode.0xba.price`).
pub fn buyback_entry_message(
  tables tables: table_store.Tables,
  entry entry: BuybackEntry,
) -> buyback_entry.BuybackEntry {
  entry_message(
    entry:,
    sent: sent_words.of(
      tables:,
      item2_id: entry.item2_id,
      item_guid: entry.item_guid,
      words: entry.words,
    ),
  )
}

/// `buyback_entry_message` with the two item words `sent`.
fn entry_message(
  entry entry: BuybackEntry,
  sent sent: sent_words.SentWords,
) -> buyback_entry.BuybackEntry {
  let Item2Id(item_id) = entry.item2_id
  // The client multiplies each fixed-budget stat point by its multiplier, so an item no
  // one crafted sends 1.0 (`opcode.0xba.random_stats`).
  let #(first, second, third, fourth, fifth) =
    sent_words.five_multipliers(sent:)
  let rune = fn(slot) {
    list.drop(sent.rune_item_ids, slot) |> list.first |> result.unwrap(0)
  }
  buyback_entry.BuybackEntry(
    buyback_id: entry.buyback_id,
    item_id:,
    quantity: entry.quantity,
    random_stats: sent.random_stats,
    rune_slots: sent.rune_slots,
    field_6: 0,
    field_7: 0,
    budget_item_id: sent.core_item2_id,
    multiplier_1: first,
    multiplier_2: second,
    multiplier_3: third,
    multiplier_4: fourth,
    multiplier_5: fifth,
    socketed_rune_item_id_1: rune(0),
    socketed_rune_item_id_2: rune(1),
    socketed_rune_item_id_3: rune(2),
    socketed_rune_item_id_4: rune(3),
    socketed_rune_item_id_5: rune(4),
    socketed_rune_item_id_6: rune(5),
    socketed_rune_item_id_7: rune(6),
    socketed_rune_item_id_8: rune(7),
    amount_1: entry.amount,
    amount_2: 0,
    currency_type_1: entry.currency_type_id,
    currency_type_2: 0,
    field_26: 0,
  )
}

/// A sentence that says which sale was not saved, for the log.
pub fn not_sold(sale sale: Sale) -> String {
  let stacks =
    [sale.first, ..sale.rest]
    |> list.map(fn(stack) {
      int.to_string(stack.sold_count)
      <> " of Item2 "
      <> int.to_string({ stack.item2_id }.value)
    })
    |> string.join(", ")
  "the sale of "
  <> stacks
  <> " for "
  <> int.to_string(sale.after - sale.held)
  <> " of currency type "
  <> int.to_string(sale.currency_type_id)
  <> " was not saved"
}

/// What the tables must hold at load for a sale: the sell fraction.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the server's sell price fraction",
      id: item_price.sell_fraction_formula,
    ),
  ]
}

/// The stacks of the sale as the store's request names them.
fn list_sold(sale sale: Sale) -> List(store.SoldStack) {
  list.map([sale.first, ..sale.rest], fn(stack) { sold_stack(stack:) })
}

/// One stack of the sale as the store's request names it.
fn sold_stack(stack stack: SoldItem) -> store.SoldStack {
  store.SoldStack(
    item_guid: stack.item_guid,
    location: stack.location,
    held_count: stack.held_count,
    sold_count: stack.sold_count,
  )
}

/// The refusals of a sale the client's checks give and this code does not.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Vendor sales",
      missing: "The buyback list holds at most what one 0xBC carries inside a wrapper, a server's guess because the client holds any number of entries; a sale past it drops the oldest entries off the list, and the player cannot buy those back.",
    ),
  ]
}
