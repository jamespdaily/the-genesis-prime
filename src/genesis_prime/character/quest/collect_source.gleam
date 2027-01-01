//// Where the item of a collect objective (quest objective type 4) comes from: a kill of a
//// creature of the objective's reward pane, or a use of a creature the objective is linked
//// to, gives 1 of the item while the player holds fewer than the objective's count.
////
//// ```
//// Killed(unit) ─▶ open type 4 objective whose reward pane lists the unit ─┐
//// Used(unit)   ─▶ open type 4 objective a creature row links the unit to ─┴▶ owed ─▶ [item]
//// ```
////
//// - **No client table gives the item.** The client counts nothing for a type 4 objective, it
////   shows the count of the item held (`quest.held_count`), and no client table gives the
////   item to a player: no Quest2 push, no Spell4Effects give or loot effect, no type 42 row
////   on a type 4 objective. The source is the server's rule, approved by Jim on 2026-12-03:
////   the creatures of the objective's reward pane hold the item, as the pane names the
////   creatures a kill objective counts (`objective.counts` reads the pane for a kill objective
////   or a kill script only, `0x140550c50`, and counts nothing for a type 4 objective), and the
////   creature a row links to the objective is the one the client offers for use
////   (`objective_link`). Each object of a linked creature gives its item once
////   (`linked_uses`).
//// - **Only the pane's creatures.** A pane that lists no creature (a faction or race test)
////   names no holder, so it gives nothing.
//// - **A dye crate gives the collection, not the dye.** Creature2 53310 (quest 9083) and 53449
////   (quest 9102) are linked to an objective that collects Item2 34058, and give the damaged
////   collection 34057, which the player salvages into it (`salvage_yield.quest_yield`). Each
////   crate's Prerequisite (23462, 24235) holds a type 14 condition of comparison 2 on 34057, and
////   the quests' texts (497558, 500255) say to salvage it. So a crate gives one only while the
////   player holds none, and it is never remembered or released: the client offers it again.
//// - **One item for each event and item.** Two open objectives for one item take the
////   shortage once, and the shortage of an objective is its count less what the bags and the loot holder hold.
//// - **The objective must be open and its quest Accepted.** A quest Achieved (state 2) has
////   its count full, though an objective's bit may not be set (`quest_view.state`).
//// - **An item with no Item2 row** cannot be held, so it is owed nothing (`gaps`).

