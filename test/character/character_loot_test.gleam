//// A creature's death drops one item from its record into the killer's bags, decided by the
//// character's rule (`genesis_prime/character/character_rule`). Expected values come from these
//// places.
//// - Jim's decisions of 2026-12-02 (issues 1354 and 1717): a kill drops one item of the
////   creature's list, count one, a creature with no list drops nothing, and until the loot
////   window step exists the item goes straight into the bags.
//// - `Item.CodeEnumItemUpdateReason` 15 is Loot (`client-facts` "item.update_reason"): a 0x111
////   with that reason makes the client print "You receive [item]" in the loot channel.
//// - Item2 14838 stacks to 50 and has no random stat entry; Item2 48169 has three kind-2 entries,
////   so one roll takes 12 bytes (`vendor_purchase_test`, `random_stat_test`).
//// - A pick takes 4 bytes of entropy, the word 0 giving the first item of the list
////   (`creature_drop_test`).
//// - The shell takes no input during an ask, and answers a `Draw` at once, so a second kill
////   meets a decision that waits only in a rule test; the rule must not lose it.
//// - Issue 1745: a drop gives an item of the client's "Quest Item" family (Item2Family 24, text
////   190358) that a type 4 objective names only to a player with an open objective of an
////   Accepted quest that is short of it, judged when the entropy arrives. Item2 16136 (Eldan
////   Scrap) is quest 6571's objective 10224, item 20785 is quest 7422's objective 13917 (count
////   2), item 13391 is quest 5474's objective 8080 (count 1); the creatures 27411 (a creature of
////   the union 10427, quest 6571's reward pane) and 23428 (the pane 6364) are those the quests'
////   panes list. The weights stay the record's: with an item left out the others share the
////   total (`creature_drop_test`).
//// - Issue 2102: a drop never gives an item that starts a quest (Item2 `quest2IdActivation`) whose
////   Quest2 `questPlayerFactionEnum` the player's faction fails; the client's `UseQuestStartItem`
////   0x14039c8a0 refuses such an item through `CanAcceptQuest` 0x140552550, whose faction check
////   0x1405529c0 allows enum 0 to faction 167 (Exile) only and enum 1 to 166 (Dominion) only.
////   Item2 6954 (Xenobreeder's Head) starts quest 3783, an enum 0 quest. The Coldburrow
////   Xenobreeder, Creature2 36884, records eight items of weights 83, 12, 23, 4, 1, 1, 1 and 1,
////   the Head first. Without the Head the seven keep their weights, a total of 43, and the first
////   word of the share that starts at `s` of that total is the ceiling of `s x 2^32 / 43`.
//// - Item2 12078 is deprecated (`item_property.is_deprecated`) and 14838 is not. A drop never
////   gives a deprecated item (Jim, 2026-12-10), and the weights of the others stay as recorded;
////   a list left with only deprecated items is no list, so its kill owes no draw and the next
////   kill's drop starts.
//// - A kill is the unit's event, and an event may not ask (`connection/character` `written`):
////   the kill owes the drop and the end of the input, `Completing`, starts it, as it starts a
////   quest the server completes (`quest_turn_in_test`). The host sends it after each input of
////   a player with a drop owed.

