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
import gleam/order

/// The quality the walker's player is geared at (ItemQuality row 3): most of a zone's quest
/// rewards. A guess at what a player of the level wears.
const quality = 3

/// An item worn at an equipped slot's bag index (location 0).
pub type Worn {
  Worn(bag_index: Int, item2_id: Int)
}

/// A quest reward that could be worn at a bag index, with its item's power level.
pub type Reward {
  Reward(bag_index: Int, item2_id: Int, power_level: Int)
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
  case loadout.of(tables:, class_id: ClassId(class_id), faction_id:) {
    Error(Nil) -> []
    Ok(held) -> {
      let wearer =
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
          house_item: False,
          tradeskills: [],
          achievements: [],
          loadout: held,
          materials: [],
        )
      let best =
        rewards(tables:, level:)
        |> list.group(fn(reward) { reward.bag_index })
        |> dict.values
        |> list.filter_map(fn(slot) {
          slot
          |> list.sort(stronger)
          |> list.find(fn(reward) { wearable(tables:, reward:, wearer:) })
        })
      dressed(worn: [], rewards: best)
    }
  }
}

/// What is worn after the rewards are put over `worn`: at each bag index that a reward takes,
/// the strongest of them; elsewhere what was worn.
pub fn dressed(
  worn worn: List(Worn),
  rewards rewards: List(Reward),
) -> List(Worn) {
  rewards
  |> list.sort(stronger)
  |> list.fold(#(dict.new(), list.new()), fn(so_far, reward) {
    let #(taken, chosen) = so_far
    case dict.has_key(taken, reward.bag_index) {
      True -> so_far
      False -> #(dict.insert(taken, reward.bag_index, Nil), [
        Worn(bag_index: reward.bag_index, item2_id: reward.item2_id),
        ..chosen
      ])
    }
  })
  |> fn(picked) {
    let #(taken, chosen) = picked
    list.append(
      list.filter(worn, fn(worn) { !dict.has_key(taken, worn.bag_index) }),
      chosen,
    )
  }
}

/// The higher power level first, then the lower item id.
fn stronger(a: Reward, b: Reward) -> order.Order {
  int.compare(b.power_level, a.power_level)
  |> order.break_tie(int.compare(a.item2_id, b.item2_id))
}

/// The rewards of the quality that the quests of this level or below give, at the lowest
/// bag index of each item's equipped slot flags.
fn rewards(
  tables tables: table_store.Tables,
  level level: Int,
) -> List(Reward) {
  use row <- list.filter_map(quest2_reward.all(tables))
  let given = quest_reward_kind.given_item(quest_reward_kind.of_row(row))
  case given, quest2.get(tables:, id: Quest2Id(row.quest2_id)) {
    Ok(item2_id), Ok(quest) if quest.con_level <= level -> {
      case
        item2.get(tables:, id: item2_id),
        item_property.equipped_slot_flags(tables:, item2_id: item2_id.value)
      {
        Ok(item), Ok(flags) if item.item_quality_id == quality && flags != 0 ->
          Ok(Reward(
            bag_index: lowest_bit(flags, 0),
            item2_id: item2_id.value,
            power_level: item.power_level,
          ))
        _, _ -> Error(Nil)
      }
    }
    _, _ -> Error(Nil)
  }
}

/// The place of the lowest bit of a mask that is not 0, counted from `from`.
fn lowest_bit(mask: Int, from: Int) -> Int {
  case int.bitwise_and(mask, 1) {
    0 -> lowest_bit(int.bitwise_shift_right(mask, 1), from + 1)
    _ -> from
  }
}

/// Whether the server's equip check lets the wearer wear the reward's item.
fn wearable(
  tables tables: table_store.Tables,
  reward reward: Reward,
  wearer wearer: Wearer,
) -> Bool {
  case
    equip_requirement.check(
      tables:,
      item2_id: Item2Id(reward.item2_id),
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