import genesis_prime/character/loot_holder.{type Holder}
import genesis_prime/character/quest/quest
import genesis_prime/character/quest/quest_log
import genesis_prime/data/gap
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{type Creature2Id, type Item2Id, Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/item2_family
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/target_group
import genesis_prime/platform/store/store.{type HeldItem, type HeldMaterial}
import genesis_prime/shared/item/salvage_yield
import genesis_prime/shared/quest/objective_event.{type Event, Killed, Used}
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view.{type QuestView}
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// What gives a collect objective its item: the creatures a row links to it (the first
/// source when it has both), or the reward pane's group when it lists creatures.
pub type Source {
  Linked(creatures: List(Creature2Id))
  Pane(group: Int)
  NoCreature
}

/// The dye crates, each with the item it gives in place of its objective's.
const crate_collections = [#(53_310, 34_057), #(53_449, 34_057)]

/// The state number of an Accepted quest (`quest_view.state`).
const accepted = 1

/// The source of the objective at `index` of the quest.
pub fn source_of(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
) -> Source {
  case objective_link.creatures_linked(tables:, quest_id:, index:) {
    [] ->
      case pane_lists_creatures(tables:, objective:) {
        True -> Pane(group: objective.reward_pane)
        False -> NoCreature
      }
    creatures -> Linked(creatures:)
  }
}

/// The items one event owes the player, each once: a kill of a creature of an open
/// collect objective's pane, or a use of a creature linked to it, owes the objective's item
/// while the held count is short.
pub fn owed(
  view view: QuestView,
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  holding holding: Holder,
  event event: Event,
) -> List(Item2Id) {
  case event {
    Killed(target:, ..) ->
      shortages(view:, tables:, items:, materials:, holding:)
      |> list.filter(fn(found) {
        let #(_, _, objective, _) = found
        pane_lists_creatures(tables:, objective:)
        && target_group.contains(
          tables:,
          group: objective.reward_pane,
          unit: target,
        )
      })
      |> items_of
    Used(target:, unit:, by_item: False, ..) -> {
      let short =
        linked_uses(view:, tables:, target:, spawn: unit.spawn_id)
        |> list.filter(fn(found) {
          held(tables:, items:, materials:, holding:, item: found.3)
          < { found.2 }.count
        })
        |> items_of
      case collection_of(target.creature_id), short {
        Error(Nil), _ -> short
        Ok(_), [] -> []
        // `short`, asked at the grant, gives none while one is held or owed.
        Ok(collection), _ -> [collection]
      }
    }
    Used(by_item: True, ..)
    | objective_event.TalkedTo(..)
    | objective_event.Cast(..)
    | objective_event.Touched(..) -> []
  }
}

/// The item the creature gives in place of its objective's, for a dye crate.
pub fn collection_of(creature_id: Creature2Id) -> Result(Item2Id, Nil) {
  list.key_find(crate_collections, creature_id.value) |> result.map(Item2Id)
}

/// Whether an open collect objective still needs this item: one of an Accepted quest, with
/// fewer held than its count. A dye crate's collection is needed while an item it salvages into
/// is, and no collection is held.
pub fn short(
  view view: QuestView,
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  holding holding: Holder,
  item item: Item2Id,
) -> Bool {
  let shortages = shortages(view:, tables:, items:, materials:, holding:)
  let needed = fn(wanted) {
    list.any(shortages, fn(found) { { found.3 }.value == wanted })
  }
  case list.any(crate_collections, fn(crate) { crate.1 == item.value }) {
    False -> needed(item.value)
    True ->
      held(tables:, items:, materials:, holding:, item:) == 0
      && salvage_yield.quest_yield(item.value)
      |> result.unwrap([])
      |> list.any(needed)
  }
}

/// The Item2Family of the client's "Quest Item" items (localized text 190358).
const quest_item_family = 24

const quest_items_key: table_store.DerivedKey(Set(Int)) =
  table_store.DerivedKey("QuestItems")

/// The quest items, as a value the tables' load builds once under the tables' key: each item
/// of Item2Family 24 that a type 4 objective names. A load whose Item2Family table lacks row
/// 24 fails.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: quest_items_key, build: fn(tables) {
    use _ <- result.try(
      item2_family.get(tables:, id: id.Item2FamilyId(quest_item_family))
      |> result.replace_error(
        "the table Item2Family has no row "
        <> int.to_string(quest_item_family)
        <> ", the client's Quest Item family",
      ),
    )
    let named =
      quest_objective.all(tables)
      |> list.filter_map(fn(row) {
        objective_kind.collected_item(objective_kind.of_row(row))
      })
      |> list.map(fn(item) { item.value })
      |> set.from_list
    Ok(
      item2.all(tables)
      |> list.filter(fn(row) {
        row.item2_family_id == quest_item_family
        && set.contains(named, item2.id(row).value)
      })
      |> list.map(fn(row) { item2.id(row).value })
      |> set.from_list,
    )
  })
}

/// Whether the item is one of the client's "Quest Item" family that a type 4 objective names:
/// a drop gives it only to a player an open collect objective still needs it of (`rollable`).
pub fn quest_item(
  tables tables: table_store.Tables,
  item item: Item2Id,
) -> Bool {
  set.contains(table_store.derived(tables:, key: quest_items_key), item.value)
}

/// Whether the item is of the client's "Quest Item" family, whether or not an objective names
/// it: the coverage measure counts those a drop still gives to any player.
pub fn of_quest_family(
  tables tables: table_store.Tables,
  item item: Item2Id,
) -> Bool {
  item2.get(tables:, id: item)
  |> result.map(fn(row) { row.item2_family_id == quest_item_family })
  |> result.unwrap(or: False)
}

/// Whether a drop may give the item to this player: any item but a quest item, and a quest
/// item only while an open collect objective still needs it (`short`).
pub fn rollable(
  view view: QuestView,
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  holding holding: Holder,
  item item: Item2Id,
) -> Bool {
  !quest_item(tables:, item:)
  || short(view:, tables:, items:, materials:, holding:, item:)
}

/// Whether the unit is one a use of gives an open collect objective its item: a creature a
/// row links to an open collect objective of an Accepted quest, whose item has a row, and
/// whose object the objective has not used yet (`linked_uses`).
pub fn offered_use(
  view view: QuestView,
  tables tables: table_store.Tables,
  unit unit: target_group.Unit,
  spawn spawn: SpawnId,
) -> Bool {
  linked_uses(view:, tables:, target: unit, spawn:) != []
}

