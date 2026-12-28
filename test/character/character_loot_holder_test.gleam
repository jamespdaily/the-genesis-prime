//// A kill's drops lie in the killer's holder, part of the character's state
//// (`genesis_prime/character/loot_holder`), and the client is sent one loot notify and one pickup
//// unit for each, decided by the character's rule (`genesis_prime/character/character_rule`).
//// Expected values come from these places.
//// - Jim's decisions of 2026-12-11: the holder is in the character's state; a kill
////   puts each drop, and each quest item the kill gives, in it and does not touch the bags, a full
////   bag included; a use of a creature has no corpse and gives its item to the bags as before;
////   a drop lives as long as its corpse, which is a guess; a map change, a camp and a logout
////   lose the drops without a word; one timer is set for the earliest deadline.
//// - The client's loot manager (`opcode.0x7f2`, reader 0x1400a4b20): each 0x07F2 names the unit
////   the loot comes from, a parent id and an explosion bit, and registers the items under their
////   loot ids; one 0x07F2 per drop sprays only that drop's bit (0x1403daf90, 0x14047f0c0,
////   0x14047f210). A loot with the explosion bit set is refused for a pickup and one with it set
////   is filed again under an id the client makes from 0xC0000000 (0x14047f0c0).
//// - The pickup check (0x1403a64f0): the unit is looked up by its unit id, which is the loot id
////   (0x1405fe2f0 skips id 0), and is accepted only when it is of type 18, the manager holds the
////   loot id, can-loot is set and explosion is 0. The unit's create is 0x262 with type 18
////   (0x140096540); its tail is read by 0x140096fa0.
//// - The removal of loot is 0x08A1, by the owner unit id (0x1405ff100); the removal of a unit is
////   0x0355, whose bit the client reads only for a unit of type 1 (0x14007c340).
//// - Quest 5474's objective 8080 (type 4, item 13391, count 1) is named by the pane of Creature2
////   23428; Item2 14838 stacks to 50 (`character_loot_test`).
//// - The tests of the item drops plant the list of Creature2 4064, of difficulty 0, whose kill
////   owes no money. A kill of Creature2 73464 (difficulty 1) or 4148 (difficulty 4) owes money
////   behind its items (`genesis_prime/shared/creature/kill_money`).

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{
  type Out, CancelsStayTimers, Draw, MovesDeadline, OfLoot,
}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules, Rules}
import genesis_prime/character/item/currency
import genesis_prime/character/loot_holder.{Corpse}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/loot_notify.{type LootNotify}
import genesis_prime/data/message/loot_remove
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/unit_create_pinata.{type UnitCreatePinata}
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/table/id.{Creature2Id, Faction2Id, Item2Id}
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/step/step.{type Now, Now}
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/deadline_timer.{
  CancelDeadlineTimer, StartDeadlineTimer,
}
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/pinata_look.{Look}
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_id_range
import gleam/list
import gleam/option.{None}
import qcheck
import support/character_rule_driver_support as driver
import support/character_tables
import support/collect_placement_support as collect
import support/facts_support
import support/kill_credit_support
import support/pinata_support
import support/place_support
import support/quest_support
import tools/owned_test

/// The creature the kills use: its list is planted by `listed`.
const beast = 4064

/// The creature of quest 5474's pane 6364, the one the kills of a quest item use.
const chompy = 23_428

/// A Creature2 of difficulty 1, whose kill owes money.
const ranked = 73_464

/// Quest 5474's collect item (objective 8080).
const collected = 13_391

/// The item the lists give: Item2 14838 stacks to 50.
const stimpack = 14_838

/// The rules with the list of Creature2 `creature`: one item, the stimpack.
fn listed(rules rules: Rules, creature creature: Int) -> Rules {
  Rules(..rules, drops: loot.lists_for(creature:, items: [#(stimpack, 3)]))
}

/// The time at monotonic `ms`, the entry's filetime.
fn at(ms ms: Int) -> Now {
  Now(monotonic_ms: ms, filetime: world_entry_support.now().filetime)
}

/// The messages stepped in order at monotonic `ms`: the state after them and every out they
/// made, in order.
fn run(
  state state: State,
  rules rules: Rules,
  at_ms ms: Int,
  messages messages: List(character_message.Message),
) -> #(State, List(Out)) {
  list.fold(messages, #(state, []), fn(so_far, message) {
    let #(state, outs) =
      character_rule.step(state: so_far.0, rules:, now: at(ms:), message:)
    #(state, list.append(so_far.1, outs))
  })
}

/// A kill by the player's unit of the creature, as unit `unit_id` whose corpse lies for
/// `corpse_for_ms`, at the place of the tests' credits.
fn a_kill(
  creature creature: Int,
  unit_id unit_id: Int,
  corpse_for_ms corpse_for_ms: Int,
  from from: unit_address.UnitAddress,
) -> character_message.Message {
  character_message.Event(
    from:,
    facts: facts_support.none(),
    event: character_message.Killed(credit: Credit(
      unit_id:,
      creature_id: Creature2Id(creature),
      faction_id: Faction2Id(0),
      level: 1,
      place: place_support.live_character_place(),
      corpse_for_ms:,
      share: kill_credit_support.paid_in_full(),
      checklist_index: 0,
    )),
  )
}

/// The kill, the end of its input and the entropy of its pick, at monotonic `ms`: the state after
/// and every out.
fn a_drop_at(
  state state: State,
  rules rules: Rules,
  at_ms ms: Int,
  kill kill: character_message.Message,
) -> #(State, List(Out)) {
  run(state:, rules:, at_ms: ms, messages: [
    kill,
    loot.end_of_input(),
    loot.drawn(<<0:32>>),
  ])
}

