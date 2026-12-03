//// A kill or a use that owes a collect objective its item (`genesis_prime/character/quest/collect_source`),
//// carried out by the character's rule (`genesis_prime/character/character_rule`). Expected values
//// come from these places.
//// - Jim's decisions of 2026-12-03 (issue 1718): a kill of a creature of an open collect
////   objective's reward pane gives 1 of the objective's item while the held count is short of
////   the objective's count; the item reaches the bags as a loot grant, `Item.CodeEnumItemUpdateReason`
////   15 (`client-facts` "item.update_reason"), and the client counts nothing for a type 4
////   objective: it shows the count of the item held (`quest.held_count`).
//// - Quest 5474: objective 8080 (type 4, item 13391, count 1, pane 6364 of Creature2 23428), the
////   only objective of its quest: one item makes it done and the quest Achieved (state 2).
//// - The item is a fixed one: it takes no draw of the connection's entropy. The kill's own drop
////   (`character_loot_test`) takes its pick of 4 bytes first, and the collect item follows it.
//// - The loot path writes the item's 0x111 with reason 15 and no 0x919
////   (`character_loot_test`): the objective's progress (0x361) and the quest's state (0x35C) follow
////   it in the answer's step.
//// - The store's answers and the lost drops are those of `character_loot_test`: a bag with no
////   room, a store that saved nothing, refused the row or is unavailable lose the item with one
////   log line; a store that gives no answer in time ends the connection (`character_ask`).

import character/character_loot_support as loot
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{
  type Out, Ask, Draw, Ends, QuestRules, Rules,
}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/item_added
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/world/spawn_id
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogError}
import genesis_prime/platform/store/store
import genesis_prime/shared/creature/creature_drop.{type DropLists, Row}
import genesis_prime/shared/quest/objective_event
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/character_rule_driver_support as driver
import support/character_tables
import support/collect_placement_support as collect
import support/facts_support
import support/message_support
import support/quest_support
import tools/owned_test

/// The creature of quest 5474's pane 6364, the one the kills use.
const chompy = 23_428

/// Quest 5474's collect item (objective 8080).
const collected = 13_391

/// The item the kill's own drop gives.
const dropped = 14_838

/// The loot reason (Item.CodeEnumItemUpdateReason 15).
const loot_reason = 15

/// Quest 5474 accepted with its one objective at 0 of 1.
fn collecting() -> store.QuestRow {
  quest_support.active(
    quest_id: 5474,
    state: 1,
    placeholder: 0,
    tracked: False,
    done_mask: 0,
    progress: [0],
  )
}

/// The list of Chompy: one item with its weight, its page having recorded 20 kills.
fn list_of(item item: Int) -> DropLists {
  let assert Ok(lists) =
    creature_drop.select(
      rows: [
        Row(
          creature_id: chompy,
          list_id: 1,
          kills: 20,
          rank_guess: False,
          item2_id: Some(item),
          drops: Some(3),
        ),
      ],
      tables: character_tables.shared(),
    )
    as "the list's rows are the tables'"
  lists
}

