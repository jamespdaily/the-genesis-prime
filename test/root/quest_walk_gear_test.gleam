//// A walked quest's player dressed with `quest_walk_support.wear` enters with what its items
//// give: the health of its level with the gear's added (`gear.max_health`) and the gear's
//// armor (property 42), over the Novice set the character starts with.

import bots/game_client
import bots/quest_walk/gear.{Worn}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/gear as item_gear
import gleam/int
import gleam/list
import gleam/option.{None}
import pog
import support/driven_time
import support/fixture_tables
import support/game_wire_support
import support/login_support
import support/novice_tables
import support/quest_walk_support
import tools/owned_test

/// A helm, a chest and a weapon of the fixture's Item2 rows that need level 50 and no class,
/// race or faction.
const worn = [
  Worn(bag_index: 0, item2_id: 447),
  Worn(bag_index: 5, item2_id: 1700),
  Worn(bag_index: 16, item2_id: 5312),
]

/// The items the character holds equipped: the Novice set of a Warrior of faction 166, with
/// `worn` put over it.
fn equipped() -> List(store.HeldItem) {
  let assert Ok(set) = novice_tables.set_of(class_id: 1, faction_id: 166)
    as "the Warrior of faction 166 has a Novice set"
  let kept =
    novice_tables.equipped_of(set:)
    |> list.filter(fn(novice) {
      !list.any(worn, fn(worn) { worn.bag_index == novice.1 })
    })
  list.append(
    kept,
    list.map(worn, fn(worn) { #(worn.item2_id, worn.bag_index) }),
  )
  |> list.map(fn(item) {
    store.HeldItem(
      item_guid: item.0,
      item2_id: Item2Id(item.0),
      location: 0,
      bag_index: item.1,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    )
  })
}

// Whole server: the health and armor of the entry are read from the items the store holds, by the connection that loads the character from a real database
pub fn a_geared_bot_enters_with_the_health_and_armor_its_items_give_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) { settings })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character_id) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Gea Red",
      class_id: 1,
      level: 50,
    )
  quest_walk_support.wear(pool:, character_id:, worn:)
  game_wire_support.send_play(game:, character_id:)
  let #(entry, _) = game_client.read_entry_kept(game:, have: <<>>)
  let tables = fixture_tables.shared()
  let gear = item_gear.of_items(tables:, items: equipped(), level: 50)
  let assert Ok(most) = item_gear.max_health(tables:, gear:, level: 50)
    as "level 50 has a CreatureLevel row"
  let player = game_client.unit_create_player_in(frames: entry)
  assert game_wire_support.health_in(frames: entry) == most
    as "the player enters with the full health its gear gives"
  let assert Ok(maximum) = game_client.property_of(unit: player, property_id: 7)
    as "the player has a maximum health"
  assert maximum == int.to_float(most) as "and that is its maximum"
  assert game_client.property_of(unit: player, property_id: 42)
    == Ok(gear.properties.armor)
    as "the player's armor is the gear's"
  login_support.stop(started)
}