/// The kill and the end of its input, which owes no pick: the state after and every out.
fn a_collect_at(
  state state: State,
  rules rules: Rules,
  at_ms ms: Int,
  kill kill: character_message.Message,
) -> #(State, List(Out)) {
  run(state:, rules:, at_ms: ms, messages: [kill, loot.end_of_input()])
}

fn notifies(outs outs: List(Out)) -> List(LootNotify) {
  loot.written(outs:)
  |> list.filter(fn(frame) { frame.message_id == loot_notify.message_id })
  |> list.map(fn(frame) {
    let assert Ok(message) = loot_notify.decode(frame.body)
      as "the rule wrote a notify the client's reader reads"
    message
  })
}

fn pickups(outs outs: List(Out)) -> List(UnitCreatePinata) {
  loot.written(outs:)
  |> list.filter(fn(frame) { frame.message_id == unit_create_pinata.message_id })
  |> list.map(fn(frame) {
    let assert Ok(message) = unit_create_pinata.decode(frame.body)
      as "the rule wrote a pickup unit the client's reader reads"
    message
  })
}

/// The owner unit ids of the 0x08A1 frames the outs write.
fn removed_owners(outs outs: List(Out)) -> List(Int) {
  loot.written(outs:)
  |> list.filter(fn(frame) { frame.message_id == loot_remove.message_id })
  |> list.map(fn(frame) {
    let assert Ok(message) = loot_remove.decode(frame.body)
      as "the rule wrote a removal the client's reader reads"
    message.owner_unit_id
  })
}

/// The unit id and the bit of each 0x0355 frame the outs write.
fn destroyed_units(outs outs: List(Out)) -> List(#(Int, Int)) {
  loot.written(outs:)
  |> list.filter(fn(frame) { frame.message_id == unit_destroyed.message_id })
  |> list.map(fn(frame) {
    let assert Ok(message) = unit_destroyed.decode(frame.body)
      as "the rule wrote a unit removal the client's reader reads"
    #(message.unit_id, message.chest_world_object_delay)
  })
}

/// The moves of the holder's timer the outs make.
fn moves(outs outs: List(Out)) -> List(deadline_timer.DeadlineTimer) {
  list.filter_map(outs, fn(out) {
    case out {
      MovesDeadline(timer: OfLoot, move:) -> Ok(move)
      _ -> Error(Nil)
    }
  })
}

/// The ids of the frames of the loot window and its pickup units the outs write.
fn loot_frame_ids(outs outs: List(Out)) -> List(Int) {
  list.filter(loot.ids(outs:), fn(id) {
    id == loot_notify.message_id
    || id == unit_create_pinata.message_id
    || id == loot_remove.message_id
    || id == unit_destroyed.message_id
  })
}

pub fn a_kill_with_a_drop_puts_it_in_the_holder_and_not_the_bags_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = listed(rules:, creature: beast)
  let #(state, outs) =
    a_drop_at(
      state: entered.character,
      rules:,
      at_ms: 0,
      kill: driver.a_kill_of(creature: beast, from: entered.unit.address),
    )
  let assert [drop] = state.loot_holder.drops as "the pick is in the holder"
  assert drop.loot_type == loot_holder.ItemLoot(Item2Id(stimpack))
    && drop.count == rules.numbers.loot_stack_count
    as "the list's item, a stack of the game number's count"
  assert drop.corpse
    == Corpse(
      unit_id: driver.killed_unit_id,
      place: place_support.live_character_place(),
      deadline_ms: driver.corpse_for_ms,
    )
    as "the corpse is the killed unit, where it lay, and the end of its time on the tests' clock"
  assert !list.any(outs, loot.is_ask) as "the store is not asked"
  assert !list.contains(loot.ids(outs:), 0x0111)
    as "no item frame: the bags get nothing"
  assert state.items == entered.character.items as "the bags are as before"
}

