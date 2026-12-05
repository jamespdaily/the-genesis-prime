//// The creatures that bind a player, the Transmat Terminals: the Creature2 rows whose
//// `bindPointId` is not 0 (`interaction.kind_4.offer`: the client offers the bind click for such
//// a creature when its BindPoint row passes the player's faction). The client's table has 55,
//// all of creation type 18, so each is drawn as a unit of type 19 (`static_object.BindPoint`).
//// The world database's spawn table holds a row of entity type 19 for 44 of them; the client
//// draws a creature only from a spawned row, so the other 11 can never be clicked, and the
//// coverage run lists them.

import genesis_prime/data/table/bind_point
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{BindPointId}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/start_place
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import gleam_community/maths

/// A creature of the Creature2 table whose bindPointId names a bind point, with the
/// creature's own description for the coverage run's lines.
pub type Terminal {
  Terminal(creature_id: Int, bind_point_id: Int, name: String)
}

/// The bind creatures split by whether the spawn table holds a row of entity type 19 for
/// them: the ones the server spawns and the ones with no spawn.
pub type Listing {
  Listing(spawned: List(Terminal), without_spawn: List(Terminal))
}

/// Every bind creature of the tables, in Creature2 id order.
pub fn terminals(tables tables: store.Tables) -> List(Terminal) {
  creature2.all(tables)
  |> list.filter(fn(row) { row.bind_point_id != 0 })
  |> list.map(fn(row) {
    Terminal(
      creature_id: row.id,
      bind_point_id: row.bind_point_id,
      name: row.description,
    )
  })
}

/// The bind creatures split by these spawn rows: the ones a row of entity type 19 names
/// and the ones none does, each in Creature2 id order.
pub fn listed(
  tables tables: store.Tables,
  rows rows: List(spawn.Row),
) -> Listing {
  let spawned = spawned_creatures(rows:)
  let #(with, without) =
    list.partition(terminals(tables:), fn(terminal) {
      set.contains(spawned, terminal.creature_id)
    })
  Listing(spawned: with, without_spawn: without)
}

/// The place of each bind point, keyed by BindPoint id, from its creature's spawn row of
/// entity type 19 (the first, when a creature has several). A bind point whose creature has
/// no spawn row has no place. `landings` reads it, and the spawn rows it takes come from the
/// world database, which holds the spawns the client's tables lack.
pub fn places(
  tables tables: store.Tables,
  rows rows: List(spawn.Row),
) -> Dict(Int, start_place.Place) {
  let by_creature =
    list.fold(rows, dict.new(), fn(found, row) {
      case
        is_terminal_row(row:) && !dict.has_key(found, row.creature_id),
        spawn.row_place(row:)
      {
        True, Ok(place) -> dict.insert(found, row.creature_id, place)
        _, _ -> found
      }
    })
  list.fold(terminals(tables:), dict.new(), fn(places, terminal) {
    case dict.get(by_creature, terminal.creature_id) {
      Ok(place) -> dict.insert(places, terminal.bind_point_id, place)
      Error(Nil) -> places
    }
  })
}

/// How far in front of a terminal a recall lands a player, in game units: a marked server guess,
/// because the client's tables name no place for the bind recall (the Teleport rows of its two
/// spells hold 0 in every column, `Spell4Effects.effectType.65`). Jim chose it, 2026-12-04.
const landing_ahead = 3.0

/// How far above the terminal's own height the recall lands a player: the same marked guess.
const landing_up = 1.5

/// The place a recall lands a player at, by BindPoint id: the terminal's own place moved
/// `landing_ahead` units in front of it, `landing_up` units up, and facing as it faces (a server
/// choice). Forward is (-sin yaw, 0, -cos yaw), the direction a unit of that yaw looks. A bind
/// point whose creature has no spawn row has none.
pub fn landings(
  tables tables: store.Tables,
  rows rows: List(spawn.Row),
) -> Dict(Int, start_place.Place) {
  dict.map_values(places(tables:, rows:), fn(_, terminal) {
    let yaw = start_place.facing(terminal).yaw
    start_place.moved(
      terminal,
      x: start_place.x(terminal) -. landing_ahead *. maths.sin(yaw),
      y: start_place.y(terminal) +. landing_up,
      z: start_place.z(terminal) -. landing_ahead *. maths.cos(yaw),
    )
  })
}

/// Whether the spawn row is of a bind point, entity type 19 (`opcode.0x262.type_data`).
fn is_terminal_row(row row: spawn.Row) -> Bool {
  static_object.unit_type_of(entity_type: row.entity_type)
  == Ok(static_object.BindPoint)
}

/// The creatures a spawn row of entity type 19 names.
fn spawned_creatures(rows rows: List(spawn.Row)) -> set.Set(Int) {
  list.filter(rows, fn(row) { is_terminal_row(row:) })
  |> list.map(fn(row) { row.creature_id })
  |> set.from_list
}

/// The lines the coverage run prints for the bind creatures: how many there are, how many
/// have a spawn row, and each one without.
pub fn report(listing listing: Listing) -> List(String) {
  let spawned = list.length(listing.spawned)
  let without = list.length(listing.without_spawn)
  [
    "bind creatures: "
      <> int.to_string(spawned + without)
      <> ", of them "
      <> int.to_string(spawned)
      <> " with a spawn (unit type 19) and "
      <> int.to_string(without)
      <> " with no spawn",
    ..list.map(listing.without_spawn, fn(terminal) {
      "no spawn: Creature2 "
      <> int.to_string(terminal.creature_id)
      <> " "
      <> terminal.name
      <> " (bind point "
      <> int.to_string(terminal.bind_point_id)
      <> ")"
    })
  ]
}

/// The BindPoint row of each bind creature: a creature whose bind point has no row is offered
/// no click by the client (`interaction.kind_4.offer`), so the load fails instead.
pub fn requirements() -> List(store.Requirement) {
  [
    store.Requirement(
      from_table: "Creature2",
      column: "bindPointId",
      to_table: "BindPoint",
      missing: fn(tables) {
        terminals(tables:)
        |> list.map(fn(terminal) { terminal.bind_point_id })
        |> list.filter(fn(bind_point_id) {
          result.is_error(bind_point.get(
            tables:,
            id: BindPointId(bind_point_id),
          ))
        })
        |> list.unique
      },
    ),
  ]
}
