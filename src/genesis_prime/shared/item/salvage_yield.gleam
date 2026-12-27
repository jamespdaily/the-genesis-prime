//// What a salvage of gear gives: one thing, drawn from the list `drops` makes of the item's
//// type, power level and quality. The client's tables name no result of a salvage
//// (`Salvage.item2TypeId`), so the kinds and their shares are retail records: the "Salvaged to"
//// tabs of Jabbithole's item pages, 4.71 million recorded results.
////
//// ```
//// Item2 type ─▶ family: kinds and their weights ─┐
//// power level, quality ─▶ each kind's items and shares ─┴▶ weight x share per item
//// ```
////
//// - **One salvage of gear gives one thing**, this project's choice: no record says how many a salvage
////   of gear gives, as the recorded shares are over all results.
//// - **Kinds** are weighted in tenths of a percent of the retail pool; old reagents with no item
////   of today are left out, so a type's weights do not add to 1000. The shares of one kind add
////   to 100.
//// - **Tier** is by the item's power level: below 15 is 1, and 15, 25, 35 and 45 start tiers 2
////   to 5 (retail: the leather, cloth, ore, relic, wood and core all change there).
//// - **The materials** are the rows of TradeskillMaterial by category and displayIndex
////   (`TradeskillMaterial.categories`): metals, leathers and cloths three to a tier (retail's
////   leather shares 73, 21 and 6 are used for all three), Omni-Plasm and the Eldan part, the
////   woods, the seven signs, the eight rune fragments and the basic and advanced power core.
//// - **The rune fragment** is the highest one whose runes' power level
////   (`TradeskillSchematic2.rune.fragment_power`, the fragment's own Item2.powerLevel) is not
////   above the item's, and the lowest below every one. Which fragment a level gives is a marked
////   guess: retail's old fragments barely follow level.
//// - **The power core** splits by the item's quality, a recorded "Rough" core counted as basic;
////   a quality above 5 takes 5's split (a marked guess).
//// - **A quest item** gives what `quest_yield` names, one of each, with no draw.
//// - Gaps: the five rarer tech scraps are never given (a marked guess), and the extra result of
////   a salvage critical (`ItemQuality.salvageCritChance`) is missing: retail gives no amounts.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_material
import genesis_prime/shared/creature/creature_drop.{type Drop, Drop}
import gleam/dict
import gleam/int
import gleam/list
import gleam/result