pub fn a_drop_sends_one_loot_notify_of_one_item_naming_the_corpse_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = listed(rules:, creature: beast)
  let #(state, outs) =
    a_drop_at(
      state: entered.character,
      rules:,
      at_ms: 0,
      kill: driver.a_kill_of(creature: beast, from: entered.unit.address),
    )
  let assert [drop] = state.loot_holder.drops
  let assert [notify] = notifies(outs:) as "one 0x07F2 for the one drop"
  assert notify.owner_unit_id == driver.killed_unit_id
    as "0x1403daf90: the owner is found as a unit; it is the corpse"
  assert notify.parent_unit_id == 0
    as "open: the parent id's use is not traced, so it is 0"
  assert notify.explosion == 0
    as "an explosion makes the client file the loot again under its own id, and the server's id names nothing"
  let assert [item] = notify.items
    as "0x14047f210: one 0x07F2 per drop, one item"
  assert item.loot_id == drop.loot_id
    && item.item_id == stimpack
    && item.amount == drop.count
    as "the item is the drop, under its loot id"
}

pub fn each_drop_gets_one_pickup_unit_with_the_loot_id_as_unit_id_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = listed(rules:, creature: beast)
  let unit = entered.unit.address
  let #(state, outs) =
    run(state: entered.character, rules:, at_ms: 0, messages: [
      a_kill(creature: beast, unit_id: 7, corpse_for_ms: 60_000, from: unit),
      loot.end_of_input(),
      loot.drawn(<<0:32>>),
      a_kill(creature: beast, unit_id: 8, corpse_for_ms: 60_000, from: unit),
      loot.end_of_input(),
      loot.drawn(<<0:32>>),
    ])
  let assert [first, second] = state.loot_holder.drops
  assert loot_frame_ids(outs:)
    == [
      loot_notify.message_id,
      unit_create_pinata.message_id,
      loot_notify.message_id,
      unit_create_pinata.message_id,
    ]
    as "each drop's 0x07F2 is followed by its 0x0262"
  let assert [first_unit, second_unit] = pickups(outs:)
    as "one pickup unit for each drop"
  assert first_unit.unit_id == first.loot_id
    && second_unit.unit_id == second.loot_id
    as "0x1403a64f0: the pickup is looked up by its unit id, which is the loot id"
  assert first.loot_id != second.loot_id as "each drop has its own id"
  assert #(first_unit.item_id, first_unit.item_count, first_unit.loot_type)
    == #(stimpack, first.count, 0)
    && #(second_unit.item_id, second_unit.item_count, second_unit.loot_type)
    == #(stimpack, second.count, 0)
    as "0x140096540: the unit stands for the item and its count, as a loot of type 0 (an item)"
  // The stimpack is of type 328, category 48 and family 16. No row is filed under its type or
  // category; family 16 is filed under row 3 (Creature2 29352), the first of the family's rows
  // in table order (0x1404422f0).
  assert first_unit.creature_id == 29_352 && second_unit.creature_id == 29_352
    as "0x1403da850: a stimpack's chest is the creature of LootPinataInfo row 3, the row filed under its family"
  assert first_unit.tail.display_info_id
    == pinata_support.first_display(
      tables: character_tables.shared(),
      creature_id: first_unit.creature_id,
    )
    && second_unit.tail.display_info_id == first_unit.tail.display_info_id
    && first_unit.tail.display_info_id != 0
    as "the toss reads the icon model of the display, which 0 would leave empty (0x14045f080)"
}

pub fn a_kill_given_quest_item_and_a_rolled_drop_each_send_the_look_the_rule_chooses_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  // A rolled drop of Item2 7439: type 237 (LootPinataInfo row 82) names Creature2 29195, whose
  // display is 26493 (0x1403da850).
  let rules =
    Rules(..rules, drops: loot.lists_for(creature: beast, items: [#(7439, 1)]))
  let #(_, outs) =
    a_drop_at(
      state: entered.character,
      rules:,
      at_ms: 0,
      kill: driver.a_kill_of(creature: beast, from: entered.unit.address),
    )
  let assert [pickup] = pickups(outs:) as "one pickup unit for the one drop"
  assert pickup.item_id == 7439 as "the rolled drop is Item2 7439"
  assert pickup.creature_id == 29_195 && pickup.tail.display_info_id == 26_493
    as "the pickup unit names the creature and display the chooser gives type 237"
  // A kill-given quest item: Item2 13391 is of type 170, category 83 and family 24; no row is
  // filed under its type or category, and family 24 is filed under row 7 (Creature2 29207).
  let #(entered, rules) = driver.a_player_with(quests: [loot.collecting()])
  let #(_, outs) =
    a_collect_at(
      state: entered.character,
      rules:,
      at_ms: 0,
      kill: driver.a_kill_of(creature: chompy, from: entered.unit.address),
    )
  let assert [quest_pickup] = pickups(outs:)
    as "one pickup unit for the kill's quest item"
  assert quest_pickup.item_id == collected
    && quest_pickup.creature_id == 29_207
    && quest_pickup.tail.display_info_id
    == pinata_support.first_display(
      tables: character_tables.shared(),
      creature_id: 29_207,
    )
    as "the quest item's pickup unit names the creature of the row filed under family 24"
}

pub fn a_drops_loot_record_is_lootable_with_no_roll_explosion_or_master_list_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = listed(rules:, creature: beast)
  let #(_, outs) =
    a_drop_at(
      state: entered.character,
      rules:,
      at_ms: 0,
      kill: driver.a_kill_of(creature: beast, from: entered.unit.address),
    )
  let assert [notify] = notifies(outs:)
  let assert [item] = notify.items
  let rows = [
    #("loot type: an item", item.loot_type, 0),
    #("can-loot set: 0x1403a64f0 refuses a loot without it", item.can_loot, 1),
    #("no roll: 0x1405fe2f0 files a roll set from it", item.requires_roll, 0),
    #(
      "not for the master looter only (open: no use traced)",
      item.master_only,
      0,
    ),
    #(
      "no explosion: 0x1403a64f0 refuses a pickup of one and 0x14047f0c0 files it under a client-made id",
      item.explosion,
      0,
    ),
    #(
      "roll time 0 (open: not read for a drop with no roll)",
      item.roll_time_ms,
      0,
    ),
    #("no master-loot candidates", list.length(item.master_list), 0),
  ]
  list.each(rows, fn(row) {
    assert row.1 == row.2 as row.0
  })
}

