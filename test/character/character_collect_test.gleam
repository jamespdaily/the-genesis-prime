//// A kill or a use that owes a collect objective its item (`genesis_prime/character/quest/collect_source`),
//// carried out by the character's rule (`genesis_prime/character/character_rule`). Expected values
//// come from these places.
//// - Jim's decisions of 2026-12-03: a kill of a creature of an open collect
////   objective's reward pane gives 1 of the objective's item while the held count is short of
////   the objective's count; a kill's item goes to the killer's holder (`character_loot_holder_test`)
////   and the client counts nothing for a type 4 objective: it shows the count of the item held
////   (`quest.held_count`), so the objective moves when the take puts the item in the bags. An
////   item a use gives goes straight into the bags as a loot grant, `Item.CodeEnumItemUpdateReason`
////   15 (`client-facts` "item.update_reason").
//// - Quest 5474: objective 8080 (type 4, item 13391, count 1, pane 6364 of Creature2 23428), the
////   only objective of its quest: one item makes it done and the quest Achieved (state 2).
//// - The item is a fixed one: it takes no draw of the connection's entropy. The kill's own drop
////   (`character_loot_test`) takes its pick of 4 bytes first, and the collect item follows it.
//// - The store's answers and the lost drops of a use's item are the bag path's: a bag with no
////   room, a store that saved nothing, refused the row or is unavailable lose the item with one
////   log line; a store that gives no answer in time ends the connection (`character_ask`).

import character/character_loot_support as loot
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Draw}
import genesis_prime/character/character_settings.{QuestRules, Rules}
import genesis_prime/character/loot_holder
import genesis_prime/character/message as character_message
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/world/spawn_id
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/set
import support/character_rule_driver_support as driver
import support/character_tables
import support/collect_placement_support as collect
import support/quest_support
import tools/owned_test

/// The creature of quest 5474's pane 6364, the one the kills use.
const chompy = 23_428

/// Quest 5474's collect item (objective 8080).
const collected = 13_391

/// The item the kill's own drop gives.
const dropped = 14_838

pub fn a_kill_of_an_open_collect_objectives_creature_puts_its_item_in_the_holder_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [loot.collecting()])
  // The kill itself asks nothing, and the end of the input holds the item at once: the item is
  // a fixed one, so no entropy is drawn.
  let #(killed, on_kill) =
    driver.steps(state: entered.character, rules:, messages: [
      driver.a_kill_of(creature: chompy, from: entered.unit.address),
    ])
  assert !list.any(on_kill, loot.is_ask) && !list.any(on_kill, loot.is_draw)
    as "a kill is the unit's event: it asks nothing, the end of the input does"
  let #(done, outs) =
    driver.steps(state: killed, rules:, messages: [loot.end_of_input()])
  assert !list.any(outs, loot.is_ask) && loot.money_waits(done)
    as "a fixed item has no pick and the holder asks nothing of the store: the one draw is the kill's money"
  assert loot.ids(outs:) == [0x07F2, 0x0262]
    as "the loot notify, then the pickup unit: no 0x111, no objective count and no quest state, as the bags did not change"
  let assert [drop] = done.loot_holder.drops
  assert drop.loot_type == loot_holder.ItemLoot(Item2Id(collected))
    && drop.count == 1
    as "1 of objective 8080's item 13391"
  assert done.items == killed.items as "the bags are as they were"
  assert done.quests == killed.quests
    as "the objective's progress is as before: the take puts the item in the bags"
  assert done.asking == None
  // A second kill gives nothing: the holder's item fills the objective's count.
  let #(again, _) =
    driver.steps(state: done, rules:, messages: [
      driver.a_kill_of(creature: chompy, from: entered.unit.address),
    ])
  let #(after, outs) =
    driver.steps(state: again, rules:, messages: [loot.end_of_input()])
  assert !list.any(outs, loot.is_ask) && !list.any(outs, loot.is_draw)
    as "1 held of 1: the kill owes nothing"
  assert after.loot_holder == done.loot_holder
}

