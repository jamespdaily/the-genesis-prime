//// The creatures of the hidden caves as migration 0135 places them, against the floors of the
//// client's cave models. Expected values come from these places.
//// - `test/fixture/cave_floors.tsv`: each creature's floor and whether a walk from the arrival
////   place reaches it (`scripts/data/cave_floors.py`, over the client's area, layout, room and
////   model files).
//// - Jabbithole's npc pages: where a player saw the creature.

import gleam/float
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/content_support
import support/database_support
import support/route_world_data
import tools/owned_test
import unit/movement/pad_support

/// A stored creature: its event and number, its place and its row's source.
type Unit {
  Unit(event: Int, number: Int, x: Float, y: Float, z: Float, source: String)
}

/// A creature's row of the list: its event and number, its x and z, the floor there and
/// whether the walk reaches it.
type Floor {
  Floor(
    event: Int,
    number: Int,
    x: Float,
    z: Float,
    height: Float,
    reached: Bool,
  )
}

/// The stored creatures of the caves' events, by event and number.
fn stored(database database: String) -> List(Unit) {
  let events =
    list.map(pad_support.caves, fn(cave) { int.to_string(cave.0) })
    |> string.join(", ")
  content_support.psql(
    database:,
    sql: "select public_event_id, unit_number, x, y, z, source from public_event_unit where public_event_id in ("
      <> events
      <> ") order by 1, 2",
  )
  |> string.split("\n")
  |> list.map(fn(line) {
    let assert [event, unit, x, y, z, source] = string.split(line, "|") as line
    Unit(
      route_world_data.whole(event),
      route_world_data.whole(unit),
      route_world_data.number(x),
      route_world_data.number(y),
      route_world_data.number(z),
      source,
    )
  })
}

/// The list's rows. Each creature has a floor: a 'none' in the list fails the reading.
fn floors() -> List(Floor) {
  let assert Ok(text) = simplifile.read("test/fixture/cave_floors.tsv")
    as "the list is committed"
  let assert [_header, ..lines] = string.split(string.trim_end(text), "\n")
  list.map(lines, fn(line) {
    let assert [event, unit, x, z, height, _model, reached] =
      string.split(line, "\t")
      as line
    Floor(
      route_world_data.whole(event),
      route_world_data.whole(unit),
      route_world_data.number(x),
      route_world_data.number(z),
      route_world_data.number(height),
      reached == "yes",
    )
  })
}

pub fn every_cave_creature_stands_on_a_floor_a_player_reaches_test() -> Nil {
  use <- owned_test.run(30_000)
  let database = database_support.new_database(on: database_support.shared())
  let units = stored(database:)
  let floors = floors()
  assert list.map(floors, fn(floor) { #(floor.event, floor.number) })
    == list.map(units, fn(unit) { #(unit.event, unit.number) })
    as "a row for each stored creature of the caves"
  assert list.length(list.unique(list.map(units, fn(unit) { unit.event })))
    == list.length(pad_support.caves)
    as "every cave has creatures"
  let off =
    list.zip(units, floors)
    |> list.filter(fn(pair) {
      let #(unit, floor) = pair
      float.absolute_value(unit.x -. floor.x) >. 0.01
      || float.absolute_value(unit.z -. floor.z) >. 0.01
      || float.absolute_value(unit.y -. floor.height) >. 0.1
    })
  assert off == []
  // Gladiator Rolock of event 540, a stored creature whose place is the world database's: the
  // walk reaches it only with the cave's shut doors left out.
  let unreached =
    list.filter_map(floors, fn(floor) {
      case floor.reached {
        True -> Error(Nil)
        False -> Ok(#(floor.event, floor.number))
      }
    })
  assert unreached == [#(540, 1)]
}

/// The creatures that stand at a sighting of their name: event, number, x and z.
const sighted = [
  #(268, 1, 6141.0, -2299.0),
  #(268, 2, 6162.0, -2295.0),
  #(268, 6, 6148.0, -2290.0),
  #(547, 6, 3830.0, -663.0),
  #(551, 6, 4798.0, -1520.0),
]

/// The creatures moved to open floor this server chose.
const chosen = [
  #(262, 6),
  #(265, 1),
  #(265, 2),
  #(265, 4),
  #(265, 5),
  #(532, 2),
  #(532, 3),
  #(532, 4),
  #(539, 1),
  #(542, 5),
  #(546, 4),
  #(547, 1),
  #(549, 2),
  #(549, 3),
  #(549, 4),
  #(551, 2),
  #(551, 5),
  #(569, 1),
]

pub fn a_cave_creature_at_a_sighting_names_the_retail_record_test() -> Nil {
  use <- owned_test.run(30_000)
  let database = database_support.new_database(on: database_support.shared())
  let units = stored(database:)
  let unit = fn(event, number) {
    let assert [unit] =
      list.filter(units, fn(unit) {
        unit.event == event && unit.number == number
      })
    unit
  }
  list.each(sighted, fn(row) {
    let #(event, number, x, z) = row
    let stored = unit(event, number)
    assert #(event, number, stored.x, stored.z, stored.source)
      == #(event, number, x, z, "retail_record")
  })
  list.each(chosen, fn(row) {
    let #(event, number) = row
    assert #(event, number, unit(event, number).source)
      == #(event, number, "server_choice")
  })
}
