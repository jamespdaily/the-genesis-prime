//// The supply satchel's pure rule (`genesis_prime/character/item/supply_satchel`) on the client's
//// own rows. Expected values come from these places.
//// - `0x1404422f0` (fact record `0x1404422f0`): the loader walks the TradeskillMaterial rows; a
////   row whose ID is below 0x200 looks its word at offset 4 (`item2IdStatRevolution`) up in the
////   Item2 map and writes the row's ID to that item's `+0x1c8`. The column at offset 8
////   (`item2Id`) is never read.
//// - `0x140419e70`: the satchel takes an item whose `+0x1c8` is not 0.
//// - `0x1403c0d70` with the reader `0x14008ddc0`: the client stores a count of 16 bits at
////   `game+0x148+2*index` for an index below 0x200.
//// - `0x14065d2f0`: the satchel window's maximum is the value RewardProperty 25
////   (TradeskillMatStackLimit) has in the 0x92C body; the Hybrid tier 1 value is 250
////   (RewardPropertyPremiumModifier row 85).
//// - `0x14041a050` and `0x140419fb0`: the client sends a move out only of a count it holds,
////   and never of 0.
//// - The cap on an add is bezgelor's rule (a lead only, marked retail by it): a material holds
////   at most the limit and the rest goes to the bags.

import genesis_prime/character/item/supply_satchel.{Added}
import genesis_prime/data/message/reward_properties.{RewardProperties}
import genesis_prime/data/message/reward_property_entry.{
  type RewardPropertyEntry,
}
import genesis_prime/data/message/reward_property_integer.{RewardPropertyInteger}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_material
import genesis_prime/platform/store/store.{HeldMaterial}
import genesis_prime/shared/item/reward_property
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/set
import qcheck
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test

/// The Item2 ids some row names in its `item2IdStatRevolution` column.
fn linked_items(tables: table_store.Tables) -> set.Set(Int) {
  tradeskill_material.all(tables)
  |> list.map(fn(row) {
    { tradeskill_material.item2_id_stat_revolution(row) }.value
  })
  |> set.from_list
}

pub fn a_material_row_names_its_item_in_the_satchel_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let rows = tradeskill_material.all(tables)
  list.each(rows, fn(row) {
    let material_id = { tradeskill_material.id(row) }.value
    let item = tradeskill_material.item2_id_stat_revolution(row)
    case material_id < supply_satchel.slots && item.value != 0 {
      True -> {
        assert supply_satchel.material_of(tables:, item2_id: item)
          == Ok(material_id)
          as "a row below 0x200 with a linked item makes that item its material"
        Nil
      }
      False -> Nil
    }
  })
  assert supply_satchel.material_of(tables:, item2_id: Item2Id(78_089)) == Ok(1)
    as "row 1 links Item2 78089"
  assert supply_satchel.material_of(tables:, item2_id: Item2Id(14_781))
    == Ok(11)
    as "row 11 links Item2 14781"
  let listed = supply_satchel.materials(tables:)
  assert list.length(listed) == 282
    as "300 rows, 18 of them (189 to 191, 253, 254, 284 to 288, 293 to 300) link no item"
  assert list.key_find(listed, 1) == Ok(Item2Id(78_089))
    as "materials lists the id and its item"
}

pub fn the_item2_id_column_makes_no_material_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  assert supply_satchel.material_of(tables:, item2_id: Item2Id(12_542))
    == Error(Nil)
    as "row 1's item2Id column (offset 8) names 12542; only offset 4 makes a material"
  assert supply_satchel.material_of(tables:, item2_id: Item2Id(78_089)) == Ok(1)
    as "the word at offset 4 of that row makes the material"
  let linked = linked_items(tables)
  tradeskill_material.all(tables)
  |> list.each(fn(row) {
    let named = tradeskill_material.item2_id(row)
    case named.value != 0 && !set.contains(linked, named.value) {
      True -> {
        assert supply_satchel.material_of(tables:, item2_id: named)
          == Error(Nil)
          as "an Item2 named only by an item2Id column is no material"
        Nil
      }
      False -> Nil
    }
  })
}

pub fn a_row_with_no_linked_item_makes_no_material_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  assert supply_satchel.materials(tables:)
    |> list.key_find(189)
    == Error(Nil)
    as "row 189 has item2IdStatRevolution 0, which is no Item2"
  // Row 41 is a material no salvage gives: the load refuses a missing item of one that is given.
  use changed <- fixture_tables.changed(
    table: "TradeskillMaterial",
    id: 41,
    with: [#("item2IdStatRevolution", Integer(999_999_999))],
  )
  assert supply_satchel.materials(tables: changed) |> list.key_find(41)
    == Error(Nil)
    as "a stat revolution word that is no Item2 id links nothing"
  assert supply_satchel.material_of(tables: changed, item2_id: Item2Id(12_816))
    == Error(Nil)
    as "the item row 41 named before the change is no material"
  assert supply_satchel.materials(tables: changed) |> list.key_find(11)
    == Ok(Item2Id(14_781))
    as "the other rows keep their items"
}

