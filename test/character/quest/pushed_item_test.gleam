//// The items a quest gives when it is accepted (`genesis_prime/character/quest/pushed_item`),
//// as the character's rule carries them out. Expected values come from these places.
//// - Quest2 9035 pushes 1 of Item2 32895, the Unusable Crafting Prototype (`pushed_itemId0`,
////   `pushed_itemCount0`); creature 22691 gives it; it is an Exile quest of level 8.
//// - QuestObjective 16242 and 16243 of quest 9035 collect Item2 32896 and 32897.
//// - A pushed count of 0 means 1: bezgelor's reading, this server's marked guess.
//// - This server's choices: only what the player does not hold is given, and bags with no room
////   refuse the accept with the generic error Item_InventoryFull (27).

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_frame
import genesis_prime/character/character_rule.{type Out, type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/inventory
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/pushed_item
import genesis_prime/character/quest/quest
import genesis_prime/character/quest/quest_log
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/quest_accept.{QuestAccept}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/salvage_yield
import genesis_prime/shared/quest/quest_row
import gleam/int
import gleam/list
import shared/item/item_charge_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/client_tables
import support/facts_support
import support/fixture_tables
import support/path_unlock_support
import support/planted_table.{Integer}
import support/quest_walker_support
import support/whole_data
import tools/owned_test
import unitest

/// The Exiles' Faction2 id.
const exile = 167

const giver = 22_691

const prototype_quest = 9035

const prototype = 32_895

const in_bags = 1

const opcode_item_added = 0x0111

/// Item.CodeEnumItemUpdateReason Quest.
const reason_quest = 8

/// An Exile of level 8 holding `items` besides what it entered with.
fn player(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
) -> #(State, Rules) {
  let #(player, rules) =
    driver.a_player_of_faction(tables:, faction: exile, level: 8, quests: [])
  #(
    State(..player.character, items: list.append(player.character.items, items)),
    rules,
  )
}

/// The dialog's accept of quest 9035, its giver one metre away.
fn accept(state state: State, rules rules: Rules) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq: 1,
      intent: intent_character.Quest(
        asked: quest.AcceptAsked(request: QuestAccept(
          item: ItemPlace(location: 300, bag_index: 4_294_967_295),
          quest_id: prototype_quest,
        )),
      ),
      facts: facts_support.at(
        picture: quest_walker_support.creature(
          creature_id: giver,
          gap: 1.0,
          alive: True,
          hostile: False,
        ),
        now_ms: 0,
      ),
    ),
  )
}

