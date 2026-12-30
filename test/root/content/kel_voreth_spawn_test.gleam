//// The spawn rows of the built dungeons, as the content load starts them: Kel Voreth's
//// (World 1336, migrations 0102, 0107 and 0115), Stormtalon's Lair's (382), the Sanctuary
//// of the Swordmaiden's (1271, both of migrations 0126 and 0127), Skullcano's (1263,
//// migration 0129) and Infestation's (1232, migrations 0138 and 0139). Expected values come
//// from these places.
//// - The WorldLocation2 rows of the goals' anchors, where the bosses stand: Kel Voreth's
////   25145, 25324 and 25325; the Lair's 12733, 12734, 12736 and 17903 (its optional boss);
////   the Sanctuary's 22123 to 22126, 22128 (Selene), 22129, 22130, 22135 and 32024 (its
////   optional bosses); Skullcano's 18091, 18092, 18093, and 18090 and 19718 (its optional
////   bosses); Infestation's 49446. That each boss stands on its anchor is a guess.
//// - Each boss's height: the client's own floor at the anchor's x and z (the ground,
////   structure and prop files; scripts/data/dungeon_scan.py `floors`). Kel Voreth's three
////   keep their anchor's height. Selene stands on the temple's floor, 8.0 above her anchor.
//// - Creature2 `minLevel` and `maxLevel` of the bosses: 20 in the Lair, 25 in Kel Voreth,
////   40 in the Sanctuary, 35 in Skullcano, 21 in Infestation.
//// - The migrations' headers: the source of each row.
//// - PublicEventObjective 453 of Kel Voreth's event (PublicEvent 161): its WorldLocation2
////   25403, and its TargetGroup 3850, which names Darkwitch Gurka (Creature2 33049), whom
////   migration 0115 stands there. That the boss stands at the anchor's x and z is a guess.
//// - The client's ground at that x and z is at -862.46, 3.75 below the anchor's own height,
////   -858.71 (the ground files of world 1336); she stands on the ground.

import genesis_prime/data/table/id.{
  Creature2Id, PublicEventObjectiveId, TargetGroupId, WorldLocation2Id,
}
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/table/target_group
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/spawn
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/string
import support/character_tables
import support/content_support
import support/database_support
import tools/owned_test

const kel_voreth = 1336

const stormtalons_lair = 382

const swordmaiden = 1271

const skullcano = 1263

const infestation = 1232

/// A migrated database of the test's own, and each world's spawns as the load puts them.
fn loaded() -> #(String, fn(Int) -> spawn.WorldSpawns) {
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "the content loads over a migrated database"
  #(database, fn(world_id) { content_spawn.world(key:, world_id:) })
}

pub fn every_dungeon_spawn_starts_and_none_is_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(database, world_of) = loaded()
  list.each(
    [kel_voreth, stormtalons_lair, swordmaiden, skullcano, infestation],
    fn(world_id) {
      let world = world_of(world_id)
      let stored =
        content_support.psql(
          database:,
          sql: "select string_agg(id::text, ',' order by id) from spawn where world_id = "
            <> int.to_string(world_id),
        )
      let started =
        list.append(dict.keys(world.by_id), dict.keys(world.objects))
        |> list.map(fn(id) {
          let SpawnId(number) = id
          number
        })
        |> list.sort(int.compare)
        |> list.map(int.to_string)
        |> string.join(",")
      assert stored != "" as int.to_string(world_id)
      assert started == stored
        as "each stored row of the world starts, as a creature or as a static object"
    },
  )
}

fn spawns_of(
  world world: spawn.WorldSpawns,
  creature creature: Int,
) -> List(creature_spawn.Spawn) {
  dict.values(world.by_id)
  |> list.filter(fn(one) { one.creature_id == Creature2Id(creature) })
}

/// Whether two coordinates are within 0.01 of each other.
fn near(a: Float, b: Float) -> Bool {
  float.loosely_equals(a, b, tolerating: 0.01)
}

pub fn each_dungeon_boss_has_one_spawn_on_its_anchor_at_its_level_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, world_of) = loaded()
  let tables = character_tables.content_tables()
  // Each boss: its world, creature, anchor, height and level.
  list.each(
    [
      #(kel_voreth, 32_534, 25_145, -899.36, 25),
      #(kel_voreth, 32_536, 25_324, -882.84, 25),
      #(kel_voreth, 32_531, 25_325, -736.46, 25),
      #(stormtalons_lair, 17_160, 12_733, -10.66, 20),
      #(stormtalons_lair, 17_166, 12_734, -48.69, 20),
      #(stormtalons_lair, 17_163, 12_736, -11.57, 20),
      #(stormtalons_lair, 24_474, 17_903, -31.17, 20),
      #(swordmaiden, 28_600, 22_123, -800.22, 40),
      #(swordmaiden, 28_721, 22_124, -773.21, 40),
      #(swordmaiden, 28_727, 22_125, -728.58, 40),
      #(swordmaiden, 28_733, 22_126, -758.07, 40),
      #(swordmaiden, 28_735, 22_128, -785.88, 40),
      #(swordmaiden, 28_985, 22_129, -776.34, 40),
      #(swordmaiden, 28_992, 22_130, -793.42, 40),
      #(swordmaiden, 28_995, 22_135, -807.4, 40),
      #(swordmaiden, 41_219, 32_024, -809.46, 40),
      #(skullcano, 24_475, 18_091, -922.25, 35),
      #(skullcano, 24_486, 18_092, -877.17, 35),
      #(skullcano, 24_489, 18_093, -692.7, 35),
      #(skullcano, 24_493, 18_090, -978.86, 35),
      #(skullcano, 24_490, 19_718, -692.03, 35),
      #(infestation, 26_833, 49_446, -499.99, 21),
    ],
    fn(boss) {
      let #(world_id, creature, location, height, level) = boss
      let why = "Creature2 " <> int.to_string(creature)
      let assert Ok(anchor) =
        world_location2.get(tables:, id: WorldLocation2Id(location))
        as why
      let assert [spawned] = spawns_of(world: world_of(world_id), creature:)
        as why
      assert near(start_place.x(spawned.place), anchor.position0)
        && near(start_place.z(spawned.place), anchor.position2)
        as why
      assert near(start_place.y(spawned.place), height) as why
      assert spawned.level == level as why
      assert spawned.health_source == creature_spawn.ClientDefault
        && spawned.health > 0
        as why
    },
  )
}

