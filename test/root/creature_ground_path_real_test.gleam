//// A creature's walk over the real ground (scripts/data/terrain_extract.py's folder), as
//// `genesis_prime/shared/creature/creature_ground_path` makes it: the one walk the
//// retail data showed crossing the air, and the retail creatures' own places. They run where
//// the client, the world data and the folder are present (tag `world_data`), and pass beside
//// the other world-data tests.

import data/world/terrain_support
import envoy
import genesis_prime/data/world/spawn_id
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/root/content/spawn_route
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/creature_ground_path
import genesis_prime/shared/creature/spawn.{type Row}
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam_community/maths
import shared/creature/creature_ground_path_support as support
import shared/creature/creature_path_support
import support/client_tables
import support/content_support
import support/database_support
import tools/import_world_data
import tools/owned_test
import unitest

fn height_of(ground: Ground) -> creature_ground_path.Height {
  fn(x, z) { terrain.height_at(ground:, x:, z:) }
}

/// The Eastern ground, the one World 426 loads.
fn eastern() -> Ground {
  let assert Ok(ground) =
    content_terrain.folder_reader(terrain_support.real_folder())("Eastern", [])
    as "the Eastern ground files are in the folder"
  ground
}

/// The walk home the server sent from (4184.4, -746.54, -5570.5) to (4112.3, -688.93,
/// -5264.2) in World 426, 14.76 units above the ground where it was highest: along the
/// ground, it is within 1 of it at every unit along its length.
pub fn the_world_426_example_walk_stays_within_one_unit_of_the_ground_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(terrain_support.real_folder_present())
  let height = height_of(eastern())
  let from = creature_path_support.at(#(4184.4, -746.54, -5570.5))
  let to = creature_path_support.at(#(4112.3, -688.93, -5264.2))
  assert support.worst_off(height:, places: [from, to]) >. 14.0
    as "the straight path is the one that crossed the air"
  let via = creature_ground_path.via(height:, from:, to:)
  assert via != [] as "the ground between is not a straight line"
  let places = [from, ..list.append(via, [to])]
  let worst = support.worst_off(height:, places:)
  let found =
    "the walk is within 1 unit of the ground: " <> float.to_string(worst)
  assert worst <=. 1.0 as found
}

/// The retail creatures of every world, 6 chords of 55 units from each at 60 degrees
/// apart that end on the ground, skipping the creatures that walk a route: the chord that
/// the server walks (its path from the spawn to a point 55 away is a chase, a rejoin or
/// a walk home) is within 2 of the ground, the client's reach, whatever the creature's
/// terrain. The chords of a creature that is not within 2 of the ground at its spawn, and
/// those that end where there is no ground, are not walked on the ground and are left out.
pub fn over_retail_non_routed_spawns_55_unit_chords_at_six_angles_stay_within_two_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(envoy.get("GENESIS_WORLD_DATA") != Error(Nil))
  use <- unitest.guard(terrain_support.real_folder_present())
  let assert Ok(world_data) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw the variable"
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder: world_data,
    )
    as "the world database imports"
  let stored = content_support.stored_spawns(database:)
  let assert Ok(routes) =
    spawn_route.rows(db: content_support.connect(database:))
    as "the route rows read back"
  let routed =
    set.from_list(
      list.map(routes, fn(route) { spawn_id.SpawnId(route.spawn_id) }),
    )
  let assert Ok(grounds) =
    content_terrain.grounds(
      tables: client_tables.with_content_tables(),
      rows: stored,
      read: content_terrain.folder_reader(terrain_support.real_folder()),
    )
    as "every spawn row of the world database has its ground file"
  let creatures =
    list.filter(stored, fn(row: Row) {
      row.entity_type == 0 && !set.contains(routed, row.id)
    })
  let measured =
    list.map(creatures, fn(row) {
      let assert Ok(ground) = dict.get(grounds, row.world_id)
        as "every World row has a ground"
      chords_of(row:, height: height_of(ground))
    })
  let total = fn(count: fn(Chords) -> Int) {
    list.fold(measured, 0, fn(sum, each) { sum + count(each) })
  }
  let walked = total(fn(each) { each.walked })
  let over = total(fn(each) { each.over })
  let over_a_plain = total(fn(each) { each.over_a_plain })
  assert walked > 100_000
    as "the creatures with a spawn on the ground have chords that are walked"
  let found =
    int.to_string(over_a_plain)
    <> " chords of ground with no step over 2 leave the 2 the client lifts from, of "
    <> int.to_string(walked)
  assert over_a_plain == 0 as found
  // A wall is the ground's own step: a path of points a unit apart cannot be on both sides of it.
  let found =
    int.to_string(over)
    <> " chords of "
    <> int.to_string(walked)
    <> " leave the 2, all across a step over 2"
  assert over * 100 < walked as found
}