pub fn a_kill_while_a_loot_draw_waits_gives_both_in_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [loot.collecting()])
  let listed =
    Rules(
      ..rules,
      drops: loot.lists_for(creature: chompy, items: [#(dropped, 3)]),
    )
  let kill = driver.a_kill_of(creature: chompy, from: entered.unit.address)
  // The kill owes the drop and the collect item: the drop's pick is drawn first.
  let #(waiting, first) =
    driver.steps(state: entered.character, rules: listed, messages: [
      kill,
      loot.end_of_input(),
    ])
  assert first == [Draw(count: 4)]
    as "the drop is first: its pick draws 4 bytes, the collect item draws nothing"
  // Another end of input while the draw waits starts nothing.
  let #(waiting, during) =
    driver.steps(state: waiting, rules: listed, messages: [loot.end_of_input()])
  assert !list.any(during, loot.is_draw) && !list.any(during, loot.is_ask)
    as "the collect item waits behind the draw: nothing is overwritten"
  // The draw is answered: the drop is held, and the collect item, owed behind it and asking
  // nothing, is held in the same step.
  let #(done, outs) =
    driver.steps(state: waiting, rules: listed, messages: [loot.drawn(<<0:32>>)])
  assert list.map(done.loot_holder.drops, fn(drop) { drop.loot_type })
    == [
      loot_holder.ItemLoot(Item2Id(dropped)),
      loot_holder.ItemLoot(Item2Id(collected)),
    ]
    as "the drop first, the collect item second"
  assert loot.ids(outs:) == [0x07F2, 0x0262, 0x07F2, 0x0262]
    as "each held item is sent as its own loot notify and pickup unit"
  assert list.count(outs, loot.is_draw) == 1 && loot.money_waits(done)
    as "the collect item takes no draw after the drop's: the one that follows is the kill's money"
  assert done.loot_owed == [] as "both were held"
}

/// Quest 7422 accepted with its one objective (13917, item 20785, count 2) at 0.
fn two_wanted() -> store.QuestRow {
  quest_support.accepted(quest_id: 7422, progress: [0])
}

/// The player's use of the creature 37589 that quest 7422's objective is linked to, the
/// object of the spawn `spawn`.
fn use_of_the_linked(
  from from: unit_address.UnitAddress,
  spawn spawn: Int,
) -> character_message.Message {
  driver.a_use_of(creature: 37_589, spawn:, by_item: False, from:)
}

fn the_item_is_lost(
  before before: State,
  after after: State,
  outs outs: List(Out),
  why why: String,
) -> Nil {
  assert after.items == before.items as { why <> ": nothing is held" }
  assert list.length(loot.lines(outs:)) == 1
    as { why <> ": exactly one log line" }
  assert list.all(loot.ids(outs:), fn(id) { id != 0x0919 && id != 0x0111 })
    as { why <> ": no 0x919 and no item frame" }
  assert after.rolling == None as { why <> ": nothing is left waiting" }
  assert after.quests == before.quests
    as { why <> ": the objective's progress is as before" }
}

pub fn a_full_bag_or_a_refused_store_loses_the_item_a_use_gave_with_a_log_line_test() -> Nil {
  use <- owned_test.run(10_000)
  // A use gives its item into the bags, not the holder: a full bag asks nothing.
  let #(full, rules) = loot.a_player_with_full_bags(quests: [two_wanted()])
  let #(used, _) =
    driver.steps(state: full.character, rules:, messages: [
      use_of_the_linked(from: full.unit.address, spawn: 11),
    ])
  let #(after, outs) =
    driver.steps(state: used, rules:, messages: [loot.end_of_input()])
  assert !list.any(outs, loot.is_ask) as "no room: the store is not asked"
  the_item_is_lost(before: used, after:, outs:, why: "a full bag")
  assert after.loot_holder.drops == []
    as "a use's item never goes to the holder"
  // The store's three failures of an ask.
  let #(entered, rules) = driver.a_player_with(quests: [two_wanted()])
  let #(used, _) =
    driver.steps(state: entered.character, rules:, messages: [
      use_of_the_linked(from: entered.unit.address, spawn: 11),
    ])
  let #(asked, outs) =
    driver.steps(state: used, rules:, messages: [loot.end_of_input()])
  assert list.any(outs, loot.is_ask)
  list.each(
    [
      #("a store that changed nothing", loot.answered(store.ItemsNotSaved)),
      #(
        "a store that refused the row",
        loot.answered(store.SaveRefused(
          constraint: "character_item_is_in_a_slot",
        )),
      ),
      #(
        "a store that is unavailable",
        character_message.Answered(outcome: character_ask.Answered(
          answer: store.Unavailable,
        )),
      ),
    ],
    fn(row) {
      let #(after, outs) = driver.steps(state: asked, rules:, messages: [row.1])
      the_item_is_lost(before: asked, after:, outs:, why: row.0)
    },
  )
}

