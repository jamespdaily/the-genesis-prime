//// The Coldburrow Xenobreeder's spawn row and drop list, hand-written in a migration
//// (`priv/migrations/0072_coldburrow_xenobreeder.sql`), and what they give: a creature that
//// stands, fights and drops the item that starts quest 3783. Expected values come from these places.
//// - The client's Creature2 row 36884: faction 463, display group 27243 (its one entry, 24669,
////   holds Creature2DisplayInfo 24656), flags 16384 (bit 0 clear: a player can target it), levels
////   5 to 6. Faction2Relationship row 1055 is faction 463 toward 165 at level 0 (Hostile), and 165
////   is a parent of both player factions, 166 (Dominion) and 167 (Exile).
//// - Jabbithole's page `coldburrow-xenobreeder-1` (zone 1, Northern Wilds, captured
////   20170902201614): 43 sightings, whose medians are x 5056 and z -5786. Its page of zone 219
////   (Coldburrow Cavern, captured 20170902184519) holds three Drops tables, of "Drop 5" (the
////   newest), "Drop 4" and "launch"; the list is the first, over 126 kills: Xenobreeder's Head 6954 x83 (65.87%), Canvas Cloth 14516 x23, Small Skeech Fetish
////   8195 x12, Cache of Corroded Coins 50806 x4, and Warrior's Dynafiber Trompers 50848,
////   Esper's Magnite Technopants 50882, Stalker's Exanweave Uniform 50867 and Herald's Ultrathread
////   Shield 51172, once each.
//// - The picks the page does not give, which the migration's comment marks: area 597 (the area
////   of the nearest of the world database's rows of the creatures that name `[NW-CBC]`, 66
////   units from the point), rotation 0, and the height -713.39, bezgelor's y for the creature
////   (bezgelor marks it as its own guess). The ground read at the place, -393.074, is the hill
////   over the cavern: the terrain files hold no cave floor, and the world database's six
////   nearest rows of area 597 (66 to 95 units away) stand at y -706 to -719.
//// - `creature_drop.pick`'s own text: the first 32-bit word falls at the point
////   `word x total_weight / 2^32` of the weights laid end to end in item-id order, so with the
////   weights 83, 12, 23, 4, 1, 1, 1, 1 for the items 6954, 8195, 14516, 50806, 50848, 50867,
////   50882, 51172 the Head holds points 0 to 82 and item 8195 points 83 to 94.

import data/world/terrain_support
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_display_group_entry
import genesis_prime/data/table/id.{Creature2Id, Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/world/start_place
import genesis_prime/data/world/terrain
import genesis_prime/root/content/creature_drop as content_creature_drop
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/creature_combat.{Attackable, Hostile}
import genesis_prime/shared/creature/creature_drop.{Drop, DropList}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import support/character_tables
import support/client_tables
import support/content_support
import support/database_support
import support/world_content_support
import tools/owned_test
import unitest

const xenobreeder = 36_884

const head = 6954

/// The list's one deprecated item, which the loaded list leaves out.
const canvas_cloth = 14_516

/// The address of the zone-1 page, where the position comes from.
const position_page = "http://www.jabbithole.com/npcs/coldburrow-xenobreeder-1"

/// The address of the zone-219 page, where the drops come from.
const drops_page = "http://www.jabbithole.com/npcs/coldburrow-xenobreeder-219"

/// The list's items and the drops of each, in item-id order.
const items = [
  #(6954, 83),
  #(8195, 12),
  #(14_516, 23),
  #(50_806, 4),
  #(50_848, 1),
  #(50_867, 1),
  #(50_882, 1),
  #(51_172, 1),
]

pub fn the_migrated_database_holds_one_xenobreeder_row_at_its_retail_spot_marked_retail_record_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  assert content_support.psql(
      database:,
      sql: "select concat_ws(' ', world_id, area_id, x, z, entity_type, faction_id, base_faction_id, display_info_id, outfit_info_id, source, coalesce(source_row::text, 'none'), coalesce(import_id::text, 'none'), coalesce(retired_by_import::text, 'none'), coalesce(page_url, 'none'), captured, facing_guess, coalesce(location_guess_of::text, 'none'), rotation_x, rotation_y, rotation_z, active_prop_id, world_socket_id) from spawn where creature_id = 36884",
    )
    == "426 597 5056 -5786 0 463 463 24656 0 retail_record none none none "
    <> position_page
    <> " 20170902201614 t none 0 0 0 0 0"
    as "one row of the creature: world 426, area 597 (a server pick), the page's medians, unit type 0, faction 463 twice, display 24656, outfit 0, a retail_record with no world-database row and no run, the zone-1 page and its capture, a guessed facing (0), no location guess, and no prop or socket"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn_stat where spawn_id in (select id from spawn where creature_id = 36884)",
    )
    == 0
    as "no stat row: its level and health come from the creature's Creature2 row"
}