import character/character_loot_support as loot
import character/quest/quest_turn_in_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{
  type Out, type Rules, Ask, Draw, Ends, Log, Rules,
}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/item_added
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/step/step.{LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/creature/creature_drop.{type DropLists, Row}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/character_tables
import support/fixture_tables
import support/quest_support
import tools/owned_test

/// The Virtual Battle Beast, the creature the kill tests use.
const beast = 73_464

/// The loot reason (Item.CodeEnumItemUpdateReason 15).
const loot_reason = 15

/// The bytes that give Item2 48169's three entries the fractions 0.0, 0.5 and 0.99, which
/// pick rows 1, 4 and 5 of the item's group: the word 0x0100000000050401 (`vendor_purchase_test`).
const bracer_entropy = <<
  0x00000000:size(32),
  0x80000000:size(32),
  0xFD70A3D7:size(32),
>>

/// The list of the beast: each item with its weight, its page having recorded 20 kills.
fn lists_of(items items: List(#(Int, Int))) -> DropLists {
  loot.lists_for(creature: beast, items:)
}

pub fn a_kill_of_a_creature_with_a_list_draws_and_grants_one_item_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let listed = Rules(..rules, drops: lists_of(items: [#(14_838, 3)]))
  let kill = driver.a_kill_of(creature: beast, from: entered.unit.address)
  let #(killed, with_list) =
    driver.steps(state: entered.character, rules: listed, messages: [kill])
  let #(plain, without_list) =
    driver.steps(state: entered.character, rules:, messages: [kill])
  assert with_list == without_list
    as "the experience and the objectives count as before, and the kill itself asks nothing"
  assert #(killed.experience, killed.quests)
    == #(plain.experience, plain.quests)
  // The end of the input draws the 4 bytes of the pick; with no list it draws nothing.
  let #(rolling, outs) =
    driver.steps(state: killed, rules: listed, messages: [loot.end_of_input()])
  assert outs == [Draw(count: 4)]
    as "a kill of a creature with a list is followed by one draw of 4 bytes for the pick"
  let #(_, none) =
    driver.steps(state: plain, rules:, messages: [loot.end_of_input()])
  assert !list.any(none, loot.is_draw)
    as "a creature with no list drops nothing: no draw"
  // Another creature's list does not make this kill draw.
  let #(other, _) =
    driver.steps(state: entered.character, rules: listed, messages: [
      driver.a_kill_of(creature: 28_739, from: entered.unit.address),
    ])
  let #(_, other) =
    driver.steps(state: other, rules: listed, messages: [loot.end_of_input()])
  assert !list.any(other, loot.is_draw)
    as "a creature that is not on the list drops nothing"
  // The draw is answered: the store is asked for one item of cost 0, no stack growth.
  let #(asked, outs) =
    driver.steps(state: rolling, rules: listed, messages: [loot.drawn(<<0:32>>)])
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
    as "the grant asks the store"
  assert item2_id == Item2Id(14_838)
    && cost == 0
    && grow == []
    && stack.stack_count == 1
    as "one Item2 of the list, a stack of the game number's count, for nothing"
  // The store's answer is one 0x111 with the loot reason, and nothing else.
  let item = loot.made(item2: 14_838, guid: 900)
  let #(done, outs) =
    driver.steps(state: asked, rules: listed, messages: [
      loot.answered(store.Bought(amount: 0, made: [item])),
    ])
  assert loot.ids(outs:) == [0x0111]
    as "one 0x111: no 0x919, no system line, as a dropped item has no price and no command"
  let assert [frame] = loot.written(outs:)
  let assert Ok(added) = item_added.decode(frame.body)
  assert added.held_item.reason == loot_reason
    as "the client's loot reason, 15, not the Cheat reason 4 of a development command's item"
  assert list.contains(done.items, item) as "the character holds the new stack"
  assert done.rolling == None && done.asking == None
}

pub fn a_gear_item_is_dropped_with_a_rolled_random_stat_word_test() -> Nil {
  use <- owned_test.run(10_000)
  let bracer = fixture_tables.root("Item2", 48_169)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let listed = Rules(..rules, drops: lists_of(items: [#(bracer, 1)]))
  let #(rolling, _) =
    driver.steps(state: entered.character, rules: listed, messages: [
      driver.a_kill_of(creature: beast, from: entered.unit.address),
      loot.end_of_input(),
    ])
  let #(rolling, outs) =
    driver.steps(state: rolling, rules: listed, messages: [loot.drawn(<<0:32>>)])
  assert list.last(outs) == Ok(Draw(count: 12))
    as "Item2 48169 has three kind-2 entries, so the made stack asks for its roll, 12 bytes"
  let #(_, outs) =
    driver.steps(state: rolling, rules: listed, messages: [
      loot.drawn(bracer_entropy),
    ])
  let assert Ok(Ask(
    request: store.Items(store.BuyFromVendor(make: [stack], cost: 0, ..)),
    ..,
  )) = list.last(outs)
    as "the roll is made and the store asked"
  assert stack.words.random_stats == 0x0100000000050401
    as "the word the three fractions pick"
}

pub fn a_kill_while_a_purchase_waits_for_entropy_is_not_lost_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let listed = Rules(..rules, drops: lists_of(items: [#(14_838, 3)]))
  let kill = driver.a_kill_of(creature: beast, from: entered.unit.address)
  let #(waiting, first) =
    driver.steps(state: entered.character, rules: listed, messages: [
      kill,
      loot.end_of_input(),
    ])
  assert first == [Draw(count: 4)]
  assert waiting.rolling != None as "the first decision waits for its entropy"
  // The second kill arrives before the first draw is answered: it counts for experience, its
  // decision waits, and the first decision is not overwritten.
  let #(both, second) =
    driver.steps(state: waiting, rules: listed, messages: [kill])
  assert list.contains(loot.ids(outs: second), 0x01AC)
    as "the second kill still counts for experience"
  let #(both, ended) =
    driver.steps(state: both, rules: listed, messages: [loot.end_of_input()])
  assert !list.any(second, loot.is_draw) && !list.any(ended, loot.is_draw)
    as "no second draw is asked while one is out: the host would answer the wrong decision"
  assert both.rolling == waiting.rolling
    as "the decision that waits is not overwritten"
  // The first draw is answered: the first item is asked for.
  let #(asked, outs) =
    driver.steps(state: both, rules: listed, messages: [loot.drawn(<<0:32>>)])
  assert list.any(outs, loot.is_ask) as "the first decision is carried out"
  // And while that ask is out, the end of an input starts nothing.
  let #(asked, during_ask) =
    driver.steps(state: asked, rules: listed, messages: [loot.end_of_input()])
  assert !list.any(during_ask, loot.is_draw)
    && !list.any(during_ask, loot.is_ask)
    as "the second decision waits behind the ask"
  // Its answer ends the ask: the end of that input starts the second decision.
  let #(_, outs) =
    driver.steps(state: asked, rules: listed, messages: [
      loot.answered(
        store.Bought(amount: 0, made: [loot.made(item2: 14_838, guid: 900)]),
      ),
      loot.end_of_input(),
    ])
  assert list.last(outs) == Ok(Draw(count: 4))
    as "the second kill's decision is drawn after the first's answer"
}

fn the_loot_is_lost(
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
}

pub fn a_full_bag_or_a_refused_store_loses_the_drop_with_a_log_line_test() -> Nil {
  use <- owned_test.run(10_000)
  // A full bag: nothing is asked.
  let #(full, rules) = loot.a_player_with_full_bags(quests: [])
  let listed = Rules(..rules, drops: lists_of(items: [#(14_838, 3)]))
  let #(killed, _) =
    driver.steps(state: full.character, rules: listed, messages: [
      driver.a_kill_of(creature: beast, from: full.unit.address),
      loot.end_of_input(),
    ])
  let #(after, outs) =
    driver.steps(state: killed, rules: listed, messages: [loot.drawn(<<0:32>>)])
  assert !list.any(outs, loot.is_ask) as "no room: the store is not asked"
  the_loot_is_lost(before: killed, after:, outs:, why: "a full bag")
  assert list.all(outs, fn(out) {
    case out {
      Log(level:, ..) -> level == LogInfo || level == LogWarning
      _ -> True
    }
  })
  // The store's three failures of an ask.
  let #(entered, rules) = driver.a_player_with(quests: [])
  let listed = Rules(..rules, drops: lists_of(items: [#(14_838, 3)]))
  let #(killed, _) =
    driver.steps(state: entered.character, rules: listed, messages: [
      driver.a_kill_of(creature: beast, from: entered.unit.address),
      loot.end_of_input(),
    ])
  let #(asked, outs) =
    driver.steps(state: killed, rules: listed, messages: [loot.drawn(<<0:32>>)])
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
      let #(after, outs) =
        driver.steps(state: asked, rules: listed, messages: [row.1])
      the_loot_is_lost(before: asked, after:, outs:, why: row.0)
    },
  )
}

/// Eldan Scrap, a quest item (Item2Family 24) that quest 6571's objective 10224 names.
const scrap = 16_136

/// Quest 6571 accepted with its one objective at 0 of 1.
fn scrap_quest() -> store.QuestRow {
  quest_support.accepted(quest_id: 6571, progress: [0])
}

/// A creature of the union 10427, the reward pane of objective 10224.
const union_creature = 27_411

/// Words that fall in each part of a list of three weights of four (the first item's share
/// is the first three quarters of the words): the first word, the last of the first item's
/// share, the first of the second's, and the last.
const words = [0, 3_221_225_471, 3_221_225_472, 4_294_967_295]

/// A kill of the creature by a player of this faction, as the player holds the quests and items,
/// up to the draw it asks for: the player waiting for the word, the rules and what the store is
/// asked.
fn killed(
  faction faction: Int,
  creature creature: Int,
  items items: List(#(Int, Int)),
  quests quests: List(store.QuestRow),
  held held: List(store.HeldItem),
) -> #(State, Rules, List(Out)) {
  let #(entered, rules) =
    driver.a_player_of_faction(
      tables: character_tables.shared(),
      faction:,
      level: 3,
      quests:,
    )
  let listed = Rules(..rules, drops: loot.lists_for(creature:, items:))
  let player =
    State(
      ..entered.character,
      items: list.append(held, entered.character.items),
    )
  let #(waiting, outs) =
    driver.steps(state: player, rules: listed, messages: [
      driver.a_kill_of(creature:, from: entered.unit.address),
      loot.end_of_input(),
    ])
  #(waiting, listed, outs)
}

/// The draw answered with the word, from the player waiting for it: what the store is asked.
fn draw_with(
  waiting waiting: State,
  rules rules: Rules,
  word word: Int,
) -> #(State, List(Out)) {
  driver.steps(state: waiting, rules:, messages: [
    loot.drawn(<<word:size(32)>>),
  ])
}

/// What the store is asked when a kill of the creature draws and the draw is answered
/// with this word, as the player holds the quests and items.
fn dropped(
  creature creature: Int,
  items items: List(#(Int, Int)),
  quests quests: List(store.QuestRow),
  held held: List(store.HeldItem),
  word word: Int,
) -> #(State, Rules, List(Out)) {
  let #(waiting, listed, _) =
    killed(faction: driver.player_faction, creature:, items:, quests:, held:)
  let #(after, outs) = draw_with(waiting:, rules: listed, word:)
  #(after, listed, outs)
}

/// Quest-item stacks the player holds already, in bag slots the novice set leaves free.
fn holding(item2 item2: Int, count count: Int) -> List(store.HeldItem) {
  [quest_turn_in_support.in_bag(guid: 800, item2_id: item2, index: 14, count:)]
}

pub fn a_kill_without_the_quest_never_drops_its_quest_item_test() -> Nil {
  use <- owned_test.run(10_000)
  // The list holds the scrap at three quarters of the weight and a vendor item at one quarter.
  let list = [#(scrap, 3), #(14_838, 1)]
  // With no quest, no word gives the scrap: the first word, which gives it with the quest, gives
  // the item left.
  list.each(words, fn(word) {
    let #(after, _, outs) =
      dropped(
        creature: union_creature,
        items: list,
        quests: [],
        held: [],
        word:,
      )
    assert loot.asked_item(outs:) == Ok(14_838)
      as { "the word " <> int.to_string(word) <> " gives the one item left" }
    assert after.rolling == None
  })
  // A quest that is not 6571 does not make the scrap needed.
  let #(_, _, outs) =
    dropped(
      creature: union_creature,
      items: list,
      quests: [quest_support.accepted(quest_id: 5474, progress: [0])],
      held: [],
      word: 0,
    )
  assert loot.asked_item(outs:) == Ok(14_838)
    as "quest 5474 does not need the scrap"
  // The kill owes the scrap to nobody either: with no quest the kill owes no collect item.
  let #(_, _, outs) =
    dropped(
      creature: union_creature,
      items: [#(scrap, 1)],
      quests: [],
      held: [],
      word: 0,
    )
  assert loot.asked_item(outs:) == Error(Nil) && loot.ids(outs:) == []
    as "a list of the scrap alone gives a player with no quest nothing and no frame"
}

pub fn a_kill_with_the_quest_open_can_drop_its_quest_item_test() -> Nil {
  use <- owned_test.run(10_000)
  let list = [#(scrap, 3), #(14_838, 1)]
  // Quest 6571 open, none held: the first word gives the scrap and the last the other item.
  let #(_, _, outs) =
    dropped(
      creature: union_creature,
      items: list,
      quests: [scrap_quest()],
      held: [],
      word: 0,
    )
  assert loot.asked_item(outs:) == Ok(scrap)
    as "the open objective needs the scrap: the pick is the recorded one"
  let #(_, _, without) =
    dropped(
      creature: union_creature,
      items: list,
      quests: [],
      held: [],
      word: 0,
    )
  assert loot.asked_item(outs: without) != Ok(scrap)
    as "the same word with no quest does not give it: the quest is what lets it through"
  let #(_, _, outs) =
    dropped(
      creature: union_creature,
      items: list,
      quests: [scrap_quest()],
      held: [],
      word: 4_294_967_295,
    )
  assert loot.asked_item(outs:) == Ok(14_838)
    as "the last word still gives the vendor item: the weights are the record's"
  // The scrap's answer is one 0x111 with the loot reason, and the objective settles in the same
  // step: 1 of 1 and the quest Achieved.
  let #(asked, listed, outs) =
    dropped(
      creature: union_creature,
      items: list,
      quests: [scrap_quest()],
      held: [],
      word: 0,
    )
  assert loot.asked_item(outs:) == Ok(scrap)
  let #(done, outs) =
    driver.steps(state: asked, rules: listed, messages: [
      loot.answered(
        store.Bought(amount: 0, made: [loot.made(item2: scrap, guid: 900)]),
      ),
    ])
  let assert Ok(frame) =
    list.find(loot.written(outs:), fn(frame) { frame.message_id == 0x0111 })
    as "the scrap's 0x111"
  let assert Ok(added) = item_added.decode(frame.body)
  assert added.held_item.reason == loot_reason
  assert list.contains(loot.ids(outs:), 0x0361)
    && list.contains(loot.ids(outs:), 0x035C)
    as "objective 10224 counts the item and the quest is Achieved, in the step of the answer"
  // The kill owed the collect item too, but the scrap filled the objective: the end of the input
  // asks nothing more.
  let #(_, outs) =
    driver.steps(state: done, rules: listed, messages: [loot.end_of_input()])
  assert loot.asked_item(outs:) == Error(Nil) && !list.any(outs, loot.is_draw)
    as "the objective is full: the collect item is not given again (the quest's own turn-in is asked)"
}

pub fn a_kill_after_the_objective_is_full_drops_no_more_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5474 wants 1 of item 13391: with one held, no word gives another.
  let tooth = [#(13_391, 3), #(14_838, 1)]
  let one_wanted = [quest_support.accepted(quest_id: 5474, progress: [0])]
  list.each(words, fn(word) {
    let #(_, _, outs) =
      dropped(
        creature: beast,
        items: tooth,
        quests: one_wanted,
        held: holding(item2: 13_391, count: 1),
        word:,
      )
    assert loot.asked_item(outs:) == Ok(14_838)
      as { "1 of 1 held, the word " <> int.to_string(word) }
  })
  let #(_, _, outs) =
    dropped(
      creature: beast,
      items: tooth,
      quests: one_wanted,
      held: [],
      word: 0,
    )
  assert loot.asked_item(outs:) == Ok(13_391) as "0 of 1 held: it can drop"
  // Quest 7422 wants 2 of item 20785: with one held, one more can drop. (With two held the
  // quest is complete at the end of the input, before any drop: `collect_source_test` holds
  // the boundary of 2 of 2.)
  let #(_, _, outs) =
    dropped(
      creature: beast,
      items: [#(20_785, 3), #(14_838, 1)],
      quests: [quest_support.accepted(quest_id: 7422, progress: [0])],
      held: holding(item2: 20_785, count: 1),
      word: 0,
    )
  assert loot.asked_item(outs:) == Ok(20_785)
    as "1 of 2 held: one more can drop"
}

pub fn a_list_of_only_quest_items_drops_nothing_and_is_not_an_error_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(after, _, outs) =
    dropped(
      creature: union_creature,
      items: [#(scrap, 3)],
      quests: [],
      held: [],
      word: 0,
    )
  assert !list.any(outs, loot.is_ask) && !list.any(outs, loot.is_draw)
    as "no item is left to pick: nothing is asked of the store"
  assert loot.ids(outs:) == [] as "no frame"
  assert list.all(outs, fn(out) {
    case out {
      Log(level: LogError, ..) | Ends(..) -> False
      Log(level: LogWarning, ..) -> False
      _ -> True
    }
  })
    as "a list the player may not draw from is not an error and not a warning"
  assert after.rolling == None && after.loot_owed == []
    as "nothing is left waiting"
}

pub fn a_refused_list_lets_the_next_owed_drop_start_test() -> Nil {
  use <- owned_test.run(10_000)
  // The first kill's list holds only the scrap, which this player may not be given; the second
  // kill's list holds an ordinary item. When the first draw is answered and nothing is left to
  // pick, the second owed drop asks for its own entropy at once, not at some later input.
  let lists = two_lists(first: union_creature, first_item: scrap)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let listed = Rules(..rules, drops: lists)
  let #(waiting, first) =
    driver.steps(state: entered.character, rules: listed, messages: [
      driver.a_kill_of(creature: union_creature, from: entered.unit.address),
      loot.end_of_input(),
    ])
  assert first == [Draw(count: 4)] as "the first owed drop asks for its entropy"
  // The second kill comes before the first draw is answered: its decision waits its turn.
  let #(both, _) =
    driver.steps(state: waiting, rules: listed, messages: [
      driver.a_kill_of(creature: beast, from: entered.unit.address),
      loot.end_of_input(),
    ])
  assert both.loot_owed != [] as "the second waits its turn"
  let #(_, outs) =
    driver.steps(state: both, rules: listed, messages: [
      loot.drawn(<<0:size(32)>>),
    ])
  assert outs == [Draw(count: 4)]
    as "the first is refused, so the second starts at once"
}

pub fn the_need_is_judged_when_the_entropy_arrives_not_when_the_kill_happened_test() -> Nil {
  use <- owned_test.run(10_000)
  let list = [#(scrap, 3), #(14_838, 1)]
  let kill_and_draw = fn(quests: List(store.QuestRow)) {
    let #(entered, rules) = driver.a_player_with(quests:)
    let listed =
      Rules(
        ..rules,
        drops: loot.lists_for(creature: union_creature, items: list),
      )
    let #(waiting, outs) =
      driver.steps(state: entered.character, rules: listed, messages: [
        driver.a_kill_of(creature: union_creature, from: entered.unit.address),
        loot.end_of_input(),
      ])
    assert list.contains(outs, Draw(count: 4))
      as "the kill draws whether or not the scrap is needed"
    #(waiting, listed)
  }
  // The quest is abandoned after the kill and before the draw is answered: the scrap is not given.
  let #(waiting, listed) = kill_and_draw([scrap_quest()])
  let abandoned = State(..waiting, quests: quest_support.log_of(rows: []))
  let #(_, outs) =
    driver.steps(state: abandoned, rules: listed, messages: [
      loot.drawn(<<0:32>>),
    ])
  assert loot.asked_item(outs:) == Ok(14_838)
    as "the quest was abandoned before the word came: the scrap is left out"
  // The quest is accepted after the kill: the scrap is let through.
  let #(waiting, listed) = kill_and_draw([])
  let accepted =
    State(..waiting, quests: quest_support.log_of(rows: [scrap_quest()]))
  let #(_, outs) =
    driver.steps(state: accepted, rules: listed, messages: [
      loot.drawn(<<0:32>>),
    ])
  assert loot.asked_item(outs:) == Ok(scrap)
    as "the quest was accepted before the word came: the scrap is let through"
}

pub fn a_chompy_list_gives_the_tooth_only_to_quest_5474_test() -> Nil {
  use <- owned_test.run(10_000)
  // Creature 23428 (Chompy), pane 6364 of quest 5474's objective 8080: its tooth, item 13391.
  let list = [#(13_391, 3), #(14_838, 1)]
  let chompy = 23_428
  let tooth_held = fn(quests, held) {
    let #(_, _, outs) =
      dropped(creature: chompy, items: list, quests:, held:, word: 0)
    loot.asked_item(outs:)
  }
  let tooth = fn(quests) { tooth_held(quests, []) }
  assert tooth([quest_support.accepted(quest_id: 5474, progress: [0])])
    == Ok(13_391)
    as "quest 5474 open: the tooth drops"
  assert tooth([]) == Ok(14_838) as "no quest: the tooth is left out"
  assert tooth([scrap_quest()]) == Ok(14_838)
    as "another quest's objective does not need the tooth"
  let achieved =
    quest_support.active(
      quest_id: 5474,
      state: 2,
      placeholder: 0,
      tracked: False,
      done_mask: 1,
      progress: [1],
    )
  // An Achieved quest whose item is not held falls back to Accepted (`objective` sets each count
  // from the bags), so the Achieved state is read with the tooth held.
  assert tooth_held([achieved], holding(item2: 13_391, count: 1)) == Ok(14_838)
    as "quest 5474 Achieved: its count is full"
}

/// Xenobreeder's Head, the item of quest 3783, an Exile quest.
const head = 6954

/// The Coldburrow Xenobreeder.
const xenobreeder = 36_884

/// A kill of the Xenobreeder by a player of this faction, up to the draw it asks for.
fn xenobreeder_killed(
  faction faction: Int,
  page page: List(#(Int, Int)),
) -> #(State, Rules, List(Out)) {
  killed(faction:, creature: xenobreeder, items: page, quests: [], held: [])
}

/// `xenobreeder_killed` and the draw answered with the word: what the store is asked.
fn xenobreeder_kill(
  faction faction: Int,
  page page: List(#(Int, Int)),
  word word: Int,
) -> #(State, Rules, List(Out)) {
  let #(waiting, listed, _) = xenobreeder_killed(faction:, page:)
  let #(after, outs) = draw_with(waiting:, rules: listed, word:)
  #(after, listed, outs)
}

/// The item the draw gives when the word answers it, from the player waiting for it.
fn picked_with(
  waiting waiting: State,
  rules rules: Rules,
  word word: Int,
) -> Result(Int, Nil) {
  let #(after, outs) = draw_with(waiting:, rules:, word:)
  loot.picked_item(state: after, outs:)
}

/// Two lists of one item each, the first of the creature and the second of a beast: the lists
/// as the tables hold them.
fn two_lists(first first: Int, first_item first_item: Int) -> DropLists {
  let rows = fn(creature, list_id, item) {
    Row(
      creature_id: creature,
      list_id:,
      kills: 20,
      rank_guess: False,
      item2_id: Some(item),
      drops: Some(3),
    )
  }
  let assert Ok(lists) =
    creature_drop.select(
      rows: [rows(first, 1, first_item), rows(beast, 2, 14_838)],
      tables: character_tables.shared(),
    )
    as "the two lists' rows are the tables'"
  lists
}

pub fn a_dominion_kill_of_the_xenobreeder_never_drops_the_head_at_any_entropy_word_test() -> Nil {
  use <- owned_test.run(20_000)
  // The six items that are left, each with the first word of its share of the total of 20: the
  // page's 14516 is a deprecated item (Item2.flags 0x4000), which the load leaves out with the
  // others' weights kept.
  let left = [
    #(0, 8195),
    #(12, 50_806),
    #(16, 50_848),
    #(17, 50_867),
    #(18, 50_882),
    #(19, 51_172),
  ]
  let #(waiting, listed, _) =
    xenobreeder_killed(faction: 166, page: loot.xenobreeder_page)
  let picks = fn(word) { picked_with(waiting:, rules: listed, word:) }
  // The first word, a middle word and the last word: never the Head, whose share of the loaded
  // page is the first 83 of 103.
  assert picks(0) == Ok(8195)
    as "the first word gives the first item left, not the Head"
  assert picks(2_147_483_648) == Ok(8195)
    as "the middle word is at point 10 of 20, still the first item's share"
  assert picks(4_294_967_295) == Ok(51_172)
    as "the last word gives the last item"
  // Each edge of the shares of the seven: the last word before it, the item before; the word
  // itself, the item.
  list.each(list.zip(left, list.drop(left, 1)), fn(pair) {
    let #(#(_, before), #(start, item)) = pair
    let word = loot.first_word_at(point: start, total: 20)
    assert picks(word - 1) == Ok(before)
      as {
        "the word "
        <> int.to_string(word - 1)
        <> " is the last of "
        <> int.to_string(before)
      }
    assert picks(word) == Ok(item)
      as {
        "the word "
        <> int.to_string(word)
        <> " is the first of "
        <> int.to_string(item)
      }
  })
  // The words that gave the Head on the loaded page, the first 83 of 103 of them, give an item
  // of the six.
  let head_edge = loot.first_word_at(point: 83, total: 103)
  list.each([0, 1000, head_edge - 1], fn(word) {
    assert picks(word) != Ok(head)
      as { "the word " <> int.to_string(word) <> " does not give the Head" }
  })
}

pub fn an_exile_kill_of_the_xenobreeder_can_drop_the_head_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(waiting, listed, _) =
    xenobreeder_killed(faction: 167, page: loot.xenobreeder_page)
  let picks = fn(word) { picked_with(waiting:, rules: listed, word:) }
  // The whole loaded page, the Head first with 83 of 103 (the deprecated item 14516's 23 is out).
  let head_edge = loot.first_word_at(point: 83, total: 103)
  assert picks(0) == Ok(head) as "the first word gives the Head"
  assert picks(head_edge - 1) == Ok(head)
    as "the last word of the Head's share gives the Head"
  assert picks(head_edge) == Ok(8195)
    as "the first word after the Head's share gives the next item, by the loaded page's weights"
  assert picks(4_294_967_295) == Ok(51_172)
  // The faction is what lets it through: the same word on the same page gives a Dominion player
  // another item.
  let #(dominion, dominion_rules, _) =
    xenobreeder_killed(faction: 166, page: loot.xenobreeder_page)
  assert picked_with(waiting: dominion, rules: dominion_rules, word: 0)
    != Ok(head)
    as "the word that gives an Exile player the Head does not give it to a Dominion player"
}

pub fn a_list_whose_items_are_all_withheld_grants_nothing_and_the_next_owed_drop_starts_test() -> Nil {
  use <- owned_test.run(10_000)
  // The first kill's list holds the Head alone, which a Dominion player may not be given; the
  // second kill's list holds an ordinary item. The first draw is answered with nothing to pick,
  // and the second owed drop asks for its entropy at once.
  let lists = two_lists(first: xenobreeder, first_item: head)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let listed = Rules(..rules, drops: lists)
  let #(waiting, first) =
    driver.steps(state: entered.character, rules: listed, messages: [
      driver.a_kill_of(creature: xenobreeder, from: entered.unit.address),
      loot.end_of_input(),
    ])
  assert first == [Draw(count: 4)] as "the first owed drop asks for its entropy"
  let #(both, _) =
    driver.steps(state: waiting, rules: listed, messages: [
      driver.a_kill_of(creature: beast, from: entered.unit.address),
      loot.end_of_input(),
    ])
  assert both.loot_owed != [] as "the second waits its turn"
  let #(after, outs) =
    driver.steps(state: both, rules: listed, messages: [
      loot.drawn(<<0:size(32)>>),
    ])
  assert outs == [Draw(count: 4)]
    as "the Head is withheld, nothing is granted, no log, and the second starts at once"
  assert after.rolling != None
  // The same list for an Exile player grants the Head.
  let #(_, _, outs) =
    xenobreeder_kill(faction: 167, page: [#(head, 3)], word: 0)
  assert loot.asked_item(outs:) == Ok(head)
    as "an Exile player is given the Head of the same list"
  // A Dominion player's list of the Head alone, with no second drop, leaves nothing waiting and
  // no error.
  let #(after, _, outs) =
    xenobreeder_kill(faction: 166, page: [#(head, 3)], word: 0)
  assert after.rolling == None && after.loot_owed == []
  assert !list.any(outs, loot.is_ask)
  assert list.all(outs, fn(out) {
    case out {
      Log(..) | Ends(..) -> False
      _ -> True
    }
  })
    as "a list the player's faction withholds entirely is not an error and not a log line"
}

pub fn the_faction_is_judged_at_entropy_time_from_the_loaded_character_test() -> Nil {
  use <- owned_test.run(10_000)
  let page = [#(head, 3), #(14_838, 1)]
  let kill_then = fn(faction: Int, to: Int) {
    let #(waiting, listed, outs) = xenobreeder_killed(faction:, page:)
    assert list.contains(outs, Draw(count: 4))
      as "the kill draws whatever the faction is"
    let changed =
      State(
        ..waiting,
        loaded: store.Character(..waiting.loaded, faction_id: to),
      )
    let #(_, outs) = draw_with(waiting: changed, rules: listed, word: 0)
    loot.asked_item(outs:)
  }
  assert kill_then(167, 166) == Ok(14_838)
    as "the character is a Dominion one when the word comes: the Head is left out"
  assert kill_then(166, 167) == Ok(head)
    as "the character is an Exile one when the word comes: the Head is let through"
  assert kill_then(166, 166) == Ok(14_838)
  assert kill_then(167, 167) == Ok(head)
}

/// A deprecated item item (Item2 flags 0x4000) of the fixture.
const stand_in = 12_078

pub fn stand_in_never_drawn_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(waiting, listed, _) =
    killed(
      faction: driver.player_faction,
      creature: beast,
      items: [#(stand_in, 5), #(14_838, 3)],
      quests: [],
      held: [],
    )
  // The first word falls in the deprecated item's share of the whole record (5 of 8), the middle one at
  // its edge and the last in the plain item's: every one gives the plain item.
  list.each(
    [
      0,
      loot.first_word_at(point: 4, total: 8),
      loot.first_word_at(point: 5, total: 8),
      2_147_483_648,
      4_294_967_295,
    ],
    fn(word) {
      assert picked_with(waiting:, rules: listed, word:) == Ok(14_838)
        as {
          "the word "
          <> int.to_string(word)
          <> " gives the plain item, never the deprecated item"
        }
    },
  )
}

pub fn only_stand_ins_gives_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  // The first kill's list holds a deprecated item alone; the second kill's list holds an ordinary item.
  let lists = two_lists(first: xenobreeder, first_item: stand_in)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let listed = Rules(..rules, drops: lists)
  let #(waiting, first) =
    driver.steps(state: entered.character, rules: listed, messages: [
      driver.a_kill_of(creature: xenobreeder, from: entered.unit.address),
      loot.end_of_input(),
    ])
  assert first == []
    as "a list of deprecated items only is no list: nothing is owed"
  assert waiting.loot_owed == [] && waiting.rolling == None
  let #(_, second) =
    driver.steps(state: waiting, rules: listed, messages: [
      driver.a_kill_of(creature: beast, from: entered.unit.address),
      loot.end_of_input(),
    ])
  assert second == [Draw(count: 4)]
    as "the next kill's drop starts at once, with no log line"
}

pub fn stand_in_and_faction_keeps_compose_test() -> Nil {
  use <- owned_test.run(20_000)
  // The Head (an Exile quest's item), a deprecated item and a plain item, the Head first.
  let page = [#(head, 3), #(stand_in, 3), #(14_838, 3)]
  let #(waiting, listed, _) = xenobreeder_killed(faction: 166, page:)
  list.each([0, 2_147_483_648, 4_294_967_295], fn(word) {
    assert picked_with(waiting:, rules: listed, word:) == Ok(14_838)
      as {
        "a Dominion player: the word "
        <> int.to_string(word)
        <> " skips the Head by faction and the deprecated item by item, and the third stays"
      }
  })
  // An Exile player may have the Head, but not the deprecated item.
  let #(exile, exile_rules, _) = xenobreeder_killed(faction: 167, page:)
  list.each([0, 2_147_483_648, 4_294_967_295], fn(word) {
    assert picked_with(waiting: exile, rules: exile_rules, word:)
      != Ok(stand_in)
      as {
        "an Exile player: the word "
        <> int.to_string(word)
        <> " never gives the deprecated item"
      }
  })
  assert picked_with(waiting: exile, rules: exile_rules, word: 0) == Ok(head)
    as "the Head stays for an Exile player"
}