/// The chords walked, those of them that leave 2 of the ground, and those of the last that
/// cross no step of more than 2.
type Chords {
  Chords(walked: Int, over: Int, over_a_plain: Int)
}

/// The chords of 55 units at the six angles from the row's place that end on the ground, and
/// how many of their paths go more than 2 from it; none for a row that is not within 2 of the
/// ground. The ground between two samples a unit apart is the client's blend of its 2-unit
/// cells, which a line between the two samples can miss by half their step, so a chord whose
/// ground steps by more than 2 between two places a unit apart (a wall) can leave the 2 the
/// client lifts from however its points are chosen: the tolerance of 1 and half of a step of 2
/// are what the points keep it to elsewhere.
fn chords_of(
  row row: Row,
  height height: creature_ground_path.Height,
) -> Chords {
  let none = Chords(walked: 0, over: 0, over_a_plain: 0)
  let on_the_ground = case option.from_result(height(row.x, row.z)) {
    Some(ground) -> float.absolute_value(row.y -. ground) <=. 2.0
    None -> False
  }
  use <- bool.guard(when: !on_the_ground, return: none)
  let from = creature_path_support.at(#(row.x, row.y, row.z))
  list.fold(terrain_support.span(from: 0, to: 5), none, fn(chords, step) {
    let angle = int.to_float(step) *. maths.pi() /. 3.0
    let ends_at =
      option.from_result(height(
        row.x +. 55.0 *. maths.cos(angle),
        row.z +. 55.0 *. maths.sin(angle),
      ))
    case ends_at {
      Some(end_y) -> {
        let chord = chord_of(row:, height:, from:, angle:, end_y:)
        Chords(
          walked: chords.walked + chord.walked,
          over: chords.over + chord.over,
          over_a_plain: chords.over_a_plain + chord.over_a_plain,
        )
      }
      None -> chords
    }
  })
}

/// The one chord of 55 units from `from` at the angle, ending at `end_y` on the ground.
fn chord_of(
  row row: Row,
  height height: creature_ground_path.Height,
  from from: Place,
  angle angle: Float,
  end_y end_y: Float,
) -> Chords {
  let to =
    creature_path_support.at(#(
      row.x +. 55.0 *. maths.cos(angle),
      end_y,
      row.z +. 55.0 *. maths.sin(angle),
    ))
  let via = creature_ground_path.via(height:, from:, to:)
  let worst =
    support.worst_off(height:, places: [from, ..list.append(via, [to])])
  let over = worst >. 2.0
  let plain = !has_a_wall(height:, row:, angle:)
  Chords(walked: 1, over: one_if(over), over_a_plain: one_if(over && plain))
}

/// Whether the ground steps by more than 2 between two of the 56 places a unit apart on the
/// chord of 55 at this angle from the row's place.
fn has_a_wall(
  height height: creature_ground_path.Height,
  row row: Row,
  angle angle: Float,
) -> Bool {
  terrain_support.span(from: 0, to: 55)
  |> list.filter_map(fn(unit) {
    let along = int.to_float(unit)
    height(
      row.x +. along *. maths.cos(angle),
      row.z +. along *. maths.sin(angle),
    )
  })
  |> list.window_by_2
  |> list.any(fn(pair) { float.absolute_value(pair.1 -. pair.0) >. 2.0 })
}

fn one_if(when when: Bool) -> Int {
  use <- bool.guard(when:, return: 1)
  0
}