/// How far from the row, in units, the world database's rows count as its neighbours in the height
/// test. A guess of this test: the nearest six rows of area 597 stand 66 to 95 units away.
const neighbourhood_units = 150.0

/// How far, in units, the stored height may lie from the median height of its neighbours. A guess
/// of this test: the six nearest rows stand within 12 of -713.39 (y -706 to -719).
const neighbour_tolerance = 15.0

pub fn the_xenobreeders_height_is_the_retail_guess_and_near_its_cavern_neighbours_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  let database = database_support.new_database(on: database_support.shared())
  let assert [row] =
    list.filter(content_support.stored_spawns(database:), fn(row) {
      row.creature_id == xenobreeder
    })
    as "the migrated database holds one row of the Xenobreeder"
  assert float.loosely_equals(row.y, -713.39, tolerating: 0.001)
    as "the stored height is bezgelor's y for the creature, which bezgelor marks as its own guess"
  // The world database's own rows of the row's world and area near its place; the content
  // database of the world data holds them as the world database records them.
  let neighbours =
    content_support.psql(
      database: world_content_support.world_content().database,
      sql: "select to_char(y, 'FM999999990.0000') from spawn where source = 'world_database' and world_id = "
        <> int.to_string(row.world_id)
        <> " and area_id = "
        <> int.to_string(row.area_id)
        <> " and (x - ("
        <> float.to_string(row.x)
        <> "))^2 + (z - ("
        <> float.to_string(row.z)
        <> "))^2 <= "
        <> float.to_string(neighbourhood_units *. neighbourhood_units)
        <> " order by y",
    )
    |> string.split("\n")
    |> list.map(fn(text) {
      let assert Ok(height) = float.parse(text) as "a neighbour's height reads"
      height
    })
  assert list.length(neighbours) >= 3
    as "at least the three nearest world-database rows of the area stand within the neighbourhood"
  assert float.absolute_value(row.y -. median(of: neighbours))
    <=. neighbour_tolerance
    as "the stored height is within the tolerance of the median height of its neighbours in the cavern"
  // The ground read at the place is the hill over the cavern, far above the row: the stored
  // height is kept (`spawn_ground` keeps a stored creature that is more than 2 off the ground).
  let assert Ok(grounds) =
    content_terrain.grounds(
      tables: client_tables.with_content_tables(),
      rows: [row],
      read: content_terrain.folder_reader(terrain_support.real_folder()),
    )
    as "the row has its ground file"
  let assert Ok(ground) = dict.get(grounds, row.world_id)
    as "the row's world has a ground"
  let assert Ok(read) = terrain.height_at(ground:, x: row.x, z: row.z)
    as "the ground has a height at the row's place"
  assert float.to_precision(read, 3) == -393.074
    as "the ground read at the place is -393.074, the hill over the cavern"
  assert read >. row.y +. 2.0
    as "it lies more than 2 above the row's height, so the server keeps the row's height"
}

/// The median of heights in ascending order: the middle one, or the mean of the two middle ones.
fn median(of heights: List(Float)) -> Float {
  let count = list.length(heights)
  let assert Ok(upper) = list.first(list.drop(heights, count / 2))
    as "a median needs a height"
  case count % 2 {
    1 -> upper
    _ -> {
      let assert Ok(lower) = list.first(list.drop(heights, count / 2 - 1))
        as "an even count has a lower middle"
      { lower +. upper } /. 2.0
    }
  }
}

