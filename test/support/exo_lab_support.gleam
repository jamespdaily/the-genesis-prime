//// Exo-Lab XC42 as the migrations and the place files store it, for the tests of its rules
//// over the fixture's tables.
//// - World 1833; WorldLocation2 29589 the landing (WorldZone 4240), 29590 a point of the
////   centre hall (WorldZone 4238) that `QuestDirection` 408 names, 29596 the middle of the
////   north room's circle (WorldZone 4239).

import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/objective.{type Advanced}
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/quest/quest_view
import gleam/list
import gleam/set
import pog
import shared/creature/spawn_support
import support/content_support
import support/quest_plan_support

pub const landing = 29_589

pub const hall = 29_590

pub const north_room = 29_596

/// The kills and the stored places of the database's rows, as the server's connections
/// hold them.
pub fn scripts(
  database database: String,
  tables tables: table_store.Tables,
) -> objective.ScriptRows {
  objective.ScriptRows(
    ..objective.no_rows(),
    kills: content_support.objective_ids_in(
      database:,
      table: kill_objective.table,
    ),
    stored_places: content_support.stored_goal_places_in(database:, tables:),
  )
}

/// The log after a settle of a player who stands at the place, in the zones the client told.
pub fn settled_at(
  log log: QuestLog,
  tables tables: table_store.Tables,
  scripts scripts: objective.ScriptRows,
  place place: Place,
  zones zones: List(Int),
) -> Advanced {
  objective.settle(
    log:,
    tables:,
    items: [],
    materials: [],
    tradeskills: [],
    zones:,
    place:,
    standing: fn() { [] },
    numbers: spawn_support.numbers,
    arrival_objectives: set.new(),
    scripts:,
    held_objectives: set.new(),
    unix_ms: 1_745_526_400_000,
    now_ms: 0,
  )
}

/// The log after a settle of a player who stands at the WorldLocation2 row.
pub fn settled(
  log log: QuestLog,
  tables tables: table_store.Tables,
  scripts scripts: objective.ScriptRows,
  location location: Int,
) -> Advanced {
  settled_at(
    log:,
    tables:,
    scripts:,
    place: quest_plan_support.place_of(location),
    zones: [],
  )
}

/// Whether the log's objective at `index` of the quest is done.
pub fn done(
  log log: QuestLog,
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
) -> Bool {
  quest_view.objective_done(
    view: quest_log.view(log:),
    quest: quest_view.quest_of(tables:, quest_id:),
    index:,
  )
}

/// Whether the log's objective at `index` of the quest is open.
pub fn open(
  log log: QuestLog,
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
) -> Bool {
  quest_view.objective_open(
    view: quest_log.view(log:),
    quest: quest_view.quest_of(tables:, quest_id:),
    index:,
  )
}

/// The stand of the Unstable Ground (Creature2 36236) in Flamedancer Enclave, the world
/// database's spawn 36015.
pub const floor_stand =
  "insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess) values ('client', 4, 36236, 1061, 1948, 2227.677, -868.4747, 3765.562, -3.141593, 0, 0, 25316, 0, 219, 219, 1966618, 0, null, null, false)"

/// Puts into a database the stands of World 1061 that only the world database holds: the
/// Flame-Watcher (35945), the floor, and Dorian Walker (42670) beside the floor, where the
/// way back lands. Each display is the one of the creature's display group.
pub fn stand_the_way_in(db db: pog.Connection) -> Nil {
  stand(db:, statements: [
    floor_stand,
    "insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess) values ('client', 0, 35945, 1061, 1948, 3058.1, -827.1, 3385.0, 0, 0, 0, 21321, 0, 1117, 1117, 0, 0, null, null, false)",
    "insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess) values ('client', 0, 42670, 1061, 1948, 2233.0, -868.4, 3771.0, 0, 0, 0, 25510, 8952, 171, 171, 0, 0, null, null, false)",
  ])
}

/// Runs each statement that stands something in a test's database.
pub fn stand(
  db db: pog.Connection,
  statements statements: List(String),
) -> Nil {
  use sql <- list.each(statements)
  let assert Ok(_) = pog.query(sql) |> pog.execute(db) as "the stand goes in"
  Nil
}
