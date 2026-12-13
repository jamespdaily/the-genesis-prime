//// The creature and display a loot's pickup unit is sent with (`genesis_prime/shared/unit/
//// pinata_look`), which the client chooses from its LootPinataInfo table. Expected values come
//// from these places.
//// - The client's chooser 0x1403da850 for an item: the Item2 row (0x1400b5df0; an item with no row
////   takes the default, Creature2 17512), then the first of the maps by item id, type
////   (Item2.item2TypeId), category and family that holds the value (0x1403d8d00), then the
////   default Creature2 17512 when none does.
//// - The same chooser for cash: the step the amount reaches, from the top down, of the thresholds
////   1, 100, 10,000 and 1,000,000, which give Creature2 19830, 19828, 19829 and 19831; below 1 it
////   gives 19830.
//// - LootPinataInfo (the client's table; the row ids are the table's):
////   - row 130 names Item2 28737 alone (Creature2 29201); the family 24 rows are 7 (29207) and
////     106 (58320).
////   - row 82 names type 237 alone (29195), and Item2 7439 is of type 237 and family 25 (family
////     25's rows are 14 and 118).
////   - rows 20, 22, 25 and 29 each name category 104 and a different type (198, 213, 221, 220):
////     Item2 3908 is of type 221 (row 25, 29162) and Item2 4685 of type 213 (row 22, 26128).
////   - row 150 names category 143 alone (29204); Item2 82641 is of category 143, type 527 and
////     family 27. Row 5 names family 2 alone (17514); Item2 2109 is of family 2, type 49 and
////     category 10.
////   - rows 1, 2, 16, 17 and 18 name no key and Creature2 17512, 19830, 19828, 19829 and 19831.
//// - Item2 1136 (type 298, category 7, family 15) is of no key any row names.
//// - The client's table builder 0x1404422f0 files each row under one key, its first non-zero
////   column of item, virtual item, type, category, family and currency, and skips a row whose
////   key is filed, so the first row in table order keeps a key. The lookups it gives (row,
////   creature): family 16 row 3 (29352), family 24 row 7 (29207), family 25 row 14 (17482),
////   family 27 row 8 (18212), family 36 row 153 (29209), category 47 row 107 (29166), category
////   138 row 118 (19236); categories 104 and 110 file no row.
//// - The display is the first Creature2DisplayGroupEntry of the creature's group by id, a server
////   choice as for a spawned creature (`genesis_prime/shared/creature/spawn` `looks`): the client
////   picks by weight only for the units it makes itself (`0x1404846c0`). The two creatures with
////   six entries are 58320 and 65527.
//// - The displays the fixture's rows give: Creature2 29195 shows 26493, 17512 shows 23902, and
////   19830, 19828, 19829 and 19831 show 26461, 26462, 26466 and 26463.

import genesis_prime/data/table/id.{Item2Id, LootPinataInfoId}
import genesis_prime/data/table/loot_pinata_info
import genesis_prime/shared/unit/pinata_look.{Cash, Item, Look}
import gleam/int
import gleam/list
import support/fixture_tables
import support/pinata_support
import support/planted_table
import tools/owned_test

pub fn an_item_takes_the_creature_of_the_first_key_that_matches_in_the_clients_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // The item's own row beats the family 24 rows (7 and 106).
  assert pinata_look.choose(tables:, loot: Item(Item2Id(28_737)))
    == pinata_support.look_of(tables:, creature_id: 29_201)
    as "0x1403d8d00: the item map is searched first; row 130 names Item2 28737"
  // The type beats the category: four rows name category 104, each with its own type.
  assert pinata_look.choose(tables:, loot: Item(Item2Id(3908)))
    == pinata_support.look_of(tables:, creature_id: 29_162)
    as "Item2 3908 is of type 221 (row 25), not the category 104's first row (20, 21296) or last (29, 29163)"
  assert pinata_look.choose(tables:, loot: Item(Item2Id(4685)))
    == pinata_support.look_of(tables:, creature_id: 26_128)
    as "Item2 4685 is of type 213 (row 22)"
  // The type beats the family: 7439's family 25 has rows 14 (17482) and 118 (19236).
  assert pinata_look.choose(tables:, loot: Item(Item2Id(7439)))
    == pinata_support.look_of(tables:, creature_id: 29_195)
    as "Item2 7439 is of type 237 (row 82), which comes before its family 25"
  // The category beats the family: family 27 has rows of its own (8, for one, 18212).
  assert pinata_look.choose(tables:, loot: Item(Item2Id(82_641)))
    == pinata_support.look_of(tables:, creature_id: 29_204)
    as "Item2 82641 is of category 143 (row 150), which comes before its family 27"
  // No row of the client's tables names both an item and its type, so the item-before-type case
  // is made: Item2 28737 is given type 237, which row 82 names.
  fixture_tables.changed(
    table: "Item2",
    id: 28_737,
    with: [#("item2TypeId", planted_table.Integer(237))],
    body: fn(edited) {
      assert pinata_look.choose(tables: edited, loot: Item(Item2Id(28_737)))
        == pinata_support.look_of(tables: edited, creature_id: 29_201)
        as "0x1403d8d00 searches the item map before the type map; type 237 names 29195"
    },
  )
}