pub fn the_migrated_database_holds_the_xenobreeders_drop_list_of_the_drop_5_page_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  assert content_support.psql(
      database:,
      sql: "select concat_ws(' ', kills, version, captured, page_url, source, rank_guess, coalesce(import_id::text, 'none'), coalesce(retired_by_import::text, 'none')) from creature_drop_list where creature_id = 36884",
    )
    == "126 Drop 5 20170902184519 "
    <> drops_page
    <> " server_choice f none none"
    as "one list, active and with no run: 126 kills of the Drop 5 table, captured with the zone-219 page, of source server_choice and no rank guess"
  assert content_support.psql(
      database:,
      sql: "select string_agg(item2_id || ' ' || drops || ' ' || kills || ' ' || source, ', ' order by item2_id) from creature_drop where list_id = (select id from creature_drop_list where creature_id = 36884)",
    )
    == "6954 83 126 server_choice, 8195 12 126 server_choice, 14516 23 126 server_choice, 50806 4 126 server_choice, 50848 1 126 server_choice, 50867 1 126 server_choice, 50882 1 126 server_choice, 51172 1 126 server_choice"
    as "eight rows of the list's source and kills: the Head 83, Canvas Cloth 23, Small Skeech Fetish 12, Cache of Corroded Coins 4 and four items once each"
  use <- unitest.guard(client_tables.present())
  list.each(items, fn(item) {
    assert result.is_ok(item2.get(
      tables: client_tables.shared(),
      id: Item2Id(item.0),
    ))
      as "each item is a row of the client's Item2 table"
  })
}

pub fn a_xenobreeder_row_starts_hostile_to_both_factions_with_its_drop_list_loaded_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a migrated database loads"
  let creature = Creature2Id(xenobreeder)
  let assert [spawn] =
    dict.values(content_spawn.world(key:, world_id: 426).by_id)
    |> list.filter(fn(spawn) { spawn.creature_id == creature })
    as "the world holds one spawn of the Xenobreeder"
  assert start_place.world_id(spawn.place) == 426 as "it starts in world 426"
  assert spawn.faction_id == 463 && spawn.base_faction_id == 463
    as "with the faction of its Creature2 row"
  assert spawn.combat.hostile_to == Hostile(exile: True, dominion: True)
    as "it is Hostile to both player factions (Faction2Relationship 1055: 463 to 165 at level 0)"
  assert spawn.combat.attackable == Attackable(exile: True, dominion: True)
    as "and both can attack it (flags 16384, bit 0 clear)"
  assert spawn.combat.fights as "it fights a player that comes near"
  assert spawn.health > 0 as "it stands with health"
  assert spawn.level == 5 || spawn.level == 6
    as "at a level its Creature2 row holds (levels 5 to 6)"
  let tables = character_tables.content_tables()
  let assert Ok(row) = creature2.get(tables:, id: creature)
    as "its Creature2 row is in the fixture"
  assert row.creature2_display_group_id == 27_243 && row.faction_id == 463
    as "which names display group 27243 and faction 463"
  assert spawn.display_info_id == 24_656
    as "its display is the one entry of the group"
  assert list.filter_map(creature2_display_group_entry.all(tables), fn(entry) {
      case entry.creature2_display_group_id == 27_243 {
        True -> Ok(entry.creature2_display_info_id)
        False -> Error(Nil)
      }
    })
    == [24_656]
    as "group 27243 holds Creature2DisplayInfo 24656 alone"
  assert creature_drop.get(
      lists: content_creature_drop.lists(key:),
      creature_id: xenobreeder,
    )
    == Ok(DropList(
      creature_id: xenobreeder,
      observed_kills: 126,
      drops: list.filter(items, fn(item) { item.0 != canvas_cloth })
        |> list.map(fn(item) { Drop(item2_id: item.0, weight: item.1) }),
      total_weight: 103,
      rank_guess: False,
    ))
    as "its loaded list holds the 7 items in item order but Canvas Cloth, a deprecated item (Item2 flags 0x4000) no drop gives, whose 23 leaves the total at 103, over the 126 kills"
}

pub fn the_pick_over_the_xenobreeders_list_gives_the_head_up_to_word_3460993063_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a migrated database loads"
  let assert Ok(weights) =
    creature_drop.get(
      lists: content_creature_drop.lists(key:),
      creature_id: xenobreeder,
    )
    as "the Xenobreeder has a list"
  let pick = fn(word) {
    creature_drop.pick(list: weights, entropy: <<word:size(32)>>)
  }
  assert pick(0) == head as "word 0 falls at point 0: the Head"
  assert pick(3_460_993_063) == head
    as "word 3460993063 falls at point 82, the Head's last (3460993063 x 103 / 2^32 = 82.99999998, whole part 82; Canvas Cloth, deprecated, is not in the list)"
  assert pick(3_460_993_064) == 8195
    as "word 3460993064 falls at point 83, the first of Small Skeech Fetish"
  assert pick(4_294_967_295) == 51_172
    as "the last word falls at point 102, the last item"
}
