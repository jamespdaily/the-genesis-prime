//// The rows of the step_on_spell table (`priv/migrations/0189_step_on_spells.sql`,
//// `0197_ship_pads.sql` and `0211_dust_devils.sql`): the Jumpshrooms, the crashed ships'
//// jump pad and the dust devils of Malgrave.
//// Expected values come from these places.
//// - bezgelor: which spell each mushroom takes and the sphere a player steps into, which
////   `pad_support.step_on_rows` holds.
//// - `Creature2` 70184: the Jumpshroom of Grimvault. 38965: the jump pad of the crashed
////   ships.
//// - The world database: 48 rows of it in World 1061, round the two generator halls. A
////   hall's centre is the middle of its eight lifts (`priv/migrations/0186_lifts.sql`).

import genesis_prime/root/content/cave_entrance
import gleam/float
import gleam/list
import support/content_support
import support/database_support
import support/route_world_data
import tools/owned_test
import unit/movement/pad_support
import unitest

/// The middle of a hall's eight lifts on the ground, x and z, in World 1061.
const halls = [
  #("the Exile's hall", 1355.0, -1256.6),
  #("the Dominion's hall", 2575.6, -1091.0),
]

/// How far from a hall's centre the foot of its wall lies at the most, in metres.
const hall_foot = 320.0

pub fn the_load_reads_the_six_stored_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    cave_entrance.step_on_rows(content_support.connect(database:))
    as "the load's query runs"
  assert rows == pad_support.step_on_rows()
}

pub fn every_generator_hall_has_24_jumpshrooms_at_its_foot_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(route_world_data.world_data_present())
  let jumpshrooms =
    list.filter_map(route_world_data.lines_of(file: "spawn.tsv"), fn(fields) {
      case fields {
        [_, _, "70184", "1061", _, x, _, z, ..] ->
          Ok(#(route_world_data.number(x), route_world_data.number(z)))
        _ -> Error(Nil)
      }
    })
  assert list.length(jumpshrooms) == 48 as "the Jumpshrooms of World 1061"
  list.each(halls, fn(hall) {
    let #(name, hall_x, hall_z) = hall
    let at_its_foot =
      list.filter(jumpshrooms, fn(place) {
        let #(x, z) = place
        let assert Ok(away) =
          float.square_root(
            { x -. hall_x }
            *. { x -. hall_x }
            +. { z -. hall_z }
            *. { z -. hall_z },
          )
          as "a sum of squares has a root"
        away <=. hall_foot
      })
    assert list.length(at_its_foot) == 24 as name
  })
}
