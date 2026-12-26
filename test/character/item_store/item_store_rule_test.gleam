//// The item store's rule (`genesis_prime/character/item_store/item_store`). Expected
//// values come from these places.
//// - The catalog is 0x988, any number of 0x98B, then 0x987; a store with nothing is the
////   store error CatalogUnavailable (`opcode.0x988`, `opcode.0x98b`, `opcode.0x987`,
////   `opcode.0x98a`, `Storefront.open`).
//// - A write that waits over 2 s closes the connection (`send_deadline_ms`), so a part
////   holds at most 16,000 bytes.
//// - The client drops an offer whose end is past or that has no live price
////   (`0x14044e0d0`), and its wait for an end is under 24.8 days (`0x14044da90`).
//// - The window shows the running discount's price, else the list price (`0x1404ed2d0`,
////   `0x14044fa30`); the premium list price is Protobucks and the other OmniBits
////   (`0x14044e0d0.prices`).
//// - A store error changes nothing of the store the client holds (`opcode.0x98a`), so it
////   answers a client that asks too often. The limit, 5 at once and then 1 a second, is the
////   server's own.
//// - A refused purchase ends the window's wait (`Storefront.purchase_wait`).
//// The offers are made up (test/support/store_catalog_support).

import bots/bot_frames
import character/world_entry_support
import genesis_prime/character/character_rule
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item_store/item_store.{Log, Send}
import genesis_prime/character/item_store/store_catalog.{
  CostRow, GroupRow, OfferRow, Rows,
}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_store_asked
import genesis_prime/data/message/store_catalog_begin
import genesis_prime/data/message/store_catalog_end
import genesis_prime/data/message/store_catalog_offers
import genesis_prime/data/message/store_catalog_request.{StoreCatalogRequest}
import genesis_prime/data/message/store_error
import genesis_prime/data/message/store_error_code
import genesis_prime/data/message/store_offer.{type StoreOffer}
import genesis_prime/data/message/store_offer_item.{StoreOfferItem}
import genesis_prime/data/message/store_offer_price.{StoreOfferPrice}
import genesis_prime/data/message/store_purchase.{StorePurchase}
import genesis_prime/data/message/store_purchase_for_character.{
  StorePurchaseForCharacter,
}
import genesis_prime/data/message/store_purchase_result.{StorePurchaseResult}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{Now}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/store_catalog_support as support
import tools/owned_test

const now = 134_000_000_000_000_000

const at = Now(monotonic_ms: 1000, filetime: now)

const catalog_request =
  item_store_asked.StoreCatalogRequest(StoreCatalogRequest(1))

/// 14 days in FILETIME's units of 100 ns.
const fourteen_days = 12_096_000_000_000

/// 2017-01-01, the start of a discount that does not end.
const discount_start = 131_277_024_000_000_000

fn catalog_of(rows: store_catalog.Rows) -> store_catalog.Catalog {
  let assert Ok(catalog) =
    store_catalog.select(rows:, tables: character_tables.content_tables())
    as "the made-up rows pass the check"
  catalog
}

fn requested(catalog: store_catalog.Catalog) -> List(Frame) {
  let #(_, effects) =
    item_store.asked(asked: catalog_request, catalog:, requests: None, now: at)
  list.map(effects, fn(effect) {
    let assert Send(frame:) = effect as "a catalog request logs nothing"
    frame
  })
}

fn offer_parts(
  frames: List(Frame),
) -> List(store_catalog_offers.StoreCatalogOffers) {
  bot_frames.decoded(
    frames,
    store_catalog_offers.message_id,
    store_catalog_offers.decode,
  )
}

fn offers_sent(rows: store_catalog.Rows) -> List(StoreOffer) {
  offer_parts(requested(catalog_of(rows)))
  |> list.flat_map(fn(part) { part.groups })
  |> list.flat_map(fn(tile) { tile.offers })
}

pub fn a_catalog_request_is_answered_start_offers_end_test() -> Nil {
  use <- owned_test.run(60_000)
  let frames = requested(catalog_of(support.rows()))
  assert list.map(frames, fn(frame) { frame.message_id })
    == [
      store_catalog_begin.message_id,
      store_catalog_offers.message_id,
      store_catalog_end.message_id,
    ]
  let assert [begin, _, end] = frames
  let assert Ok(begin) = store_catalog_begin.decode(begin.body)
    as "0x988 reads back"
  assert list.map(begin.categories, fn(category) {
      #(category.category_id, category.parent_id, category.displayable)
    })
    == [#(27, 26, 1), #(28, 27, 1)]
  assert begin.coin_packages == []
  assert end.body == <<>>
  let assert [empty] = requested(store_catalog.none())
    as "a store with no offer answers with one message"
  assert empty.message_id == store_error.message_id
  assert store_error.decode(empty.body)
    == Ok(store_error.StoreError(store_error_code.CatalogUnavailable))
}

/// Through the character's rule, which keeps the count from one request to the next.
pub fn a_client_that_asks_without_end_is_sent_five_catalogs_and_then_one_a_second_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let rules =
    character_rule.Rules(..rules, store_catalog: catalog_of(support.rows()))
  let #(_, answers) =
    list.append(list.repeat(0, 100), [999, 1000, 1000])
    |> list.map_fold(from: player.character, with: fn(state, after_ms) {
      let #(state, outs) =
        character_rule.step(
          state:,
          rules:,
          now: world_entry_support.after(ms: after_ms),
          message: character_message.Forwarded(
            seq: 1,
            intent: intent_character.ItemStore(asked: catalog_request),
            facts: facts_support.none(),
          ),
        )
      #(
        state,
        list.map(driver.all_frames(outs:), fn(frame) { frame.message_id }),
      )
    })
  let catalog = [
    store_catalog_begin.message_id,
    store_catalog_offers.message_id,
    store_catalog_end.message_id,
  ]
  let refused = [store_error.message_id]
  assert answers
    == list.flatten([
      list.repeat(catalog, 5),
      list.repeat(refused, 95),
      [refused, catalog, refused],
    ])
}

