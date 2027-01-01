//// A creature's walk over the real ground (scripts/data/terrain_extract.py's folder), as
//// `genesis_prime/shared/creature/creature_ground_path` makes it: the one walk the
//// retail data showed crossing the air, and the retail creatures' own places. They run where
//// the client, the world data and the folder are present (tag `world_data`). The sweeps over every
//// retail creature run only with `GENESIS_WHOLE_DATA=1` (the nightly).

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
import support/whole_data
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
  use <- owned_test.run(60_000)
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
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
    whole_data.real_ground(),
  ])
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
/// of its stored static objects (the objects a stored row made, not those the server placed for a quest).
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
    let stored_ids = set.from_list(list.map(stored, fn(row: Row) { row.id }))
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
        dict.filter(world.objects, fn(id, _) { set.contains(stored_ids, id) })
        |> dict.values
        |> list.map(fn(object) { object.place })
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

/// The stored units (creatures and static objects) of each world by the metre cell their x and z fall in, each as
/// its x, y and z: this test's own index, apart from the planner's.
fn unit_cells(
  real real: Real,
) -> Dict(#(Int, Int, Int), List(#(Float, Float, Float))) {
  let creatures =
    list.map(real.started, fn(started) {
      #(started.row.world_id, started.row.x, started.row.y, started.row.z)
    })
  let objects =
    list.flat_map(dict.to_list(real.objects), fn(entry) {
      list.map(entry.1, fn(place) {
        #(
          entry.0,
          start_place.x(place),
          start_place.y(place),
          start_place.z(place),
        )
      })
    })
  list.fold(list.append(creatures, objects), dict.new(), fn(cells, unit) {
    let key = cell_of(world: unit.0, x: unit.1, z: unit.3)
    dict.upsert(cells, key, fn(held) {
      [#(unit.1, unit.2, unit.3), ..option.unwrap(held, [])]
    })
  })
}

fn cell_of(world world: Int, x x: Float, z z: Float) -> #(Int, Int, Int) {
  #(world, float.truncate(float.floor(x)), float.truncate(float.floor(z)))
}

