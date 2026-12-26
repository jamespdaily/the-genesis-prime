//// What a death takes from worn gear (genesis_prime/character/item/wear). Expected values come
//// from these places.
//// - `0x1403b5400`: only armor (Item2Family 1) and weapons (2) hold durability, their power
////   level plus 20: Item2 13154 is armor and 13176 a weapon of power level 5 (25 points),
////   37683 a weapon of power level 50 (70 points), 91747 a shield, which is neither.
//// - The client's death text 453205 names the equipped items alone.
//// - How much a death takes the client does not hold. The server's guess is 5 percent of the
////   most (the game number gear_death_loss_percent), at least 1 point: 1 of 25 and 4 of 70.

import genesis_prime/character/item/wear
import genesis_prime/platform/store/store.{DurabilityChange}
import genesis_prime/shared/item/durability
import support/character_tables
import support/durability_support
import tools/owned_test

pub fn a_death_wears_each_equipped_armor_and_weapon_and_nothing_else_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let items = [
    durability_support.item(
      guid: 1,
      item2_id: 13_154,
      location: 0,
      bag_index: 0,
      lost: 0,
    ),
    durability_support.item(
      guid: 2,
      item2_id: 37_683,
      location: 0,
      bag_index: 16,
      lost: 68,
    ),
    // A shield holds no durability.
    durability_support.item(
      guid: 3,
      item2_id: 91_747,
      location: 0,
      bag_index: 15,
      lost: 0,
    ),
    // A broken item loses no more.
    durability_support.item(
      guid: 4,
      item2_id: 13_176,
      location: 0,
      bag_index: 1,
      lost: 25,
    ),
    // In the bags, as an item offered in a trade is, and in the bank.
    durability_support.item(
      guid: 5,
      item2_id: 13_176,
      location: 1,
      bag_index: 0,
      lost: 0,
    ),
    durability_support.item(
      guid: 6,
      item2_id: 13_154,
      location: 2,
      bag_index: 0,
      lost: 0,
    ),
  ]
  assert wear.taken(tables:, items:, percent: 5)
    == [
      DurabilityChange(item_guid: 1, lost: 1),
      DurabilityChange(item_guid: 2, lost: 70),
    ]
    as "5 percent of each worn item's most, and no more than the most"
  assert durability.fraction(most: 70, lost: 70) == 0.0
    as "the weapon is broken"
}

/// Two deaths with no place save between them: the save holds both losses, 2 of the armor's 25
/// points and 8 of a weapon's 70, and a weapon 5 points from broken stops at its 70.
pub fn two_deaths_before_a_save_are_both_in_it_and_an_item_stops_at_broken_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let worn = fn(guid, item2_id, bag_index, lost) {
    durability_support.item(guid:, item2_id:, location: 0, bag_index:, lost:)
  }
  let died = fn(items) {
    wear.death(
      tables:,
      items:,
      worn: wear.taken(tables:, items:, percent: 5),
      amount: 0.05,
      unit_id: 1,
    ).0
  }
  let after =
    [
      worn(1, 13_154, 0, 0),
      worn(2, 37_683, 16, 0),
      worn(3, 37_683, 17, 65),
    ]
    |> died
    |> died
  assert wear.to_save(tables:, items: after)
    == [
      DurabilityChange(item_guid: 1, lost: 2),
      DurabilityChange(item_guid: 2, lost: 8),
      DurabilityChange(item_guid: 3, lost: 70),
    ]
}
