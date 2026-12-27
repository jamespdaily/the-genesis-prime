//// What a crafted weapon or armor gives, asks and is sent with: its power core's level, its
//// chosen properties, their multipliers and its maker. Expected values come from these places.
//// - The rows are the client's own, roots of the fixture: Item2 81404 is a weapon and 81620 a
////   chest piece, both of power level 20, whose two ItemStat 441 entries are crafting sockets
////   of share 0.5; Item2 84107 is a power core of power level 18.
//// - `0x14040d5d0`: a crafted item is built at its core's power level.
//// - `0x14040e6d0`: a socket takes the property whose byte in the word is the property plus 1.
//// - `0x14040ca70`: a property's value is its share of the budget curve at the power level
////   (13.8 at 18) times the slot's armorModifier (0.75 for the weapon, 1.25 for the chest),
////   times the entry's multiplier, times the property's valuePerPoint (10 for 32 and 34, 1.5
////   for 5).
//// - `0x14040df10`: the Assault and Support ratings are the curve (132 x level for the weapon,
////   3.6 x level for the armor) times the slot modifier, split by the item's support percentage
////   (-0.5 the weapon, -1 the chest) with the split byte: 0 leans to Assault, 255 to Support.
//// - `0x140591bd0`: one click of charge is 1/16 of a multiplier.
//// - `0x140444130`: the look is the item's own row's.
//// - `opcode.0x111.shared_item_random_stats` and `0x14008c0d0`: the frame holds the word, the
////   core, the five multipliers and the maker; a plain item holds none of the last three.

import genesis_prime/character/mail/mail
import genesis_prime/character/vendor/item_price
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_added
import genesis_prime/data/table/id.{Item2Id, UnitProperty2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldItem, HeldItem}
import genesis_prime/shared/item/durability
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_property.{type ItemProperties}
import genesis_prime/shared/item/sent_words
import gleam/dict
import gleam/float
import gleam/list
import gleam/option.{type Option, None, Some}
import support/crafted_support
import support/fixture_tables
import support/planted_table.{Integer}
import support/rune_slot_support
import tools/owned_test

const weapon = 81_404

const chest = 81_620

const core = 84_107

const maker = 900

/// A crafted item's values: what each entry chose and its clicks, and the split.
fn crafted(
  property_ids property_ids: List(Int),
  charges charges: List(Int),
  split split: Int,
) -> Option(store.Crafted) {
  Some(crafted_support.crafted(property_ids:, charges:, split:, maker:))
}

fn held(
  item2_id item2_id: Int,
  crafted crafted: Option(store.Crafted),
) -> HeldItem {
  crafted_support.held(guid: 7, item2_id:, crafted:)
}

fn built(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
  crafted crafted: Option(store.Crafted),
) -> ItemProperties {
  let assert Ok(properties) =
    item_property.of_item(
      tables:,
      item2_id: fixture_tables.root("Item2", item2_id),
      random_stats: 0,
      crafted:,
      level: 20,
    )
    as "the item's and the core's rows are in the tables"
  properties
}

fn close(value value: Float, to expected: Float) -> Bool {
  float.absolute_value(value -. expected) <. 0.001
}

