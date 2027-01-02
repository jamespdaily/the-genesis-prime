//// The dust devils of Malgrave as the content load starts them. Expected values come from
//// these places.
//// - `Creature2` 36581: the Tanglewind Dust Devil, Friendly to both (faction 219), which no
////   goal names: a stored row of it starts only because it throws a player (the
////   step_on_spell table).
//// - The world database: its spawn rows 36250 to 36260, the eleven stands of Creature2 36581
////   in World 1061, each of display 23813.

import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/start_place
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/creature/creature_spawn
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/string
import support/content_support
import support/database_support
import support/route_world_data
import tools/owned_test
import unitest

const dust_devil = 36_581

const malgrave_world = 1061

/// A stored row of a dust devil as the world database's row `row`, at its place.
fn stand(row row: Int, x x: String, y y: String, z z: String) -> String {
  "insert into spawn (source, source_row, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) values ('world_database', "
  <> string.join(
    [
      int.to_string(row),
      "0",
      int.to_string(dust_devil),
      int.to_string(malgrave_world),
      "1936",
      x,
      y,
      z,
      "0",
      "0",
      "0",
      "23813",
      "0",
      "219",
      "219",
      "0",
      "0",
    ],
    ", ",
  )
  <> ")"
}

/// The dust devils the content load starts in World 1061 over the database.
fn started(database database: String) -> List(creature_spawn.Spawn) {
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "the database loads"
  dict.values(content_spawn.world(key:, world_id: malgrave_world).by_id)
  |> list.filter(fn(one) { one.creature_id == Creature2Id(dust_devil) })
}

pub fn the_load_starts_a_creature_that_throws_test() -> Nil {
  use <- owned_test.run(60_000)
  let row = stand(row: 36_250, x: "2016.286", y: "-680.1362", z: "3181.292")
  // #(case, what changes the database, the dust devils started)
  [
    #("with its step_on_spell row", row, 1),
    #(
      "with the step_on_spell row deleted",
      row <> "; delete from step_on_spell where creature_id = 36581",
      0,
    ),
  ]
  |> list.each(fn(case_) {
    let #(name, sql, expected) = case_
    let database = database_support.new_database(on: database_support.shared())
    content_support.change(database:, sql:)
    assert list.length(started(database:)) == expected as name
  })
}

pub fn all_eleven_dust_devils_start_in_malgrave_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(route_world_data.world_data_present())
  let stands =
    list.filter_map(route_world_data.lines_of(file: "spawn.tsv"), fn(fields) {
      case fields {
        [row, _, "36581", "1061", _, x, y, z, ..] ->
          Ok(#(route_world_data.whole(row), x, y, z))
        _ -> Error(Nil)
      }
    })
  assert list.length(stands) == 11 as "the stands of the world database"
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: list.map(stands, fn(one) {
      stand(row: one.0, x: one.1, y: one.2, z: one.3)
    })
      |> string.join("; "),
  )
  let devils = started(database:)
  assert list.length(devils) == 11 as "each stand starts"
  list.each(stands, fn(one) {
    let #(row, x, _, z) = one
    assert list.any(devils, fn(devil) {
      float.absolute_value(
        start_place.x(devil.place) -. route_world_data.number(x),
      )
      <. 0.01
      && float.absolute_value(
        start_place.z(devil.place) -. route_world_data.number(z),
      )
      <. 0.01
    })
      as { "spawn row " <> int.to_string(row) }
  })
  list.each(devils, fn(devil) {
    let attackable = devil.combat.attackable
    let hostile = devil.combat.hostile_to
    assert !attackable.exile
      && !attackable.dominion
      && !hostile.exile
      && !hostile.dominion
      as "a dust devil fights nobody"
  })
}