pub fn a_drops_kind_and_flags_are_written_as_the_clients_words_test() -> Nil {
  use <- owned_test.run(10_000)
  // `CanTakeLoot` (0x1403a64f0) reads the loot record's words: loot type 0 is an item and 2 is
  // cash, can-loot must be 1 and explosion 0 for a take.
  let lootable =
    loot_holder.Drop(
      loot_id: 1,
      count: 3,
      corpse: Corpse(
        unit_id: 7,
        place: place_support.live_character_place(),
        deadline_ms: 0,
      ),
      loot_type: loot_holder.ItemLoot(Item2Id(stimpack)),
      can_loot: True,
      explosion: False,
    )
  let rows = [
    #("an item drop", lootable, #(0, 1, 0)),
    #(
      "a cash drop",
      loot_holder.Drop(..lootable, loot_type: loot_holder.CashLoot(1)),
      #(2, 1, 0),
    ),
    #(
      "a drop that cannot be looted",
      loot_holder.Drop(..lootable, can_loot: False),
      #(0, 0, 0),
    ),
    #(
      "a drop in an explosion",
      loot_holder.Drop(..lootable, explosion: True),
      #(0, 1, 1),
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, drop, words) = row
    let item = loot_holder.item_of(drop:)
    assert #(item.loot_type, item.can_loot, item.explosion) == words
      as { why <> ": the loot type, can-loot and explosion words" }
  })
}

pub fn loot_ids_stay_above_the_ghost_range_below_the_client_made_range_and_never_repeat_test() -> Nil {
  use <- owned_test.run(10_000)
  // Map ids are below 2^20, a ghost's id is 2^20 plus its player's id, below 2^21
  // (`unit_id_range`), and the client makes the ids of its explosions from 0xC0000000
  // (0x14047f0c0); 0x1405fe2f0 skips id 0.
  let ghosts_end = 2 * unit_id_range.unit_id_limit
  let client_made = 0xC0000000
  // The holder gives the ids from one counter, so the drops of one character never repeat.
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = listed(rules:, creature: beast)
  let kills =
    list.flat_map([1, 2, 3, 4], fn(unit_id) {
      [
        a_kill(
          creature: beast,
          unit_id:,
          corpse_for_ms: 60_000,
          from: entered.unit.address,
        ),
        loot.end_of_input(),
        loot.drawn(<<0:32>>),
      ]
    })
  let #(state, _) =
    run(state: entered.character, rules:, at_ms: 0, messages: kills)
  let ids = list.map(state.loot_holder.drops, fn(drop) { drop.loot_id })
  assert list.length(ids) == 4 && list.length(list.unique(ids)) == 4
    as "four drops, four ids"
  assert list.all(ids, fn(id) { id >= ghosts_end && id < client_made })
  use counter <- qcheck.given(qcheck.bounded_int(from: 0, to: 1_000_000))
  let id = unit_id_range.loot_id(counter:)
  assert id >= ghosts_end && id < client_made
    as "above every ghost's id and below the client-made ones"
  assert id != 0 as "0x1405fe2f0 skips id 0"
  assert unit_id_range.loot_id(counter: counter + 1) != id
    as "the next drop's id is another"
}

