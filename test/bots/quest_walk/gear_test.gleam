//// What the walked quests' player wears (`gear.chosen`), over the client's rows. Expected
//// values come from these places.
//// - A quest reward of type 1 gives the Item2 row it names (`quest_reward_kind`), and a
////   quest's level is its Quest2.conLevel.
//// - An item's classRequired and raceRequired are masks with bit id - 1, 0 for any; its
////   requiredLevel is the least level it may be worn at (`Item2`), and its category's
////   proficiency mask must share a bit with Class.startingItemProficiencies
////   (`equip_requirement`).
//// - An item takes the equipped slot whose bit its slot flags hold (`ItemSlot`).

import bots/quest_walk/gear.{Reward, Worn}
import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/data/table/class
import genesis_prime/data/table/id.{ClassId, Item2Id, Quest2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_reward
import genesis_prime/shared/item/item_property
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import support/client_tables
import tools/owned_test
import unitest

/// Warrior, Engineer, Esper, Medic, Stalker and Spellslinger (`Class`).
const classes = [1, 2, 3, 4, 5, 7]

/// Human, of both factions.
const race = 1

const factions = [166, 167]

/// The least Quest2.conLevel of a quest that gives each item.
fn given_at(tables: table_store.Tables) -> Dict(Int, Int) {
  list.fold(quest2_reward.all(tables), dict.new(), fn(given, reward) {
    let item = quest_reward_kind.given_item(quest_reward_kind.of_row(reward))
    let quest = quest2.get(tables:, id: Quest2Id(reward.quest2_id))
    case item, quest {
      Ok(item), Ok(quest) ->
        case dict.get(given, item.value) {
          Ok(level) if level <= quest.con_level -> given
          _ -> dict.insert(given, item.value, quest.con_level)
        }
      _, _ -> given
    }
  })
}

fn held(mask: Int, number: Int) -> Bool {
  mask == 0 || int.bitwise_and(mask, int.bitwise_shift_left(1, number - 1)) != 0
}

/// Fails unless the worn item is one the character of this class and level may wear.
fn assert_allowed(
  tables tables: table_store.Tables,
  given given: Dict(Int, Int),
  class_id class_id: Int,
  level level: Int,
  worn worn: gear.Worn,
) -> Nil {
  let Worn(bag_index:, item2_id:) = worn
  let name =
    "class "
    <> int.to_string(class_id)
    <> " level "
    <> int.to_string(level)
    <> " item "
    <> int.to_string(item2_id)
    <> " at bag index "
    <> int.to_string(bag_index)
  let assert Ok(item) = item2.get(tables:, id: Item2Id(item2_id)) as name
  let assert Ok(row) = class.get(tables:, id: ClassId(class_id)) as name
  let assert Ok(required) = item_property.equip_requirements(tables:, item2_id:)
    as name
  let assert Ok(flags) = item_property.equipped_slot_flags(tables:, item2_id:)
    as name
  assert held(item.class_required, class_id) as { name <> ": class" }
  assert held(item.race_required, race) as { name <> ": race" }
  assert required.proficiency_mask == 0
    || int.bitwise_and(
      required.proficiency_mask,
      row.starting_item_proficiencies,
    )
    != 0
    as { name <> ": proficiency" }
  assert int.bitwise_and(flags, int.bitwise_shift_left(1, bag_index)) != 0
    as { name <> ": slot" }
  assert item.required_level <= level as { name <> ": requiredLevel" }
  let assert Ok(quest_level) = dict.get(given, item2_id)
    as { name <> ": no quest gives it" }
  assert quest_level <= level as { name <> ": the quest's conLevel" }
}

pub fn every_level_wears_only_items_it_may_wear_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let given = given_at(tables)
  use class_id <- list.each(classes)
  use faction_id <- list.each(factions)
  use level <- list.each(
    list.repeat(Nil, 50) |> list.index_map(fn(_, i) { i + 1 }),
  )
  let worn = gear.chosen(tables:, class_id:, race_id: race, faction_id:, level:)
  let slots = list.map(worn, fn(worn) { worn.bag_index })
  assert list.unique(slots) == slots as "one item at each bag index"
  list.each(worn, fn(worn) {
    assert_allowed(tables:, given:, class_id:, level:, worn:)
  })
  case level {
    50 -> {
      assert list.length(worn) >= 6
        as {
          "class "
          <> int.to_string(class_id)
          <> " at level 50 wears rewards in most of its slots, not "
          <> int.to_string(list.length(worn))
        }
    }
    _ -> Nil
  }
}

pub fn the_best_reward_of_a_slot_is_worn_and_a_slot_with_none_stays_as_it_was_test() -> Nil {
  use <- owned_test.run(5000)
  let worn =
    gear.dressed(worn: [Worn(0, 10), Worn(16, 20)], rewards: [
      Reward(bag_index: 0, item2_id: 100, power_level: 5, quality: 3),
      Reward(bag_index: 0, item2_id: 101, power_level: 9, quality: 3),
      Reward(bag_index: 1, item2_id: 102, power_level: 3, quality: 3),
    ])
  assert list.sort(worn, fn(a, b) { int.compare(a.bag_index, b.bag_index) })
    == [Worn(0, 101), Worn(1, 102), Worn(16, 20)]
    as "the stronger reward, the only reward, and the item no reward replaces"
}
