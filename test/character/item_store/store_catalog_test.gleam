//// The check of the store's rows (`genesis_prime/character/item_store/store_catalog`).
//// Expected values come from these places.
//// - The client shows the top categories, whose parent is 26, and their children and no
////   deeper (`opcode.0x98b.categories`).
//// - An offer's prices are floats, and 16,777,216 is the last whole number up to which a
////   32-bit float holds every whole number.
//// - The window crosses out the list price only for a discount over 0
////   (`StorefrontLib.CodeEnumStoreDiscountType`).
//// - The things an offer holds are rows of the client's AccountItem table
////   (`0x1400a0c90`), and what a take of each gives is
////   `genesis_prime/character/account_inventory.grant_of`.

import genesis_prime/character/account_inventory
import genesis_prime/character/item_store/store_catalog.{
  CostRow, GroupRow, LeftOut, OfferRow, Rows,
}
import genesis_prime/data/content/refusal
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_tables
import support/store_catalog_support as support
import tools/owned_test

/// A case of the check: what is wrong, the rows and the row the refusal names.
type Bad {
  Bad(name: String, rows: store_catalog.Rows, table: String, id: Int)
}

fn with_offer(offer: store_catalog.OfferRow) -> store_catalog.Rows {
  Rows(..support.rows(), offers: [offer])
}

fn with_group(group: store_catalog.GroupRow) -> store_catalog.Rows {
  Rows(..support.rows(), groups: [group])
}

pub fn a_bad_catalog_row_is_refused_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let offer = support.offer(id: 10, group: 1)
  let group = support.group(id: 1)
  let assert Ok(_) = store_catalog.select(rows: support.rows(), tables:)
    as "the made-up rows pass the check"
  let assert Ok(_) =
    store_catalog.select(
      rows: with_offer(OfferRow(..offer, omnibits: support.at_list(16_777_216))),
      tables:,
    )
    as "the largest price a float holds exactly passes"
  let category = fn(id, parent) {
    Rows(
      ..support.rows(),
      categories: list.append(support.rows().categories, [
        support.category(id:, parent:),
      ]),
    )
  }
  [
    Bad("a third level", category(29, 28), "store_category", 29),
    Bad("an unknown parent", category(50, 999), "store_category", 50),
    Bad(
      "a tile in an unknown category",
      with_group(GroupRow(..group, category_ids: [999])),
      "store_group",
      1,
    ),
    Bad(
      "a display the client lacks",
      with_group(GroupRow(..group, display_info_id: 16_000)),
      "store_group",
      1,
    ),
    Bad(
      "a tile too large for one part",
      with_group(GroupRow(..group, description: string.repeat("a", 8100))),
      "store_group",
      1,
    ),
    Bad(
      "a thing the client lacks",
      with_offer(OfferRow(..offer, account_item_ids: [999_999])),
      "store_offer",
      10,
    ),
    Bad(
      "no thing",
      with_offer(OfferRow(..offer, account_item_ids: [], counts: [])),
      "store_offer",
      10,
    ),
    Bad(
      "a count of 0",
      with_offer(OfferRow(..offer, counts: [0])),
      "store_offer",
      10,
    ),
    Bad(
      "a price under 1",
      with_offer(OfferRow(..offer, omnibits: support.at_list(0))),
      "store_offer",
      10,
    ),
    Bad(
      "a price past what a float holds exactly",
      with_offer(OfferRow(..offer, protobucks: support.at_list(16_777_217))),
      "store_offer",
      10,
    ),
    Bad(
      "a list price under its price",
      with_offer(
        OfferRow(..offer, omnibits: CostRow(Some(5), Some(4), Some(10.0))),
      ),
      "store_offer",
      10,
    ),
    Bad(
      "a price under its list price with no percentage",
      with_offer(OfferRow(..offer, omnibits: CostRow(Some(5), Some(8), None))),
      "store_offer",
      10,
    ),
    Bad(
      "a price with no list price",
      with_offer(OfferRow(..offer, omnibits: CostRow(Some(5), None, None))),
      "store_offer",
      10,
    ),
    Bad(
      "a list price with no price",
      with_offer(OfferRow(..offer, protobucks: CostRow(None, Some(5), None))),
      "store_offer",
      10,
    ),
  ]
  |> list.each(fn(bad) {
    let assert Error(refusals) = store_catalog.select(rows: bad.rows, tables:)
      as { bad.name <> " is refused" }
    assert list.map(refusals, fn(one) { #(one.table, one.row) })
      == [#(bad.table, refusal.RowId(bad.id))]
      as { bad.name <> ": the refusal names the row" }
  })
}

pub fn an_offer_the_server_cannot_hand_over_is_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let holding = fn(id, group, things) {
    OfferRow(
      ..support.offer(id:, group:),
      account_item_ids: things,
      counts: list.map(things, fn(_) { 1 }),
    )
  }
  let rows =
    Rows(
      categories: support.rows().categories,
      groups: [support.group(id: 1), support.group(id: 2)],
      offers: [
        holding(10, 1, [
          support.item_thing,
          support.entitlement_thing,
          support.currency_thing,
        ]),
        holding(11, 2, [
          support.character_entitlement_thing,
          support.instant_thing,
        ]),
        holding(12, 2, [support.item_thing, support.counted_currency_thing]),
        holding(13, 2, [support.nothing_thing]),
      ],
    )
  let assert Ok(catalog) = store_catalog.select(rows:, tables:)
    as "an offer that cannot be handed over refuses nothing"
  assert catalog.listed == 1
  assert catalog.left_out
    == [
      LeftOut(
        11,
        support.character_entitlement_thing,
        account_inventory.CharacterEntitlement,
      ),
      LeftOut(
        12,
        support.counted_currency_thing,
        account_inventory.CurrencyNotTakeable(1),
      ),
      LeftOut(13, support.nothing_thing, account_inventory.GrantsNothing),
    ]
  assert list.map(list.flatten(catalog.parts), fn(tile) { tile.group_id })
    == [1]
    as "a tile with no listed offer is not sent"
  assert store_catalog.coverage(catalog:)
    == "item store catalog: 1 offers listed, 3 left out because the server cannot hand over what they hold"
  assert store_catalog.coverage(catalog: store_catalog.none())
    == "item store catalog: 0 offers listed, 0 left out because the server cannot hand over what they hold"
}