pub fn an_item_with_a_category_or_family_row_alone_takes_that_rows_creature_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  assert pinata_look.choose(tables:, loot: Item(Item2Id(82_641)))
    == pinata_support.look_of(tables:, creature_id: 29_204)
    as "LootPinataInfo row 150 names category 143 alone"
  assert pinata_look.choose(tables:, loot: Item(Item2Id(2109)))
    == pinata_support.look_of(tables:, creature_id: 17_514)
    as "LootPinataInfo row 5 names family 2 alone; Item2 2109 is of family 2"
}

pub fn an_item_that_matches_no_key_takes_the_default_creature_17512_and_its_display_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  assert pinata_look.choose(tables:, loot: Item(Item2Id(1136)))
    == Look(creature_id: 17_512, display_info_id: 23_902)
    as "0x1403da850: an item no map names takes Creature2 17512, whose display is 23902"
}

pub fn an_item_with_no_item2_row_takes_the_default_look_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // The client's Item2 table ends at id 93022.
  assert pinata_look.choose(tables:, loot: Item(Item2Id(4_000_000)))
    == Look(creature_id: 17_512, display_info_id: 23_902)
    as "0x1400b5df0 finds no row: the chooser gives the default creature 17512"
}

pub fn cash_takes_the_creature_of_the_largest_step_not_above_the_amount_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let steps = [
    #(0, Look(creature_id: 19_830, display_info_id: 26_461)),
    #(1, Look(creature_id: 19_830, display_info_id: 26_461)),
    #(99, Look(creature_id: 19_830, display_info_id: 26_461)),
    #(100, Look(creature_id: 19_828, display_info_id: 26_462)),
    #(9999, Look(creature_id: 19_828, display_info_id: 26_462)),
    #(10_000, Look(creature_id: 19_829, display_info_id: 26_466)),
    #(999_999, Look(creature_id: 19_829, display_info_id: 26_466)),
    #(1_000_000, Look(creature_id: 19_831, display_info_id: 26_463)),
    #(1_000_001, Look(creature_id: 19_831, display_info_id: 26_463)),
  ]
  list.each(steps, fn(step) {
    let #(amount, look) = step
    assert pinata_look.choose(tables:, loot: Cash(amount:)) == look
      as "0x1403da850: the creature of the highest of the steps 1, 100, 10000 and 1000000 the amount reaches; below 1 the first"
  })
}

pub fn a_creature_with_several_display_entries_takes_the_first_by_entry_id_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // A guess (marked in the rule): Creature2 58320 and 65527 each have six display entries; the
  // client's weighted pick runs only for the units it creates itself, so the lowest entry id is
  // this server's choice, the one a spawned creature of the same group is sent with.
  // Item2 42569 is named by row 120 (Creature2 65527); no Item2 has type 377, which row 106
  // (Creature2 58320) names, so Item2 1136 is given it.
  assert pinata_look.choose(tables:, loot: Item(Item2Id(42_569)))
    == Look(creature_id: 65_527, display_info_id: 35_026)
    as "Creature2 65527: the first of its six entries by id shows 35026"
  fixture_tables.changed(
    table: "Item2",
    id: 1136,
    with: [#("item2TypeId", planted_table.Integer(377))],
    body: fn(edited) {
      assert pinata_look.choose(tables: edited, loot: Item(Item2Id(1136)))
        == Look(creature_id: 58_320, display_info_id: 25_519)
        as "Creature2 58320: the first of its six entries by id shows 25519"
    },
  )
}

/// Item2 1136 (type 298, category 7, family 15) matches no key, so giving it a category and a
/// family tests exactly the keys given.
fn lookup(
  category category: Int,
  family family: Int,
  row row: Int,
  creature creature: Int,
) -> Nil {
  fixture_tables.changed(
    table: "Item2",
    id: 1136,
    with: [
      #("item2CategoryId", planted_table.Integer(category)),
      #("item2FamilyId", planted_table.Integer(family)),
    ],
    body: fn(edited) {
      let assert Ok(found) =
        loot_pinata_info.get(tables: edited, id: LootPinataInfoId(row))
        as "the row is in the tables"
      assert found.creature2_id_chest == creature
        as "the row names the creature the client's lookup gives"
      assert pinata_look.choose(tables: edited, loot: Item(Item2Id(1136)))
        == pinata_support.look_of(tables: edited, creature_id: creature)
        as {
          "an item of category "
          <> int.to_string(category)
          <> " and family "
          <> int.to_string(family)
          <> " takes LootPinataInfo row "
          <> int.to_string(row)
        }
    },
  )
}

pub fn a_row_for_a_category_or_family_several_rows_share_takes_the_row_the_client_picks_test() -> Nil {
  use <- owned_test.run(10_000)
  // Family 16 is named by row 3 and by the type-keyed rows 108 to 114, and family 24 by rows 7
  // and 106: the client files a row under its most specific key only and keeps the first row of
  // a key, so a type-keyed row does not compete with row 3.
  lookup(category: 7, family: 16, row: 3, creature: 29_352)
  lookup(category: 7, family: 24, row: 7, creature: 29_207)
  lookup(category: 7, family: 25, row: 14, creature: 17_482)
  lookup(category: 7, family: 27, row: 8, creature: 18_212)
  lookup(category: 7, family: 36, row: 153, creature: 29_209)
  lookup(category: 47, family: 15, row: 107, creature: 29_166)
  // Row 118 also names family 25, which row 14 holds: the row is filed under its category.
  lookup(category: 138, family: 15, row: 118, creature: 19_236)
  // No row is filed under categories 104 and 110, so an item of one falls to its family.
  lookup(category: 104, family: 2, row: 5, creature: 17_514)
  lookup(category: 110, family: 24, row: 7, creature: 29_207)
}
