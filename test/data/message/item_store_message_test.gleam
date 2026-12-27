//// The item store's messages against the client's own layouts. Expected values come from
//// these places.
//// - `opcode.0x82d`: the language number (14 bits). `opcode.0x82a`: the offer id (32), the
////   currency (5), the price (float), the language number (14), the category id (32), the
////   realm id (14), the character id (64) and the quantity (32). `opcode.0x828`: the same,
////   then 32 bits the client leaves 0, a realm id (14), a character id (64) and a name.
//// - `opcode.0x82e` and `opcode.0x989`: empty bodies. `opcode.0x98e`: a count (32) and that
////   many rows of record `0x1400a14c0`.
//// - The server's messages: the fact file's `vector.opcode.0x...body` records, each the
////   bytes the client's own reader took whole, hand-packed here from the widths of
////   `opcode.0x988`, `opcode.0x98b`, `opcode.0x98a`, `opcode.0x98c` and the records they
////   name, so the bytes owe nothing to the codec under test.

import genesis_prime/data/message/store_catalog_begin.{StoreCatalogBegin}
import genesis_prime/data/message/store_catalog_offers.{StoreCatalogOffers}
import genesis_prime/data/message/store_catalog_outdated
import genesis_prime/data/message/store_catalog_request.{StoreCatalogRequest}
import genesis_prime/data/message/store_category.{StoreCategory}
import genesis_prime/data/message/store_coin_package.{StoreCoinPackage}
import genesis_prime/data/message/store_error.{StoreError}
import genesis_prime/data/message/store_error_code
import genesis_prime/data/message/store_history_request
import genesis_prime/data/message/store_offer.{StoreOffer}
import genesis_prime/data/message/store_offer_group.{StoreOfferGroup}
import genesis_prime/data/message/store_offer_item.{StoreOfferItem}
import genesis_prime/data/message/store_offer_price.{StoreOfferPrice}
import genesis_prime/data/message/store_purchase.{StorePurchase}
import genesis_prime/data/message/store_purchase_for_character.{
  StorePurchaseForCharacter,
}
import genesis_prime/data/message/store_purchase_history.{StorePurchaseHistory}
import genesis_prime/data/message/store_purchase_result.{StorePurchaseResult}
import genesis_prime/data/message/store_purchase_row.{StorePurchaseRow}
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

/// The 32 bits of 1.0, 2.0 and 30.0.
const one = 0x3F800000

const two = 0x40000000

const thirty = 0x41F00000

fn text(text: String) -> List(#(Int, Int)) {
  message_support.basic_text_bits(text:)
}