/// The open collect objectives a use of the object of the spawn `spawn` gives its item to:
/// those the creature is linked to (`open_collects`) that have not remembered this object
/// (`quest_log.is_used`; the objective's `used` set is saved with the quest). The use that
/// gives the item is the one that remembers the spawn (`objective.advance`), so each object
/// gives its item once, as each object of a type 5 objective counts once.
pub fn linked_uses(
  view view: QuestView,
  tables tables: table_store.Tables,
  target target: target_group.Unit,
  spawn spawn: SpawnId,
) -> List(#(Int, Int, quest_row.Objective, Item2Id)) {
  open_collects(view:, tables:)
  |> list.filter(fn(found) {
    let #(quest_id, index, _, _) = found
    list.contains(
      objective_link.creatures_linked(tables:, quest_id:, index:),
      target.creature_id,
    )
    && !quest_view.is_used(
      view:,
      quest: quest_view.quest_of(tables:, quest_id:),
      index:,
      unit: spawn,
    )
  })
}

/// The creature of each pane of a type 4 objective a quest names that the Creature2 table
/// lacks: a load that cannot place the creature of a pane must not start.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "QuestObjective",
      column: "targetGroupIdRewardPane",
      to_table: "Creature2",
      missing: fn(tables) {
        quest_log.listed_objectives(tables)
        |> dict.values
        |> list.filter_map(fn(places) {
          list.first(places) |> result.map(fn(place) { place.2 })
        })
        |> list.filter(fn(objective) {
          result.is_ok(objective_kind.collected_item(objective.kind))
        })
        |> list.flat_map(fn(objective) {
          target_group.listed_creatures(tables:, group: objective.reward_pane)
        })
        |> list.unique
        |> list.filter(fn(creature_id) {
          result.is_error(creature2.get(
            tables:,
            id: id.Creature2Id(creature_id),
          ))
        })
      },
    ),
  ]
}

/// What a collect objective does not get from the server.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Collect objectives",
      missing: "that a creature of a collect objective's reward pane has a spawn the player can fight: the load has no spawn table to check it, so a pane creature that the world database places nowhere gives its item to no kill",
    ),
    gap.Entry(
      area: "Collect objectives",
      missing: "an item for an objective whose item has no Item2 row: no item can be held for it, so a kill or a use owes nothing and the objective stays open",
    ),
    gap.Entry(
      area: "Collect objectives",
      missing: "an item for an objective that no creature is linked to and no reward pane lists a creature of: no client table names a holder, so another quest's reward, a creature only a retail record names or no source at all gives it to no one (the coverage measure counts each). A salvage result comes from the quest item the player salvages",
    ),
  ]
}

/// Whether the objective's reward pane lists a creature.
fn pane_lists_creatures(
  tables tables: table_store.Tables,
  objective objective: quest_row.Objective,
) -> Bool {
  use <- bool.guard(when: objective.reward_pane == 0, return: False)
  target_group.listed_creatures(tables:, group: objective.reward_pane) != []
}

/// The open collect objectives of the Accepted quests whose item has an Item2 row, as quest
/// id, index, objective and item.
fn open_collects(
  view view: QuestView,
  tables tables: table_store.Tables,
) -> List(#(Int, Int, quest_row.Objective, Item2Id)) {
  list.flat_map(quest_view.active_ids(view:), fn(quest_id) {
    let quest = quest_view.quest_of(tables:, quest_id:)
    use <- bool.guard(
      when: quest_view.state(view:, quest:) != accepted,
      return: [],
    )
    quest_view.open_objectives(view:, quest:)
    |> list.filter_map(fn(open) {
      let #(index, objective) = open
      use item <- result.try(objective_kind.collected_item(objective.kind))
      use _ <- result.map(item2.get(tables:, id: item))
      #(quest_id, index, objective, item)
    })
  })
}

/// The open collect objectives the held items and the drops that lie for the player do not
/// fill yet.
fn shortages(
  view view: QuestView,
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  holding holding: Holder,
) -> List(#(Int, Int, quest_row.Objective, Item2Id)) {
  open_collects(view:, tables:)
  |> list.filter(fn(found) {
    held(tables:, items:, materials:, holding:, item: found.3)
    < { found.2 }.count
  })
}

/// How many of the item the player holds: in the bags (`quest.held_count`) and in the drops
/// that lie for the player, which the take will put there.
fn held(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
  holding holding: Holder,
  item item: Item2Id,
) -> Int {
  quest.held_count(tables:, items:, materials:, item2_id: item)
  + loot_holder.count_of(holder: holding, item2_id: item)
}

fn items_of(
  found: List(#(Int, Int, quest_row.Objective, Item2Id)),
) -> List(Item2Id) {
  list.map(found, fn(entry) { entry.3 }) |> list.unique
}