pub fn a_pickup_unit_stands_at_the_corpse_place_and_names_each_tail_value_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = listed(rules:, creature: beast)
  let #(_, outs) =
    a_drop_at(
      state: entered.character,
      rules:,
      at_ms: 0,
      kill: driver.a_kill_of(creature: beast, from: entered.unit.address),
    )
  let assert [unit] = pickups(outs:)
  let tail = unit.tail
  let #(position, rotation) =
    player_unit.standing(place: place_support.live_character_place())
  assert tail.movement_commands
    == [start_movement.Position(position), start_movement.Rotation(rotation)]
    as "0x140096fa0: the unit is placed by its kind 2 and kind 14 commands, at the corpse's place"
  let rows = [
    #("create flags: none of the flags 0x140096fa0 reads", tail.create_flags, 0),
    #(
      "no stats: the unit has no health or level to show",
      list.length(tail.stats),
      0,
    ),
    #("no properties", list.length(tail.properties), 0),
    #("no item visuals", list.length(tail.item_visuals), 0),
    #("no casts", list.length(tail.casts), 0),
    #(
      "server time estimate start: only a movement of kind 0 reads it and none is sent",
      tail.server_time_estimate_start,
      0,
    ),
    #(
      "open: the faction of a pickup unit: nothing reads it for type 18, so 0",
      tail.faction_id,
      0,
    ),
    #(
      "open: the base faction of a pickup unit: nothing reads it for type 18, so 0",
      tail.base_faction_id,
      0,
    ),
    #(
      "open: the world object a pickup unit claims: none, so 0",
      tail.world_object_id,
      0,
    ),
    #(
      "open: the socket of the world object: none, so 0",
      tail.world_socket_id,
      0,
    ),
    #(
      "0x1403da850: the display info of a pickup unit is the first display of the chest creature the chooser names, which the client draws",
      tail.display_info_id,
      pinata_support.first_display(
        tables: character_tables.shared(),
        creature_id: unit.creature_id,
      ),
    ),
    #("open: the outfit of a pickup unit: none, so 0", tail.outfit_info_id, 0),
  ]
  list.each(rows, fn(row) {
    assert row.1 == row.2 as row.0
  })
}

pub fn a_kill_given_collect_item_goes_to_the_holder_and_a_use_given_one_to_the_bags_test() -> Nil {
  use <- owned_test.run(10_000)
  // The kill row: quest 5474's item for a kill of Creature2 23428, a grant of 1 with no roll.
  let #(entered, rules) = driver.a_player_with(quests: [loot.collecting()])
  let #(state, outs) =
    a_collect_at(
      state: entered.character,
      rules:,
      at_ms: 0,
      kill: driver.a_kill_of(creature: chompy, from: entered.unit.address),
    )
  let assert [drop] = state.loot_holder.drops
    as "a kill's quest item is in the holder"
  assert drop.loot_type == loot_holder.ItemLoot(Item2Id(collected))
    && drop.count == 1
    && drop.corpse.unit_id == driver.killed_unit_id
    as "1 of objective 8080's item, at the corpse"
  assert !list.any(outs, loot.is_ask) && !list.contains(loot.ids(outs:), 0x0111)
    as "the kill's quest item does not touch the bags"
  assert state.items == entered.character.items
  assert list.length(notifies(outs:)) == 1 && list.length(pickups(outs:)) == 1
    as "the client is sent it as any drop"
  // The use row: a use has no corpse, and its item goes to the bags as before
  // (`character_collect_test` the_use_of_a_placed_collect_creature_gives_the_item_once_test).
  let spawn =
    collect.placed_id_of(
      tables: character_tables.content_tables(),
      creature: 11_277,
      worlds: [22],
    )
  let #(entered, rules) =
    driver.a_player_with(quests: [
      quest_support.accepted(quest_id: 3503, progress: [0]),
    ])
  let #(used, outs) =
    run(state: entered.character, rules:, at_ms: 0, messages: [
      driver.a_use_of(
        creature: 11_277,
        spawn:,
        by_item: False,
        from: entered.unit.address,
      ),
      loot.end_of_input(),
    ])
  assert loot.asked_item(outs:) == Ok(6497)
    as "a use asks the bags for the item"
  assert used.loot_holder.drops == [] && notifies(outs:) == []
    as "a use has no corpse: nothing is held or sent"
}

