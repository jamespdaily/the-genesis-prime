//// The results a salvage of gear draws from (`shared/item/salvage_yield.drops`). Expected values
//// come from these places.
//// - The kinds and their weights by item type, the tier breaks at item levels 15, 25, 35 and 45,
////   the shares within a kind (the tier's three materials, Omni-Plasm and Eldan part, the
////   elements, the power core by item quality) and the scrap change at level 35 are retail shares
////   (Jabbithole's "Salvaged to" tabs); the client holds none of them.
//// - `table_rows -- TradeskillMaterial`, by category and displayIndex: metals (1), leathers (6)
////   and cloths (7) three to a tier; Omni-Plasm and Eldan parts (5); woods (8); the seven signs
////   and eight rune fragments (18); power cores six to a tier, the basic and advanced at 1 and 2.
//// - A fragment's Item2.powerLevel is the power of the runes it makes: 10, 20, 30, 40, 50, 80,
////   100 and 120. Which fragment a gear level gives is a marked guess.
//// - Item2 13099 Nano Tech Parts and 16034 Eldan Tech Remnants are no satchel material.

import genesis_prime/character/item/supply_satchel
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/salvage
import genesis_prime/data/table/salvage_exception
import genesis_prime/shared/creature/creature_drop.{type Drop}
import genesis_prime/shared/item/salvage_yield
import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/set
import support/character_tables
import support/client_tables
import tools/owned_test
import unitest

const metals = [
  [81_821, 81_822, 81_823],
  [81_830, 81_831, 81_832],
  [81_839, 81_840, 81_841],
  [81_848, 81_849, 81_850],
  [81_857, 81_858, 81_859],
]

const leathers = [
  [81_824, 81_825, 81_826],
  [81_833, 81_834, 81_835],
  [81_842, 81_843, 81_844],
  [81_851, 81_852, 81_853],
  [81_860, 81_861, 81_862],
]

const cloths = [
  [81_827, 81_828, 81_829],
  [81_836, 81_837, 81_838],
  [81_845, 81_846, 81_847],
  [81_854, 81_855, 81_856],
  [81_863, 81_864, 81_865],
]

/// Omni-Plasm and the Eldan part of each tier.
const relics = [
  [14_781, 14_774],
  [14_782, 14_775],
  [14_783, 14_776],
  [14_784, 14_777],
  [16_565, 14_778],
]

const woods = [[14_700], [14_701], [14_702], [14_703], [14_704]]

/// The basic and the advanced power core of each tier.
const cores = [
  [82_659, 82_660],
  [82_661, 82_662],
  [82_663, 82_664],
  [82_665, 82_666],
  [82_667, 82_668],
]

/// Fire, Water, Earth, Air, Life, Logic and Fusion.
const signs = [78_089, 78_090, 78_091, 78_092, 78_093, 78_094, 78_095]

const fragments = [
  78_096, 78_097, 78_098, 78_099, 78_100, 78_101, 78_102, 78_103,
]

const nano_tech_parts = 13_099

const eldan_tech_remnants = 16_034

/// The list of the fixture's row 447 with these three words replaced.
fn drops_of(
  item2_type item2_type: Int,
  level level: Int,
  quality quality: Int,
) -> List(Drop) {
  let tables = character_tables.shared()
  let assert Ok(row) = item2.get(tables:, id: Item2Id(447))
  let assert Ok(drops) =
    salvage_yield.drops(
      tables:,
      row: item2.Item2(
        ..row,
        item2_type_id: item2_type,
        item_quality_id: quality,
      ),
      level:,
    )
    as { "the type " <> int.to_string(item2_type) <> " has results" }
  drops
}

