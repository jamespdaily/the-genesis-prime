//// What the walked quests' player wears: for each equipped slot, the best quest reward its
//// level, class, race and faction let it wear.
////
//// ```
//// Quest2Reward items of quests up to the level ─▶ quality 3 ─▶ by slot, strongest first
////                                                             ─▶ first the server's check allows
//// ```

import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/character/item/wearer
import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/data/table/id.{ClassId, Item2Id, Quest2Id, RaceId}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_reward
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/loadout
import gleam/dict
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None}
import gleam/order
import gleam/result

/// The quality the walker's player is geared at (ItemQuality row 3): most of a zone's quest
/// rewards. A guess at what a player of the level wears.
const quality = 3

/// An item worn at an equipped slot's bag index (location 0).
pub type Worn {
  Worn(bag_index: Int, item2_id: Int)
}

/// A quest reward that could be worn at a bag index, with its item's power level and quality.
pub type Reward {
  Reward(bag_index: Int, item2_id: Int, power_level: Int, quality: Int)
}

/// The rewards a character of this class, race, faction and level wears. A class and faction
/// with no CharacterCreation row is no character, and wears none.
pub fn chosen(
  tables tables: table_store.Tables,
  class_id class_id: Int,
  race_id race_id: Int,
  faction_id faction_id: Int,
  level level: Int,
) -> List(Worn) {
  case wearer_of(tables:, class_id:, race_id:, faction_id:, level:) {
    Error(Nil) -> []
    Ok(wearer) -> {
      let best =
        rewards(tables:, level:)
        |> list.group(fn(reward) { reward.bag_index })
        |> dict.values
        |> list.filter_map(fn(slot) {
          slot
          |> list.sort(stronger)
          |> list.find(fn(reward) {
            wearable(tables:, item2_id: reward.item2_id, wearer:)
          })
        })
      dressed(worn: [], rewards: best)
    }
  }
}

/// The walker's character as the equip check reads it, none for a class and faction with no
/// CharacterCreation row.
pub fn wearer_of(
  tables tables: table_store.Tables,
  class_id class_id: Int,
  race_id race_id: Int,
  faction_id faction_id: Int,
  level level: Int,
) -> Result(Wearer, Nil) {
  use held <- result.map(loadout.of(
    tables:,
    class_id: ClassId(class_id),
    faction_id:,
  ))
  wearer.of(
    open_sets: limited_action_set.open_sets_of(opened: []),
    tables:,
    faction_id:,
    level:,
    race_id: RaceId(race_id),
    class_id: ClassId(class_id),
    // A Soldier (0) who is male (0), in no world and no zone: what the walk's own
    // character is does not change which reward its class and level allow.
    path: 0,
    gender: 0,
    world_id: 0,
    zone: 0,
    items: [],
    tradeskills: [],
    achievements: [],
    loadout: held,
    materials: [],
  )
}

/// What is worn after the rewards are put over `worn`: at each bag index that a reward takes,
/// the strongest of them; elsewhere what was worn.
pub fn dressed(
  worn worn: List(Worn),
  rewards rewards: List(Reward),
) -> List(Worn) {
  // The weakest first, since `dict.from_list` keeps the last of a bag index.
  let taken =
    rewards
    |> list.sort(fn(a, b) { stronger(b, a) })
    |> list.map(fn(reward) { #(reward.bag_index, reward.item2_id) })
    |> dict.from_list
  list.append(
    list.filter(worn, fn(worn) { !dict.has_key(taken, worn.bag_index) }),
    list.map(dict.to_list(taken), fn(slot) {
      Worn(bag_index: slot.0, item2_id: slot.1)
    }),
  )
}

/// The higher power level first, then the lower item id.
pub fn stronger(a: Reward, b: Reward) -> order.Order {
  int.compare(b.power_level, a.power_level)
  |> order.break_tie(int.compare(a.item2_id, b.item2_id))
}

/// The rewards of the quality that the quests of this level or below give, each at the bag
/// index its item is equipped at.
fn rewards(
  tables tables: table_store.Tables,
  level level: Int,
) -> List(Reward) {
  use row <- list.filter_map(quest2_reward.all(tables))
  let given = quest_reward_kind.given_item(quest_reward_kind.of_row(row))
  case given, quest2.get(tables:, id: Quest2Id(row.quest2_id)) {
    Ok(item2_id), Ok(quest) if quest.con_level <= level ->
      case ranked(tables:, item2_id: item2_id.value) {
        Ok(reward) if reward.quality == quality -> Ok(reward)
        _ -> Error(Nil)
      }
    _, _ -> Error(Nil)
  }
}

/// The item at the bag index it is equipped at, with its power level and quality; none for an item with
/// no row or no equipped slot.
pub fn ranked(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Reward, Nil) {
  use item <- result.try(
    item2.get(tables:, id: Item2Id(item2_id)) |> result.replace_error(Nil),
  )
  use bag_index <- result.map(
    item_property.equipped_slot_flags(tables:, item2_id:)
    |> result.replace_error(Nil)
    |> result.try(item_property.equipped_slot_index),
  )
  Reward(
    bag_index:,
    item2_id:,
    power_level: item.power_level,
    quality: item.item_quality_id,
  )
}

/// Whether the server's equip check lets the wearer wear the item.
pub fn wearable(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
  wearer wearer: Wearer,
) -> Bool {
  case
    equip_requirement.check(
      tables:,
      item2_id: Item2Id(item2_id),
      crafted: None,
      wearer:,
    )
  {
    Ok(equip_requirement.Wearable) -> True
    Ok(equip_requirement.Refused(..))
    | Ok(equip_requirement.PrerequisiteNotRead(..)) -> False
    // An item whose rows the tables cannot give is not put on, and is named.
    Error(error) -> {
      io.println_error(equip_requirement.describe(error:))
      False
    }
  }
}