pub fn a_linked_creature_used_twice_gives_one_item_and_a_second_spawn_gives_the_second_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [two_wanted()])
  // The use of spawn 11 owes the item, and the end of the input asks the store for it.
  let #(used, _) =
    driver.steps(state: entered.character, rules:, messages: [
      use_of_the_linked(from: entered.unit.address, spawn: 11),
    ])
  let #(asked, outs) =
    driver.steps(state: used, rules:, messages: [loot.end_of_input()])
  assert loot.asked_item(outs:) == Ok(20_785)
    as "the first use of spawn 11 asks the store for item 20785"
  let #(held, _) =
    driver.steps(state: asked, rules:, messages: [
      loot.answered(
        store.Bought(amount: 0, made: [
          loot.made(item2: 20_785, guid: 900, count: 1),
        ]),
      ),
    ])
  // The same object again: 1 held of 2, but the object gave its item already.
  let #(again, _) =
    driver.steps(state: held, rules:, messages: [
      use_of_the_linked(from: entered.unit.address, spawn: 11),
    ])
  let #(_, outs) =
    driver.steps(state: again, rules:, messages: [loot.end_of_input()])
  assert !list.any(outs, loot.is_ask) && !list.any(outs, loot.is_draw)
    as "a second use of spawn 11 asks nothing"
  // Another object of the same creature gives the second item.
  let #(other, _) =
    driver.steps(state: again, rules:, messages: [
      use_of_the_linked(from: entered.unit.address, spawn: 12),
    ])
  let #(_, outs) =
    driver.steps(state: other, rules:, messages: [loot.end_of_input()])
  assert loot.asked_item(outs:) == Ok(20_785)
    as "spawn 12 asks the store for the second item"
  assert quest_support.used_of(log: held.quests, quest_id: 7422) == [#(0, 11)]
    as "spawn 11 is remembered for objective 0, as a type 5 use's is, and saved with the log"
}

/// Quest 3503 accepted with its one objective (4511, item 6497, count 1) at 0.
fn one_wanted() -> store.QuestRow {
  quest_support.accepted(quest_id: 3503, progress: [0])
}

/// The spawn id the server places for Creature2 11277, the creature quest 3503's objective 4511
/// is linked to: its one row in World 22, with the filler stored there.
fn placed_spawn() -> Int {
  collect.placed_id_of(
    tables: character_tables.content_tables(),
    creature: 11_277,
    worlds: [22],
  )
}

/// The step of a use of the creature, then of the end of the input, and the outs of the second.
fn used_then_ended(
  state state: State,
  rules rules: character_settings.Rules,
  from from: unit_address.UnitAddress,
  creature creature: Int,
  spawn spawn: Int,
) -> #(State, List(Out)) {
  let #(used, _) =
    driver.steps(state:, rules:, messages: [
      driver.a_use_of(creature:, spawn:, by_item: False, from:),
    ])
  driver.steps(state: used, rules:, messages: [loot.end_of_input()])
}

pub fn the_use_of_a_placed_collect_creature_gives_the_item_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let spawn = placed_spawn()
  let #(entered, rules) = driver.a_player_with(quests: [one_wanted()])
  let #(asked, outs) =
    used_then_ended(
      state: entered.character,
      rules:,
      from: entered.unit.address,
      creature: 11_277,
      spawn:,
    )
  assert loot.asked_item(outs:) == Ok(6497)
    as "the use of the placed spawn asks the store for item 6497"
  let #(held, _) =
    driver.steps(state: asked, rules:, messages: [
      loot.answered(
        store.Bought(amount: 0, made: [
          loot.made(item2: 6497, guid: 900, count: 1),
        ]),
      ),
    ])
  let #(_, outs) =
    used_then_ended(
      state: held,
      rules:,
      from: entered.unit.address,
      creature: 11_277,
      spawn:,
    )
  assert loot.asked_item(outs:) == Error(Nil)
    as "a second use of the object gives nothing"
  assert quest_support.used_of(log: held.quests, quest_id: 3503)
    == [#(0, spawn)]
    as "the placed spawn is remembered for objective 0"
}

pub fn a_use_with_no_quest_or_a_done_one_gives_no_item_test() -> Nil {
  use <- owned_test.run(10_000)
  let spawn = placed_spawn()
  let completed = quest_support.completed(quest_id: 3503, at: 1)
  list.each([[], [completed]], fn(quests) {
    let #(entered, rules) = driver.a_player_with(quests:)
    let #(_, outs) =
      used_then_ended(
        state: entered.character,
        rules:,
        from: entered.unit.address,
        creature: 11_277,
        spawn:,
      )
    assert loot.asked_item(outs:) == Error(Nil) as "no open objective, no item"
  })
}

