//// The player's item store: the client's catalog request, its purchases and its purchase
//// history. A pure rule: the request, the catalog the server started with and the buyer in, the
//// frames, log lines and what to ask the store out. The character's rule asks the store and
//// tells the client its answer.
////
//// ```
//// 0x82D ─▶ 0x988 (categories), 0x98B (tiles, in parts), 0x987
////          (no offer, or asked too often: 0x98A 0)
//// 0x82A ─▶ judged ─▶ refused: 0x98C, no (and 0x989 when the catalog is old)
////                └▶ passes: ask `BuyOffer` ─▶ 0x975 per entry, 0x966 (a currency among them),
////                                             0x966 (the paid total), 0x98C, yes
////                                          └▶ too dear: 0x966 (the true total), 0x98C, no
//// 0x82E ─▶ ask `ListPurchases` ─▶ 0x98E, the newest first
//// 0x828 ─▶ 0x98C, no
//// ```
////
//// - **A purchase is checked in this order**, and the first that fails names the number of
////   0x98C (the window shows one text for all): the offer is listed; it has a price in that
////   currency; the price sent is the price shown; the quantity is 1; the realm and character are
////   the player's; every entitlement its rows ask for is held; something in it can still be
////   taken (`account_inventory.allowed`); the inventory holds at most `most_entries` after it.
////   The balance is the database's to judge, in the purchase's one transaction.
//// - **One thing that can still be taken sells the whole offer** at its full price, as the
////   client's window does (`Storefront.already_owned`): the others stay in the inventory, and
////   their take is refused.
//// - **Every offer and price ends 14 days after the answer** that carries it: the client
////   drops what has ended, so an end of 0 would empty the store.
//// - **What happens at each failure point:**
////
//// | Point | What happens |
//// |---|---|
//// | no list is imported | 0x98A 0, and the window says the catalog is unavailable |
//// | a slow player | a part of 16,000 bytes needs about 8 KB a second, or the write closes the connection as for any frame |
//// | the connection ends during the answer | nothing is held outside it; the next open asks again |
//// | an offer ends while the client holds it | the client drops it; a new request gives 14 more days |
//// | the server restarted with other prices | the old price is refused and 0x989 has the client ask again |
//// | a second click while a purchase is out | the character takes no message while it asks, so it is judged after it, on the new balance |
//// | the connection ends or the store gives no answer during a purchase | the transaction committed or did not; the next login shows which |
//// | the request is sent many times | `request_burst` are answered at once and then `requests_a_second`; each one over that gets 0x98A 0, whose button asks again, and the client keeps the catalog it holds (`opcode.0x98a`) |

import genesis_prime/character/account_inventory
import genesis_prime/character/item_store/store_catalog.{type Catalog}
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_store_asked.{type ItemStoreAsked}
import genesis_prime/data/message/store_catalog_begin.{StoreCatalogBegin}
import genesis_prime/data/message/store_catalog_end
import genesis_prime/data/message/store_catalog_offers.{StoreCatalogOffers}
import genesis_prime/data/message/store_catalog_outdated
import genesis_prime/data/message/store_error.{StoreError}
import genesis_prime/data/message/store_error_code
import genesis_prime/data/message/store_offer.{StoreOffer}
import genesis_prime/data/message/store_offer_group.{
  type StoreOfferGroup, StoreOfferGroup,
}
import genesis_prime/data/message/store_offer_price.{StoreOfferPrice}
import genesis_prime/data/message/store_purchase.{type StorePurchase}
import genesis_prime/data/message/store_purchase_history.{StorePurchaseHistory}
import genesis_prime/data/message/store_purchase_result.{StorePurchaseResult}
import genesis_prime/data/message/store_purchase_row.{StorePurchaseRow}
import genesis_prime/data/table/account_item
import genesis_prime/data/table/id.{AccountItemId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/client_connection.{type Allowance}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  type LogLevel, type Now, LogDebug, LogWarning,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/item_store/purchase_refusal
import genesis_prime/shared/player/account_entitlement
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import gleam/result
import gleam/set.{type Set}

/// How long after an answer its offers and prices end: 14 days in FILETIME's units of
/// 100 ns. A server choice, under the 24.8 days the client's wait can count (`0x14044da90`).
const offers_last = 12_096_000_000_000

/// The most catalogs a player is sent at once, and how many a second after that. The client
/// asks only when its store is not ready or is old (`Storefront.open`), so these bind no
/// real client. A guess the server makes: a request is a few bytes and its answer hundreds of
/// thousands, so without a limit one client could keep its connection's process encoding.
const request_burst = 5

const requests_a_second = 1

/// The most entries an account's inventory holds after a purchase, the server's choice: world
/// entry sends them all in one 0x96D of 180 bits each, and a frame holds about 5,800.
const most_entries = 1000

/// What the rule asks to have carried out.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
}

