//// The exit of a built dungeon (genesis_prime/unit/player/objective): the player leaves the
//// dungeon it is in, whatever other dungeon holds the same exit creature. bezgelor's five
//// adventure files name one exit, Creature2 36869.

import character/world_entry_support
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/soldier_event
import genesis_prime/root/content/soldier_event as content_soldier_event
import genesis_prime/shared/player/zone_exit
import genesis_prime/unit/unit_settings.{UnitSettings}
import gleam/list
import gleam/option.{None, Some}
import support/dungeon_scene_support as scene
import support/owned_key
import support/quest_plan_support
import tools/owned_test

/// The exit creature that bezgelor's adventures share.
const shared_exit = 36_869

pub fn an_exit_two_dungeons_share_leaves_the_players_own_test() -> Nil {
  use <- owned_test.run(5000)
  let dungeon_of = fn(world_id, return_location_id, start_location_id) {
    dungeon.Dungeon(
      world_id:,
      entrances: [dungeon.Entrance(33_528, return_location_id, faction: None)],
      exit_creature_id: shared_exit,
      start_location_id:,
      entry: dungeon.WalkedInto(None),
      fall_height: None,
      finder_map_id: None,
      landings: [],
    )
  }
  let key = owned_key.new_fixture_key()
  store.put_content(
    key:,
    table: dungeon.content_table,
    id: 0,
    value: dungeon.indexed(pads: [], records: [
      dungeon_of(1336, 24_997, 40_297),
      dungeon_of(382, 12_676, 17_697),
    ]),
  )
  zone_exit.put(key:, exits: zone_exit.none())
  content_soldier_event.put(key:, events: soldier_event.indexed(events: []))
  let settings = world_entry_support.unit_settings()
  let settings =
    UnitSettings(
      ..settings,
      tables: store.with_content(tables: settings.tables, key:),
    )
  // #(where the player stands, the return row of that dungeon)
  [#(40_297, 24_997), #(17_697, 12_676)]
  |> list.each(fn(row) {
    let #(inside, outside) = row
    let unit =
      scene.unit_at(
        place: quest_plan_support.place_of(location_id: inside),
        dead: False,
      )
    let #(leaving, _) =
      scene.used_object_over(
        unit:,
        unit_settings: settings,
        creature_id: shared_exit,
      )
    assert leaving.departing
      == Some(quest_plan_support.place_of(location_id: outside))
      as "the player leaves for the return place of the dungeon it is in"
  })
}
