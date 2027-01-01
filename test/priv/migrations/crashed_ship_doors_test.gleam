//// The consoles of the two crashed ships of Western Grimvault: the exits of the migration
//// `crashed_ship_doors` and the two exit consoles of the place file `crashed_ships`. Expected
//// values come from these places.
//// - Creature2 38466 and 38467 (the Fist of Azrion), 46791 and 46792 (the Widowmaker) cast
////   Spell4 49872, 49873, 51364 and 51368, each with a yes-or-no question
////   (ClientSideInteraction 929, 930, 941 and 942, `interactionType` 4).
//// - The landings are the client's WorldLocation2 rows, all of World 1061: 30459 in WorldZone
////   2081 (the Fist), 32610 in 2309 (the Widowmaker), 32779 and 38258 at the ships' doors.
////   The pairs of console and landing are bezgelor's.
//// - The two exit consoles stand in the metre the retail record gives (1536, -4266 and 2036,
////   -4266), at the height bezgelor 3211739ae's designed_scenery.json gives.

import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/shared/player/zone_exit.{Row}
import gleam/float
import gleam/list
import gleam/option.{None}
import support/content_support
import support/database_support
import support/fixture_tables
import support/quest_plan_support
import support/quest_support
import support/zone_exit_support
import tools/owned_test

/// #(the console, the WorldLocation2 row its yes lands at)
const doors = [
  #(38_466, 30_459),
  #(38_467, 32_779),
  #(46_791, 32_610),
  #(46_792, 38_258),
]

/// #(the exit console, x, y, z)
const exit_consoles = [
  #(38_467, 1536.6, -1528.75, -4266.84),
  #(46_792, 2036.57, -1528.5, -4266.77),
]

pub fn the_four_ship_consoles_are_exits_the_load_accepts_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = zone_exit_support.migrated(tables: fixture_tables.shared())
  let rows = zone_exit_support.migrated_rows()
  list.each(doors, fn(door) {
    let #(console, landing) = door
    assert list.filter(rows, fn(row) { row.creature_id == console })
      == [
        Row(
          creature_id: console,
          world_location2_id: landing,
          objective_id: None,
        ),
      ]
      as "one exit row, which names no objective"
    assert zone_exit.landing(
        tables:,
        quests: quest_support.view_of(rows: []),
        creature_id: Creature2Id(console),
      )
      == Ok(quest_plan_support.place_of(location_id: landing))
      as "the load takes the row and the yes lands at its place"
  })

  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let stored = content_support.stored_spawns(database:)
  let close = fn(one: Float, other: Float) {
    float.absolute_value(one -. other) <. 0.01
  }
  list.each(exit_consoles, fn(console) {
    let #(creature, x, y, z) = console
    let assert [row] =
      list.filter(stored, fn(row) { row.creature_id == creature })
      as "the exit console stands once"
    assert row.world_id == 1061 && close(row.x, x) && close(row.y, y)
    assert close(row.z, z)
  })
}
