//// A creature's walk over the real ground (scripts/data/terrain_extract.py's folder), as
//// `genesis_prime/shared/creature/creature_ground_path` makes it: the one walk the
//// retail data showed crossing the air, and the retail creatures' own places. They run where
//// the client, the world data and the folder are present (tag `world_data`), and pass beside
//// the other world-data tests.

import data/world/terrain_support
import envoy
import genesis_prime/data/table/id.{type Creature2Id, Creature2Id}
import genesis_prime/data/world/spawn_id
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/content/spawn_route
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/creature_ground_path
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/creature/spawn_ground
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam_community/maths
import shared/creature/creature_ground_path_support as support
import shared/creature/creature_path_support
import support/client_tables
import support/content_support
import support/database_support
import support/world_content_support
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
  assert walked > 100_000
    as "the creatures with a spawn on the ground have chords that are walked"
  let found =
    int.to_string(over)
    <> " chords leave the 2 the client lifts from, of "
    <> int.to_string(walked)
  assert over == 0 as found
}

/// The chords walked, and those of them that leave 2 of the ground.
type Chords {
  Chords(walked: Int, over: Int)
}

/// The chords of 55 units at the six angles from the row's place that end on the ground, and
/// how many of their paths go more than 2 from it; none for a row that is not within 2 of the
/// ground.
fn chords_of(
  row row: Row,
  height height: creature_ground_path.Height,
) -> Chords {
  let none = Chords(walked: 0, over: 0)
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
  Chords(walked: 1, over: one_if(worst >. 2.0))
}

fn one_if(when when: Bool) -> Int {
  use <- bool.guard(when:, return: 1)
  0
}

/// What the tests read of the spawn the content load made of a started creature. The whole spawn is not kept:
/// the real world is held in one persistent term for the run, and 32,000 spawns, with their combat values and
/// bases, filled most of a gigabyte of it.
type Loaded {
  Loaded(
    place: Place,
    level: Int,
    creature_id: Creature2Id,
    display_info_id: Int,
  )
}

/// A started creature of the world database: its stored row, the place the row records and what the content
/// load made of it.
type Started {
  Started(row: Row, retail: Place, loaded: Loaded)
}

/// Every started stored creature of every world, each world's ground (the one the load keeps) and the places
/// of its started static objects.
type Real {
  Real(
    started: List(Started),
    grounds: Dict(Int, Ground),
    objects: Dict(Int, List(Place)),
  )
}

/// The real world as the shared content load made it, read once for the run.
fn real() -> Real {
  database_support.once("creature_ground_path_real", fn() {
    let content = world_content_support.world_content()
    let stored = content_support.stored_spawns(database: content.database)
    let worlds = list.unique(list.map(stored, fn(row: Row) { row.world_id }))
    let spawns =
      dict.from_list(
        list.map(worlds, fn(world_id) {
          #(world_id, content_spawn.world(key: content.key, world_id:))
        }),
      )
    Real(
      started: list.filter_map(stored, fn(row: Row) {
        use world <- result.try(dict.get(spawns, row.world_id))
        use loaded <- result.try(dict.get(world.by_id, row.id))
        use retail <- result.map(spawn.row_place(row:))
        Started(
          row:,
          retail:,
          loaded: Loaded(
            place: loaded.place,
            level: loaded.level,
            creature_id: loaded.creature_id,
            display_info_id: loaded.display_info_id,
          ),
        )
      }),
      grounds: dict.from_list(
        list.map(worlds, fn(world_id) {
          #(world_id, content_terrain.world(key: content.key, world_id:))
        }),
      ),
      objects: dict.map_values(spawns, fn(_, world) {
        list.map(dict.values(world.objects), fn(object) { object.place })
      }),
    )
  })
}

/// The ground of the world a started creature stands in.
fn ground_of(real real: Real, started started: Started) -> Ground {
  let assert Ok(ground) = dict.get(real.grounds, started.row.world_id)
    as "every world with a stored row has a ground"
  ground
}