/// The stacks the one ask of the store makes, each as its Item2 and count.
fn made_by(outs outs: List(Out)) -> List(#(Int, Int)) {
  list.flat_map(path_unlock_support.asked(outs:), fn(request) {
    case request {
      store.Items(store.BuyFromVendor(item2_id:, make:, cost: 0, ..)) ->
        list.map(make, fn(stack) { #(item2_id.value, stack.stack_count) })
      _ -> panic as "the accept asks for items at no cost and nothing else"
    }
  })
}

fn held_prototype(guid guid: Int, index index: Int) -> HeldItem {
  item_charge_support.held(
    guid:,
    item2: prototype,
    location: in_bags,
    bag_index: index,
    count: 1,
    charges: 0,
  )
}

pub fn accepting_a_quest_gives_its_pushed_item_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = player(tables: character_tables.shared(), items: [])
  let #(accepted, outs) = accept(state:, rules:)
  assert quest_log.stored_state(log: accepted.quests, quest_id: prototype_quest)
    == 1
    as "the quest is accepted"
  assert made_by(outs:) == [#(prototype, 1)]
    as "Quest2 9035 pushes one of 32895"
  let assert [store.Items(store.BuyFromVendor(make: [stack], ..))] =
    path_unlock_support.asked(outs:)
    as "one stack is made"
  let made =
    store.HeldItem(
      item_guid: 9200,
      item2_id: Item2Id(prototype),
      location: stack.location,
      bag_index: stack.bag_index,
      stack_count: stack.stack_count,
      words: stack.words,
    )
  let #(saved, answered) =
    character_rule.step(
      state: accepted,
      rules:,
      now: world_entry_support.now(),
      message: loot.answered(store.Bought(amount: 0, made: [made])),
    )
  assert list.contains(saved.items, made) as "the prototype is in the bags"
  let #(_, applied) = driver.applied_each(state: saved, rules:, outs:)
  // The answer's item frames go before the unit's copy.
  let frames =
    list.append(loot.written(outs: answered), driver.all_frames(outs: applied))
  let assert [added] =
    world_entry_support.items_added(
      frames: list.filter(frames, fn(frame) {
        frame.message_id == opcode_item_added
      }),
    )
    as "one 0x111 tells the client of the item"
  assert #(added.held_item.item.item_id, added.held_item.reason)
    == #(prototype, reason_quest)
  assert driver.system_lines(outs: answered) == []
    as "no line of a development command is written"
}

pub fn a_pushed_count_of_zero_gives_one_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changed(
    table: "Quest2",
    id: prototype_quest,
    with: [#("pushed_itemCount0", Integer(0))],
  )
  let #(state, rules) = player(tables:, items: [])
  let #(_, outs) = accept(state:, rules:)
  assert made_by(outs:) == [#(prototype, 1)]
}

pub fn an_item_already_held_is_not_given_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let held = held_prototype(guid: 9101, index: 4)
  let #(state, rules) = player(tables: character_tables.shared(), items: [held])
  let #(accepted, outs) = accept(state:, rules:)
  assert quest_log.stored_state(log: accepted.quests, quest_id: prototype_quest)
    == 1
    as "the quest is accepted"
  assert path_unlock_support.asked(outs:) == []
    as "the player holds what the quest pushes"
  // A quest that pushes two of an item the player holds one of gives the one that is short.
  use tables <- fixture_tables.changed(
    table: "Quest2",
    id: prototype_quest,
    with: [#("pushed_itemCount0", Integer(2))],
  )
  let #(state, rules) = player(tables:, items: [held])
  let #(_, outs) = accept(state:, rules:)
  assert made_by(outs:) == [#(prototype, 1)] as "only the shortage is given"
}

pub fn full_bags_refuse_the_accept_and_leave_the_log_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(base, rules) = player(tables: character_tables.shared(), items: [])
  let assert Ok(size) = inventory.size(items: base.items, tables: rules.tables)
    as "the bags' size is read"
  let taken =
    list.filter_map(base.items, fn(item) {
      case item.location == in_bags {
        True -> Ok(item.bag_index)
        False -> Error(Nil)
      }
    })
  let fillers =
    int.range(from: 0, to: size, with: [], run: fn(indexes, index) {
      [index, ..indexes]
    })
    |> list.filter(fn(index) { !list.contains(taken, index) })
    |> list.map(fn(index) { held_filler(index:) })
  let full = State(..base, items: list.append(base.items, fillers))
  let #(after, outs) = accept(state: full, rules:)
  assert after.quests == full.quests as "the quest is not accepted"
  assert after.items == full.items
  assert path_unlock_support.asked(outs:) == [] as "nothing is asked"
  assert driver.all_frames(outs:)
    == [character_frame.generic_error_frame(code: inventory.inventory_full)]
    as "the accept is answered with Item_InventoryFull alone"
}

/// A full stack of an item no quest pushes, at a place of the bags.
fn held_filler(index index: Int) -> HeldItem {
  item_charge_support.held(
    guid: 8000 + index,
    item2: 14_784,
    location: in_bags,
    bag_index: index,
    count: 250,
    charges: 0,
  )
}

/// The items and counts of the row's six push slots that name an item.
fn pushed_slots(row row: Quest2) -> List(#(Int, Int)) {
  [
    #(row.pushed_item_id0, row.pushed_item_count0),
    #(row.pushed_item_id01, row.pushed_item_count01),
    #(row.pushed_item_id02, row.pushed_item_count02),
    #(row.pushed_item_id03, row.pushed_item_count03),
    #(row.pushed_item_id04, row.pushed_item_count04),
    #(row.pushed_item_id05, row.pushed_item_count05),
  ]
  |> list.filter(fn(slot) { slot.0 != 0 })
}

pub fn every_pushed_item_is_held_by_the_tables_or_counted_as_a_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let pushing =
    quest2.all(tables)
    |> list.filter(fn(row) { pushed_slots(row:) != [] })
  let slots = list.flat_map(pushing, fn(row) { pushed_slots(row:) })
  let items = list.map(slots, fn(slot) { slot.0 }) |> list.unique
  let missing =
    list.filter(items, fn(item) {
      item2.get(tables:, id: Item2Id(item)) == Error(Nil)
    })
  let deprecated =
    list.filter(items, fn(item) {
      item_property.is_deprecated(tables:, item: Item2Id(item))
    })
  assert list.length(deprecated) == 3 as "deprecated pushed items"
  assert #(list.length(pushing), list.length(slots), list.length(items))
    == #(114, 117, 108)
    as "114 quests fill 117 push slots with 108 items"
  assert list.length(missing) == 9
    as "9 pushed items have no Item2 row, the gap that is counted"
  assert list.count(pushing, fn(row) { list.length(pushed_slots(row:)) == 2 })
    == 3
    as "3 quests push two items, of which the first is given"
  list.each(pushing, fn(row) {
    let assert [#(first, count), ..] = pushed_slots(row:)
      as "the quest pushes an item"
    let expected = case
      list.contains(missing, first) || list.contains(deprecated, first)
    {
      True -> pushed_item.NoItem(item2_id: Item2Id(first))
      False ->
        pushed_item.Item(item2_id: Item2Id(first), count: int.max(count, 1))
    }
    assert pushed_item.owed(quest: row, tables:, items: [], materials: [])
      == expected
      as { "quest " <> int.to_string(quest2.id(row).value) }
  })
}

pub fn the_prototypes_yield_is_what_its_quests_objectives_name_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let quests =
    quest2.all(tables)
    |> list.filter(fn(row) {
      list.any(pushed_slots(row:), fn(slot) { slot.0 == prototype })
    })
    |> list.map(fn(row) { quest2.id(row).value })
    |> list.sort(int.compare)
  assert quests == [9035, 9044, 9048, 9049]
  let assert Ok(yields) = salvage_yield.quest_yield(prototype)
    as "the prototype has a yield"
  list.each(quests, fn(quest_id) {
    let assert Ok(found) = quest_row.quest_of(tables:, id: quest_id)
      as "the quest's rows are read"
    let collected =
      list.map(found.objectives, fn(objective) {
        let assert Ok(item) = objective_kind.collected_item(objective.kind)
          as "each objective collects an item"
        #(item.value, objective.count)
      })
    assert list.sort(collected, fn(a, b) { int.compare(a.0, b.0) })
      == list.map(yields, fn(item) { #(item, 1) })
      as { "quest " <> int.to_string(quest_id) <> " collects the two parts" }
  })
}