/// What a store request comes to.
pub type Next {
  /// It is answered at once.
  Answer(effects: List(Effect))
  /// The purchase passed: ask the store to make it.
  Buy(purchase: Purchase)
  /// Ask the store for the account's purchases.
  ReadPurchases
}

/// A purchase that passed the rule's checks: what is paid and the AccountItem id of each entry
/// it adds.
pub type Purchase {
  Purchase(
    offer_id: Int,
    offer_name: String,
    account_currency_type_id: Int,
    price: Int,
    account_item_ids: List(Int),
  )
}

/// Who buys, as a purchase is judged: the player's realm and character, the entries that wait in
/// the account's inventory, the unlocks the account holds, the looks it has unlocked and its count
/// of each entitlement (given plus stored).
pub type Buyer {
  Buyer(
    tables: table_store.Tables,
    realm_id: Int,
    character_id: Int,
    held: List(store.HeldAccountItem),
    generic_unlocks: Set(Int),
    looks: Set(Int),
    counts: Dict(Int, Int),
  )
}

/// The client's store request, judged against the catalog at `now` and the buyer, and what is
/// left of the player's catalog requests after it (`None`: none was made yet).
/// The language number each request carries is not used: the list holds one language. Nor is
/// the category a purchase names.
pub fn asked(
  asked asked: ItemStoreAsked,
  catalog catalog: Catalog,
  requests requests: Option(Allowance),
  buyer buyer: Buyer,
  now now: Now,
) -> #(Option(Allowance), Next) {
  case asked {
    item_store_asked.StoreCatalogRequest(..) ->
      case
        client_connection.spend_fixed(
          left: requests,
          burst: request_burst,
          per_second: requests_a_second,
          now_ms: now.monotonic_ms,
        )
      {
        Ok(left) -> #(
          Some(left),
          Answer(list.map(
            answer(catalog:, until: now.filetime + offers_last),
            Send,
          )),
        )
        Error(Nil) -> #(
          requests,
          Answer([
            Log(level: LogDebug, text: "store catalog asked for too often"),
            Send(unavailable()),
          ]),
        )
      }
    item_store_asked.StorePurchase(message:) -> #(
      requests,
      case judged(asked: message, catalog:, buyer:) {
        Ok(purchase) -> Buy(purchase:)
        Error(refusal) -> Answer(refused(offer_id: message.offer_id, refusal:))
      },
    )
    item_store_asked.StoreHistoryRequest(..) -> #(requests, ReadPurchases)
    item_store_asked.StorePurchaseForCharacter(..) -> #(
      requests,
      Answer([
        Log(level: LogWarning, text: purchase_refusal.text),
        Send(purchase_refusal.frame()),
      ]),
    )
  }
}

/// Why a purchase is refused.
type Refused {
  Refused(error: store_error_code.StoreErrorCode, why: String)
  /// The client holds another catalog than the server's.
  CatalogOld(error: store_error_code.StoreErrorCode, why: String)
}