fn pairs(drops: List(Drop)) -> List(#(Int, Int)) {
  list.map(drops, fn(drop) { #(drop.item2_id, drop.weight) })
}

/// The items of a tier (1 to 5) of a list of five.
fn tier(of families: List(List(Int)), tier tier: Int) -> List(Int) {
  let assert Ok(items) = list.first(list.drop(families, tier - 1))
  items
}

/// Each item with the kind's weight times its share.
fn kind(weight: Int, items: List(Int), shares: List(Int)) -> List(#(Int, Int)) {
  list.zip(items, list.map(shares, int.multiply(_, weight)))
}

fn material(weight: Int, items: List(Int)) -> List(#(Int, Int)) {
  kind(weight, items, [73, 21, 6])
}

fn sign(weight: Int) -> List(#(Int, Int)) {
  kind(weight, signs, [22, 22, 22, 20, 6, 5, 3])
}

pub fn each_item_type_salvages_into_its_familys_results_test() -> Nil {
  use <- owned_test.run(60_000)
  let core = fn(weight, at, shares) { kind(weight, tier(cores, at), shares) }
  let fragment = fn(weight, item) { [#(item, weight * 100)] }
  let scrap = fn(weight, item) { [#(item, weight * 100)] }
  // Light armor: cloth. Quality 3 splits the core 75 / 25.
  assert pairs(drops_of(item2_type: 1, level: 12, quality: 3))
    == list.flatten([
      material(336, tier(cloths, 1)),
      sign(165),
      fragment(90, 78_096),
      core(136, 1, [75, 25]),
      scrap(179, nano_tech_parts),
    ])
    as "light armor"
  // Medium armor: leather. Quality 4 splits the core 42 / 58.
  assert pairs(drops_of(item2_type: 8, level: 20, quality: 4))
    == list.flatten([
      material(424, tier(leathers, 2)),
      sign(161),
      fragment(88, 78_097),
      core(132, 2, [42, 58]),
      scrap(174, nano_tech_parts),
    ])
    as "medium armor"
  // Heavy armor: metal. Quality 5 splits the core 33 / 67.
  assert pairs(drops_of(item2_type: 15, level: 44, quality: 5))
    == list.flatten([
      material(412, tier(metals, 4)),
      sign(158),
      fragment(95, 78_099),
      core(131, 4, [33, 67]),
      scrap(191, eldan_tech_remnants),
    ])
    as "heavy armor"
  // A weapon: metal. The scrap changes at level 35.
  list.each([#(34, nano_tech_parts), #(35, eldan_tech_remnants)], fn(at) {
    let #(level, scrapped) = at
    let at_tier = case level {
      34 -> 3
      _ -> 4
    }
    assert pairs(drops_of(item2_type: 45, level:, quality: 1))
      == list.flatten([
        material(373, tier(metals, at_tier)),
        sign(172),
        fragment(104, 78_098),
        core(148, at_tier, [75, 25]),
        scrap(175, scrapped),
      ])
      as { "a weapon of level " <> int.to_string(level) }
  })
  // An energy shield, quality 7: the core of quality 5.
  assert pairs(drops_of(item2_type: 53, level: 10, quality: 7))
    == list.flatten([
      material(356, tier(metals, 1)),
      sign(190),
      fragment(101, 78_096),
      core(166, 1, [33, 67]),
      scrap(160, nano_tech_parts),
    ])
    as "an energy shield"
  assert pairs(drops_of(item2_type: 298, level: 25, quality: 2))
    == list.flatten([
      material(364, tier(metals, 3)),
      sign(166),
      fragment(120, 78_097),
      core(147, 3, [75, 25]),
      scrap(168, nano_tech_parts),
    ])
    as "a weapon attachment"
  assert pairs(drops_of(item2_type: 299, level: 36, quality: 4))
    == list.flatten([
      material(303, tier(leathers, 4)),
      material(82, tier(metals, 4)),
      sign(189),
      fragment(102, 78_098),
      core(141, 4, [42, 58]),
      scrap(162, eldan_tech_remnants),
    ])
    as "a support system"
  assert pairs(drops_of(item2_type: 301, level: 45, quality: 4))
    == list.flatten([
      kind(421, tier(relics, 5), [80, 20]),
      sign(167),
      fragment(117, 78_099),
      core(119, 5, [42, 58]),
      scrap(164, eldan_tech_remnants),
    ])
    as "an implant"
  assert pairs(drops_of(item2_type: 155, level: 10, quality: 2))
    == list.flatten([
      kind(445, tier(woods, 1), [100]),
      material(115, tier(metals, 1)),
      material(87, tier(leathers, 1)),
      material(77, tier(cloths, 1)),
      scrap(219, nano_tech_parts),
    ])
    as "a decor item"
  // Each type of a family draws the family's list.
  list.each(
    [
      [1, 2, 3, 4, 5, 6],
      [8, 9, 10, 11, 12, 13],
      [15, 16, 17, 18, 19, 20],
      [45, 46, 48, 51, 79, 204],
    ],
    fn(types) {
      let assert [first, ..rest] = types
      list.each(rest, fn(item2_type) {
        assert drops_of(item2_type:, level: 30, quality: 3)
          == drops_of(item2_type: first, level: 30, quality: 3)
          as { "the type " <> int.to_string(item2_type) }
      })
    },
  )
}

pub fn the_material_tier_follows_the_items_power_level_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(14, 1),
      #(15, 2),
      #(24, 2),
      #(25, 3),
      #(34, 3),
      #(35, 4),
      #(44, 4),
      #(45, 5),
      #(140, 5),
    ],
    fn(row) {
      let #(level, at) = row
      let name = "level " <> int.to_string(level)
      let ids = fn(item2_type) {
        list.map(drops_of(item2_type:, level:, quality: 3), fn(drop) {
          drop.item2_id
        })
      }
      // Decor: wood, metal, leather and cloth, then the scrap.
      assert list.take(ids(155), 10)
        == list.flatten([
          tier(woods, at),
          tier(metals, at),
          tier(leathers, at),
          tier(cloths, at),
        ])
        as name
      // An implant: its relics first and its two power cores before the scrap.
      let implant = ids(301)
      assert list.take(implant, 2) == tier(relics, at) as name
      assert list.filter(implant, list.contains(list.flatten(cores), _))
        == tier(cores, at)
        as name
    },
  )
}

pub fn the_rune_fragment_follows_the_items_power_level_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(9, 78_096),
      #(10, 78_096),
      #(79, 78_100),
      #(80, 78_101),
      #(120, 78_103),
    ],
    fn(row) {
      let #(level, expected) = row
      assert list.filter_map(
          drops_of(item2_type: 15, level:, quality: 3),
          fn(drop) {
            case list.contains(fragments, drop.item2_id) {
              True -> Ok(drop.item2_id)
              False -> Error(Nil)
            }
          },
        )
        == [expected]
        as { "level " <> int.to_string(level) }
    },
  )
}

