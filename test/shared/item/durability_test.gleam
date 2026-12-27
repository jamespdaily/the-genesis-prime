//// The durability of gear (genesis_prime/shared/item/durability) over the client's committed
//// rows. Expected values come from these places.
//// - `0x1403b5400`: an item holds durability only when its Item2Family is 1 (armor) or 2
////   (weapon), and the most it holds is its power level plus GameFormula 559's dataint01, 20.
//// - `0x1403b5360`: the client shows round(most x fraction) points, at least 1 unless the
////   fraction is 0.

import genesis_prime/data/message/float32
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/shared/item/durability
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None}
import support/character_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test

/// GameFormula 559's dataint01, the points an item holds above its power level.
const points_above_the_power_level = 20

/// The points the client shows of an item of `most` points whose durability it was sent as
/// `fraction` (`0x1403b5360`): most x fraction + 0.5 in single precision, cut to a whole
/// number, at least 1 unless the fraction is 0.
fn shown(most most: Int, fraction fraction: Float) -> Int {
  case fraction == 0.0 {
    True -> 0
    False ->
      int.max(
        1,
        float.truncate(float32.sum(
          float32.product(int.to_float(most), fraction),
          0.5,
        )),
      )
  }
}

pub fn armor_and_weapons_hold_their_power_level_plus_20_and_other_items_hold_no_durability_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  // A weapon and an armor of power level 5, a weapon of 50, an armor of 60, and a stack, a
  // consumable and a bag, which are neither.
  [
    #(13_176, 25),
    #(13_154, 25),
    #(37_683, 70),
    #(12_314, 80),
    #(14_838, 0),
    #(20_791, 0),
    #(12_049, 0),
  ]
  |> list.each(fn(row) {
    let #(item2_id, most) = row
    assert durability.most(tables:, item2_id:, crafted: None) == most
      as { "the most durability of Item2 " <> int.to_string(item2_id) }
  })
  list.each(item2.all(tables), fn(row) {
    let Item2Id(item2_id) = item2.id(row)
    let expected = case row.item2_family_id {
      1 | 2 -> row.power_level + points_above_the_power_level
      _ -> 0
    }
    assert durability.most(tables:, item2_id:, crafted: None) == expected
      as { "the most durability of Item2 " <> int.to_string(item2_id) }
  })
}

/// The client fills a proxy item's power level from the item's own row and not from Item2 74201
/// (`0x1404445d0.proxy`, 0x1404447f6), and both its most durability and its price read that
/// word.
pub fn a_proxy_weapon_holds_its_own_power_level_plus_20_test() -> Nil {
  use <- owned_test.run(60_000)
  let weapon = fixture_tables.root("Item2", 13_176)
  let proxy = fixture_tables.root("Item2", 74_201)
  use tables <- fixture_tables.changed(table: "Item2", id: weapon, with: [
    #("flags", Integer(0x4000)),
  ])
  let assert Ok(source) = item2.get(tables:, id: Item2Id(proxy))
    as "Item2 has row 74201"
  assert source.power_level == 1
    as "the row GameFormula 1214 names has another level than the weapon's 5"
  assert durability.most(tables:, item2_id: weapon, crafted: None) == 25
}

pub fn the_client_shows_the_points_left_for_every_gear_item_and_every_loss_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  item2.all(tables)
  |> list.filter(fn(row) {
    case row.item2_family_id {
      1 | 2 -> True
      _ -> False
    }
  })
  |> list.map(fn(row) { row.power_level + points_above_the_power_level })
  |> list.unique
  |> list.each(fn(most) {
    int.range(from: 0, to: most, with: Nil, run: fn(_, lost) {
      let fraction = durability.fraction(most:, lost:)
      assert shown(most:, fraction:) == most - lost
        as {
          "an item of "
          <> int.to_string(most)
          <> " points that lost "
          <> int.to_string(lost)
        }
    })
    assert durability.fraction(most:, lost: most) == 0.0
      as "a broken item is sent the fraction 0.0"
  })
}