fn judged(
  asked asked: StorePurchase,
  catalog catalog: Catalog,
  buyer buyer: Buyer,
) -> Result(Purchase, Refused) {
  use offer <- result.try(
    listed_offer(catalog:, offer_id: asked.offer_id)
    |> result.replace_error(CatalogOld(
      store_error_code.InvalidOffer,
      "it is not listed",
    )),
  )
  use shown <- result.try(
    list.find(offer.prices, fn(price) {
      price.account_currency_type_id == asked.account_currency_type_id
    })
    |> result.replace_error(CatalogOld(
      store_error_code.InvalidPrice,
      "it has no price in the currency",
    )),
  )
  use <- bool.guard(
    when: asked.price != shown.price,
    return: Error(CatalogOld(
      store_error_code.InvalidPrice,
      "the price sent is not the price shown",
    )),
  )
  use <- bool.guard(
    when: asked.quantity != 1,
    return: Error(Refused(store_error_code.GenericFail, "the quantity is not 1")),
  )
  use <- bool.guard(
    when: asked.realm_id != buyer.realm_id
      || asked.character_id != buyer.character_id,
    return: Error(Refused(
      store_error_code.GenericFail,
      "it names another character than the player's",
    )),
  )
  use things <- result.try(
    list.try_map(offer.items, fn(thing) {
      account_item.get(
        tables: buyer.tables,
        id: AccountItemId(thing.account_item_id),
      )
      |> result.map(fn(row) { #(row, thing.count) })
      |> result.replace_error(Refused(
        store_error_code.GenericFail,
        "one of its things has no AccountItem row",
      ))
    }),
  )
  use <- bool.guard(
    when: !list.all(things, fn(thing) {
      let needed = { thing.0 }.entitlement_id_purchase
      needed == 0
      || account_entitlement.count(counts: buyer.counts, id: needed) != 0
    }),
    return: Error(Refused(
      store_error_code.MissingEntitlement,
      "an entitlement it asks for is not held",
    )),
  )
  use <- bool.guard(
    when: !list.any(things, fn(thing) { takeable(row: thing.0, buyer:) }),
    return: Error(Refused(
      store_error_code.CannotUseOffer,
      "nothing in it can still be taken",
    )),
  )
  let entries = list.fold(things, 0, fn(sum, thing) { sum + thing.1 })
  use <- bool.guard(
    when: list.length(buyer.held) + entries > most_entries,
    return: Error(Refused(
      store_error_code.GenericFail,
      "the account's inventory has no room for it",
    )),
  )
  use price <- result.try(
    // The catalog's prices are whole numbers up to 2^24 (`store_catalog`).
    float32.of_column(number: shown.price)
    |> result.map(float.round)
    |> result.replace_error(Refused(
      store_error_code.GenericFail,
      "the listed price is not a finite number",
    )),
  )
  Ok(Purchase(
    offer_id: offer.offer_id,
    offer_name: offer.name,
    account_currency_type_id: asked.account_currency_type_id,
    price:,
    account_item_ids: list.flat_map(things, fn(thing) {
      list.repeat({ thing.0 }.id, thing.1)
    }),
  ))
}

fn takeable(row row: account_item.AccountItem, buyer buyer: Buyer) -> Bool {
  use <- bool.guard(
    when: account_inventory.look_unlocked(
      tables: buyer.tables,
      row:,
      looks: buyer.looks,
    ),
    return: False,
  )
  account_inventory.grant_of(tables: buyer.tables, row:)
  |> result.map(fn(grant) {
    account_inventory.allowed(
      tables: buyer.tables,
      row:,
      grant:,
      generic_unlocks: buyer.generic_unlocks,
      counts: buyer.counts,
      waiting: buyer.held,
    )
    |> result.is_ok
  })
  |> result.unwrap(False)
}

fn listed_offer(
  catalog catalog: Catalog,
  offer_id offer_id: Int,
) -> Result(store_offer.StoreOffer, Nil) {
  list.find_map(list.flatten(catalog.parts), fn(tile) {
    list.find(tile.offers, fn(offer) { offer.offer_id == offer_id })
  })
}

fn refused(offer_id offer_id: Int, refusal refusal: Refused) -> List(Effect) {
  let outdated = case refusal {
    Refused(..) -> []
    CatalogOld(..) -> [
      Send(frame_of(
        store_catalog_outdated.message_id,
        store_catalog_outdated.StoreCatalogOutdated,
        store_catalog_outdated.encode,
      )),
    ]
  }
  [
    Log(
      level: LogWarning,
      text: "store purchase of offer "
        <> int.to_string(offer_id)
        <> " refused: "
        <> refusal.why,
    ),
    Send(purchase_refusal.frame_with(error: refusal.error)),
    ..outdated
  ]
}

/// The 0x98C that answers a purchase the store made: succeeded, with the number 0.
pub fn bought_frame() -> Frame {
  frame_of(
    store_purchase_result.message_id,
    StorePurchaseResult(
      succeeded: 1,
      error: store_error_code.CatalogUnavailable,
    ),
    store_purchase_result.encode,
  )
}

/// The 0x98E of the account's purchases, in the order given.
pub fn history_frame(purchases purchases: List(store.HeldPurchase)) -> Frame {
  let rows =
    list.map(purchases, fn(purchase) {
      StorePurchaseRow(
        purchase_id: purchase.purchase_id,
        purchased_at: purchase.purchased_at_filetime,
        account_currency_type_id: purchase.account_currency_type_id,
        real_currency: 0,
        price: float32.to_bits(int.to_float(purchase.price)),
        offer_name: purchase.offer_name,
        refunded: 0,
        refunded_at: 0,
        quantity: 1,
      )
    })
  frame_of(
    store_purchase_history.message_id,
    StorePurchaseHistory(purchases: rows),
    store_purchase_history.encode,
  )
}

/// The store error that says the catalog is unavailable.
fn unavailable() -> Frame {
  frame_of(
    store_error.message_id,
    StoreError(error: store_error_code.CatalogUnavailable),
    store_error.encode,
  )
}

/// The catalog's messages, every offer and price ending at the FILETIME `until`, or the
/// store error of a store with no offer.
fn answer(catalog catalog: Catalog, until until: Int) -> List(Frame) {
  case catalog.parts {
    [] -> [unavailable()]
    parts -> {
      let begin =
        frame_of(
          store_catalog_begin.message_id,
          StoreCatalogBegin(
            categories: catalog.categories,
            real_currency: 0,
            coin_packages: [],
          ),
          store_catalog_begin.encode,
        )
      let offers =
        list.map(parts, fn(part) {
          frame_of(
            store_catalog_offers.message_id,
            StoreCatalogOffers(groups: list.map(part, ending(_, until))),
            store_catalog_offers.encode,
          )
        })
      let end =
        frame_of(
          store_catalog_end.message_id,
          store_catalog_end.StoreCatalogEnd,
          store_catalog_end.encode,
        )
      list.flatten([[begin], offers, [end]])
    }
  }
}

fn frame_of(
  message_id: Int,
  message: message,
  encode: fn(message) -> Result(BitArray, bit_stream.EncodeError),
) -> Frame {
  Frame(message_id:, body: bit_stream.must(message, encode))
}

/// The tile with each of its offers and prices ending at `until`.
fn ending(tile: StoreOfferGroup, until: Int) -> StoreOfferGroup {
  StoreOfferGroup(
    ..tile,
    offers: list.map(tile.offers, fn(offer) {
      StoreOffer(
        ..offer,
        end_time: until,
        prices: list.map(offer.prices, fn(price) {
          StoreOfferPrice(..price, end_time: until)
        }),
      )
    }),
  )
}

pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Item store",
      missing: "a gift and a purchase for another character of the account (0x828) are refused, and so is a purchase at character select",
    ),
    gap.Entry(
      area: "Item store",
      missing: "the catalog request at character select is not answered, so the small store there holds only what an earlier visit to the world gave it",
    ),
  ]
}