/// The item the store is asked for, when the outs end in an ask for one.
fn asked_item(outs outs: List(Out)) -> Result(Int, Nil) {
  case list.last(outs) {
    Ok(Ask(request: store.Items(store.BuyFromVendor(item2_id:, ..)), ..)) ->
      Ok(item2_id.value)
    _ -> Error(Nil)
  }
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

pub fn a_collected_item_reaches_the_bags_and_settles_the_objective_in_one_step_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [collecting()])
  // The kill itself asks nothing, and the end of the input asks the store at once: the item is
  // a fixed one, so no entropy is drawn.
  let #(killed, on_kill) =
    driver.steps(state: entered.character, rules:, messages: [
      driver.a_kill_of(creature: chompy, from: entered.unit.address),
    ])
  assert !list.any(on_kill, loot.is_ask) && !list.any(on_kill, loot.is_draw)
    as "a kill is the unit's event: it asks nothing, the end of the input does"
  let #(asked, outs) =
    driver.steps(state: killed, rules:, messages: [loot.end_of_input()])
  assert !list.any(outs, loot.is_draw)
    as "a fixed item has no pick: no draw of the connection's entropy"
  let assert Ok(Ask(
    request: store.Items(store.BuyFromVendor(
      item2_id:,
      cost:,
      grow:,
      make: [stack],
      ..,
    )),
    ..,
  )) = list.last(outs)
    as "the end of the input asks the store"
  assert item2_id == Item2Id(collected)
    && cost == 0
    && grow == []
    && stack.stack_count == 1
    as "1 of objective 8080's item 13391, for nothing"
  // The answer: the item's 0x111 with the loot reason and no 0x919, then the objective at 1 of 1
  // and the quest Achieved, in the same step.
  let item = loot.made(item2: collected, guid: 900)
  let #(done, outs) =
    driver.steps(state: asked, rules:, messages: [
      loot.answered(store.Bought(amount: 0, made: [item])),
    ])
  let of_interest = fn(frame: Frame) {
    list.contains([0x0111, 0x0919, 0x0361, 0x035C], frame.message_id)
  }
  assert list.map(list.filter(loot.written(outs:), of_interest), fn(frame) {
      frame.message_id
    })
    == [0x0111, 0x0361, 0x035C]
    as "the item, then the objective's count, then the quest's state: no 0x919"
  assert list.filter(loot.written(outs:), of_interest)
    |> list.drop(1)
    |> list.map(fn(frame) { #(frame.message_id, frame.body) })
    == [
      message_support.quest_progress_frame(quest: 5474, index: 0, progress: 1),
      message_support.quest_state_frame(quest: 5474, state: 2),
    ]
    as "objective 8080 at 1 of 1, and quest 5474 Achieved (state 2)"
  let assert Ok(frame) =
    list.find(loot.written(outs:), fn(frame) { frame.message_id == 0x0111 })
  let assert Ok(added) = item_added.decode(frame.body)
  assert added.held_item.reason == loot_reason
    as "the client's loot reason 15, so it prints 'You receive'"
  assert list.contains(done.items, item) as "the character holds the item"
  assert done.rolling == None && done.asking == None
  // A second kill gives nothing: the held count is at the objective's count.
  let #(again, _) =
    driver.steps(state: done, rules:, messages: [
      driver.a_kill_of(creature: chompy, from: entered.unit.address),
    ])
  let #(_, outs) =
    driver.steps(state: again, rules:, messages: [loot.end_of_input()])
  assert !list.any(outs, loot.is_ask) && !list.any(outs, loot.is_draw)
    as "1 held of 1: the kill owes nothing"
}

pub fn a_kill_while_a_loot_draw_waits_gives_both_in_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [collecting()])
  let listed = Rules(..rules, drops: list_of(item: dropped))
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
  // The draw is answered: the drop's item is asked, then it is saved.
  let #(asked, outs) =
    driver.steps(state: waiting, rules: listed, messages: [loot.drawn(<<0:32>>)])
  assert asked_item(outs:) == Ok(dropped) as "the drop's item first"
  let #(saved, outs) =
    driver.steps(state: asked, rules: listed, messages: [
      loot.answered(
        store.Bought(amount: 0, made: [loot.made(item2: dropped, guid: 900)]),
      ),
      loot.end_of_input(),
    ])
  // The end of that input starts the collect item, with no draw.
  assert !list.any(outs, loot.is_draw)
    as "the collect item takes no draw after the drop's"
  assert asked_item(outs:) == Ok(collected) as "the collect item second"
  let #(done, outs) =
    driver.steps(state: saved, rules: listed, messages: [
      loot.answered(
        store.Bought(amount: 0, made: [loot.made(item2: collected, guid: 901)]),
      ),
    ])
  assert list.contains(loot.ids(outs:), 0x0361)
    as "the objective counts the item in the step of its answer"
  assert done.loot_owed == [] as "both were taken"
}