pub fn a_full_kill_owes_money_after_its_item_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let kill_of = fn(creature, unit_id) {
    a_kill(creature:, unit_id:, corpse_for_ms: 60_000, from: unit)
  }
  let credits = loot_holder.CashLoot(currency.credits_type)
  // With a list: the item's pick, then the money's roll, each with its own draw.
  let with_list = listed(rules:, creature: ranked)
  let #(picking, first) =
    run(state: entered.character, rules: with_list, at_ms: 0, messages: [
      kill_of(ranked, 7),
      loot.end_of_input(),
    ])
  assert list.count(first, loot.is_draw) == 1
    as "the item's pick is drawn first"
  let #(rolling, after_pick) =
    run(state: picking, rules: with_list, at_ms: 0, messages: [
      loot.drawn(<<0:32>>),
    ])
  assert list.map(rolling.loot_holder.drops, fn(drop) { drop.loot_type })
    == [loot_holder.ItemLoot(Item2Id(stimpack))]
    as "the item is held before the money is drawn"
  assert list.filter(after_pick, loot.is_draw) == [Draw(count: 4)]
    as "then the money draws its 4 bytes"
  let #(held, _) =
    run(state: rolling, rules: with_list, at_ms: 0, messages: [
      loot.drawn(<<0:32>>),
    ])
  assert list.map(held.loot_holder.drops, fn(drop) { drop.loot_type })
    == [loot_holder.ItemLoot(Item2Id(stimpack)), credits]
    as "the item first, then the money"
  // Without a list: the money alone. A level 1 creature of difficulty 1 has a share under 1
  // copper, and the least is 1.
  let #(rolling, outs) =
    a_collect_at(
      state: entered.character,
      rules:,
      at_ms: 0,
      kill: kill_of(ranked, 7),
    )
  assert list.filter(outs, loot.is_draw) == [Draw(count: 4)]
    as "a creature with no list pays money"
  let #(held, _) =
    run(state: rolling, rules:, at_ms: 0, messages: [loot.drawn(<<0:32>>)])
  assert list.map(held.loot_holder.drops, fn(drop) {
      #(drop.loot_type, drop.count)
    })
    == [#(credits, 1)]
  // No money: a creature of difficulty 0 has no weight, and a quest-only credit is paid none.
  let quest_only =
    character_message.Event(
      from: unit,
      facts: facts_support.none(),
      event: character_message.Killed(credit: Credit(
        unit_id: 7,
        creature_id: Creature2Id(ranked),
        faction_id: Faction2Id(0),
        level: 1,
        place: place_support.live_character_place(),
        corpse_for_ms: 60_000,
        share: kill_credit.QuestOnly,
        checklist_index: 0,
      )),
    )
  list.each(
    [
      #(kill_of(beast, 7), "a creature of difficulty 0"),
      #(quest_only, "a quest-only credit"),
    ],
    fn(row) {
      let #(kill, why) = row
      let #(state, outs) =
        a_collect_at(state: entered.character, rules:, at_ms: 0, kill:)
      assert !list.any(outs, loot.is_draw) as { why <> ": no draw" }
      assert state.loot_owed == [] && state.loot_holder.drops == []
        as { why <> ": no money" }
    },
  )
  // A second kill while the first roll waits: its money waits and is rolled after.
  let #(waiting, _) =
    a_collect_at(
      state: entered.character,
      rules:,
      at_ms: 0,
      kill: kill_of(ranked, 7),
    )
  let #(waiting, during) =
    a_collect_at(state: waiting, rules:, at_ms: 0, kill: kill_of(ranked, 8))
  assert !list.any(during, loot.is_draw) as "the first roll is not overwritten"
  let #(second, _) =
    run(state: waiting, rules:, at_ms: 0, messages: [
      loot.drawn(<<0:32>>),
    ])
  let #(both, _) =
    run(state: second, rules:, at_ms: 0, messages: [loot.drawn(<<0:32>>)])
  assert list.map(both.loot_holder.drops, fn(drop) {
      #(drop.corpse.unit_id, drop.loot_type)
    })
    == [#(7, credits), #(8, credits)]
    as "the second kill's money is not lost"
}

pub fn held_money_is_sent_as_cash_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  // Creature2 4148 has difficulty 4, weight 0.8: at level 20 the share is 400 copper, and the
  // middle word of the roll gives the share itself.
  let kill =
    character_message.Event(
      from: entered.unit.address,
      facts: facts_support.none(),
      event: character_message.Killed(credit: Credit(
        unit_id: 7,
        creature_id: Creature2Id(4148),
        faction_id: Faction2Id(0),
        level: 20,
        place: place_support.live_character_place(),
        corpse_for_ms: 60_000,
        share: kill_credit_support.paid_in_full(),
        checklist_index: 0,
      )),
    )
  let #(state, outs) =
    run(state: entered.character, rules:, at_ms: 0, messages: [
      kill,
      loot.end_of_input(),
      loot.drawn(<<0x80000000:32>>),
    ])
  assert loot_frame_ids(outs:)
    == [loot_notify.message_id, unit_create_pinata.message_id]
    as "the notify, then the pickup unit"
  let assert [drop] = state.loot_holder.drops
  let assert [notify] = notifies(outs:)
  let assert [item] = notify.items
  assert #(item.loot_id, item.loot_type, item.item_id, item.amount)
    == #(drop.loot_id, 2, 1, 400)
    as "0x1405fe2f0: loot type 2 is cash, its item id the CurrencyType (Credits 1)"
  assert #(item.can_loot, item.explosion) == #(1, 0)
  let assert [pickup] = pickups(outs:)
  assert #(pickup.unit_id, pickup.loot_type, pickup.item_id, pickup.item_count)
    == #(drop.loot_id, 2, 1, 400)
    as "the pickup unit stands for the same loot"
  assert pickup.creature_id == 19_828
    as "0x1403da850: an amount from 100 to 9999 takes the chest creature 19828"
}