/// The y of the ground under a started creature's row, when it has ground and the row is within 2 of it.
fn within_reach(
  real real: Real,
  started started: Started,
) -> Result(Float, Nil) {
  let row = started.row
  use ground_y <- result.try(result.replace_error(
    terrain.height_at(ground: ground_of(real:, started:), x: row.x, z: row.z),
    Nil,
  ))
  case float.absolute_value(row.y -. ground_y) <=. 2.0 {
    True -> Ok(ground_y)
    False -> Error(Nil)
  }
}

/// The started units (creatures and static objects) of each world by the metre cell their x and z fall in, each
/// as its number (-1 for an object) and x and z: this test's own index, apart from the planner's.
fn unit_cells(
  real real: Real,
) -> Dict(#(Int, Int, Int), List(#(Int, Float, Float))) {
  let creatures =
    list.map(real.started, fn(started) {
      #(started.row.world_id, number_of(started), started.row.x, started.row.z)
    })
  let objects =
    list.flat_map(dict.to_list(real.objects), fn(entry) {
      list.map(entry.1, fn(place) {
        #(entry.0, -1, start_place.x(place), start_place.z(place))
      })
    })
  list.fold(list.append(creatures, objects), dict.new(), fn(cells, unit) {
    let key = cell_of(world: unit.0, x: unit.2, z: unit.3)
    dict.upsert(cells, key, fn(held) {
      [#(unit.1, unit.2, unit.3), ..option.unwrap(held, [])]
    })
  })
}

fn number_of(started: Started) -> Int {
  let spawn_id.SpawnId(number) = started.row.id
  number
}

fn cell_of(world world: Int, x x: Float, z z: Float) -> #(Int, Int, Int) {
  #(world, float.truncate(float.floor(x)), float.truncate(float.floor(z)))
}