pub fn every_tile_is_sent_once_in_parts_of_at_most_16000_bytes_test() -> Nil {
  use <- owned_test.run(60_000)
  let ids =
    int.range(from: 1, to: 41, with: [], run: fn(all, id) { [id, ..all] })
    |> list.reverse
  let tile = fn(id) {
    GroupRow(..support.group(id:), description: case id {
      // One tile near the limit: 7,700 characters are 15,400 bytes.
      20 -> string.repeat("b", 7700)
      _ -> string.repeat("a", 1000)
    })
  }
  let frames =
    requested(
      catalog_of(Rows(
        categories: support.rows().categories,
        groups: list.map(ids, tile),
        offers: list.map(ids, fn(id) { support.offer(id:, group: id) }),
      )),
    )
  assert list.all(frames, fn(frame) {
    bit_array.byte_size(frame.body) <= 16_000
  })
  let parts = offer_parts(frames)
  assert list.length(parts) > 1
  assert list.flat_map(parts, fn(part) {
      list.map(part.groups, fn(sent) { sent.group_id })
    })
    == ids
}

pub fn every_offer_and_price_ends_14_days_after_the_answer_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows =
    Rows(..support.rows(), offers: [
      support.offer(id: 10, group: 1),
      support.offer(id: 11, group: 1),
    ])
  let offers = offers_sent(rows)
  assert list.length(offers) == 2
  let ends =
    list.flat_map(offers, fn(offer) {
      [offer.end_time, ..list.map(offer.prices, fn(price) { price.end_time })]
    })
  assert ends == list.repeat(now + fourteen_days, 6)
}

pub fn an_offer_carries_the_prices_the_window_shows_test() -> Nil {
  use <- owned_test.run(60_000)
  let end = now + fourteen_days
  let bits = float32.to_bits
  let plain = fn(currency, price) {
    StoreOfferPrice(currency, bits(price), 0, bits(0.0), 0, end)
  }
  let offer = support.offer(id: 10, group: 1)
  let discounted =
    OfferRow(
      ..offer,
      omnibits: support.not_sold,
      protobucks: CostRow(Some(900), Some(1200), Some(25.0)),
    )
  [
    #("both currencies", offer, 30.0, 2.0, [plain(6, 2.0), plain(11, 30.0)]),
    #(
      "OmniBits only",
      OfferRow(..offer, protobucks: support.not_sold),
      0.0,
      2.0,
      [plain(6, 2.0)],
    ),
    #(
      "Protobucks only",
      OfferRow(..offer, omnibits: support.not_sold),
      30.0,
      0.0,
      [plain(11, 30.0)],
    ),
    #("discounted", discounted, 1200.0, 0.0, [
      StoreOfferPrice(11, bits(900.0), 2, bits(25.0), discount_start, end),
    ]),
  ]
  |> list.each(fn(row) {
    let #(name, given, premium, alternative, prices) = row
    let assert [sent] = offers_sent(Rows(..support.rows(), offers: [given]))
      as name
    assert sent.premium_list_price == bits(premium) as name
    assert sent.alternative_list_price == bits(alternative) as name
    assert sent.prices == prices as name
    assert sent.items == [StoreOfferItem(support.item_thing, 1)] as name
    assert #(sent.offer_id, sent.field_6, sent.required_tier) == #(10, 4, 0)
      as name
  })
}

pub fn a_purchase_is_refused_until_buying_is_built_test() -> Nil {
  use <- owned_test.run(60_000)
  let catalog = catalog_of(support.rows())
  [
    item_store_asked.StorePurchase(StorePurchase(10, 6, 0, 1, 27, 1, 7, 1)),
    item_store_asked.StorePurchaseForCharacter(StorePurchaseForCharacter(
      10,
      6,
      0,
      1,
      27,
      1,
      7,
      1,
      0,
      0,
      0,
      "Made Up",
    )),
  ]
  |> list.each(fn(asked) {
    let assert #(None, [Log(..), Send(frame:)]) =
      item_store.asked(asked:, catalog:, requests: None, now: at)
      as "a purchase logs one line and is answered"
    assert frame.message_id == store_purchase_result.message_id
    assert store_purchase_result.decode(frame.body)
      == Ok(StorePurchaseResult(0, store_error_code.GenericFail))
  })
}