pub fn a_kill_fills_the_holder_whatever_the_bags_hold_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = [
    #("bags full", loot.a_player_with_full_bags(quests: [])),
    #("bags empty", driver.a_player_with(quests: [])),
  ]
  list.each(rows, fn(row) {
    let #(why, #(entered, rules)) = row
    let rules = listed(rules:, creature: beast)
    let #(state, outs) =
      a_drop_at(
        state: entered.character,
        rules:,
        at_ms: 0,
        kill: driver.a_kill_of(creature: beast, from: entered.unit.address),
      )
    assert list.length(state.loot_holder.drops) == 1
      as { why <> ": the drop is held" }
    assert loot.lines(outs:) == []
      as { why <> ": no log line: nothing is lost" }
    assert list.length(notifies(outs:)) == 1
      as { why <> ": the client is told" }
    assert state.items == entered.character.items
      as { why <> ": the bags are as before" }
  })
}

pub fn a_held_quest_item_counts_toward_the_objectives_need_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [loot.collecting()])
  let unit = entered.unit.address
  let #(first, _) =
    a_collect_at(
      state: entered.character,
      rules:,
      at_ms: 0,
      kill: a_kill(
        creature: chompy,
        unit_id: 7,
        corpse_for_ms: 60_000,
        from: unit,
      ),
    )
  assert list.length(first.loot_holder.drops) == 1
    as "the first kill's item is held"
  let #(second, outs) =
    a_collect_at(
      state: first,
      rules:,
      at_ms: 1000,
      kill: a_kill(
        creature: chompy,
        unit_id: 8,
        corpse_for_ms: 60_000,
        from: unit,
      ),
    )
  assert list.length(second.loot_holder.drops) == 1
    as "objective 8080 needs one and the holder holds one: the second kill gives none"
  assert notifies(outs:) == [] && pickups(outs:) == []
    as "nothing is offered that the take would refuse"
  // Held cash names its CurrencyType where a drop of an item names its Item2: Credits, 1, is
  // no Item2 1 (0x1405fe2f0).
  let cash =
    loot_holder.hold(
      holder: loot_holder.empty(),
      corpse: Corpse(
        unit_id: 7,
        place: place_support.live_character_place(),
        deadline_ms: 60_000,
      ),
      loot_type: loot_holder.CashLoot(currency.credits_type),
      count: 40,
      look: Look(creature_id: 19_830, display_info_id: 1),
      now_ms: 0,
    )
  assert loot_holder.count_of(holder: cash.holder, item2_id: Item2Id(1)) == 0
    as "held cash counts toward no item"
}

pub fn the_deadline_clears_the_holder_and_sends_remove_and_a_removal_per_unit_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5474's item and the creature's list make two drops of one corpse (unit 7, a deadline
  // of 1000 + 60000); a second corpse (unit 8) dies at 5000 and lies until 65000.
  let #(entered, rules) = driver.a_player_with(quests: [loot.collecting()])
  let rules = listed(rules:, creature: chompy)
  let unit = entered.unit.address
  let #(held, _) =
    a_drop_at(
      state: entered.character,
      rules:,
      at_ms: 1000,
      kill: a_kill(
        creature: chompy,
        unit_id: 7,
        corpse_for_ms: 60_000,
        from: unit,
      ),
    )
  let #(held, _) =
    run(state: held, rules:, at_ms: 1000, messages: [loot.drawn(<<0:32>>)])
  let assert [first, second, money] = held.loot_holder.drops
    as "the corpse's three drops, the pick, the quest item and the money"
  let timer = character_message.Timer(timer: character_message.LootHolderTimer)
  // Row: a fire before the earliest deadline only re-arms.
  let #(early, outs) =
    run(state: held, rules:, at_ms: 30_000, messages: [timer])
  assert early.loot_holder.drops == held.loot_holder.drops
    && loot_frame_ids(outs:) == []
    as "a fire before the deadline holds everything and sends nothing"
  assert moves(outs:) == [StartDeadlineTimer(after_ms: 31_000)]
    as "the timer, which has fired, is started for what is left of the earliest deadline"
  // Row: at the deadline one 0x08A1 for the owner and one 0x0355 per pickup unit.
  let #(cleared, outs) =
    run(state: held, rules:, at_ms: 61_000, messages: [timer])
  assert cleared.loot_holder.drops == [] as "the corpse's drops are gone"
  assert removed_owners(outs:) == [driver.killed_unit_id]
    as "0x1405ff100: one removal by the owner, however many drops it had"
  assert destroyed_units(outs:)
    == [#(first.loot_id, 0), #(second.loot_id, 0), #(money.loot_id, 0)]
    as "one removal of each pickup unit, its bit 0 (0x14007c340 reads it for a chest only)"
  assert moves(outs:) == [] as "no deadline is left: no timer runs"
  // Row: a later corpse's drops stay and the timer moves to it.
  let #(both, _) =
    a_drop_at(
      state: held,
      rules:,
      at_ms: 5000,
      kill: a_kill(
        creature: chompy,
        unit_id: 8,
        corpse_for_ms: 60_000,
        from: unit,
      ),
    )
  let #(later, outs) =
    run(state: both, rules:, at_ms: 61_000, messages: [timer])
  assert list.unique(
      list.map(later.loot_holder.drops, fn(drop) { drop.corpse.unit_id }),
    )
    == [8]
    as "the later corpse's drops stay"
  assert removed_owners(outs:) == [driver.killed_unit_id]
    as "only the earlier corpse is removed"
  assert moves(outs:) == [StartDeadlineTimer(after_ms: 4000)]
    as "the timer moves to the later deadline, 65000, from now"
}

pub fn a_second_kill_adds_a_holder_entry_and_moves_the_timer_only_when_it_is_earlier_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = listed(rules:, creature: beast)
  let unit = entered.unit.address
  let #(first, outs) =
    a_drop_at(
      state: entered.character,
      rules:,
      at_ms: 1000,
      kill: a_kill(
        creature: beast,
        unit_id: 7,
        corpse_for_ms: 60_000,
        from: unit,
      ),
    )
  assert moves(outs:) == [StartDeadlineTimer(after_ms: 60_000)]
    as "the first drop starts the timer for its corpse's end"
  let #(second, outs) =
    a_drop_at(
      state: first,
      rules:,
      at_ms: 5000,
      kill: a_kill(
        creature: beast,
        unit_id: 8,
        corpse_for_ms: 60_000,
        from: unit,
      ),
    )
  assert list.length(second.loot_holder.drops) == 2
    as "the second kill adds its entry"
  assert moves(outs:) == []
    as "a later deadline (65000 against 61000) leaves the timer as it is"
  let #(third, outs) =
    a_drop_at(
      state: second,
      rules:,
      at_ms: 6000,
      kill: a_kill(
        creature: beast,
        unit_id: 9,
        corpse_for_ms: 10_000,
        from: unit,
      ),
    )
  assert list.length(third.loot_holder.drops) == 3
  assert moves(outs:)
    == [CancelDeadlineTimer, StartDeadlineTimer(after_ms: 10_000)]
    as "an earlier deadline (16000) moves the timer to it"
}

