//// What the tests of the map's rule share: the map's realm, a map with no
//// players and a character of a known look.

import genesis_prime/data/table/id.{type Creature2Id, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/public_event
import genesis_prime/map/map.{type State}
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{type Character, Character}
import genesis_prime/shared/creature/creature_kind.{type Kinds, Kind, Kinds}
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/creature_spawn.{type Spawn}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object.{type StaticObject}
import gleam/dict.{type Dict}
import gleam/option
import gleam/set
import shared/creature/spawn_support
import support/character_support
import support/character_tables

/// The open world's map the tests stand on.
const ship = MapId(world_id: 3460, instance: 0)

/// The map's realm: not 1, so a unit built with a fixed realm fails.
pub const realm_id = 7

/// How long a spawn whose creature crashed stays empty in the tests' maps: the
/// server's 60 s respawn, the default kind's.
pub const respawn_ms = 60_000

/// How long a creature no player sees keeps running in the tests' maps, and
/// how often the map looks for one: the server's 60 s and 10 s. A rule's test
/// drives the clock through the inputs' times, so it waits for neither.
pub const idle_stop_ms = 60_000

pub const sweep_ms = 10_000

/// A map of the World table's row 3460 with no players, run as `incarnation`.
pub fn empty(incarnation incarnation: Int) -> State {
  standing(incarnation:, spawns: [])
}

/// A map of the World table's row 3460 with no players that stands a creature at
/// each of the spawns, run as `incarnation`.
pub fn standing(
  incarnation incarnation: Int,
  spawns spawns: List(Spawn),
) -> State {
  standing_with(incarnation:, spawns:, kinds: default_kinds())
}

/// The server's 60 s respawn for every creature.
fn default_kinds() -> Kinds {
  Kinds(
    default: Kind(
      respawn_ms:,
      attack_spell4_id: Spell4Id(5649),
      alternate_spell4_ids: [],
      attack_interval_ms: 1500,
      guard: option.None,
      specials: [],
    ),
    no_strike: set.new(),
    by_creature: dict.new(),
  )
}

/// As `in_map`, with these static objects in its world too.
pub fn in_map_with_objects(
  map map: MapId,
  spawns spawns: List(Spawn),
  objects objects: List(StaticObject),
) -> State {
  in_map_with_walks(map:, spawns:, objects:, walks: dict.new())
}

/// As `in_map_with_objects`, with the walks of its dungeon events' walkers.
pub fn in_map_with_walks(
  map map: MapId,
  spawns spawns: List(Spawn),
  objects objects: List(StaticObject),
  walks walks: Dict(Creature2Id, spawn.Way),
) -> State {
  built(
    map:,
    incarnation: 1,
    tables: character_tables.shared(),
    world: spawn.with_walks(
      world: spawn.world_spawns(spawns:, objects:),
      walks:,
    ),
    kinds: default_kinds(),
    summons: spawn_support.summon_checks(),
    events: [],
  )
}

/// The same map with the kinds the test chooses.
pub fn standing_with(
  incarnation incarnation: Int,
  spawns spawns: List(Spawn),
  kinds kinds: Kinds,
) -> State {
  with_objects(incarnation:, spawns:, objects: [], kinds:)
}

/// The same map with these static objects in its world too.
pub fn with_objects(
  incarnation incarnation: Int,
  spawns spawns: List(Spawn),
  objects objects: List(StaticObject),
  kinds kinds: Kinds,
) -> State {
  with_summons(
    incarnation:,
    spawns:,
    objects:,
    kinds:,
    summons: spawn_support.summon_checks(),
  )
}

/// The same map on the tables the test chooses, with these spawns and public event records.
pub fn on_tables(
  tables tables: table_store.Tables,
  spawns spawns: List(Spawn),
  kinds kinds: Kinds,
  events events: List(public_event.Record),
) -> State {
  on_tables_with_objects(tables:, spawns:, objects: [], kinds:, events:)
}

/// The map of `on_tables` with these static objects too.
pub fn on_tables_with_objects(
  tables tables: table_store.Tables,
  spawns spawns: List(Spawn),
  objects objects: List(StaticObject),
  kinds kinds: Kinds,
  events events: List(public_event.Record),
) -> State {
  built(
    map: ship,
    incarnation: 1,
    tables:,
    world: spawn.world_spawns(spawns:, objects:),
    kinds:,
    summons: spawn_support.summon_checks(),
    events:,
  )
}

/// The map of `on_tables`, with no public event record, whose summons and event creatures
/// are checked with `summons`.
pub fn on_tables_with_summons(
  tables tables: table_store.Tables,
  spawns spawns: List(Spawn),
  kinds kinds: Kinds,
  summons summons: spawn.SummonChecks,
) -> State {
  built(
    map: ship,
    incarnation: 1,
    tables:,
    world: spawn.world_spawns(spawns:, objects: []),
    kinds:,
    summons:,
    events: [],
  )
}

/// The same map whose development summons are checked with `summons`.
pub fn with_summons(
  incarnation incarnation: Int,
  spawns spawns: List(Spawn),
  objects objects: List(StaticObject),
  kinds kinds: Kinds,
  summons summons: spawn.SummonChecks,
) -> State {
  built(
    map: ship,
    incarnation:,
    tables: character_tables.shared(),
    world: spawn.world_spawns(spawns:, objects:),
    kinds:,
    summons:,
    events: [],
  )
}

/// The same map as `map`, a world and an instance of it, with these spawns.
pub fn in_map(map map: MapId, spawns spawns: List(Spawn)) -> State {
  in_map_with_objects(map:, spawns:, objects: [])
}

fn built(
  map map: MapId,
  incarnation incarnation: Int,
  tables tables: table_store.Tables,
  world world: spawn.WorldSpawns,
  kinds kinds: Kinds,
  summons summons: spawn.SummonChecks,
  events events: List(public_event.Record),
) -> State {
  map.new(map.Settings(
    map:,
    incarnation:,
    realm_id:,
    tables:,
    spawns: world,
    summons:,
    kinds:,
    numbers: spawn_support.numbers,
    idle_stop_ms:,
    sweep_ms:,
    creature_sets: creature_set.none(),
    event_records: events,
  ))
}

/// A map of the World table's row 3460 with no players whose world holds these spawns (`spawn.world_spawns`,
/// `spawn.routed_world_spawns`), run as `incarnation`.
pub fn with_world(
  incarnation incarnation: Int,
  world world: spawn.WorldSpawns,
) -> State {
  map.new(
    map.Settings(
      map: MapId(world_id: 3460, instance: 0),
      incarnation:,
      realm_id:,
      tables: character_tables.shared(),
      spawns: world,
      summons: spawn_support.summon_checks(),
      kinds: Kinds(
        default: Kind(
          respawn_ms:,
          attack_spell4_id: Spell4Id(5649),
          alternate_spell4_ids: [],
          attack_interval_ms: 1500,
          guard: option.None,
          specials: [],
        ),
        no_strike: set.new(),
        by_creature: dict.new(),
      ),
      numbers: spawn_support.numbers,
      idle_stop_ms:,
      sweep_ms:,
      creature_sets: creature_set.none(),
      event_records: [],
    ),
  )
}

/// A Dominion human male whose id is `number`, with the look of
/// CharacterCustomization row 10. Its saved place is not the place a Join
/// carries, which is the place the unit is made at.
pub fn character(number number: Int) -> Character {
  Character(
    ..character_support.character(number:),
    look: character_tables.row_10_look(),
  )
}

/// The address the map of `empty(incarnation: 1)` issues as its `number`th: the one
/// every test of a creature names its players by (`unit_address.issue`).
pub fn address(number number: Int) -> UnitAddress {
  address_in(incarnation: 1, number:)
}

/// The address the map of the run `incarnation` issues as its `number`th.
pub fn address_in(
  incarnation incarnation: Int,
  number number: Int,
) -> UnitAddress {
  address_for(incarnation:, number:, rank: number)
}

/// The address the map of the run `incarnation` issues as its `number`th, to the connection
/// ranked `rank`.
pub fn address_for(
  incarnation incarnation: Int,
  number number: Int,
  rank rank: Int,
) -> UnitAddress {
  unit_address.issue(
    map: MapId(world_id: 3460, instance: 0),
    incarnation:,
    number:,
    rank:,
  )
}

/// The address of the unit the player of connection `connection` has in the map `state` now,
/// as the map issued it at the join (never built from the number); a connection with no unit
/// in the map gets an address the map never issued.
pub fn unit(state state: State, connection connection: Int) -> UnitAddress {
  case map.address_of_joiner(state:, joiner: ConnectionId(connection)) {
    Ok(address) -> address
    Error(Nil) ->
      address_for(incarnation: 1, number: 1000 + connection, rank: connection)
  }
}
