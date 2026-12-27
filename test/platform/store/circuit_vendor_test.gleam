//// The vendors of the circuit craft's goods (`priv/migrations/0123_circuit_craft.sql`) on a
//// migrated database, and the vendor import over them. Expected values come from these places.
//// - This project's choice, marked `server_choice`: the vendbots 35997, 36130, 36131 and 36133
////   sell the 20 power core parts (Item2 81866 to 81885), the 5 catalysts (84010 to 84014) and
////   the 5 weak power cores (84106 to 84110), and nine crafting suppliers sell the weak cores,
////   each from position 1001.
//// - The client computes each price from its own tables (`0x14041bf80`): the five weak cores
////   cost 10, 50, 250, 1,250 and 6,250 credits.
//// - The vendor import replaces the `retail_record` rows alone and never deletes a vendor of
////   another source (`tools/retail_vendor_import`'s header).

import genesis_prime/character/item/currency
import genesis_prime/character/vendor/item_price
import genesis_prime/character/vendor/vendor
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/string
import support/character_tables
import support/client_tables
import support/content_support
import support/database_support
import support/retail_drops_support.{Coin, Sold} as support
import tools/owned_test
import tools/retail_creature_vendor.{NotAVendor}
import tools/retail_drop_import.{Write}
import tools/retail_vendor_import
import unitest

const vendbots = [35_997, 36_130, 36_131, 36_133]

const suppliers = [
  36_411, 36_428, 36_430, 36_432, 36_452, 36_454, 36_466, 36_467, 36_469,
]

/// The supplier the import is run over.
const supplier = 36_411

fn parts() -> List(Int) {
  from(81_866, to: 81_885)
}

fn catalysts() -> List(Int) {
  from(84_010, to: 84_014)
}

fn cores() -> List(Int) {
  from(84_106, to: 84_110)
}

/// The ids `first` to `to`, in order.
fn from(first: Int, to to: Int) -> List(Int) {
  int.range(from: to, to: first - 1, with: [], run: list.prepend)
}

/// The creature's stock as "position:item:source" lines.
fn stock(database database: String, creature creature: Int) -> List(String) {
  content_support.psql(
    database:,
    sql: "select position || ':' || item_id || ':' || source from vendor_item where creature_id = "
      <> int.to_string(creature)
      <> " order by position",
  )
  |> string.split("\n")
}

/// The stock of `goods` from position 1001.
fn placed(goods goods: List(Int)) -> List(String) {
  list.index_map(goods, fn(item, index) {
    int.to_string(1001 + index)
    <> ":"
    <> int.to_string(item)
    <> ":server_choice"
  })
}

fn source_of(database database: String, creature creature: Int) -> String {
  content_support.psql(
    database:,
    sql: "select source from vendor where creature_id = "
      <> int.to_string(creature),
  )
}

pub fn every_part_and_weak_core_is_sold_at_the_clients_price_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let database = database_support.new_database(on: database_support.shared())
  let tables = client_tables.shared()
  let goods = list.flatten([parts(), catalysts(), cores()])
  list.each(vendbots, fn(creature) {
    assert stock(database:, creature:) == placed(goods:)
      as "a vendbot sells every part, catalyst and weak core"
  })
  list.each(suppliers, fn(creature) {
    assert stock(database:, creature:) == placed(goods: cores())
      as "a supplier sells every weak core"
  })
  list.each(list.append(vendbots, suppliers), fn(creature) {
    assert source_of(database:, creature:) == "server_choice"
      as "the vendor is this project's choice"
  })
  let price = fn(item_id) {
    let assert Ok(Some(vendor.BuyPrice(
      base: item_price.Price(currency_type_id:, amount:),
      additive: False,
    ))) = vendor.check_item(tables:, item_id:)
      as "the client's tables price the item"
    assert currency_type_id == currency.credits_type && amount > 0
      as "in credits"
    amount
  }
  list.each(goods, price)
  assert list.map(cores(), price) == [10, 50, 250, 1250, 6250]
}

fn inputs() -> retail_creature_vendor.Inputs {
  retail_creature_vendor.Inputs(
    pages: [],
    creatures: [
      support.vendor_creature(id: supplier, name: "Sup", mark: NotAVendor),
    ],
    geography: support.geography(),
    tables: character_tables.shared(),
  )
}

/// The vendor import of a page on which the supplier sells Item2 12044.
fn imported(database database: String) -> Nil {
  let page =
    support.Page(..support.page(name: "Sup"), sells: [
      Sold(item: 12_044, cost: Coin(copper: 100)),
    ])
  let assert Ok(_) =
    retail_vendor_import.run(
      db: content_support.connect(database:),
      text: support.file(pages: [page]),
      context: inputs(),
      mode: Write(accept_smaller: True),
    )
    as "the import finishes"
  Nil
}

pub fn the_vendor_import_and_the_circuit_vendors_work_in_either_order_test() -> Nil {
  use <- owned_test.run(120_000)
  let shared = database_support.shared()
  let both = ["1:12044:retail_record", ..placed(goods: cores())]
  // Ours, then the import twice.
  let database = database_support.new_database(on: shared)
  support.plant_spawns(database:, spawns: [#(supplier, 0, 100)])
  imported(database:)
  imported(database:)
  assert stock(database:, creature: supplier) == both
  assert source_of(database:, creature: supplier) == "server_choice"
  // The import, then ours, then the import.
  let database =
    database_support.database_before_migration(
      on: shared,
      called: "circuit_craft",
    )
  support.plant_spawns(database:, spawns: [#(supplier, 0, 100)])
  imported(database:)
  assert stock(database:, creature: supplier) == ["1:12044:retail_record"]
  assert source_of(database:, creature: supplier) == "retail_record"
  let assert Ok(_) =
    database_support.migrate(
      with: database_support.settings(),
      database:,
      arguments: [],
    )
    as "our rows apply over the imported ones"
  assert stock(database:, creature: supplier) == both
  assert source_of(database:, creature: supplier) == "server_choice"
    as "the vendor becomes ours, so the import never deletes it"
  imported(database:)
  assert stock(database:, creature: supplier) == both
  assert source_of(database:, creature: supplier) == "server_choice"
}