/// The quest items a player salvages, each with what it gives, with no draw:
/// - 32895, the Unusable Crafting Prototype of quests 9035, 9044, 9048 and 9049, gives the two
///   parts their type 4 objectives collect (client texts 483378, 485131).
/// - 34057, the Damaged Protostar Dye Collection of quests 9083 and 9102, gives the dye
///   34058 (client texts 497558, 500255 say so; retail records 2,258 of 2,281 results).
const quest_yields = [#(32_895, [32_896, 32_897]), #(34_057, [34_058])]

/// The scrap below item level 35 (Nano Tech Parts) and from it (Eldan Tech Remnants).
const scrap_below = 13_099

const scrap_from = 16_034

const scrap_changes_at = 35

/// The item levels where tiers 2 to 5 start.
const tier_starts = [15, 25, 35, 45]

/// TradeskillMaterial categories.
const category_metal = 1

const category_leather = 6

const category_cloth = 7

const category_relic = 5

const category_wood = 8

const category_rune = 18

const category_core = 24

/// The elements' shares, in the signs' displayIndex order: Fire, Water, Earth, Air, Life,
/// Logic and Fusion.
const sign_shares = [22, 22, 22, 20, 6, 5, 3]

/// The shares of the three materials of a tier, in displayIndex order.
const material_shares = [73, 21, 6]

/// Omni-Plasm and the Eldan part.
const relic_shares = [80, 20]

/// What a salvage draws one of.
type Kind {
  Metal
  Leather
  Cloth
  Relic
  Wood
  Sign
  Fragment
  Core
  Scrap
}

/// The items of each kind, by tier, from the tables.
type Materials {
  Materials(
    metals: List(List(Int)),
    leathers: List(List(Int)),
    cloths: List(List(Int)),
    relics: List(List(Int)),
    woods: List(List(Int)),
    signs: List(Int),
    /// The rune fragments with the power level of their runes, lowest first.
    fragments: List(#(Int, Int)),
    /// The basic and the advanced core.
    cores: List(List(Int)),
  )
}

const materials_key: table_store.DerivedKey(Materials) =
  table_store.DerivedKey("SalvageYieldMaterials")

/// The items a salvage gives, read from TradeskillMaterial once with the tables. A row or an
/// item that is missing fails the load, and so does a missing item of a quest item's yield.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: materials_key, build: fn(tables) {
    let rows =
      list.map(tradeskill_material.all(tables), fn(row) {
        #(
          #(
            { tradeskill_material.tradeskill_material_category_id(row) }.value,
            row.display_index,
          ),
          tradeskill_material.item2_id_stat_revolution(row),
        )
      })
      |> dict.from_list
    let item = fn(category, index) {
      dict.get(rows, #(category, index))
      |> result.try(fn(id) {
        item2.get(tables:, id:) |> result.replace(id.value)
      })
      |> result.replace_error(
        "salvage gives the material of TradeskillMaterial category "
        <> int.to_string(category)
        <> " and displayIndex "
        <> int.to_string(index)
        <> ", whose row or item is missing",
      )
    }
    let items = fn(category, indexes) {
      list.try_map(indexes, item(category, _))
    }
    // The items of each of the five tiers: `indexes` gives a tier's displayIndexes.
    let tiers = fn(category, indexes) {
      list.try_map([0, 1, 2, 3, 4], fn(tier) { items(category, indexes(tier)) })
    }
    let three = fn(tier) { [3 * tier, 3 * tier + 1, 3 * tier + 2] }
    use metals <- result.try(tiers(category_metal, three))
    use leathers <- result.try(tiers(category_leather, three))
    use cloths <- result.try(tiers(category_cloth, three))
    use relics <- result.try(
      tiers(category_relic, fn(tier) { [tier, 5 + tier] }),
    )
    use woods <- result.try(tiers(category_wood, fn(tier) { [tier] }))
    use cores <- result.try(
      tiers(category_core, fn(tier) { [6 * tier + 1, 6 * tier + 2] }),
    )
    use signs <- result.try(items(category_rune, [0, 1, 2, 3, 4, 5, 6]))
    use fragments <- result.try(
      items(category_rune, [7, 8, 9, 10, 11, 12, 13, 14]),
    )
    use fragments <- result.try(
      list.try_map(fragments, fn(id) {
        item2.get(tables:, id: Item2Id(id))
        |> result.map(fn(row) { #(row.power_level, id) })
        |> result.replace_error("a rune fragment has no Item2 row")
      }),
    )
    use _ <- result.try(
      list.try_map([scrap_below, scrap_from], fn(id) {
        item2.get(tables:, id: Item2Id(id))
        |> result.replace_error(
          "salvage gives the scrap Item2 "
          <> int.to_string(id)
          <> ", which has no row",
        )
      }),
    )
    use _ <- result.try(
      list.flat_map(quest_yields, fn(quest_yield) { quest_yield.1 })
      |> list.try_map(fn(id) {
        item2.get(tables:, id: Item2Id(id))
        |> result.replace_error(
          "salvage gives the quest item Item2 "
          <> int.to_string(id)
          <> ", which has no row",
        )
      }),
    )
    Ok(Materials(
      metals:,
      leathers:,
      cloths:,
      relics:,
      woods:,
      signs:,
      fragments:,
      cores:,
    ))
  })
}

/// The items a quest item salvages into, one of each; an error for an item that is not one of
/// them.
pub fn quest_yield(item2_id: Int) -> Result(List(Int), Nil) {
  list.key_find(quest_yields, item2_id)
}

