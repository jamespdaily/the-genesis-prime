//// The player's item store: the client's catalog request and its purchases. A pure rule:
//// the request and the catalog the server started with in, the frames and log lines out.
////
//// ```
//// 0x82D ─▶ 0x988 (categories), 0x98B (tiles, in parts), 0x987     (no offer: 0x98A 0)
//// 0x82A, 0x828 ─▶ 0x98C, no
//// ```
////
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
//// | the request is sent many times | each is answered in turn on the player's own connection |

import genesis_prime/character/item_store/store_catalog.{type Catalog}
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/item_store_asked.{type ItemStoreAsked}
import genesis_prime/data/message/store_catalog_begin.{StoreCatalogBegin}
import genesis_prime/data/message/store_catalog_end
import genesis_prime/data/message/store_catalog_offers.{StoreCatalogOffers}
import genesis_prime/data/message/store_error.{StoreError}
import genesis_prime/data/message/store_error_code
import genesis_prime/data/message/store_offer.{StoreOffer}
import genesis_prime/data/message/store_offer_group.{
  type StoreOfferGroup, StoreOfferGroup,
}
import genesis_prime/data/message/store_offer_price.{StoreOfferPrice}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogWarning}
import genesis_prime/shared/item_store/purchase_refusal
import gleam/list

/// How long after an answer its offers and prices end: 14 days in FILETIME's units of
/// 100 ns. A server choice, under the 24.8 days the client's wait can count (`0x14044da90`).
const offers_last = 12_096_000_000_000

/// What the rule asks to have carried out.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
}

/// The client's store request, judged against the catalog at the FILETIME `now_filetime`.
/// The language number each request carries is not used: the list holds one language.
pub fn asked(
  asked asked: ItemStoreAsked,
  catalog catalog: Catalog,
  now_filetime now_filetime: Int,
) -> List(Effect) {
  case asked {
    item_store_asked.StoreCatalogRequest(..) ->
      list.map(answer(catalog:, until: now_filetime + offers_last), Send)
    item_store_asked.StorePurchase(..)
    | item_store_asked.StorePurchaseForCharacter(..) -> [
      Log(level: LogWarning, text: purchase_refusal.text),
      Send(purchase_refusal.frame()),
    ]
  }
}

/// The catalog's messages, every offer and price ending at the FILETIME `until`, or the
/// store error of a store with no offer.
fn answer(catalog catalog: Catalog, until until: Int) -> List(Frame) {
  case catalog.parts {
    [] -> [
      Frame(
        message_id: store_error.message_id,
        body: bit_stream.must(
          StoreError(error: store_error_code.CatalogUnavailable),
          store_error.encode,
        ),
      ),
    ]
    parts -> {
      let begin =
        Frame(
          message_id: store_catalog_begin.message_id,
          body: bit_stream.must(
            StoreCatalogBegin(
              categories: catalog.categories,
              real_currency: 0,
              coin_packages: [],
            ),
            store_catalog_begin.encode,
          ),
        )
      let offers =
        list.map(parts, fn(part) {
          Frame(
            message_id: store_catalog_offers.message_id,
            body: bit_stream.must(
              StoreCatalogOffers(groups: list.map(part, ending(_, until))),
              store_catalog_offers.encode,
            ),
          )
        })
      let end =
        Frame(
          message_id: store_catalog_end.message_id,
          body: bit_stream.must(
            store_catalog_end.StoreCatalogEnd,
            store_catalog_end.encode,
          ),
        )
      list.flatten([[begin], offers, [end]])
    }
  }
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
      missing: "no purchase is taken yet, in the world or at character select: each is refused",
    ),
    gap.Entry(
      area: "Item store",
      missing: "the catalog request at character select is not answered, so the small store there holds only what an earlier visit to the world gave it",
    ),
  ]
}
