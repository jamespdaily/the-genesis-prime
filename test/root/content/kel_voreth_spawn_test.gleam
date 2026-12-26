//// The spawn rows of the Ruins of Kel Voreth (world 1336), which migrations 0102
//// (`priv/migrations/0102_kel_voreth_spawns.sql`) and 0107 (its doors) insert, as the
//// content load starts them. Expected values come from these places.
//// - WorldLocation2 25145, 25324 and 25325: the anchors of Grond (Creature2 32534),
////   Drokk (32536) and Trogun (32531). That each boss stands on its anchor is a
////   guess.
//// - Creature2 `minLevel` and `maxLevel` of the three bosses: 25.
//// - The migration's header: the source of each row.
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

/// A migrated database of the test's own and the world's spawns as the load
/// puts them.
fn loaded_kel_voreth() -> #(String, spawn.WorldSpawns) {
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "the content loads over a migrated database"
  #(database, content_spawn.world(key:, world_id: kel_voreth))
}

pub fn every_kel_voreth_spawn_starts_and_none_is_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(database, world) = loaded_kel_voreth()
  let stored =
    content_support.psql(
      database:,
      sql: "select string_agg(id::text, ',' order by id) from spawn where world_id = 1336",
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
  assert stored != "" as "the migrated database holds spawns of the world"
  assert started == stored
    as "each stored row of the world starts, as a creature or as a static object"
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

pub fn each_kel_voreth_boss_has_one_spawn_on_its_anchor_at_its_level_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, world) = loaded_kel_voreth()
  let tables = character_tables.content_tables()
  list.each([#(32_534, 25_145), #(32_536, 25_324), #(32_531, 25_325)], fn(boss) {
    let #(creature, location) = boss
    let assert Ok(anchor) =
      world_location2.get(tables:, id: WorldLocation2Id(location))
      as "the anchor has a WorldLocation2 row"
    let assert [spawned] = spawns_of(world:, creature:)
      as "the boss has one spawn"
    assert near(start_place.x(spawned.place), anchor.position0)
      && near(start_place.y(spawned.place), anchor.position1)
      && near(start_place.z(spawned.place), anchor.position2)
      as "the boss stands on its anchor"
    assert spawned.level == 25 as "the boss has its creature's level"
    assert spawned.health_source == creature_spawn.ClientDefault
      && spawned.health > 0
      as "no health is recorded, so the boss has the formula's health"
  })
}

pub fn darkwitch_gurka_stands_in_kel_voreth_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, world) = loaded_kel_voreth()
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

pub fn the_kel_voreth_rows_name_their_source_and_hold_a_height_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let creatures_of = fn(source) {
    content_support.psql(
      database:,
      sql: "select string_agg(distinct creature_id::text, ',') from spawn where world_id = 1336 and source = '"
        <> source
        <> "'",
    )
  }
  let rows_where = fn(condition) {
    content_support.count(
      database:,
      sql: "select count(*) from spawn where world_id = 1336 and " <> condition,
    )
  }
  assert creatures_of("client")
    == "32531,32534,32536,32778,32779,33049,34155,54221"
    as "the four bosses, placed from the client's anchors, and the four doors, placed from the client's props"
  assert creatures_of("server_choice") == "37119,37121,37123,37125,37127"
    as "the server chose the places of the Blood Pit slaves"
  assert rows_where("source = 'retail_record'") > 0
    && rows_where("source not in ('client', 'server_choice', 'retail_record')")
    == 0
    as "every other row is a retail record"
  assert rows_where("facing_guess <> (source = 'retail_record')") == 0
    as "the facing of each retail record is marked as a guess"
  assert rows_where(
      "creature_id = 40771 and entity_type = 14 and source = 'retail_record'",
    )
    == 1
    as "the exit portal is one static object of unit type 14, at a retail tester's place"
  assert rows_where("y = 0") == 0 as "no row is left without a height"
}