/// Whether another stored unit stands within 0.5 of the creature in x and z and 0.1 to 2.0 below its row: the
/// guess of `spawn_ground`, written again here so the planner is not checked against itself.
fn stands_over_a_unit(
  cells cells: Dict(#(Int, Int, Int), List(#(Float, Float, Float))),
  started started: Started,
) -> Bool {
  let row = started.row
  let #(world, cell_x, cell_z) =
    cell_of(world: row.world_id, x: row.x, z: row.z)
  list.any([-1, 0, 1], fn(dx) {
    list.any([-1, 0, 1], fn(dz) {
      list.any(
        result.unwrap(dict.get(cells, #(world, cell_x + dx, cell_z + dz)), []),
        fn(unit) {
          let #(x, y, z) = unit
          let off_x = x -. row.x
          let off_z = z -. row.z
          let below = row.y -. y
          below >=. 0.1
          && below <=. 2.0
          && off_x *. off_x +. off_z *. off_z <=. 0.25
        },
      )
    })
  })
}

/// Every stored creature that is not prop-placed, does not stand over another stored unit (one within 0.5 in x and
/// z that is 0.1 to 2.0 below its row), and whose row is within 2 of its ground starts at the ground's y, within
/// 0.001. The checks are this test's own, not the planner's.
pub fn every_stored_creature_within_two_of_its_ground_starts_on_the_ground_test() -> Nil {
  // deadline: the import and the load of the whole world, shared with the tests that read it
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_content(),
  ])
  let real = real()
  let cells = unit_cells(real:)
  let checked =
    list.filter_map(real.started, fn(started) {
      use <- bool.guard(
        when: started.row.world_object_id != 0
          || stands_over_a_unit(cells:, started:),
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
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_content(),
  ])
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
/// prop, and over another stored unit are pinned over the world database's spawn file (the one the pin names):
/// a creature left in the air or under the ground starts where its row says, so each count falls with the work
/// that finds the ground those creatures stand on (the collision objects), and this test is then edited.
pub fn the_creatures_the_ground_rule_leaves_in_the_air_or_under_it_are_counted_test() -> Nil {
  // deadline: the import and the load of the whole world, shared with the tests that read it
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  // The counts were made over the spawn.tsv the pin names; a republished file fails this test until
  // the pin and the counts are redone together.
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_content(),
    whole_data.spawn_file_pin(),
  ])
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
  // The counts follow the ground files of the folder the load reads (GENESIS_TERRAIN_DIR, else
  // ~/.genesis-prime/terrain) as well as the rows: in CI, those `client_data.sh publish` packed.
  // Harvest nodes (entity type 5) are 3,169 of the rows: 192 stand far above, 394 far below, 4 over no ground
  // and 2,579 are put on it, none on a prop or over a unit. The rows captured at a health of 0, which start at
  // full, are 215: 12 far above, 13 far below, 1 over a unit and 189 put on the ground; two of the other rows
  // stand over one of them. The vendbots are 19: 4 far above, 1 on a prop and 14 put on the ground. The dust devils
  // of World 1061 are 11: 7 far above and 4 put on the ground. The rows beside
  // these and the dungeons' of migrations 0126, 0129, 0138, 0147, 0152 and 0155 are 42,578, which count 5,418, 3,487, 185 and 33,031.
  // The destructibles, the world database's 13 rows of unit type 2, are all put on their ground.
  // The Sanctuary's ground has no hole, so a creature under it stands in rock, where no player meets it.
  let buried =
    list.zip(real.started, standings)
    |> list.filter_map(fn(each) {
      case { each.0 }.row, each.1 {
        row, spawn_ground.FarBelow if row.world_id == 1271 ->
          Ok(#(row.creature_id, row.x, row.y, row.z))
        _, _ -> Error(Nil)
      }
    })
  assert buried == []
    as "no creature of the Sanctuary of the Swordmaiden stands under its ground"
  assert list.length(standings) == 46_887
    as "the stored creature rows the load starts (the placed creatures of the objectives are not rows): the Defend starter of migration 0201, the 12 world database rows of the creatures migration 0199's standing_creature rows name and the Red Caretaker below it writes, the 53 world database rows of the creatures migration 0203's standing_creature rows name, the Canimid of migration 0191, whose other stands are static objects, the world database's 42,450, the Coldburrow Xenobreeder's, which migration 0072 writes, the 95 creatures of World 1336, which migration 0102 writes, Darkwitch Gurka of the same world, which migration 0115 writes, the 30 on a prop that start because a talk, use or choice step beyond the training world names their creature, the 3,169 harvest nodes the server serves, the three plants of World 51 among them, the 156 creatures of Stormtalon's Lair and the Sanctuary of the Swordmaiden, which migration 0126 writes, the 83 creatures of Skullcano, which migration 0129 writes, the 20 of Infestation, which migration 0138 writes, the 421 creatures of Fragment Zero, which migration 0147 writes, the 35 Xenobite eggs of its bonus goals, which migration 0152 writes, the 7 of its way back, which migration 0155 writes, the 86 creatures of the optional goals of the four open dungeons, which migration 0169 writes, the 3 Calmwater chanters, which migration 0184 writes, the 19 vendbots, which start because they sell, the 3 converters, which start because their window converts, the 215 rows captured at a health of 0 and the 13 destructibles of World 1061, Acolyte Maros, whom migration 0195 writes, and the 11 dust devils of World 1061 (Creature2 36581), which start because they throw a player (migration 0211)"
  assert count(spawn_ground.FarAbove) == 5651
    as "creatures more than 2 above their ground, with Arrluk (32971) and Immuyak (32975) of migration 0199's standing creatures, 6 of migration 0203's (Creature2 24359, 26210, 48657 and 62418 and two of 26286), with 4 of World 1336: two of Creature2 32547 and one of 32618 on a structure (migration 0102), the 50991 at (256.51, -891.9, 289.23), 192 harvest nodes, 6 on a prop's floor in the Sanctuary of the Swordmaiden, 4 vendbots, 12 rows captured at a health of 0, and 4 Spirits of the Sanctuary's optional goal on its structures (Creature2 29222 and 29266, migration 0169), and 7 of the 11 dust devils of World 1061 (Creature2 36581, migration 0211)"
  assert count(spawn_ground.FarBelow) == 4203
    as "creatures more than 2 below their ground: the Red Caretaker below of migration 0199 in its room under the ground, the Canimid of migration 0191 on the floor of a lab room under World 22, the world database's 3,485 and the Xenobreeder, whose stored height (-713.39, the cavern's) is 320 below the hill the ground file reads, 394 harvest nodes, 13 rows captured at a health of 0, 20 of Skullcano (World 1263) on the floor of its boss room or its cave, under the mountain, and 267 of Fragment Zero (World 3180), the 35 eggs of migration 0152 and Captain Hugo in his cell, where migration 0155 puts him, among them, on the floors of its wings, under the surface the ground file reads, and the 21 lava nodes of Skullcano's optional goal in its cave (migration 0169)"
  assert count(spawn_ground.NoGroundHere) == 260
    as "creatures with no ground under them, 4 of them harvest nodes the 31 of Stormtalon's Lair, the 20 Pell of its optional goal (migration 0169) and the 20 of Infestation, whose ship is all props"
  assert list.count(real.started, fn(started) {
      started.row.world_object_id != 0
    })
    == 444
    as "creatures placed on a prop (a world object id the row names), whatever their height"
  assert count(spawn_ground.OnAProp) == 336
    as "creatures within 2 of their ground that stand on a prop"
  assert count(spawn_ground.OverAUnit) == 123
    as "creatures within 2 of their ground that stand over another stored unit, 3 of them with a row captured at a health of 0 (a unit the server placed for a quest does not count)"
  assert list.count(standings, fn(each) {
      case each {
        spawn_ground.OnTheGround(..) -> True
        _ -> False
      }
    })
    == 36_314
    as "creatures within 2 of their ground that are put on it, 10 of migration 0199's standing creatures, 47 of migration 0203's, 2,579 of them harvest nodes, 14 vendbots, the 3 converters, 189 captured at a health of 0, Acolyte Maros of migration 0195, the Defend starter of migration 0201, 196 of Fragment Zero, 41 of the optional goals' 86 creatures (migration 0169), the 3 Calmwater chanters (migration 0184), the 13 destructibles and 4 of the 11 dust devils (migration 0211)"
}