/// The results a salvage of an item of `row` and power level `level` draws from, with their
/// weights; an error for a type with none. The level is the item's own to give, as a crafted
/// item's is its power core's (`item_property.level_row`).
pub fn drops(
  tables tables: table_store.Tables,
  row row: item2.Item2,
  level level: Int,
) -> Result(List(Drop), Nil) {
  use kinds <- result.map(family(row.item2_type_id))
  let materials = table_store.derived(tables:, key: materials_key)
  list.flat_map(kinds, fn(kind) {
    let #(kind, weight) = kind
    list.map(
      results(materials:, kind:, level:, quality: row.item_quality_id),
      fn(found) {
        let #(item2_id, share) = found
        Drop(item2_id:, weight: weight * share)
      },
    )
  })
}

/// The kinds an Item2 type salvages into, with their weights.
fn family(item2_type_id: Int) -> Result(List(#(Kind, Int)), Nil) {
  let gear = fn(material, sign, fragment, core, scrap) {
    Ok(
      list.append(material, [
        #(Sign, sign),
        #(Fragment, fragment),
        #(Core, core),
        #(Scrap, scrap),
      ]),
    )
  }
  case item2_type_id {
    // Light, medium and heavy armor.
    1 | 2 | 3 | 4 | 5 | 6 -> gear([#(Cloth, 336)], 165, 90, 136, 179)
    8 | 9 | 10 | 11 | 12 | 13 -> gear([#(Leather, 424)], 161, 88, 132, 174)
    15 | 16 | 17 | 18 | 19 | 20 -> gear([#(Metal, 412)], 158, 95, 131, 191)
    // Weapons, the energy shield, the weapon attachment, the support system and the implant.
    45 | 46 | 48 | 51 | 79 | 204 -> gear([#(Metal, 373)], 172, 104, 148, 175)
    53 -> gear([#(Metal, 356)], 190, 101, 166, 160)
    298 -> gear([#(Metal, 364)], 166, 120, 147, 168)
    299 -> gear([#(Leather, 303), #(Metal, 82)], 189, 102, 141, 162)
    301 -> gear([#(Relic, 421)], 167, 117, 119, 164)
    // Decor.
    155 ->
      Ok([
        #(Wood, 445),
        #(Metal, 115),
        #(Leather, 87),
        #(Cloth, 77),
        #(Scrap, 219),
      ])
    _ -> Error(Nil)
  }
}

/// The items of one kind for an item of `level` and `quality`, each with its share of 100.
fn results(
  materials materials: Materials,
  kind kind: Kind,
  level level: Int,
  quality quality: Int,
) -> List(#(Int, Int)) {
  let tier = list.count(tier_starts, fn(start) { level >= start })
  // The load read five tiers of each, so the drop leaves the item's own first.
  let of_tier = fn(tiers, shares) {
    list.drop(tiers, tier) |> list.take(1) |> list.flatten |> list.zip(shares)
  }
  case kind {
    Metal -> of_tier(materials.metals, material_shares)
    Leather -> of_tier(materials.leathers, material_shares)
    Cloth -> of_tier(materials.cloths, material_shares)
    Relic -> of_tier(materials.relics, relic_shares)
    Wood -> of_tier(materials.woods, [100])
    Sign -> list.zip(materials.signs, sign_shares)
    Fragment -> fragment(materials.fragments, level)
    Core -> of_tier(materials.cores, core_shares(quality))
    Scrap ->
      case level < scrap_changes_at {
        True -> [#(scrap_below, 100)]
        False -> [#(scrap_from, 100)]
      }
  }
}

/// The highest fragment whose runes are not above `level`, else the lowest; `fragments` are
/// lowest first.
fn fragment(fragments: List(#(Int, Int)), level: Int) -> List(#(Int, Int)) {
  list.take_while(fragments, fn(fragment) { fragment.0 <= level })
  |> list.last
  |> result.lazy_or(fn() { list.first(fragments) })
  |> result.map(fn(fragment) { [#(fragment.1, 100)] })
  |> result.unwrap([])
}

/// The shares of the basic and the advanced core by item quality.
fn core_shares(quality: Int) -> List(Int) {
  case quality {
    4 -> [42, 58]
    _ if quality < 4 -> [75, 25]
    _ -> [33, 67]
  }
}