pub fn every_salvageable_type_has_a_family_and_every_result_is_held_by_the_tables_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // The lowest Salvage row of each type: type 0 is one no item has.
  let lowest =
    list.fold(salvage.all(tables), dict.new(), fn(lowest, row) {
      dict.upsert(lowest, row.item2_type_id, fn(level) {
        int.min(option.unwrap(level, row.level), row.level)
      })
    })
    |> dict.delete(0)
  assert dict.size(lowest) == 29 as "the item types a Salvage row names"
  let excepted =
    set.from_list(
      list.map(salvage_exception.all(tables), fn(row) { row.item2_id }),
    )
  let gear =
    list.filter(item2.all(tables), fn(row) {
      !set.contains(excepted, row.id)
      && int.bitwise_and(row.flags, 0x100) == 0
      && result.map(dict.get(lowest, row.item2_type_id), fn(level) {
        level <= row.power_level
      })
      == Ok(True)
    })
  assert list.length(gear) == 51_808
  assert set.from_list(list.map(gear, fn(row) { row.item2_type_id }))
    == set.from_list(dict.keys(lowest))
    as "each type has an item"
  let given =
    list.fold(gear, set.new(), fn(given, row) {
      let assert Ok(drops) =
        salvage_yield.drops(tables:, row:, level: row.power_level)
        as { "Item2 " <> int.to_string(row.id) <> " has results" }
      list.fold(drops, given, fn(given, drop) {
        assert drop.weight > 0
        set.insert(given, drop.item2_id)
      })
    })
  list.each(set.to_list(given), fn(item2_id) {
    let name = "Item2 " <> int.to_string(item2_id)
    assert result.is_ok(item2.get(tables:, id: Item2Id(item2_id))) as name
    let held_by_the_satchel =
      result.is_ok(supply_satchel.material_of(
        tables:,
        item2_id: Item2Id(item2_id),
      ))
    let scrap = list.contains([nano_tech_parts, eldan_tech_remnants], item2_id)
    assert held_by_the_satchel != scrap as name
  })
}