pub fn an_item_with_no_material_row_is_refused_by_the_satchel_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  assert !supply_satchel.can_move_in(tables:, item2_id: Item2Id(12_542))
    as "0x140419e70: an item with +0x1c8 == 0 is refused"
  assert supply_satchel.can_move_in(tables:, item2_id: Item2Id(78_089))
    as "an item of material 1 is taken"
}

pub fn a_satchel_index_is_the_material_id_and_stays_below_512_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  list.each(supply_satchel.materials(tables:), fn(entry) {
    let #(material_id, item) = entry
    assert material_id < 512 as "the client's array holds 512 counts"
    assert supply_satchel.material_of(tables:, item2_id: item)
      == Ok(material_id)
      as "the index is the row's ID"
  })
  qcheck.given(
    qcheck.tuple2(
      qcheck.bounded_int(from: 0, to: 1000),
      qcheck.bounded_int(from: 1, to: 65_535),
    ),
    fn(drawn) {
      let #(material_id, count) = drawn
      let bytes =
        supply_satchel.counts_bytes([HeldMaterial(material_id:, count:)])
      assert bit_array.byte_size(bytes) == 1024
      case material_id < 512 {
        True -> {
          assert bit_array.slice(bytes, material_id * 2, 2)
            == Ok(<<count:16-little>>)
            as "count i is at byte 2i, 16 bits little endian"
          Nil
        }
        False -> {
          assert bytes == <<0:size(8192)>>
            as "an id at or above 512 is never stored"
          Nil
        }
      }
    },
  )
}

pub fn an_add_never_passes_the_limit_and_returns_the_rest_test() -> Nil {
  use <- owned_test.run(10_000)
  qcheck.given(
    qcheck.tuple3(
      qcheck.bounded_int(from: 1, to: 65_535),
      qcheck.bounded_int(from: 0, to: 70_000),
      qcheck.bounded_int(from: 0, to: 65_535),
    ),
    fn(drawn) {
      let #(limit, count, held_draw) = drawn
      let held = held_draw % { limit + 1 }
      let added = supply_satchel.add(held:, count:, limit:)
      assert added.stored + added.returned == held + count
        as "stored plus returned is what was held plus added"
      assert added.stored <= limit as "stored is never above the limit"
      assert added.returned >= 0
      assert added.stored == int.min(held + count, limit)
        as "the satchel takes up to the limit"
    },
  )
}

pub fn a_count_always_fits_sixteen_bits_test() -> Nil {
  use <- owned_test.run(10_000)
  qcheck.given(
    qcheck.tuple3(
      qcheck.bounded_int(from: 0, to: 200_000),
      qcheck.bounded_int(from: 0, to: 200_000),
      qcheck.bounded_int(from: 0, to: 65_535),
    ),
    fn(drawn) {
      let #(limit, count, held) = drawn
      let added = supply_satchel.add(held:, count:, limit:)
      assert added.stored <= supply_satchel.largest_count
        as "reader 0x14008ddc0 reads 16 bits"
      assert added.stored + added.returned == held + count
      assert added.stored >= held as "an add never lowers a count"
      assert added.stored > held
        || count == 0
        || added.stored >= int.min(limit, supply_satchel.largest_count)
        as "an add that has room adds"
    },
  )
}

pub fn the_limit_is_the_value_0x92c_sends_for_property_25_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let RewardProperties(properties:) =
    reward_property.message(values: reward_property.premium_values(
      tables:,
      system: reward_property.hybrid_system,
      tier: reward_property.signature_tier,
    ))
  let sent =
    list.filter_map(properties, fn(entry: RewardPropertyEntry) {
      case entry.property_id == 25 {
        True -> Ok(entry.value)
        False -> Error(Nil)
      }
    })
  assert list.length(sent) == 1 as "the 0x92C body carries property 25 once"
  assert sent == [RewardPropertyInteger(value: 250)]
    as "RewardPropertyPremiumModifier row 85"
  assert supply_satchel.limit(tables:) == 250
}

pub fn an_add_to_a_full_material_returns_everything_test() -> Nil {
  use <- owned_test.run(10_000)
  assert supply_satchel.add(held: 250, count: 7, limit: 250)
    == Added(stored: 250, returned: 7)
  assert supply_satchel.add(held: 249, count: 7, limit: 250)
    == Added(stored: 250, returned: 6)
    as "one place left takes one"
}

pub fn a_take_of_more_than_held_or_of_nothing_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  assert supply_satchel.take(held: 5, count: 6) == Error(Nil)
    as "more than is held"
  assert supply_satchel.take(held: 5, count: 0) == Error(Nil)
    as "0x140419fb0: the client sends only a non-zero count"
  assert supply_satchel.take(held: 0, count: 1) == Error(Nil)
    as "a material with nothing held"
  assert supply_satchel.take(held: 5, count: 2) == Ok(3)
  assert supply_satchel.take(held: 5, count: 5) == Ok(0)
}
