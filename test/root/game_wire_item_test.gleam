//// Items on the whole server: a bot that moves, splits, equips, deletes, buys, sells and buys
//// back, and finds the items and credits after a relog.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.

import bots/fight_bot
import bots/game_client
import bots/item_bot
import character/item/equip_requirement_support
import character/item/item_flags_support
import genesis_prime/character/character_state
import genesis_prime/character/item/equip_requirement.{Wearable, Wearer}
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/experience_gained
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_place
import genesis_prime/data/message/player_character_state
import genesis_prime/data/table/id.{ClassId, Item2Id, XpPerLevelId}
import genesis_prime/data/table/xp_per_level
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/root/server
import genesis_prime/shared/item/item_property
import gleam/int
import gleam/list
import gleam/option.{None}
import pog
import shared/creature/spawn_support
import support/driven_time
import support/game_wire_support.{
  beast_place, entry_stat, new_player_at_level,
  on_rows_without_paralytic_surges_recharge, press_until_dead_reading, send_play,
  supplier_ingavak,
}
import support/login_support
import support/vendor_support
import tools/owned_test

// ---- a purchase is saved ----

/// The credits the character is given before it buys (the table's value is a server
/// choice, `starting_credits`; the test gives its own so it does not depend on it).
const credits_before_the_buy = 1000

/// The credits slot of the entry's 0x25E: the first of 15 u64 little-endian, the types 1
/// to 15 in order, credits first (opcode.0x25e).
fn credits_in_entry(frames frames: List(Frame)) -> Int {
  let assert [Frame(body:, ..)] =
    list.filter(frames, fn(frame) { frame.message_id == 0x025E })
    as "the entry sends one 0x25E"
  let assert Ok(state) = player_character_state.decode(body)
    as "the client's reader reads the 0x25E"
  let assert <<credits:unsigned-little-size(64), _:bytes>> = state.currencies
  credits
}

// ---- a bot plays the items, the vendor and the levels ----

/// The Item2 the bot buys, splits, moves, sells and buys back: it stacks to 50 and a
/// lot is 1 item (`vendor_purchase_test`'s rows), and the client shows 67 credits for it
/// at the multiplier 1.0 (`vendor.start_zone_prices`).
const stimpack = 14_838

const stimpack_cost = 67

/// What Supplier Ingavak pays for one: the sell base 10 at his multiplier 1.0
/// (`item_price_test`).
const stimpack_sells_for = 10

/// The Item2 the bot buys a lot of and deletes: a lot is 5 items at 13 credits each
/// (`vendor_purchase_test`: 20791 stacks to 99, buyFromVendorStackCount 5).
const bandage = 20_791

const bandage_lot_cost = 65

/// A slot of the inventory (location 1).
fn in_bags(bag_index bag_index: Int) -> item_place.ItemPlace {
  item_place.ItemPlace(location: 1, bag_index:)
}

/// The chest's slot among the worn items: bag index 0, the lowest bit of its slot flags
/// (`inventory_test`).
const chest_slot = item_place.ItemPlace(location: 0, bag_index: 0)