pub fn the_store_requests_decode_from_the_clients_bits_test() -> Nil {
  use <- owned_test.run(60_000)
  message_support.assert_codec(
    name: "0x82D",
    body: message_support.packed([#(14, 1)]),
    value: StoreCatalogRequest(language_number: 1),
    encode: store_catalog_request.encode,
    decode: store_catalog_request.decode,
  )
  let shared = [
    #(32, 10),
    #(5, 11),
    #(32, thirty),
    #(14, 1),
    #(32, 27),
    #(14, 7),
    #(64, 0x0102030405060708),
    #(32, 1),
  ]
  message_support.assert_codec(
    name: "0x82A",
    body: message_support.packed(shared),
    value: StorePurchase(10, 11, thirty, 1, 27, 7, 0x0102030405060708, 1),
    encode: store_purchase.encode,
    decode: store_purchase.decode,
  )
  message_support.assert_codec(
    name: "0x828",
    body: message_support.packed(
      list.flatten([
        shared,
        [#(32, 0), #(14, 8), #(64, 9)],
        text("Made Up"),
      ]),
    ),
    value: StorePurchaseForCharacter(
      10,
      11,
      thirty,
      1,
      27,
      7,
      0x0102030405060708,
      1,
      0,
      8,
      9,
      "Made Up",
    ),
    encode: store_purchase_for_character.encode,
    decode: store_purchase_for_character.decode,
  )
}

pub fn the_store_answers_match_the_clients_reader_test() -> Nil {
  use <- owned_test.run(60_000)
  message_support.assert_vector(
    name: "vector.opcode.0x988.body",
    body: message_support.packed(
      list.flatten([
        [#(32, 1)],
        text("Hats"),
        text("Made up"),
        [#(32, 27), #(32, 26), #(32, 1), #(1, 1)],
        [#(3, 0), #(32, 1)],
        [#(32, 1)],
        text("Pack"),
        [#(32, 2), #(32, one), #(32, 3)],
      ]),
    ),
    value: StoreCatalogBegin(
      categories: [StoreCategory("Hats", "Made up", 27, 26, 1, 1)],
      real_currency: 0,
      coin_packages: [StoreCoinPackage(1, "Pack", 2, one, 3)],
    ),
    encode: store_catalog_begin.encode,
    decode: store_catalog_begin.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x98b.body",
    body: message_support.packed(
      list.flatten([
        // One tile.
        [#(32, 1), #(32, 1), #(32, 2)],
        text("Tile"),
        text("Made up"),
        [#(14, 159), #(32, 1)],
        // Its offer.
        [#(32, 10)],
        text("Offer"),
        text("Made up"),
        [
          #(32, thirty),
          #(32, two),
          #(32, 4),
          #(64, 0x01DB000000000000),
          #(8, 0),
        ],
        // One price, then one thing.
        [#(32, 1), #(5, 6), #(32, two), #(2, 0), #(32, 0)],
        [#(64, 0), #(64, 0x01DB000000000000)],
        [#(32, 1), #(32, 0), #(15, 28), #(32, 1)],
        // The categories that list the tile and its place in each.
        [#(32, 1), #(32, 27), #(32, 3)],
      ]),
    ),
    value: StoreCatalogOffers([
      StoreOfferGroup(
        1,
        2,
        "Tile",
        "Made up",
        159,
        [
          StoreOffer(
            10,
            "Offer",
            "Made up",
            thirty,
            two,
            4,
            0x01DB000000000000,
            0,
            [StoreOfferPrice(6, two, 0, 0, 0, 0x01DB000000000000)],
            [StoreOfferItem(28, 1)],
          ),
        ],
        [27],
        [3],
      ),
    ]),
    encode: store_catalog_offers.encode,
    decode: store_catalog_offers.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x98a.body",
    body: message_support.packed([#(5, 0)]),
    value: StoreError(store_error_code.CatalogUnavailable),
    encode: store_error.encode,
    decode: store_error.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x98c.body",
    body: message_support.packed([#(1, 0), #(5, 4)]),
    value: StorePurchaseResult(0, store_error_code.GenericFail),
    encode: store_purchase_result.encode,
    decode: store_purchase_result.decode,
  )
}

pub fn the_history_messages_match_the_clients_bytes_test() -> Nil {
  use <- owned_test.run(60_000)
  message_support.assert_codec(
    name: "0x82E",
    body: <<>>,
    value: store_history_request.StoreHistoryRequest,
    encode: store_history_request.encode,
    decode: store_history_request.decode,
  )
  message_support.assert_codec(
    name: "0x989",
    body: <<>>,
    value: store_catalog_outdated.StoreCatalogOutdated,
    encode: store_catalog_outdated.encode,
    decode: store_catalog_outdated.decode,
  )
  let row = fn(id, time, name) {
    list.flatten([
      [#(64, id), #(64, time), #(5, 6), #(3, 0), #(32, thirty)],
      text(name),
      [#(1, 0), #(64, 0), #(32, 1)],
    ])
  }
  let sent = fn(id, time, name) {
    StorePurchaseRow(id, time, 6, 0, thirty, name, 0, 0, 1)
  }
  message_support.assert_vector(
    name: "vector.opcode.0x98e.body",
    body: message_support.packed(
      list.flatten([
        [#(32, 2)],
        row(0x0102030405060708, 0x01DB000000000000, "Offer"),
        row(9, 0x01DA000000000000, "Made up"),
      ]),
    ),
    value: StorePurchaseHistory([
      sent(0x0102030405060708, 0x01DB000000000000, "Offer"),
      sent(9, 0x01DA000000000000, "Made up"),
    ]),
    encode: store_purchase_history.encode,
    decode: store_purchase_history.decode,
  )
}

pub fn the_store_messages_round_trip_test() -> Nil {
  use <- owned_test.run(60_000)
  let word = message_support.unsigned_of(32)
  let long = message_support.unsigned_of(64)
  let written = qcheck.string_from(qcheck.printable_ascii_codepoint())
  let price =
    qcheck.map6(
      message_support.unsigned_of(5),
      word,
      message_support.unsigned_of(2),
      word,
      long,
      long,
      StoreOfferPrice,
    )
  let item = qcheck.map2(message_support.unsigned_of(15), word, StoreOfferItem)
  let offer = {
    use #(offer_id, name, description) <- qcheck.bind(qcheck.tuple3(
      word,
      written,
      written,
    ))
    use #(premium, alternative, flags) <- qcheck.bind(qcheck.tuple3(
      word,
      word,
      word,
    ))
    use #(end, tier, prices, items) <- qcheck.map(qcheck.tuple4(
      long,
      message_support.unsigned_of(8),
      message_support.few(price),
      message_support.few(item),
    ))
    StoreOffer(
      offer_id,
      name,
      description,
      premium,
      alternative,
      flags,
      end,
      tier,
      prices,
      items,
    )
  }
  let tile = {
    use #(group_id, flags, name, description) <- qcheck.bind(qcheck.tuple4(
      word,
      word,
      written,
      written,
    ))
    use #(display, offers, places) <- qcheck.map(qcheck.tuple3(
      message_support.unsigned_of(14),
      message_support.few(offer),
      message_support.few(qcheck.tuple2(word, word)),
    ))
    StoreOfferGroup(
      group_id,
      flags,
      name,
      description,
      display,
      offers,
      list.map(places, fn(place) { place.0 }),
      list.map(places, fn(place) { place.1 }),
    )
  }
  qcheck.given(message_support.few(tile), fn(tiles) {
    let message = StoreCatalogOffers(tiles)
    let assert Ok(body) = store_catalog_offers.encode(message)
      as "0x98B encodes"
    assert store_catalog_offers.decode(body) == Ok(message)
  })
  let category =
    qcheck.map6(
      written,
      written,
      word,
      word,
      word,
      message_support.unsigned_of(1),
      StoreCategory,
    )
  let package = qcheck.map5(word, written, word, word, word, StoreCoinPackage)
  qcheck.given(
    qcheck.tuple3(
      message_support.few(category),
      message_support.unsigned_of(3),
      message_support.few(package),
    ),
    fn(drawn) {
      let message = StoreCatalogBegin(drawn.0, drawn.1, drawn.2)
      let assert Ok(body) = store_catalog_begin.encode(message)
        as "0x988 encodes"
      assert store_catalog_begin.decode(body) == Ok(message)
    },
  )
  let asked = {
    use #(offer_id, currency, price, language) <- qcheck.bind(qcheck.tuple4(
      word,
      message_support.unsigned_of(5),
      word,
      message_support.unsigned_of(14),
    ))
    use #(category_id, realm, character, quantity) <- qcheck.bind(qcheck.tuple4(
      word,
      message_support.unsigned_of(14),
      long,
      word,
    ))
    use #(unset, other_realm, other, name) <- qcheck.map(qcheck.tuple4(
      word,
      message_support.unsigned_of(14),
      long,
      written,
    ))
    StorePurchaseForCharacter(
      offer_id,
      currency,
      price,
      language,
      category_id,
      realm,
      character,
      quantity,
      unset,
      other_realm,
      other,
      name,
    )
  }
  qcheck.given(asked, fn(message) {
    let assert Ok(body) = store_purchase_for_character.encode(message)
      as "0x828 encodes"
    assert store_purchase_for_character.decode(body) == Ok(message)
  })
}