pub fn a_full_bag_or_a_refused_store_loses_the_collect_item_with_a_log_line_test() -> Nil {
  use <- owned_test.run(10_000)
  // A full bag: nothing is asked.
  let #(full, rules) = loot.a_player_with_full_bags(quests: [collecting()])
  let #(killed, _) =
    driver.steps(state: full.character, rules:, messages: [
      driver.a_kill_of(creature: chompy, from: full.unit.address),
    ])
  let #(after, outs) =
    driver.steps(state: killed, rules:, messages: [loot.end_of_input()])
  assert !list.any(outs, loot.is_ask) as "no room: the store is not asked"
  the_item_is_lost(before: killed, after:, outs:, why: "a full bag")
  // The store's three failures of an ask.
  let #(entered, rules) = driver.a_player_with(quests: [collecting()])
  let #(killed, _) =
    driver.steps(state: entered.character, rules:, messages: [
      driver.a_kill_of(creature: chompy, from: entered.unit.address),
    ])
  let #(asked, outs) =
    driver.steps(state: killed, rules:, messages: [loot.end_of_input()])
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

pub fn a_store_that_times_out_does_not_lose_the_collect_item_of_the_kill_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [collecting()])
  let listed = Rules(..rules, drops: list_of(item: dropped))
  let no_answer =
    character_message.Answered(outcome: character_ask.NoAnswerInTime)
  // The drop is saved, and the store gives no answer to the collect item's ask: the connection
  // ends with one error line naming the item, and what the drop gave is held.
  let #(waiting, _) =
    driver.steps(state: entered.character, rules: listed, messages: [
      driver.a_kill_of(creature: chompy, from: entered.unit.address),
      loot.end_of_input(),
    ])
  let #(asked, _) =
    driver.steps(state: waiting, rules: listed, messages: [loot.drawn(<<0:32>>)])
  let drop = loot.made(item2: dropped, guid: 900)
  let #(saved, outs) =
    driver.steps(state: asked, rules: listed, messages: [
      loot.answered(store.Bought(amount: 0, made: [drop])),
      loot.end_of_input(),
    ])
  assert asked_item(outs:) == Ok(collected)
  let #(after, outs) =
    driver.steps(state: saved, rules: listed, messages: [no_answer])
  let assert [Ends(level: LogError, text:)] =
    list.filter(outs, fn(out) {
      case out {
        Ends(..) -> True
        _ -> False
      }
    })
    as "a store that gives no answer in time ends the connection with one error line"
  assert text != ""
  assert list.contains(after.items, drop)
    as "the drop the kill gave before is held: the timeout loses only the ask it hit"
  assert list.all(loot.ids(outs:), fn(id) { id != 0x0919 && id != 0x0111 })
    as "no item frame: the item is neither shown nor lost to the client"
  // The drop's own ask gives no answer while the collect item is owed: the connection ends.
  // The owed list is not saved, so the item is lost with the process; the objective stays open
  // and the next kill owes it again.
  let #(waiting, _) =
    driver.steps(state: entered.character, rules: listed, messages: [
      driver.a_kill_of(creature: chompy, from: entered.unit.address),
      loot.end_of_input(),
    ])
  let #(asked, _) =
    driver.steps(state: waiting, rules: listed, messages: [loot.drawn(<<0:32>>)])
  let #(after, outs) =
    driver.steps(state: asked, rules: listed, messages: [no_answer])
  assert list.any(outs, fn(out) {
    case out {
      Ends(level: LogError, ..) -> True
      _ -> False
    }
  })
    as "the drop's ask timing out ends the connection"
  assert list.length(after.loot_owed) == 1
    as "the step that ended the connection leaves the collect item in the queue unchanged: the rule does not drop it on the error"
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
  use_of(from:, creature: 37_589, spawn:)
}

/// The player's use of the creature, the object of the spawn `spawn`.
fn use_of(
  from from: unit_address.UnitAddress,
  creature creature: Int,
  spawn spawn: Int,
) -> character_message.Message {
  character_message.Event(
    from:,
    facts: facts_support.none(),
    event: character_message.Counted(event: objective_event.Used(
      target: quest_support.unit_of(creature:),
      checklist_index: 0,
      unit: quest_support.unit_ref(unit_id: spawn),
      by_item: False,
    )),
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
  assert asked_item(outs:) == Ok(20_785)
    as "the first use of spawn 11 asks the store for item 20785"
  let #(held, _) =
    driver.steps(state: asked, rules:, messages: [
      loot.answered(
        store.Bought(amount: 0, made: [loot.made(item2: 20_785, guid: 900)]),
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
  assert asked_item(outs:) == Ok(20_785)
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
  rules rules: character_rule.Rules,
  from from: unit_address.UnitAddress,
  creature creature: Int,
  spawn spawn: Int,
) -> #(State, List(Out)) {
  let #(used, _) =
    driver.steps(state:, rules:, messages: [use_of(from:, creature:, spawn:)])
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
  assert asked_item(outs:) == Ok(6497)
    as "the use of the placed spawn asks the store for item 6497"
  let #(held, _) =
    driver.steps(state: asked, rules:, messages: [
      loot.answered(
        store.Bought(amount: 0, made: [loot.made(item2: 6497, guid: 900)]),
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
  assert asked_item(outs:) == Error(Nil)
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
    assert asked_item(outs:) == Error(Nil) as "no open objective, no item"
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
  assert asked_item(outs:) == Error(Nil)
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
    assert asked_item(outs:) == Ok(17_646)
      as "each use of the same spawn asks for the item"
    // The first item makes a stack; each later one grows it, which the ask already says.
    let made = case guid {
      900 -> [loot.made(item2: 17_646, guid:)]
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
  assert asked_item(outs:) == Error(Nil)
    as "5 held of 5: the sixth use gives nothing"
  assert quest_support.used_of(log: five.quests, quest_id: 6646) == []
    as "a spawn that may count again is not remembered"
}