pub fn a_placed_spawns_id_is_the_same_whichever_rows_are_stored_and_a_restart_keeps_its_use_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.content_tables()
  let spawn = placed_spawn()
  let other_rows =
    collect.placed_over(tables:, stored: [
      collect.stored(tables:, id: 77, creature_id: collect.filler, world_id: 22),
      collect.stored(tables:, id: 78, creature_id: collect.filler, world_id: 51),
      collect.stored(tables:, id: 79, creature_id: 11_277, world_id: 426),
    ])
  let assert [again] =
    list.filter(other_rows.click_rows, fn(row) { row.creature_id == 11_277 })
    as "the creature is placed once whichever rows are stored"
  let spawn_id.SpawnId(number) = again.id
  assert number == spawn as "the id is the rank's, not the stored rows'"
  // The saved log of a player who used the spawn before a restart remembers it.
  let #(entered, rules) =
    driver.a_player_holding(spawns: [spawn], quests: [
      quest_support.accepted_with_used(quest_id: 3503, progress: [0], used: [
        #(0, spawn),
      ]),
    ])
  let #(_, outs) =
    used_then_ended(
      state: entered.character,
      rules:,
      from: entered.unit.address,
      creature: 11_277,
      spawn:,
    )
  assert loot.asked_item(outs:) == Error(Nil)
    as "the remembered spawn gives nothing after the restart"
}

pub fn a_collect_objective_with_fewer_creatures_than_its_count_lets_one_object_count_again_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 6646's objective 11552 is type 4, item 17646, count 5, and Creature2 31760 stands once
  // at its marker 24485 in World 22: the supply is short of the count, so the objective is one
  // whose unit counts again (`objective_units.reused`).
  let tables = character_tables.content_tables()
  let spawn = collect.placed_id_of(tables:, creature: 31_760, worlds: [22])
  let #(entered, rules) =
    driver.a_player_with(quests: [
      quest_support.accepted(quest_id: 6646, progress: [0]),
    ])
  let rules =
    Rules(
      ..rules,
      quests: QuestRules(
        ..rules.quests,
        reused_unit_objectives: set.from_list([11_552]),
      ),
    )
  let from = entered.unit.address
  let each_use = fn(state: State, guid: Int) {
    let #(asked, outs) =
      used_then_ended(state:, rules:, from:, creature: 31_760, spawn:)
    assert loot.asked_item(outs:) == Ok(17_646)
      as "each use of the same spawn asks for the item"
    // The first item makes a stack; each later one grows it, which the ask already says.
    let made = case guid {
      900 -> [loot.made(item2: 17_646, guid:, count: 1)]
      _ -> []
    }
    let #(held, _) =
      driver.steps(state: asked, rules:, messages: [
        loot.answered(store.Bought(amount: 0, made:)),
      ])
    held
  }
  let five = list.fold([900, 901, 902, 903, 904], entered.character, each_use)
  let #(_, outs) =
    used_then_ended(state: five, rules:, from:, creature: 31_760, spawn:)
  assert loot.asked_item(outs:) == Error(Nil)
    as "5 held of 5: the sixth use gives nothing"
  assert quest_support.used_of(log: five.quests, quest_id: 6646) == []
    as "a spawn that may count again is not remembered"
}

// Quests 9083 (Thayd) and 9102 (Illium) collect one Item2 34058 by a use of a dye crate,
// Creature2 53310 and 53449. The crate's Prerequisite (23462 and 24235) holds a type 14
// condition of comparison 2 on Item2 34057, so the client offers the use only while the player
// holds none; client texts 497558 and 500255 say the crate gives that damaged collection, which
// the player salvages into the dye.
pub fn the_dye_crate_gives_the_collection_and_not_the_quests_item_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([#(9083, 53_310), #(9102, 53_449)], fn(case_) {
    let #(quest_id, crate) = case_
    let name = "quest " <> int.to_string(quest_id)
    let #(entered, rules) =
      driver.a_player_with(quests: [
        quest_support.accepted(quest_id:, progress: [0]),
      ])
    let use_crate = fn(state, spawn) {
      let #(used, _) =
        driver.steps(state:, rules:, messages: [
          driver.a_use_of(
            creature: crate,
            spawn:,
            by_item: False,
            from: entered.unit.address,
          ),
        ])
      driver.steps(state: used, rules:, messages: [loot.end_of_input()])
    }
    let #(asked, outs) = use_crate(entered.character, 11)
    assert loot.asked_item(outs:) == Ok(34_057)
      as { name <> ": the crate gives the damaged collection" }
    let #(holding, _) =
      driver.steps(state: asked, rules:, messages: [
        loot.answered(
          store.Bought(amount: 0, made: [
            loot.made(item2: 34_057, guid: 9200, count: 1),
          ]),
        ),
      ])
    list.each([11, 12], fn(spawn) {
      let #(after, outs) = use_crate(holding, spawn)
      assert !list.any(outs, loot.is_ask) && after.loot_owed == []
        as { name <> ": no crate gives while a collection is held" }
      assert after.quests == holding.quests
        as { name <> ": and no crate is remembered as used" }
    })
    // The collection is gone (destroyed): the client offers the same crate again.
    let without = character.State(..holding, items: entered.character.items)
    let #(_, outs) = use_crate(without, 11)
    assert loot.asked_item(outs:) == Ok(34_057)
      as { name <> ": the same crate gives another" }
  })
}
