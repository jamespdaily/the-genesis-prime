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

import character/quest/quest_turn_in_support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{
  type Out, Ask, Draw, Ends, Log, Rules, ToLink, ToUnit,
}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/item_added
import genesis_prime/data/table/id.{Creature2Id, Faction2Id, Item2Id}
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogInfo, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/creature/creature_drop.{type DropLists, Row}
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import shared/item/item_expiry_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/fixture_tables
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
  let rows =
    list.map(items, fn(item) {
      Row(
        creature_id: beast,
        list_id: 1,
        kills: 20,
        rank_guess: False,
        item2_id: Some(item.0),
        drops: Some(item.1),
      )
    })
  let assert Ok(lists) =
    creature_drop.select(rows:, tables: character_tables.shared())
    as "the list's rows are the tables'"
  lists
}

fn a_kill(
  of creature: Int,
  by player: driver.Player,
) -> character_message.Message {
  character_message.Event(
    from: player.unit.address,
    facts: facts_support.none(),
    event: character_message.Killed(credit: Credit(
      unit_id: 7,
      creature_id: Creature2Id(creature),
      faction_id: Faction2Id(0),
      level: 1,
    )),
  )
}

/// The frames the outs write to the link or put before the unit's copy.
fn written(outs outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Frames(frames:)) -> frames
      ToUnit(unit_message.Copy(before:, ..)) -> before
      _ -> []
    }
  })
}

fn ids(outs outs: List(Out)) -> List(Int) {
  list.map(written(outs:), fn(frame) { frame.message_id })
}

fn drawn(entropy: BitArray) -> character_message.Message {
  character_message.Drawn(entropy:)
}

fn answered(answer: store.ItemsAnswer) -> character_message.Message {
  character_message.Answered(
    outcome: character_ask.Answered(answer: store.ForItems(answer)),
  )
}

fn made(item2 item2: Int, guid guid: Int) -> store.HeldItem {
  item_expiry_support.held(
    guid:,
    item2:,
    location: 1,
    bag_index: 0,
    count: 1,
    expires_at_unix_ms: None,
  )
}

/// The Draw and Ask lines of a step: what it leaves for the host to carry out.
fn is_draw(out: Out) -> Bool {
  case out {
    Draw(..) -> True
    _ -> False
  }
}

fn is_ask(out: Out) -> Bool {
  case out {
    Ask(..) -> True
    _ -> False
  }
}