pub fn a_map_change_a_camp_or_a_logout_clears_the_holder_and_cancels_its_timer_without_a_message_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = listed(rules:, creature: beast)
  let #(held, _) =
    a_drop_at(
      state: entered.character,
      rules:,
      at_ms: 0,
      kill: driver.a_kill_of(creature: beast, from: entered.unit.address),
    )
  assert held.loot_holder.drops != [] as "the player holds a drop"
  let there =
    place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 500.0,
      y: 0.0,
      z: 0.0,
    )
  // Each row: the message, and whether the leave cancels the stay's timers (a logout ends the
  // connection, which ends its timers with it).
  let rows = [
    #(
      "map change",
      character_message.MapChange(
        from: entered.unit.address,
        move: character_message.Move(
          place: there,
          health: None,
          told: None,
          kind: character_message.Ordered,
        ),
      ),
      True,
    ),
    #("camp", character_message.Save(then: after_save.Camped), True),
    #(
      "logout",
      character_message.Save(then: after_save.Leaving(notice: None)),
      False,
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, message, cancels_stay_timers) = row
    let #(after, outs) =
      run(state: held, rules:, at_ms: 1000, messages: [message])
    assert after.loot_holder.drops == [] as { why <> ": the holder is cleared" }
    assert loot_frame_ids(outs:) == []
      as { why <> ": no message: the client's world is gone with the stay" }
    assert moves(outs:) == []
      as { why <> ": the timer is not moved by a clear" }
    assert list.contains(outs, CancelsStayTimers) == cancels_stay_timers
      as {
        why <> ": the leave cancels the stay's timers, the holder's among them"
      }
  })
}

pub fn a_drop_after_a_map_change_gets_a_loot_id_not_given_before_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = listed(rules:, creature: beast)
  let #(before, _) =
    a_drop_at(
      state: entered.character,
      rules:,
      at_ms: 0,
      kill: driver.a_kill_of(creature: beast, from: entered.unit.address),
    )
  let assert [first] = before.loot_holder.drops
    as "the first drop is in the holder"
  let there =
    place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 500.0,
      y: 0.0,
      z: 0.0,
    )
  let #(left, _) =
    run(state: before, rules:, at_ms: 1000, messages: [
      character_message.MapChange(
        from: entered.unit.address,
        move: character_message.Move(
          place: there,
          health: None,
          told: None,
          kind: character_message.Ordered,
        ),
      ),
    ])
  // The map's join answers with a new unit and builds the character's state again.
  let #(joined, unit, _) =
    world_entry_support.rejoined_at(
      character: left,
      entered: entered.unit,
      landing: there,
    )
  let #(after, _) =
    a_drop_at(
      state: joined,
      rules:,
      at_ms: 2000,
      kill: driver.a_kill_of(creature: beast, from: unit.address),
    )
  let assert [second] = after.loot_holder.drops
    as "the drop after the map change is the only one held: the map change cleared the first"
  assert second.loot_id != first.loot_id
    as "an id given before the map change is not given again: the client may still know it"
}