pub fn darkwitch_gurka_stands_in_kel_voreth_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, world_of) = loaded()
  let world = world_of(kel_voreth)
  let tables = character_tables.content_tables()
  let assert Ok(objective) =
    public_event_objective.get(tables:, id: PublicEventObjectiveId(453))
    as "the optional boss's objective"
  let assert Ok(group) =
    target_group.get(tables:, id: TargetGroupId(objective.object_id))
    as "its target group"
  assert objective.world_location2_id == 25_403 && group.data0 == 33_049
    as "the objective names Gurka at WorldLocation2 25403"
  let assert Ok(anchor) =
    world_location2.get(tables:, id: WorldLocation2Id(25_403))
    as "the anchor has a WorldLocation2 row"
  let assert [spawned] = spawns_of(world:, creature: 33_049)
    as "Gurka has one spawn"
  assert near(start_place.x(spawned.place), anchor.position0)
    && near(start_place.y(spawned.place), -862.46)
    && near(start_place.z(spawned.place), anchor.position2)
    && spawned.level == 25
    as "she stands on the ground under the anchor at her creature's level"
}

pub fn the_dungeon_rows_name_their_source_and_hold_a_height_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  // Each world: the creatures placed from the client's anchors, props and places, those
  // placed by the server's own choice, and those at places another server calls guesses.
  list.each(
    [
      // The four bosses, from the client's anchors, and the four doors, from its props; the
      // Blood Pit's slaves are the server's choice.
      #(
        kel_voreth,
        "32531,32534,32536,32778,32779,33049,34155,54221",
        "37119,37121,37123,37125,37127",
        "",
      ),
      // Four bosses, four doors and the exit.
      #(
        stormtalons_lair,
        "17160,17163,17166,24474,35180,36078,36079,40735,40770",
        "",
        "",
      ),
      // Nine bosses, three kinds of door, the exit and the Demon and the Ravager of the
      // optional goals; the three teleport pads are the server's choice; the Guardian and two
      // totems of those goals are guesses.
      #(
        swordmaiden,
        "28600,28721,28727,28733,28735,28985,28992,28995,29198,29254,29894,39856,41148,41219,44332",
        "42801,42803,42804",
        "28774,43173",
      ),
      // Five bosses, three doors, the exit, and the treasures and missile panels of the
      // optional goals; the lift's console is the server's choice.
      #(
        skullcano,
        "24475,24486,24489,24490,24493,24675,25230,32942,32943,40772,44332",
        "25368",
        "",
      ),
      // The vents, breaches, supplies, panel, boss, exit and three doors.
      #(infestation, "22489,22493,22494,22662,22806,26833,36844", "", ""),
    ],
    fn(row) {
      let #(world_id, client, chosen, guessed) = row
      let world = "world_id = " <> int.to_string(world_id)
      let creatures_of = fn(source) {
        content_support.psql(
          database:,
          sql: "select string_agg(distinct creature_id::text, ',') from spawn where "
            <> world
            <> " and source = '"
            <> source
            <> "'",
        )
      }
      let rows_where = fn(condition) {
        content_support.count(
          database:,
          sql: "select count(*) from spawn where "
            <> world
            <> " and "
            <> condition,
        )
      }
      assert creatures_of("client") == client
      assert creatures_of("server_choice") == chosen
      assert creatures_of("bezgelor_guess") == guessed
      assert rows_where("source = 'retail_record'") > 0
        && rows_where(
          "source not in ('client', 'server_choice', 'bezgelor_guess', 'retail_record')",
        )
        == 0
        as "every other row is a retail record"
      assert rows_where("facing_guess <> (source = 'retail_record')") == 0
        as "the facing of each retail record is marked as a guess"
      assert rows_where("y = 0") == 0 as "no row is left without a height"
    },
  )
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where world_id = 1336 and creature_id = 40771 and entity_type = 14 and source = 'retail_record'",
    )
    == 1
    as "Kel Voreth's exit portal is one static object of unit type 14, at a retail tester's place"
}
