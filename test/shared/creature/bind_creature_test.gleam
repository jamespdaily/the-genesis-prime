//// The Transmat Terminals, the Creature2 rows with a bind point
//// (`genesis_prime/shared/creature/bind_creature`), and how the server spawns them. Expected values
//// come from these places.
//// - The client's Creature2 and BindPoint tables: 55 Creature2 rows have `bindPointId`
////   not 0 (all creation type 18, so unit type 19), each naming a different one of the
////   62 BindPoint rows. The client's interaction code finds the row when it decides
////   the offer (`interaction.kind_4.offer`: no BindPoint row, no offer).
//// - The client draws a creature only from a spawned row, so a terminal with no spawn row
////   can never be clicked (`0x140479560.c:365`).
//// - The world database (`spawn.tsv`, marked source: spawn data): 44 rows of entity type
////   19, one for each of 44 of the 55 terminals, and none for the other 11. The three
////   planted rows below are rows of it, field for field: spawn 40 (Creature2 10483, world 51,
////   area 21), spawn 25841 (26294, world 51, area 227) and spawn 59807 (10817, world 22,
////   area 484), each with display 22371, outfit 0 and faction 219. Creature2 22411 has no row.
//// The whole database's counts (44 and 11) are held in `world_data_counts_test`, which needs it.

import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/shared/creature/bind_creature.{Terminal}
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/creature/static_object
import gleam/dict
import gleam/int
import gleam/list
import gleam/set
import shared/combat/rating_support
import shared/creature/spawn_support
import support/character_tables
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test
import unitest

/// A row of the world database's entity type 19, as `spawn.tsv` holds it.
fn terminal_row(
  number number: Int,
  creature creature_id: Int,
  world world_id: Int,
  area area_id: Int,
  at at: #(Float, Float, Float),
  facing facing: #(Float, Float, Float),
  prop world_object_id: Int,
) -> Row {
  spawn.Row(
    ..spawn_support.beast_row(number:),
    entity_type: 19,
    creature_id:,
    world_id:,
    area_id:,
    x: at.0,
    y: at.1,
    z: at.2,
    rotation_x: facing.0,
    rotation_y: facing.1,
    rotation_z: facing.2,
    display_info_id: 22_371,
    outfit_info_id: 0,
    faction_id: 219,
    base_faction_id: 219,
    world_object_id:,
  )
}

/// The three spawn rows of the terminals the fixture holds that have a spawn.
fn terminal_rows() -> List(Row) {
  [
    terminal_row(
      number: 40,
      creature: 10_483,
      world: 51,
      area: 21,
      at: #(4136.58, -1058.25, -4088.81),
      facing: #(2.908661, 0.03703955, -0.1524573),
      prop: 10_378,
    ),
    terminal_row(
      number: 25_841,
      creature: 26_294,
      world: 51,
      area: 227,
      at: #(3447.618, -943.3118, -398.8342),
      facing: #(-1.367446, -0.1770789, 0.1669305),
      prop: 1_138_724,
    ),
    terminal_row(
      number: 59_807,
      creature: 10_817,
      world: 22,
      area: 484,
      at: #(-5598.124, -983.4636, -782.9216),
      facing: #(-2.876639, 0.0, 0.0),
      prop: 218_446,
    ),
  ]
}

fn place_of(
  world world_id: Int,
  area world_zone_id: Int,
  at at: #(Float, Float, Float),
  facing facing: #(Float, Float, Float),
) -> start_place.Place {
  let assert Ok(place) =
    start_place.place(
      world_id:,
      world_zone_id:,
      x: at.0,
      y: at.1,
      z: at.2,
      facing: start_place.Facing(yaw: facing.0, pitch: facing.1, roll: facing.2),
    )
    as "the planted place is in a world"
  place
}

pub fn every_bind_creature_names_a_bind_point_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(_) = fixture_tables.load(rows: fixture_tables.rows())
    as "the fixture's rows load"
  // A terminal whose bind point has no row would be offered no click by the client
  // (`interaction.kind_4.offer`), so the load fails instead of the click.
  let assert Ok(rows) =
    fixture_tables.change(
      rows: fixture_tables.rows(),
      table: "Creature2",
      id: 10_483,
      with: [#("bindPointId", Integer(1000))],
    )
    as "the fixture holds Creature2 10483"
  assert fixture_tables.load(rows:)
    == Error(store.RowMissing(
      from_table: "Creature2",
      column: "bindPointId",
      to_table: "BindPoint",
      id: 1000,
    ))
    as "a Creature2 row naming BindPoint 1000, which has no row, fails the load"
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  assert list.length(bind_creature.terminals(tables:)) == 55
    as "the client's Creature2 table has 55 rows with a bindPointId"
  assert list.flat_map(bind_creature.requirements(), fn(requirement) {
      requirement.missing(tables)
    })
    == []
    as "each of the 55 names a BindPoint row"
}