pub fn a_kill_of_a_creature_with_a_list_draws_and_grants_one_item_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let listed = Rules(..rules, drops: lists_of(items: [#(14_838, 3)]))
  let kill = a_kill(of: beast, by: entered)
  let #(killed, with_list) =
    driver.steps(state: entered.character, rules: listed, messages: [kill])
  let #(plain, without_list) =
    driver.steps(state: entered.character, rules:, messages: [kill])
  assert !list.any(without_list, is_draw)
    as "a creature with no list drops nothing: no draw"
  assert with_list == list.append(without_list, [Draw(count: 4)])
    as "a kill of a creature with a list is the kill's own outs, then one draw of 4 bytes for the pick"
  assert #(killed.experience, killed.quests)
    == #(plain.experience, plain.quests)
    as "the experience and the objectives count as before"
  // Another creature's list does not make this kill draw.
  let #(_, other) =
    driver.steps(state: entered.character, rules: listed, messages: [
      a_kill(of: 28_739, by: entered),
    ])
  assert !list.any(other, is_draw)
    as "a creature that is not on the list drops nothing"
  // The draw is answered: the store is asked for one item of cost 0, no stack growth.
  let #(asked, outs) =
    driver.steps(state: killed, rules: listed, messages: [drawn(<<0:32>>)])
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
  let item = made(item2: 14_838, guid: 900)
  let #(done, outs) =
    driver.steps(state: asked, rules: listed, messages: [
      answered(store.Bought(amount: 0, made: [item])),
    ])
  assert ids(outs:) == [0x0111]
    as "one 0x111: no 0x919, no system line, as a dropped item has no price and no command"
  let assert [frame] = written(outs:)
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
  let #(killed, _) =
    driver.steps(state: entered.character, rules: listed, messages: [
      a_kill(of: beast, by: entered),
    ])
  let #(rolling, outs) =
    driver.steps(state: killed, rules: listed, messages: [drawn(<<0:32>>)])
  assert list.last(outs) == Ok(Draw(count: 12))
    as "Item2 48169 has three kind-2 entries, so the made stack asks for its roll, 12 bytes"
  let #(_, outs) =
    driver.steps(state: rolling, rules: listed, messages: [
      drawn(bracer_entropy),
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
  let kill = a_kill(of: beast, by: entered)
  let #(waiting, first) =
    driver.steps(state: entered.character, rules: listed, messages: [kill])
  assert list.last(first) == Ok(Draw(count: 4))
  assert waiting.rolling != None as "the first decision waits for its entropy"
  // The second kill arrives before the first draw is answered: it is told as a kill, its
  // decision waits, and the first decision is not overwritten.
  let #(both, second) =
    driver.steps(state: waiting, rules: listed, messages: [kill])
  assert !list.any(second, is_draw)
    as "no second draw is asked while one is out: the host would answer the wrong decision"
  assert both.rolling == waiting.rolling
    as "the decision that waits is not overwritten"
  assert list.contains(ids(outs: second), 0x01AC)
    as "the second kill still counts for experience"
  // The first draw is answered: the first item is asked for.
  let #(asked, outs) =
    driver.steps(state: both, rules: listed, messages: [drawn(<<0:32>>)])
  assert list.any(outs, is_ask) as "the first decision is carried out"
  // Its answer starts the second decision: it is drawn for now.
  let #(_, outs) =
    driver.steps(state: asked, rules: listed, messages: [
      answered(store.Bought(amount: 0, made: [made(item2: 14_838, guid: 900)])),
    ])
  assert list.last(outs) == Ok(Draw(count: 4))
    as "the second kill's decision is drawn after the first's answer"
  // And while an ask is out, a kill's decision waits behind it as well.
  let #(_, during_ask) =
    driver.steps(state: asked, rules: listed, messages: [kill])
  assert !list.any(during_ask, is_draw) && !list.any(during_ask, is_ask)
    as "a kill taken while an ask is out asks and draws nothing yet"
}

/// A character whose bags are full: the novice set and fifteen stacks of Item2 179.
fn a_player_with_full_bags() -> #(driver.Player, character_rule.Rules) {
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 1, faction: 166, level: 4)
  let filler =
    list.index_map(list.repeat(Nil, 15), fn(_, index) {
      quest_turn_in_support.in_bag(
        guid: 700 + index,
        item2_id: 179,
        index:,
        count: 1,
      )
    })
  let #(_, played, unit) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: list.append(world_entry_support.novice_items(character:), filler),
      quests: [],
      now: world_entry_support.now(),
    )
  #(
    driver.Player(character: played, unit:),
    world_entry_support.character_rules(character: played, tables:),
  )
}

/// The log lines among the outs, with the connection's end counted as the line it carries.
fn lines(outs outs: List(Out)) -> List(String) {
  list.filter_map(outs, fn(out) {
    case out {
      Log(text:, ..) | Ends(text:, ..) -> Ok(text)
      _ -> Error(Nil)
    }
  })
}

fn the_loot_is_lost(
  before before: State,
  after after: State,
  outs outs: List(Out),
  why why: String,
) -> Nil {
  assert after.items == before.items as { why <> ": nothing is held" }
  assert list.length(lines(outs:)) == 1 as { why <> ": exactly one log line" }
  assert list.all(ids(outs:), fn(id) { id != 0x0919 && id != 0x0111 })
    as { why <> ": no 0x919 and no item frame" }
  assert after.rolling == None as { why <> ": nothing is left waiting" }
}

pub fn a_full_bag_or_a_refused_store_loses_the_drop_with_a_log_line_test() -> Nil {
  use <- owned_test.run(10_000)
  // A full bag: nothing is asked.
  let #(full, rules) = a_player_with_full_bags()
  let listed = Rules(..rules, drops: lists_of(items: [#(14_838, 3)]))
  let #(killed, _) =
    driver.steps(state: full.character, rules: listed, messages: [
      a_kill(of: beast, by: full),
    ])
  let #(after, outs) =
    driver.steps(state: killed, rules: listed, messages: [drawn(<<0:32>>)])
  assert !list.any(outs, is_ask) as "no room: the store is not asked"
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
      a_kill(of: beast, by: entered),
    ])
  let #(asked, outs) =
    driver.steps(state: killed, rules: listed, messages: [drawn(<<0:32>>)])
  assert list.any(outs, is_ask)
  list.each(
    [
      #("a store that changed nothing", answered(store.ItemsNotSaved)),
      #(
        "a store that refused the row",
        answered(store.SaveRefused(constraint: "character_item_is_in_a_slot")),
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