// Whole server: the bag, the vendor and the store run together on a real connection and a real database, which no layer below holds
pub fn a_bot_moves_splits_equips_deletes_buys_sells_buys_back_and_levels_up_and_finds_it_all_after_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- on_rows_without_paralytic_surges_recharge()
  // Supplier Ingavak (Creature2 28739) stands 3.0 from the player's edge, behind the
  // player, within the 9.0 a vendor request is answered up to (opcode.0x7ea); the Beast
  // stands 3 m ahead, where the fight of the medic's test strikes it. The player is an
  // Exile (faction 167), to whom his faction 171 is friendly (Faction2Relationship 771),
  // with 1000 credits and one experience point less than level 2 asks for
  // (XpPerLevel row 2's minXpForLevel).
  let time = driven_time.new()
  let vendors =
    vendor_support.stocking_items(
      creature_ids: [28_739],
      items: vendor_support.ingavaks_items,
    )
  let ingavak = supplier_ingavak(vendors:, ahead: False)
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        game: server.Served(
          ..settings.game,
          settings: connection_state.Settings(
            ..settings.game.settings,
            tables:,
            vendors:,
          ),
        ),
        world: server.World(
          ..settings.world,
          spawns: spawn_support.key_in(
            world_id: 1387,
            spawns: [
              ingavak,
              spawn_support.beast_without_deflect_at(
                number: 1,
                place: beast_place(x: 1.5, z: 0.5),
              ),
            ],
            respawn_ms: 1000,
          ),
        ),
      )
    })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  let assert Ok(level_two) = xp_per_level.get(tables:, id: XpPerLevelId(2))
    as "XpPerLevel has a row 2"
  let experience_before = level_two.min_xp_for_level - 1
  let assert Ok(_) =
    pog.query(
      "update character set faction_id = 167, experience = $2 where character_id = $1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(experience_before))
    |> pog.execute(pool)
    as "the character is of the faction Ingavak is friendly to, one point short of level 2"
  let assert Ok(_) =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(credits_before_the_buy))
    |> pog.execute(pool)
    as "the character holds credits"
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
      && list.length(game_client.creatures_created_in(frames:)) >= 2
    })
  assert credits_in_entry(frames: entry) == credits_before_the_buy
    as "the entry carries the credits the character holds"
  assert entry_stat(entry:, stat_id: 10) == 1
    as "the entry's 0x262 shows level 1"
  let shown = game_client.creatures_created_in(frames: entry)
  let assert Ok(vendor) =
    list.find(shown, fn(unit) { unit.creature_id == 28_739 })
    as "Supplier Ingavak is in sight"
  let assert Ok(beast) =
    list.find(shown, fn(unit) { unit.creature_id != 28_739 })
    as "the Beast is in sight"
  let assert Ok(chest) =
    list.find(item_bot.answer_in(frames: entry).added, fn(held) {
      held.item.location == chest_slot.location
      && held.item.bag_index == chest_slot.bag_index
    })
    as "the creation loadout wears a chest piece"
  let chest = chest.item
  // 1: buys 3 of the stimpack. A lot is 1 item, so 3 lots; a new stack goes to the
  // lowest empty slot (`vendor_purchase_test`), for the credits the window shows.
  let #(window, have) =
    item_bot.open_vendor(game:, have:, unit_id: vendor.unit_id)
  let assert Ok(row) =
    list.find(window.items, fn(row) { row.entry_id == stimpack })
    as "the window shows the stimpack"
  assert window.buy_multiplier == float32.to_bits(1.0)
    as "the window's multiplier is the 1.0 at which the client shows 67 for the stimpack (vendor.start_zone_prices)"
  let #(bought, have) =
    item_bot.buy(game:, have:, unique_id: row.unique_id, quantity: 3)
  assert bought.refused == [] as "the buy is allowed"
  assert list.map(bought.currencies, fn(told) { #(told.kind, told.total) })
    == [#(0, credits_before_the_buy - 3 * stimpack_cost)]
    as "opcode.0x919: kind 0 sets the total, the credits less 3 stimpacks"
  let assert [added] = bought.added as "3 lots of 1 item fill one new stack"
  let stack = added.item
  assert #(stack.item_id, stack.location, stack.bag_index, stack.stack_count)
    == #(stimpack, 1, 0, 3)
    as "vendor_purchase_test: a stack of 3 at the lowest empty slot of the inventory"
  // 2: splits 1 off into an empty slot.
  let #(split, have) =
    item_bot.split(
      game:,
      have:,
      item_guid: stack.item_guid,
      to: in_bags(bag_index: 5),
      count: 1,
    )
  assert split.refused == [] as "the split is allowed"
  assert list.map(split.count_changed, fn(changed) {
      #(changed.item_guid, changed.count)
    })
    == [#(stack.item_guid, 2)]
    as "opcode.0x17f: the stack keeps 2"
  let assert [split_off] = split.added as "the one split off is a new item"
  let single = split_off.item
  assert #(
      single.item_id,
      single.location,
      single.bag_index,
      single.stack_count,
    )
    == #(stimpack, 1, 5, 1)
    as "opcode.0x17d: the split goes to the slot the bot named, with the count it named"
  // 3: moves the one to another empty slot.
  let #(moved, have) =
    item_bot.move(
      game:,
      have:,
      from: in_bags(bag_index: 5),
      to: in_bags(bag_index: 7),
    )
  assert moved.refused == [] as "the move is allowed"
  assert list.map(moved.moved, fn(moved) {
      #(moved.item_guid, item_bot.place_of(moved.place))
    })
    == [#(single.item_guid, in_bags(bag_index: 7))]
    as "opcode.0x569: the item is at the new slot"
  // 4: sells the stack of 2, bought minutes ago and so inside its refund window: the vendor
  // pays the 67 each cost, not the 10 the row sells for, and the sale is the Buyback list's
  // first.
  let #(sold, have) =
    item_bot.sell(
      game:,
      have:,
      place: item_place.ItemPlace(
        location: stack.location,
        bag_index: stack.bag_index,
      ),
      quantity: 2,
    )
  let credits_after_the_sale =
    credits_before_the_buy - 3 * stimpack_cost + 2 * stimpack_cost
  assert sold.refused == [] as "the sale is allowed"
  assert list.map(sold.currencies, fn(told) { #(told.kind, told.total) })
    == [#(0, credits_after_the_sale)]
    as "opcode.0x919: the credits plus the 67 each of the 2 cost, since the stack is inside its refund window"
  assert list.map(sold.removed, fn(removed) {
      #(removed.item_guid, removed.reason)
    })
    == [#(stack.item_guid, 7)]
    as "opcode.0x148 with the reason 7, Vendor"
  let assert [listed] = sold.buyback_added
    as "the sale is added to the Buyback list"
  assert #(
      listed.item_id,
      listed.quantity,
      listed.amount_1,
      listed.currency_type_1,
    )
    == #(stimpack, 2, 2 * stimpack_cost, 1)
    as "opcode.0xba.price: the entry holds the item, its count, the credits paid and the currency type 1"
  // 5: buys it back for what the entry holds: the vendor_purchase rule fills a stack
  // below the stack limit first, so the held stack of 1 grows to 3.
  let #(back, have) =
    item_bot.buy_back(game:, have:, buyback_id: listed.buyback_id)
  assert back.refused == [] as "the buy back is allowed"
  assert list.map(back.currencies, fn(told) { #(told.kind, told.total) })
    == [#(0, credits_before_the_buy - 3 * stimpack_cost)]
    as "opcode.0xba.price: a buy back costs what its entry holds, so the credits are as before the sale"
  assert back.buyback_removed == [listed.buyback_id]
    as "opcode.0xbd: the entry leaves the Buyback list"
  assert back.added == [] as "the bought-back items make no new stack"
  assert list.map(back.count_changed, fn(changed) {
      #(changed.item_guid, changed.count, changed.reason)
    })
    == [#(single.item_guid, 3, 16)]
    as "opcode.0x17f with the reason 16, Buyback: the moved stack of 1 grows to 3"
  // 6: buys a lot of bandages and deletes it.
  let assert Ok(bandage_row) =
    list.find(window.items, fn(row) { row.entry_id == bandage })
    as "the window shows the bandage"
  let #(lot, have) =
    item_bot.buy(game:, have:, unique_id: bandage_row.unique_id, quantity: 1)
  assert lot.refused == [] as "the buy is allowed"
  assert list.map(lot.currencies, fn(told) { #(told.kind, told.total) })
    == [
      #(0, credits_before_the_buy - 3 * stimpack_cost - bandage_lot_cost),
    ]
    as "opcode.0x919: the credits less the 65 of a lot"
  let assert [lot_added] = lot.added as "a lot is one new stack"
  let bandages = lot_added.item
  assert #(bandages.item_id, bandages.stack_count) == #(bandage, 5)
    as "a lot of 20791 is 5 items"
  let #(deleted, have) =
    item_bot.delete(
      game:,
      have:,
      place: item_place.ItemPlace(
        location: bandages.location,
        bag_index: bandages.bag_index,
      ),
    )
  assert deleted.refused == [] as "the delete is allowed"
  assert list.map(deleted.removed, fn(removed) {
      #(removed.item_guid, removed.reason)
    })
    == [#(bandages.item_guid, 21)]
    as "opcode.0x149: the item goes with the reason 21, Delete"
  // 7 and 8: takes the chest off into an empty slot and puts it back on.
  let #(off, have) =
    item_bot.move(game:, have:, from: chest_slot, to: in_bags(bag_index: 10))
  assert off.refused == [] as "the chest comes off"
  assert list.map(off.moved, fn(moved) {
      #(moved.item_guid, item_bot.place_of(moved.place))
    })
    == [#(chest.item_guid, in_bags(bag_index: 10))]
    as "opcode.0x182: the chest is in the bag slot it was moved to"
  let #(on, have) =
    item_bot.move(game:, have:, from: in_bags(bag_index: 10), to: chest_slot)
  assert on.refused == [] as "the chest goes on"
  assert list.map(on.moved, fn(moved) {
      #(moved.item_guid, item_bot.place_of(moved.place))
    })
    == [#(chest.item_guid, chest_slot)]
    as "opcode.0x182: the chest is in the chest slot again"
  // 9: kills the Beast with the Medic's first ability, as the medic's test does.
  let own = game_client.unit_create_player_in(frames: entry)
  let own_place = game_client.placed_at(unit: own)
  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(own_place.0, own_place.2), target: #(
      1.5,
      0.5,
    )),
    clock: 100,
  )
  let #(have, _, fight) =
    press_until_dead_reading(
      time:,
      game:,
      have:,
      bag_index: 2,
      cast_ms: fight_bot.paralytic_surge_cast_ms,
      lingers_ms: fight_bot.paralytic_surge_lingers_ms,
      beast: beast.unit_id,
      cast_id: 1,
    )
  let #(fight, have) = case
    list.any(fight, fn(frame) { frame.message_id == 0x01AC })
  {
    True -> #(fight, have)
    False -> {
      let #(more, have) =
        game_client.read_until(game:, have:, found: fn(more) {
          list.any(more, fn(frame) { frame.message_id == 0x01AC })
        })
      #(list.append(fight, more), have)
    }
  }
  // The shell writes each effect with its own send, so the level's 0x938 can come in a
  // later read than the 0x1AC; the pong follows all the connection wrote before it
  // took the ping (pongs 1 and 3 are the actions' and the press loop's).
  let #(after_the_gain, have) =
    game_client.read_until_pong(game:, have:, number: 4)
  let fight = list.append(fight, after_the_gain)
  let assert [Frame(body: gain, ..)] =
    list.filter(fight, fn(frame) { frame.message_id == 0x01AC })
    as "the kill sends one 0x1AC"
  let assert Ok(gained) = experience_gained.decode(gain)
    as "the client's reader reads the 0x1AC"
  assert gained.source_kind == 2 && gained.source_unit_id == beast.unit_id
    as "opcode.0x1ac: kind 2, KillCreature, naming the Beast"
  assert gained.experience > 0 as "the kill gives experience"
  assert list.contains(
    game_client.fight_in(frames: fight),
    game_client.LevelIs(unit_id: own.unit_id, level: 2),
  )
    as "opcode.0x938: stat 10 of the player is 2, as the experience crosses level 2's minXpForLevel"
  // 10: camps and plays the same character again.
  let #(second_entry, _) =
    game_client.camp_and_play(game:, have:, character_id: character)
  assert entry_stat(entry: second_entry, stat_id: 10) == 2
    as "opcode.0x262: the entry shows level 2"
  let assert [Frame(body: state_body, ..)] =
    list.filter(second_entry, fn(frame) { frame.message_id == 0x025E })
    as "the entry sends one 0x25E"
  let assert Ok(state) = player_character_state.decode(state_body)
    as "the client's reader reads the 0x25E"
  assert state.experience == experience_before + gained.experience
    as "opcode.0x25e: the experience the character had and the kill's 0x1AC gave"
  assert credits_in_entry(frames: second_entry)
    == credits_before_the_buy - 3 * stimpack_cost - bandage_lot_cost
    as "opcode.0x25e: the credits after the buy, the sale, the buy back and the lot"
  let held =
    list.map(item_bot.answer_in(frames: second_entry).added, fn(held) {
      held.item
    })
  let in_the_bags =
    list.filter_map(held, fn(item) {
      case item.location == 1 {
        True -> Ok(#(item.bag_index, item.item_id, item.stack_count))
        False -> Error(Nil)
      }
    })
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
  assert in_the_bags == [#(in_bags(bag_index: 7).bag_index, stimpack, 3)]
    as "one stack of 3 at the moved slot: the sold stack's slot is empty and the lot is deleted"
  assert list.any(held, fn(item) {
    item.location == chest_slot.location
    && item.bag_index == chest_slot.bag_index
    && item.item_id == chest.item_id
  })
    as "the chest is worn"
  game_client.close(game:)
  login_support.stop(started)
}

// ---- a refund inside its window ----

/// The server's refund window: 2 hours, the `refund_window_ms` game number's value.
const refund_window_ms = 7_200_000

/// The window and first cost entry (kind, amount, currency type) the 0x111 of the stack in the
/// bag slot carries.
fn refund_of(
  frames frames: List(Frame),
  item_id item_id: Int,
) -> #(Int, #(Int, Int, Int)) {
  let assert Ok(held) =
    list.find(item_bot.answer_in(frames:).added, fn(held) {
      held.item.item_id == item_id && held.item.location == 1
    })
    as "a 0x111 adds the item to the bag"
  let item = held.item
  #(
    item.refund_window_ms,
    #(
      item.refund_cost_0_kind,
      item.refund_cost_0_value_a,
      item.refund_cost_0_value_b,
    ),
  )
}

// Whole server: a bought item is refunded inside its window and sold plain after it; no layer below holds the vendor's 0x111 buy, the refund entry the item record carries and the 0x919 sale together
pub fn a_bought_item_is_refunded_inside_its_window_and_sold_plain_after_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- on_rows_without_paralytic_surges_recharge()
  // Supplier Ingavak sells the stimpack, which the client shows for 67 credits at his
  // multiplier 1.0, and the first of his items the client's own check lets a player wear
  // (`item_property.is_equippable`) that this Medic of level 5 passes the equip checks for
  // (`equip_requirement.check`: race, class, faction, proficiency and level). The player is an
  // Exile, holding 100,000 credits.
  let medic =
    equip_requirement_support.engineer()
    |> equip_requirement_support.of_class(class_id: 4)
    |> equip_requirement_support.at_level(level: 5)
  let medic =
    Wearer(
      ..medic,
      faction_id: 167,
      item_proficiencies: character_state.item_proficiencies(
        tables:,
        class_id: ClassId(4),
      ),
    )
  let assert Ok(wearable) =
    list.find(vendor_support.ingavaks_items, fn(item2_id) {
      item2_id != stimpack
      && item_property.is_equippable(tables:, item2_id:) == Ok(True)
      && equip_requirement.check(
        tables:,
        item2_id: Item2Id(item2_id),
        crafted: None,
        wearer: medic,
      )
      == Ok(Wearable)
    })
    as "Ingavak sells an item this player may wear"
  let assert Ok(slot_flags) =
    item_property.equipped_slot_flags(tables:, item2_id: wearable)
    as "the wearable has a row"
  let assert Ok(wearable_slot) = item_property.equipped_slot_index(slot_flags:)
    as "the wearable has a slot"
  let time = driven_time.new()
  let vendors =
    vendor_support.stocking_items(creature_ids: [28_739], items: [
      stimpack,
      wearable,
    ])
  let ingavak = supplier_ingavak(vendors:, ahead: False)
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        game: server.Served(
          ..settings.game,
          settings: connection_state.Settings(
            ..settings.game.settings,
            tables:,
            vendors:,
          ),
        ),
        world: server.World(
          ..settings.world,
          spawns: spawn_support.key_in(
            world_id: 1387,
            spawns: [ingavak],
            respawn_ms: 1000,
          ),
        ),
      )
    })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 5,
    )
  let assert Ok(_) =
    pog.query("update character set faction_id = 167 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character is of the faction Ingavak is friendly to"
  let assert Ok(_) =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, 100000)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character holds credits"
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
      && list.length(game_client.creatures_created_in(frames:)) >= 1
    })
  let assert Ok(vendor) =
    list.find(game_client.creatures_created_in(frames: entry), fn(unit) {
      unit.creature_id == 28_739
    })
    as "Supplier Ingavak is in sight"
  let #(window, have) =
    item_bot.open_vendor(game:, have:, unit_id: vendor.unit_id)
  let assert Ok(stimpack_row) =
    list.find(window.items, fn(row) { row.entry_id == stimpack })
    as "the window shows the stimpack"
  let assert Ok(wearable_row) =
    list.find(window.items, fn(row) { row.entry_id == wearable })
    as "the window shows the wearable"
  // 1: a stimpack bought now carries the whole window and its price in credits:
  // opcode 0x111, `0x140569d30` (kind 2, an amount in the currency type named).
  let #(first, have) =
    item_bot.buy(game:, have:, unique_id: stimpack_row.unique_id, quantity: 1)
  assert first.refused == [] as "the buy is allowed"
  let assert [first_added] = first.added as "the buy makes one stack"
  assert refund_of(frames: first.frames, item_id: stimpack)
    == #(refund_window_ms, #(2, stimpack_cost, 1))
    as "the 0x111 carries the 2 h window and the 67 credits one cost"
  let first_stack = first_added.item
  // 2: an hour later the player plays again: the entry sends the hour that is left.
  driven_time.advance(time:, ms: 3_600_000)
  let #(second_entry, have) =
    game_client.camp_and_play(game:, have:, character_id: character)
  let #(left, cost) = refund_of(frames: second_entry, item_id: stimpack)
  assert left > 0 && left <= 3_600_000 && left > 3_600_000 - 60_000
    as "the entry sends the time left, about an hour, not the 2 h the stack was bought with"
  assert cost == #(2, stimpack_cost, 1)
    as "the price entry is the 67 credits one cost"
  // 3: sold inside the window, the stack pays the 67 it cost. The vendor's create may come
  // after the entry's last frame, and a click on a unit out of sight is refused.
  let vendor_in_sight = fn(frames) {
    list.any(game_client.creatures_created_in(frames:), fn(unit) {
      unit.creature_id == 28_739
    })
  }
  let have = case vendor_in_sight(second_entry) {
    True -> have
    False -> game_client.read_until(game:, have:, found: vendor_in_sight).1
  }
  let #(window, have) =
    item_bot.open_vendor(game:, have:, unit_id: vendor.unit_id)
  assert window.items != [] as "the vendor window opens again"
  let #(sold, have) =
    item_bot.sell(
      game:,
      have:,
      place: item_place.ItemPlace(
        location: first_stack.location,
        bag_index: first_stack.bag_index,
      ),
      quantity: 1,
    )
  assert sold.refused == [] as "the sale is allowed"
  assert list.map(sold.currencies, fn(told) { #(told.kind, told.total) })
    == [#(0, 100_000)]
    as "opcode.0x919: inside its window the stack pays what it cost, so the credits are as before the buy"
  // 4: a stimpack bought, then two hours and a second on, is sold at the plain price; the
  // window's end sends 0x567 with bit 3 (0x1403d8bc0).
  let #(second, have) =
    item_bot.buy(game:, have:, unique_id: stimpack_row.unique_id, quantity: 1)
  assert second.refused == [] as "the second buy is allowed"
  let assert [second_added] = second.added as "the buy makes one stack"
  let second_stack = second_added.item
  driven_time.advance(time: time, ms: refund_window_ms + 1000)
  let #(plain, have) =
    item_bot.sell(
      game:,
      have:,
      place: item_place.ItemPlace(
        location: second_stack.location,
        bag_index: second_stack.bag_index,
      ),
      quantity: 1,
    )
  assert sold_plain_flags(plain.frames, second_stack.item_guid)
    == [#(second_stack.item_guid, 8)]
    as "opcode.0x567: the window's end set bit 3 on the stack, before the sale"
  assert list.map(plain.currencies, fn(told) { #(told.kind, told.total) })
    == [#(0, 100_000 - stimpack_cost + stimpack_sells_for)]
    as "opcode.0x919: after its window the stack pays the plain 10"
  // 5: a wearable bought and worn closes its refund at once: 0x567 with bit 3, and the sale
  // after it pays the plain price, not the price it cost.
  let #(bought, have) =
    item_bot.buy(game:, have:, unique_id: wearable_row.unique_id, quantity: 1)
  assert bought.refused == [] as "the wearable is bought"
  let assert [wearable_added] = bought.added as "the buy makes one item"
  let piece = wearable_added.item
  let #(off, have) =
    item_bot.move(game:, have:, from: chest_slot, to: in_bags(bag_index: 10))
  assert off.refused == [] as "the chest comes off"
  let #(on, have) =
    item_bot.move(
      game:,
      have:,
      from: in_bags(bag_index: piece.bag_index),
      to: item_place.ItemPlace(location: 0, bag_index: wearable_slot),
    )
  assert on.refused == [] as "the wearable goes on"
  assert item_flags_support.flags_in(frames: on.frames)
    == [#(piece.item_guid, 8)]
    as "opcode.0x567: equipping the wearable sets bit 3, no refund"
  let #(back, have) =
    item_bot.move(
      game:,
      have:,
      from: item_place.ItemPlace(location: 0, bag_index: wearable_slot),
      to: in_bags(bag_index: piece.bag_index),
    )
  assert back.refused == [] as "the wearable comes off"
  let credits_before =
    100_000 - stimpack_cost + stimpack_sells_for - wearable_row.amount
  let #(piece_sold, _) =
    item_bot.sell(
      game:,
      have:,
      place: in_bags(bag_index: piece.bag_index),
      quantity: 1,
    )
  assert piece_sold.refused == [] as "the sale is allowed"
  let assert [told] = piece_sold.currencies as "the sale pays credits"
  assert told.total - credits_before != wearable_row.amount
    as "the worn item pays its plain price, not the price it cost"
  game_client.close(game:)
  login_support.stop(started)
}

/// The 0x567s of the frames that name the guid.
fn sold_plain_flags(frames: List(Frame), guid: Int) -> List(#(Int, Int)) {
  list.filter(item_flags_support.flags_in(frames:), fn(sent) { sent.0 == guid })
}