/// Whether another started unit stands within 0.5 of the creature in x and z.
fn has_a_neighbour(
  cells cells: Dict(#(Int, Int, Int), List(#(Int, Float, Float))),
  started started: Started,
) -> Bool {
  let row = started.row
  let own = number_of(started)
  let #(world, cell_x, cell_z) =
    cell_of(world: row.world_id, x: row.x, z: row.z)
  list.any([-1, 0, 1], fn(dx) {
    list.any([-1, 0, 1], fn(dz) {
      list.any(
        result.unwrap(dict.get(cells, #(world, cell_x + dx, cell_z + dz)), []),
        fn(unit) {
          let #(number, x, z) = unit
          let off_x = x -. row.x
          let off_z = z -. row.z
          number != own && off_x *. off_x +. off_z *. off_z <=. 0.25
        },
      )
    })
  })
}

/// Every stored creature that is not prop-placed, has no other started unit within 0.5, and whose row is within 2
/// of its ground starts at the ground's y, within 0.001. The checks are this test's own, not the planner's.
pub fn every_stored_creature_within_two_of_its_ground_starts_on_the_ground_test() -> Nil {
  // deadline: the import and the load of the whole world, shared with the tests that read it
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  let real = real()
  let cells = unit_cells(real:)
  let checked =
    list.filter_map(real.started, fn(started) {
      use <- bool.guard(
        when: started.row.world_object_id != 0
          || has_a_neighbour(cells:, started:),
        return: Error(Nil),
      )
      use ground_y <- result.map(within_reach(real:, started:))
      #(started, ground_y)
    })
  assert list.length(checked) > 30_000
    as "most started creatures are within reach of their ground and stand alone"
  let off =
    list.filter(checked, fn(each) {
      let #(started, ground_y) = each
      float.absolute_value(start_place.y(started.loaded.place) -. ground_y)
      >. 0.001
    })
  let found =
    int.to_string(list.length(off))
    <> " of "
    <> int.to_string(list.length(checked))
    <> " creatures within 2 of their ground start off it, the first of spawn "
    <> string_of_first(off)
  assert list.is_empty(off) as found
}

fn string_of_first(off: List(#(Started, Float))) -> String {
  case off {
    [#(started, ground_y), ..] -> {
      let spawn_id.SpawnId(number) = started.row.id
      int.to_string(number)
      <> " at y "
      <> float.to_string(start_place.y(started.loaded.place))
      <> " over ground "
      <> float.to_string(ground_y)
    }
    [] -> "none"
  }
}

/// The planned creature of every stored creature row has the row's x, z, facing, world, zone, creature and display,
/// and its level when the row records one; only y may differ, and only for a row within 2 of its ground.
pub fn grounding_a_stored_creature_changes_only_its_y_test() -> Nil {
  // deadline: the import and the load of the whole world, shared with the tests that read it
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  let real = real()
  let other_than_y =
    list.filter(real.started, fn(started) {
      let loaded = started.loaded
      let row = started.row
      let level_kept = case row.level {
        Some(stat) -> loaded.level == float.truncate(stat)
        None -> True
      }
      let only_y =
        loaded.place
        == start_place.moved(
          place: started.retail,
          x: row.x,
          y: start_place.y(loaded.place),
          z: row.z,
        )
      !{
        only_y
        && level_kept
        && loaded.creature_id == Creature2Id(row.creature_id)
        && loaded.display_info_id == row.display_info_id
      }
    })
  assert list.is_empty(other_than_y)
    as "a planned creature differs from its row in more than y, or in its level, creature or display"
  let moved =
    list.filter(real.started, fn(started) {
      start_place.y(started.loaded.place) != started.row.y
    })
  let lifted_far =
    list.count(moved, fn(started) {
      float.absolute_value(start_place.y(started.loaded.place) -. started.row.y)
      >. 0.25
    })
  let beyond_reach =
    list.filter(moved, fn(started) {
      result.is_error(within_reach(real:, started:))
    })
  assert list.is_empty(beyond_reach)
    as "a creature whose row is not within 2 of its ground, or has none, keeps the row's y"
  assert lifted_far > 7000
    as "the creatures more than 0.25 off the ground, within 2 of it, are put on it"
}

/// The creatures more than 2 above their ground, more than 2 below it, with no ground under them, placed on a
/// prop, and over another started unit are pinned over the world database's spawn file (the one the pin names):
/// a creature left in the air or under the ground starts where its row says, so each count falls with the work
/// that finds the ground those creatures stand on (the collision objects), and this test is then edited.
pub fn the_creatures_the_ground_rule_leaves_in_the_air_or_under_it_are_counted_test() -> Nil {
  // deadline: the import and the load of the whole world, shared with the tests that read it
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  // The counts were made over the spawn.tsv the pin names; a republished file skips this test until
  // the pin and the counts are redone together.
  use <- unitest.guard(
    world_content_support.spawn_file_sha256()
    == world_content_support.pinned_spawn_sha256,
  )
  let real = real()
  let units =
    dict.map_values(
      list.group(real.started, fn(started) { started.row.world_id }),
      fn(world_id, started) {
        spawn_ground.units(places: list.append(
          list.map(started, fn(each) { each.retail }),
          result.unwrap(dict.get(real.objects, world_id), []),
        ))
      },
    )
  let standings =
    list.map(real.started, fn(started) {
      let assert Ok(world_units) = dict.get(units, started.row.world_id)
        as "every world with a started creature has its units"
      spawn_ground.standing(
        height: height_of(ground_of(real:, started:)),
        units: world_units,
        place: started.retail,
        world_object_id: started.row.world_object_id,
      )
    })
  let count = fn(wanted) { list.count(standings, fn(each) { each == wanted }) }
  assert list.length(standings) == 42_442
    as "the stored creature rows the load starts (the placed creatures of the objectives are not rows)"
  assert count(spawn_ground.FarAbove) == 5395
    as "creatures more than 2 above their ground"
  assert count(spawn_ground.FarBelow) == 3485
    as "creatures more than 2 below their ground"
  assert count(spawn_ground.NoGroundHere) == 185
    as "creatures with no ground under them"
  assert list.count(real.started, fn(started) {
      started.row.world_object_id != 0
    })
    == 412
    as "creatures placed on a prop (a world object id the row names), whatever their height"
  assert count(spawn_ground.OnAProp) == 324
    as "creatures within 2 of their ground that stand on a prop"
  assert count(spawn_ground.OverAUnit) == 122
    as "creatures within 2 of their ground that stand over another started unit"
  assert list.count(standings, fn(each) {
      case each {
        spawn_ground.OnTheGround(..) -> True
        _ -> False
      }
    })
    == 32_931
    as "creatures within 2 of their ground that are put on it"
}