/// Whether the item's budget holds exactly the values of `expected`, each a property and its
/// value.
fn budget_is(
  properties properties: ItemProperties,
  expected expected: List(#(Int, Float)),
) -> Bool {
  dict.size(properties.budget) == list.length(expected)
  && list.all(expected, fn(row) {
    case dict.get(properties.budget, UnitProperty2Id(row.0)) {
      Ok(value) -> close(value:, to: row.1)
      Error(Nil) -> False
    }
  })
}

pub fn a_crafted_item_gives_its_chosen_properties_at_the_cores_level_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let plain_sockets = [0, 0, 0, 0, 0]
  let made = fn(item2_id, property_ids, charges, split) {
    built(tables:, item2_id:, crafted: crafted(property_ids:, charges:, split:))
  }

  let sword = made(weapon, [32, 5, 0, 0, 0], plain_sockets, 0)
  assert budget_is(properties: sword, expected: [#(32, 51.75), #(5, 7.7625)])
    as "the weapon's two chosen properties, at the core's level 18"
  assert close(value: sword.assault_rating, to: 1503.5625)
    && close(value: sword.support_rating, to: 501.1875)
    as "the weapon's ratings at level 18, leaning to Assault"

  let supporting = made(weapon, [32, 5, 0, 0, 0], plain_sockets, 255)
  assert close(value: supporting.assault_rating, to: 501.1875)
    && close(value: supporting.support_rating, to: 1503.5625)
    as "split to Support"

  let plate = made(chest, [34, 29, 0, 0, 0], plain_sockets, 0)
  assert budget_is(properties: plate, expected: [#(34, 86.25), #(29, 86.25)])
    && close(value: plate.assault_rating, to: 81.0)
    && close(value: plate.support_rating, to: 0.0)
    && close(value: plate.armor, to: 450.0)
    && close(value: plate.base_health, to: 1350.0)
    as "the chest piece's properties, ratings, Armor and Base Health at level 18"
  let supporting = made(chest, [34, 29, 0, 0, 0], plain_sockets, 255)
  assert close(value: supporting.assault_rating, to: 0.0)
    && close(value: supporting.support_rating, to: 81.0)
    as "split to Support"

  let overcharged = made(chest, [32, 5, 0, 0, 0], [1, -4, 0, 0, 0], 0)
  assert budget_is(properties: overcharged, expected: [
    #(32, 91.640625),
    #(5, 9.703125),
  ])
    as "one click raises the first socket by 1/16, four clicks back take 1/4 off the second"
}

/// How many rune slots the item is sent with (`opcode.0x111.rune_words`).
fn rune_slot_count(
  tables tables: table_store.Tables,
  item item: HeldItem,
) -> Int {
  let sent =
    sent_words.of(
      tables:,
      item2_id: item.item2_id,
      item_guid: item.item_guid,
      words: item.words,
    )
  list.count(rune_slot_support.types(sent.rune_slots), fn(kind) { kind != 0 })
}

pub fn every_reader_of_a_crafted_items_level_takes_the_cores_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let made = crafted([32, 5, 0, 0, 0], [0, 0, 0, 0, 0], 0)
  let item2_id = Item2Id(fixture_tables.root("Item2", weapon))

  // The sell price: GameFormula 1078 at level 20 and at level 18.
  let price = fn(crafted) {
    item_price.sell_price(tables:, item2_id:, crafted:)
  }
  assert price(None) == Ok(item_price.Price(currency_type_id: 1, amount: 1890))
  assert price(made) == Ok(item_price.Price(currency_type_id: 1, amount: 1530))

  // The instant mail fee: 1000 and 0.0625 of the sell price.
  let fee = fn(crafted) {
    mail.cost(tables:, delivery_speed: 0, items: [
      held(weapon, crafted),
    ])
  }
  assert fee(None) == Ok(1118)
  assert fee(made) == Ok(1095)

  // The most durability is the level plus 20 (`0x1403b5400`), and a repair of all of it costs
  // trunc(0.25 x the buy price + 0.5) (`0x1403b54a0`). The buy price is GameFormula 1078's 7.5 x
  // level², times the quality 3 and the row's vendor multipliers, 1.4: 12600 at level 20 and
  // 10206 at level 18, a quarter of which is 2551.5.
  let id = item2_id.value
  let most = fn(crafted) { durability.most(tables:, item2_id: id, crafted:) }
  assert most(None) == 40
  assert most(made) == 38
  assert item_price.repair_cost(tables:, item2_id: id, crafted: None, lost: 40)
    == Ok(3150)
  assert item_price.repair_cost(tables:, item2_id: id, crafted: made, lost: 38)
    == Ok(2552)

  // Rune slots: none below level 5, so a core of level 4 takes the plain item's slot away.
  assert rune_slot_count(tables:, item: held(weapon, None)) == 1
  use low <- fixture_tables.changed(
    table: "Item2",
    id: fixture_tables.root("Item2", core),
    with: [#("powerLevel", Integer(4))],
  )
  assert rune_slot_count(tables: low, item: held(weapon, made)) == 0
}

pub fn a_worn_crafted_item_looks_as_its_own_row_says_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let worn = fn(crafted) {
    let item = held(weapon, crafted)
    gear.of_items(
      tables:,
      items: [HeldItem(..item, location: 0, bag_index: 16)],
      level: 20,
    )
  }
  let plain = worn(None)
  let made = worn(crafted([32, 5, 0, 0, 0], [0, 0, 0, 0, 0], 0))
  // Source 78's display is 3223 for levels 20 to 29 and 127 for levels 5 to 19.
  let assert [visual] = plain.visuals as "the weapon is drawn"
  assert visual.display_id == 3223
  assert made.visuals == plain.visuals
    as "the look follows the row's level 20, not the core's 18"
  assert close(value: made.properties.assault_rating, to: 1503.5625)
    as "what it gives follows the core's level"
}

pub fn an_item_added_frame_names_the_core_the_multipliers_and_the_maker_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let sent = fn(crafted) {
    let frame =
      item_frame.held_item_frame(
        tables:,
        item: held(weapon, crafted),
        now_unix_ms: 0,
        reason: 0,
      )
    let assert Ok(item_added.ItemAdded(held_item:)) =
      item_added.decode(frame.body)
    #(
      held_item.item.random_stats,
      held_item.item.budget_item_id,
      held_item.item.stat_multipliers,
      held_item.item.crafter_character_id,
    )
  }
  assert sent(crafted([32, 5, 0, 0, 0], [1, -4, 0, 0, 0], 255))
    == #(
      0x01FF000000000621,
      fixture_tables.root("Item2", core),
      list.map([1.0625, 0.75, 1.0, 1.0, 1.0], float32.to_bits),
      maker,
    )
  assert sent(None) == #(0x0100000000000000, 0, [], 0)
}