pub fn bind_creatures_with_a_spawn_are_spawned_test() -> Nil {
  use <- owned_test.run(10_000)
  let selection =
    spawn.select(
      kills: set.new(),
      rows: terminal_rows(),
      tables: character_tables.content_tables(),
      formulas: rating_support.formulas(),
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      factions: creature_faction.none(),
    )
  assert selection.refusals == [] as "the client's checks pass the three rows"
  let objects =
    dict.values(selection.worlds)
    |> list.flat_map(fn(world) { dict.values(world.objects) })
    |> list.sort(fn(first, second) {
      let SpawnId(first) = first.id
      let SpawnId(second) = second.id
      int.compare(first, second)
    })
  assert list.map(objects, fn(object) {
      #(object.unit_type, object.creature_id)
    })
    == [
      #(static_object.BindPoint, Creature2Id(10_483)),
      #(static_object.BindPoint, Creature2Id(26_294)),
      #(static_object.BindPoint, Creature2Id(10_817)),
    ]
    as "each terminal with a spawn row becomes a unit of type 19"
  assert list.map(objects, fn(object) { object.world_object_id })
    == [10_378, 1_138_724, 218_446]
    as "each stands with the map object the row names"
  let counts = fn(world_id) {
    let assert Ok(coverage) =
      list.find(selection.coverage, fn(world) { world.world_id == world_id })
      as "the world has a coverage"
    #(
      list.filter(coverage.objects_sent, fn(entry) {
        entry.0 == static_object.BindPoint
      }),
      coverage.other_types,
      list.filter(coverage.left_out, fn(entry) { entry.0 == spawn.ServiceLink }),
    )
  }
  assert counts(51)
    == #([#(static_object.BindPoint, 2)], [], [#(spawn.ServiceLink, 0)])
    as "world 51 sends two type 19 objects and leaves none out as a service link"
  assert counts(22)
    == #([#(static_object.BindPoint, 1)], [], [#(spawn.ServiceLink, 0)])
    as "world 22 sends one"
}

pub fn bind_creatures_without_a_spawn_are_listed_with_their_reason_test() -> Nil {
  use <- owned_test.run(10_000)
  let listing =
    bind_creature.listed(
      tables: character_tables.content_tables(),
      rows: terminal_rows(),
    )
  assert list.map(listing.spawned, fn(terminal) {
      #(terminal.creature_id, terminal.bind_point_id)
    })
    == [#(10_483, 6), #(10_817, 8), #(26_294, 32)]
    as "the fixture's terminals with a spawn row, in Creature2 order"
  assert listing.without_spawn
    == [
      Terminal(
        creature_id: 22_411,
        bind_point_id: 25,
        name: "Transmat Terminal - Galeras - Tract 4 - Sky Reach Post",
      ),
    ]
    as "the terminal with no row is listed apart"
  assert bind_creature.report(listing)
    == [
      "bind creatures: 4, of them 3 with a spawn (unit type 19) and 1 with no spawn",
      "no spawn: Creature2 22411 Transmat Terminal - Galeras - Tract 4 - Sky Reach Post (bind point 25)",
    ]
    as "the coverage lines name the count and each terminal left without one"
}

pub fn each_bind_point_has_one_place_from_its_creature_spawn_test() -> Nil {
  use <- owned_test.run(10_000)
  let places =
    bind_creature.places(
      tables: character_tables.content_tables(),
      rows: terminal_rows(),
    )
  assert dict.size(places) == 3
    as "one place for each terminal with a spawn row"
  assert dict.get(places, 6)
    == Ok(
      place_of(
        world: 51,
        area: 21,
        at: #(4136.58, -1058.25, -4088.81),
        facing: #(2.908661, 0.03703955, -0.1524573),
      ),
    )
    as "bind point 6 is where Creature2 10483 stands"
  assert dict.get(places, 8)
    == Ok(
      place_of(
        world: 22,
        area: 484,
        at: #(-5598.124, -983.4636, -782.9216),
        facing: #(-2.876639, 0.0, 0.0),
      ),
    )
    as "bind point 8 is where Creature2 10817 stands"
  assert dict.get(places, 32)
    == Ok(
      place_of(
        world: 51,
        area: 227,
        at: #(3447.618, -943.3118, -398.8342),
        facing: #(-1.367446, -0.1770789, 0.1669305),
      ),
    )
    as "bind point 32 is where Creature2 26294 stands"
  assert dict.get(places, 25) == Error(Nil)
    as "bind point 25's creature has no spawn row, so the point has no place"
}
