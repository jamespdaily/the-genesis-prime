//// The content load at start (`genesis_prime/root/content/content`), run on databases of the
//// test's own. Expected values come from these places.
//// - The design of the world spawns (its sections 1
////   and 6): the load waits for the database as readiness does and the tree
////   starts after it; a database whose migrations differ stops the start with the
////   difference; a refused row stops the start with the reason, and every refusal
////   of every table is logged first, so two bad rows are both named by table, id
////   and rule; a failed query stops the start with the database's reason.
//// - The migrations' own refusals are those of `genesis_prime/platform/migration` (the
////   sentences `migration_start_test` pins).
//// - The 27 Virtual Defense Daguns are server-choice rows of migration 0008, so a
////   migrated database holds them and the load puts them in World 3460's term.
//// - Migration 0027 gives the tutorial boss (Creature2 73499, whose row says faction
////   219, Friendly to both player factions) faction 233, Hostile to both
////   (Faction2Relationship 746), so the boss starts; Creature2 74862 keeps 219.
//// The waits are the load's own settings, shortened here, so no test waits 30 s.

import character/quest/tutorial_support
import data/world/terrain_support
import genesis_prime/character/item_store/store_catalog.{
  CategoryRow, CostRow, GroupRow, OfferRow, Rows,
}
import genesis_prime/character/quest/arrival_objective
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/held_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/tool_objective
import genesis_prime/connection/state as connection_state
import genesis_prime/data/content/manifest.{Manifest}
import genesis_prime/data/content/refusal.{Refusal}
import genesis_prime/data/language_file
import genesis_prime/data/table/id.{ClassId, Creature2Id, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spline2
import genesis_prime/data/table/spline2_node
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/dungeon_event
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/platform/address/spawn_source.{Summoned}
import genesis_prime/platform/migration
import genesis_prime/platform/readiness
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/root/content/class_resource as content_class_resource
import genesis_prime/root/content/content
import genesis_prime/root/content/creature_auto_attack as content_creature_auto_attack
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/content/creature_names
import genesis_prime/root/content/game_number as content_game_number
import genesis_prime/root/content/objective_set
import genesis_prime/root/content/projector_landing as content_projector_landing
import genesis_prime/root/content/server_proxy as content_server_proxy
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/content/spawn_route as content_spawn_route
import genesis_prime/root/content/store_catalog as content_store_catalog
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/root/content/tutorial_quest as content_tutorial_quest
import genesis_prime/root/content/vendor as content_vendor
import genesis_prime/root/content/zone_welcome as content_zone_welcome
import genesis_prime/shared/creature/creature_attack_guess
import genesis_prime/shared/creature/creature_auto_attack.{type Row, Row}
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_route_book.{SpawnRoute}
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/flight/flight_book
import genesis_prime/shared/player/zone_welcome
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/server_proxy
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/faction_level
import genesis_prime/unit/movement/projector
import gleam/dict
import gleam/erlang/atom
import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/result
import gleam/set
import gleam/string
import pog
import shared/creature/spawn_support
import shared/spell/server_proxy_support
import support/already_there
import support/character_tables
import support/client_tables
import support/content_support
import support/database_support
import support/fixture_tables
import support/language_file_support
import support/literal_area
import support/login_support
import support/place_support
import support/planted_table
import support/retail_giver_support
import support/route_world_data
import support/spell_tables
import support/whole_data
import support/world_content_support
import tools/log_capture
import tools/open_wait
import tools/owned_test
import unitest

/// A spawn row of a creature the client has no row for, as the world database's
/// row `row`.
fn bad_row(row row: Int, creature creature: Int) -> String {
  row_in(world: 3460, row:, creature:)
}

/// The dungeons and events of the database's dungeon rows, as a load puts them.
fn stored_dungeons(
  database: String,
) -> #(dungeon.Dungeons, dungeon_event.Events) {
  let records =
    content_support.dungeon_records(
      database:,
      tables: character_tables.shared(),
    )
  #(
    dungeon.indexed(records: records.dungeons, pads: records.pads),
    dungeon_event.indexed(records: records.events),
  )
}

/// A stored spawn row of a creature, as the world database's row `row`, in the world.
fn row_in(world world: Int, row row: Int, creature creature: Int) -> String {
  row_showing(world:, row:, creature:, display: 26_565)
}

/// `row_in` with the creature's display: the spawn row's display must be one of the creature's
/// own display group.
fn row_showing(
  world world: Int,
  row row: Int,
  creature creature: Int,
  display display: Int,
) -> String {
  "insert into spawn (source, source_row, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) values ('world_database', "
  <> int.to_string(row)
  <> ", 0, "
  <> int.to_string(creature)
  <> ", "
  <> int.to_string(world)
  <> ", 0, 0, 0, 0, 0, 0, 0, "
  <> int.to_string(display)
  <> ", 0, 1441, 1441, 0, 0)"
}

/// How many of the spawns stand a creature of this Creature2 id.
fn count_of(
  spawns spawns: dict.Dict(a, creature_spawn.Spawn),
  creature creature: Int,
) -> Int {
  list.count(dict.values(spawns), fn(one) {
    one.creature_id == Creature2Id(creature)
  })
}

pub fn the_load_puts_the_migrated_databases_spawns_in_the_worlds_term_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a migrated database loads"
  let world = content_spawn.world(key:, world_id: 3460)
  assert dict.size(world.by_id) == 27 + 12 + 4 + 6
    as "migration 0008's 27 Virtual Defense Daguns, the 16 creatures that start of the ones the fixture's kill objectives with a marker in World 3460 place, the boss and the four Sim-Turrets included, and the 6 that start of the talk, use and receiver stands the fixture's rows hold (Creature2 74812, 73491, 74861 at two markers, 74863 and 73421)"
  assert count_of(spawns: world.by_id, creature: 73_465) == 27
    as "the 27 Virtual Defense Daguns are the stored spawns the template holds"
  assert list.map([73_492, 73_567, 73_473, 73_566], fn(creature) {
      count_of(spawns: world.by_id, creature:)
    })
    == [2, 1, 2, 1]
    as "objective 21290's group 14356 (73492, 73567, 73492) and objective 21317's group 14402 (73473, 73566, 73473) place 3 each, alternating the group's creatures"
  assert count_of(spawns: world.by_id, creature: 73_464) == 5
    as "objective 21286 (quest 10518) counts 5 of Creature2 73464, which stands 5 times"
  assert dict.size(content_spawn.world(key:, world_id: 870).by_id) == 0
    as "a World row with no spawn that starts has an empty term"
  assert dict.size(content_spawn.world(key:, world_id: 22).by_id) == 78
    as "in World 22 the Dominion's receiver of Drusera's quests (Creature2 61415) at WorldLocation2 53071, the receiver circle of quest 10575, which the fixture holds, the Caretaker (Creature2 38401, the giver of quest 7759, whose row the fixture holds) at the two places the server gives it, one checklist unit the fixture's rows lack a stored row for (Creature2 26910), the Canimid of migration 0191, the Defend starter of migration 0201, two quest people of migration 0203 at their goals' markers (Creature2 13809 and 30224), the 62 units the server places there because that migration gives the world stored rows, five of them for objective 17984 (quest 9426, group 8855), the receivers of quests 6207, 6227, 6271, 6571 and 7913, whose rows the fixture holds (Creature2 27482, 27455, 28005, 29830 and 37927), and the three stands of the fixture's Auroria device rows: the data device and Brinlanya Moonstone of quest 6810 (Creature2 31924 and 31923) and the first stealth device of quest 6783 (30516)"
  assert list.sort(
      dict.keys(content_terrain.world(key:, world_id: 3460).areas),
      int.compare,
    )
    == [64 * 128 + 63, 64 * 128 + 64]
    as "migration 0008's 27 stored spawns stand at x -9.0 to 84.8 and z 252.1 to 328.7: area row 64, columns 63 and 64 (area_file.cell), the two squares the ground holds"
  assert dict.size(content_terrain.world(key:, world_id: 22).areas) == 41
    as "World 22 holds 41 ground squares: those of the circles the talk, use and choice stands name in it, of the 16 cave pads migration 0124 stores in it, of the checklist units of the fixture's rows, of the circle of checklist 13987 (WorldLocation2 44828), of the stands of migration 0191 and the units the server places beside them, of the starter of migration 0201, and of the marker of goal 8268 (WorldLocation2 17867) in World 870, whose asset World 22 shares, of the fragments of migration 0199, of the two quest people of migration 0203, of the two Strange Glade pads of migration 0202 (WorldLocation2 32354 and 32360), of the receivers of quests 6207, 6227, 6271, 6571 and 7913, and of the two markers of the fixture's Auroria device rows (WorldLocation2 24587 and 24222)"
}

pub fn the_boss_starts_with_its_chosen_faction_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a migrated database loads"
  let world = content_spawn.world(key:, world_id: 3460)
  assert count_of(spawns: world.by_id, creature: 73_499) == 1
    as "objectives 21296 and 21310 place one boss at marker 51744, and migration 0027 gives it faction 233 in place of its Creature2 row's 219, Friendly to both"
  let assert Ok(boss) =
    list.find(dict.values(world.by_id), fn(one) {
      one.creature_id == Creature2Id(73_499)
    })
    as "the boss starts"
  assert boss.faction_id == 233 && boss.base_faction_id == 233
    as "Faction2Relationship 746 makes 233 Hostile to the parent of both player factions"
}

pub fn the_sim_turrets_start_with_their_chosen_factions_and_charges_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a migrated database loads"
  let world = content_spawn.world(key:, world_id: 3460)
  let factions = fn(creature) {
    world.by_id
    |> dict.values
    |> list.filter(fn(one) { one.creature_id == Creature2Id(creature) })
    |> list.map(fn(one) { #(one.faction_id, one.base_faction_id) })
  }
  assert factions(73_494) == [#(1441, 1441), #(1441, 1441)]
    as "objective 21288 counts 2 of Creature2 73494, which migration 0029 gives faction 1441, Hostile to Exile (Faction2Relationship 2943)"
  assert factions(74_862) == [#(1442, 1442), #(1442, 1442)]
    as "objective 21316 counts 2 of Creature2 74862, which migration 0029 gives faction 1442, Hostile to Dominion (Faction2Relationship 2946)"
  let kinds = content_creature_kind.kinds(key:)
  let charge = fn(creature) {
    let kind = creature_kind.kind_of(kinds:, creature2_id: creature)
    #(kind.attack_spell4_id, kind.attack_interval_ms)
  }
  assert charge(73_494) == #(Spell4Id(85_469), 3000)
    as "migration 0029 gives the Exile turret its charge, Spell4 85469, and the interval server choice"
  assert charge(74_862) == #(Spell4Id(86_978), 3000)
    as "migration 0029 gives the Dominion turret its charge, Spell4 86978, and the interval server choice"
}

pub fn a_summon_of_the_boss_after_the_load_takes_its_chosen_faction_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a migrated database loads"
  let assert Ok(summoned) =
    spawn.summoned(
      checks: content_spawn.summon_checks(key:),
      summoned: Summoned(
        id: SpawnId(-1),
        creature_id: Creature2Id(73_499),
        level: option.None,
        place: place_support.at(
          world_id: 3460,
          world_zone_id: 5968,
          x: 0.0,
          y: 0.0,
          z: 0.0,
        ),
      ),
    )
    as "the summon checks the load put hold the boss's chosen faction, so the boss would start"
  assert summoned.faction_id == 233 && summoned.base_faction_id == 233
    as "Faction2Relationship 746 makes 233 Hostile to the parent of both player factions"
}

pub fn the_load_puts_the_kinds_in_a_term_the_default_row_is_the_60_second_choice_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, source) values (73464, 5000, 5649, 1500, 'server_choice')",
  )
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  let kinds = content_creature_kind.kinds(key:)
  assert creature_kind.kind_of(kinds:, creature2_id: 73_464).respawn_ms == 5000
    as "a creature with a row of its own takes it"
  assert creature_kind.kind_of(kinds:, creature2_id: 73_465).respawn_ms
    == 60_000
    as "any other creature takes the default row of migration 0009 (death.creature_respawn)"
}

pub fn a_database_with_no_default_kind_stops_the_load_naming_the_table_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "delete from creature_kind where creature_id = 0",
  )
  let #(loaded, _key) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = loaded
    as "no default row stops the start"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.row) })
    == [#("creature_kind", refusal.RowId(0))]
}

pub fn a_kind_row_for_a_creature_the_client_does_not_hold_stops_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, source) values (200001, 5000, 5649, 1500, 'server_choice')",
  )
  let #(loaded, _key) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = loaded
    as "a refused kind row stops the start"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.row) })
    == [#("creature_kind", refusal.RowId(200_001))]
}

pub fn a_held_row_naming_an_objective_the_client_does_not_hold_stops_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "insert into held_objective (objective_id, kind, source) values (4000000, 'instance_run', 'server_choice')",
  )
  let #(loaded, _key) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = loaded
    as "a refused held row stops the start"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.row) })
    == [#("held_objective", refusal.RowId(4_000_000))]
}

pub fn the_content_load_puts_the_held_objectives_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  let held = objective_set.read(key:, table: held_objective.table)
  assert set.size(held) == 146
    as "migrations 0034, 0039 and 0041 seed 146 held_objective rows"
  assert list.all([12_547, 17_882, 21_536, 19_357, 21_267], fn(objective) {
    set.contains(held, objective)
  })
    as "migration 0034's first row (12547, an instance run), a pvp_match row (17882) and its last row (21536), migration 0039's 19357 and migration 0041's 21267 (a store purchase, which the load accepts: type 5, visible, required, unlinked)"
  assert !set.contains(held, 12_548)
    as "an objective migration 0034 does not list is not held"
}

/// A content table whose rows each name a QuestObjective: what the migrated database holds in
/// it, how the connections' settings carry it, and a row the load refuses.
type ObjectiveTable {
  ObjectiveTable(
    table: String,
    /// How many rows the migrations seed.
    size: Int,
    /// Rows the migrations seed, and the reason each is listed.
    members: List(Int),
    /// An objective the migrations do not list.
    not_a_member: Int,
    carried: fn(connection_state.Settings) -> set.Set(Int),
    /// An objective the load refuses, and why.
    refused: Int,
    refused_because: String,
  )
}

pub fn an_objective_table_loads_its_rows_and_a_refused_row_stops_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = [
    ObjectiveTable(
      table: arrival_objective.table,
      size: 72,
      members: [4770, 19_336, 19_357, 7342, 18_099],
      not_a_member: 4849,
      carried: fn(settings) { settings.arrival_objectives },
      // QuestObjective 4849 is a visible marked script that a type 42 spell effect names: a
      // cast advances it, so it is no place (`objective_action.named`).
      refused: 4849,
      refused_because: "an objective a spell effect names",
    ),
    ObjectiveTable(
      table: kill_objective.table,
      size: 12,
      members: [8010, 8249, 8866, 14_232, 14_583, 15_996],
      not_a_member: 7515,
      carried: fn(settings) { settings.script_rows.kills },
      // QuestObjective 4000000 is no row of the client's table.
      refused: 4_000_000,
      refused_because: "an objective the client lacks",
    ),
    ObjectiveTable(
      table: click_objective.table,
      size: 6,
      members: [5201, 7652, 7653, 7654, 8366, 16_170],
      not_a_member: 7515,
      carried: fn(settings) { settings.script_rows.clicks },
      refused: 4_000_000,
      refused_because: "an objective the client lacks",
    ),
    ObjectiveTable(
      table: tool_objective.table,
      size: 21,
      members: [7367, 7224, 13_904, 8753, 14_488, 9215, 9219],
      not_a_member: 7515,
      carried: fn(settings) { settings.script_rows.tools },
      refused: 4_000_000,
      refused_because: "an objective the client lacks",
    ),
  ]
  list.each(tables, fn(row) {
    let database = database_support.new_database(on: database_support.shared())
    let #(loaded, key) = content_support.load(database:)
    assert loaded == Ok(Nil) as row.table
    let rows = objective_set.read(key:, table: row.table)
    assert set.size(rows) == row.size
      as { row.table <> ": the migrations seed this many rows" }
    assert list.all(row.members, fn(objective) { set.contains(rows, objective) })
      as { row.table <> ": the first, last or named rows its migrations list" }
    assert !set.contains(rows, row.not_a_member)
      as { row.table <> ": an objective its migrations do not list is no row" }
    assert row.carried(login_support.servers_settings_over(spawns: key).game.settings())
      == rows
      as { row.table <> ": the settings the load's key gave carry the table" }
    let refused = database_support.new_database(on: database_support.shared())
    content_support.change(
      database: refused,
      sql: "insert into "
        <> row.table
        <> " (objective_id, source) values ("
        <> int.to_string(row.refused)
        <> ", 'server_choice')",
    )
    let #(loaded, _key) = content_support.load(database: refused)
    let assert Error(content.Refused(refusals:)) = loaded
      as {
        row.table
        <> ": a row naming "
        <> row.refused_because
        <> " stops the start"
      }
    assert list.map(refusals, fn(refused) { #(refused.table, refused.row) })
      == [#(row.table, refusal.RowId(row.refused))]
      as { row.table <> ": the refusal names the table and the row" }
  })
}

pub fn the_load_puts_every_term_the_game_listener_reads_at_start_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  // The readers of the content terms `genesis_prime.game` puts in each connection's
  // settings: a term the load did not put crashes its reader.
  let _classes = content_class_resource.classes(key:)
  let _proxies = content_server_proxy.proxies(key:)
  let _welcomes = content_zone_welcome.zone_welcomes(key:)
  let _vendors = content_vendor.vendors(key:)
  let _numbers = content_game_number.numbers(key:)
  let _visibility = content_spawn.visibility(key:)
  let _chain = content_tutorial_quest.chain(key:)
  let _landings = content_projector_landing.landings(key:)
  let _reused = content_spawn.reused_unit_objectives(key:)
  let _virtual = content_spawn.virtual_pane_objectives(key:)
  let _held = objective_set.read(key:, table: held_objective.table)
  let _arrivals = objective_set.read(key:, table: arrival_objective.table)
  let _kills = objective_set.read(key:, table: kill_objective.table)
  let _clicks = objective_set.read(key:, table: click_objective.table)
  let _tools = objective_set.read(key:, table: tool_objective.table)
  // The built dungeons and their events, which the tables' readers take under this key.
  let #(dungeons, events) = stored_dungeons(database)
  assert table_store.content(key:, table: dungeon.content_table, id: 0)
    == dungeons
    as "the load puts the built dungeons"
  assert table_store.content(key:, table: dungeon_event.content_table, id: 0)
    == events
    as "the load puts their events"
}

pub fn the_load_puts_the_reused_objectives_of_every_type_test() -> Nil {
  use <- owned_test.run(60_000)
  // The migrations seed spawns of no quest creature, so every objective of a count above
  // 1 whose creatures the objective lists has a supply of none and is reused
  // (`objective_units.reused`); the load puts the set under the key the connection's
  // settings read. The fixture's rows (`table_rows -- QuestObjective <id>`): 4470 is type
  // 12 (Creature2 11070, count 3), 4813 type 32 (crate 12919, count 6), 15980 type 5
  // (Creature2 19277, count 3), 10383 type 23 (TargetGroup 3568, count 15) and 11555
  // type 11 (reward pane 3699, count 4); 17932 is type 12 with count 1.
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  let reused = content_spawn.reused_unit_objectives(key:)
  assert list.all([4470, 4813, 15_980, 10_383, 11_555], fn(objective_id) {
    set.contains(reused, objective_id)
  })
    as "an objective of each of types 12, 32, 5, 23 and 11 whose world holds none of its units is reused"
  assert !set.contains(reused, 17_932)
    as "an objective of count 1 is never reused"
}

pub fn the_load_puts_the_virtual_pane_objectives_the_stored_spawns_stand_for_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 3486's objective 4485 is a type 32 slot no creature links (`QuestObjective` 4485:
  // count 5, reward pane TargetGroup 4985 = Creature2 11924 and 11925). A stored row of
  // Creature2 11925 makes a pane creature stand (the migrated database holds rows of no quest
  // creature but the Virtual Defense Daguns of World 3460), so the load puts the objective in
  // the term; the row removed, the next load of the same database does not.
  // Quest 5348's objective 7911 is one too, with a creature set for its pane (TargetGroup 6209,
  // type 9, value 22680): a stored row of Creature2 23301, which migration 0063 gives that value,
  // puts it in the term only when the load hands its creature sets on.
  let database = database_support.new_database(on: database_support.shared())
  let #(bare, bare_key) = content_support.load(database:)
  assert bare == Ok(Nil)
  assert !set.contains(
    content_spawn.virtual_pane_objectives(key: bare_key),
    4485,
  )
    as "no pane creature of objective 4485 stands in the migrated database"
  content_support.change(
    database:,
    sql: row_showing(world: 22, row: 1, creature: 11_925, display: 22_936),
  )
  content_support.change(
    database:,
    sql: row_showing(world: 22, row: 2, creature: 23_301, display: 21_753),
  )
  let #(standing, standing_key) = content_support.load(database:)
  assert standing == Ok(Nil)
  assert set.contains(
    content_spawn.virtual_pane_objectives(key: standing_key),
    4485,
  )
    as "a stored row of Creature2 11925 puts objective 4485 in the term"
  assert !set.contains(
      content_spawn.virtual_pane_objectives(key: bare_key),
      7911,
    )
    && set.contains(
      content_spawn.virtual_pane_objectives(key: standing_key),
      7911,
    )
    as "a stored row of Creature2 23301, a member of the pane's creature set, puts objective 7911 in the term"
  content_support.change(
    database:,
    sql: "delete from spawn where creature_id = 11925",
  )
  let #(removed, removed_key) = content_support.load(database:)
  assert removed == Ok(Nil)
  assert !set.contains(
    content_spawn.virtual_pane_objectives(key: removed_key),
    4485,
  )
    as "with the row removed the next load does not put objective 4485"
}

pub fn the_servers_settings_run_over_a_real_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  // `genesis_prime.settings` reads every content term the game listener needs: a term
  // the load did not put crashes here, naming it.
  let settings = login_support.servers_settings_over(spawns: key)
  let tables = settings.game.settings().tables
  let #(dungeons, events) = stored_dungeons(database)
  assert table_store.content_of(tables:, table: dungeon.content_table, id: 0)
    == dungeons
    as "the settings' tables read the built dungeons"
  assert table_store.content_of(
      tables:,
      table: dungeon_event.content_table,
      id: 0,
    )
    == events
    as "the settings' tables read the built dungeons' events"
  assert tables
    == table_store.with_content(tables: character_tables.shared(), key:)
    as "the settings' tables hold the key of the load they started from"
  assert set.contains(settings.game.settings().held_objectives, 12_547)
    as "migration 0034's first held objective (12547) is in the settings the load's key gave"
  assert set.contains(settings.game.settings().arrival_objectives, 4770)
    as "migration 0038's Tower objective (4770) is in the settings the load's key gave"
  assert settings.game.settings().tutorial_chain
    == content_tutorial_quest.chain(key:)
    as "the settings carry the tutorial chain the load put"
}

pub fn the_helpers_content_terms_equal_the_loads_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  let loaded_terms = content_support.terms(key)
  let helped_terms = content_support.terms(spawn_support.key_without_spawns())
  assert loaded_terms != []
    as "the load's content terms are found in the store; a changed store layout would empty both lists"
  assert list.filter(loaded_terms, fn(term) {
      !list.contains(helped_terms, term)
    })
    |> list.map(term_name)
    == []
    as "a content term the load puts and the test helper does not: add it to spawn_support's puts"
  assert list.filter(helped_terms, fn(term) {
      !list.contains(loaded_terms, term)
    })
    |> list.map(term_name)
    == []
    as "a content term the test helper puts and the load does not"
}

/// A content term as `data/table/id`, for a failure that names it.
fn term_name(term: #(String, Int)) -> String {
  term.0 <> "/" <> int.to_string(term.1)
}

pub fn a_refused_kind_row_does_not_hide_a_refused_spawn_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "insert into creature_kind (creature_id, respawn_ms, attack_spell4_id, attack_interval_ms, source) values (200001, 5000, 5649, 1500, 'server_choice')",
  )
  content_support.change(database:, sql: bad_row(row: 1, creature: 200_002))
  let #(loaded, _key) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = loaded
    as "the refused rows stop the start"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.rule) })
    == [
      #("spawn", "Creature2 200002 has no row"),
      #("creature_kind", "the client's Creature2 table has no such creature"),
    ]
    as "the spawns are checked with the kinds the load took, so one start names both bad rows"
  // The kinds the spawns are checked with when a kind row is refused (`taken`) still hold the
  // creatures that never strike, so a refused kind row does not make one of them fight again.
  let default_row =
    creature_kind.Row(
      creature_id: 0,
      respawn_ms: 60_000,
      attack_spell4_id: 5649,
      attack_interval_ms: 1500,
      guard: None,
    )
  let assert Ok(taken) =
    creature_kind.taken(
      boss_rows: [],
      rows: [
        default_row,
        creature_kind.Row(..default_row, creature_id: 200_001),
      ],
      special_rows: [],
      auto_attack_rows: [],
      no_strike: set.from_list([73_464]),
      tables: character_tables.content_tables(),
    )
    as "the default row is taken, the refused row is left out"
  assert creature_kind.never_strikes(kinds: taken, creature2_id: 73_464)
    as "the creature in the no-strike set still never strikes"
  assert !creature_kind.never_strikes(kinds: taken, creature2_id: 73_465)
    as "a creature outside the set does"
}

pub fn a_database_that_answers_late_is_waited_for_and_loaded_from_test() -> Nil {
  use <- owned_test.run(60_000)
  // The probe finds the database away for its first five asks, as a database that
  // is still starting is, and then asks the pool: no wall-clock wait, and a
  // window of 100 ms that passes with no answer, which the load warns about and
  // asks again after.
  let database = database_support.new_database(on: database_support.shared())
  let away = process.new_subject()
  list.each(list.repeat(Nil, 5), fn(_) { process.send(away, Nil) })
  let #(loaded, key) =
    content_support.load_asking(
      database:,
      ask: readiness.Settings(within_ms: 100, attempt_ms: 500, pause_ms: 50),
      probe: fn(db) {
        fn(reply) {
          case
            already_there.look(
              away,
              because: "this test filled away before the load, and the probe the load runs here takes from it",
            )
          {
            Ok(Nil) -> Error(Nil)
            Error(Nil) -> content.pool_probe(db)(reply)
          }
        }
      },
    )
  assert loaded == Ok(Nil)
    as "the load asked again until the database answered, and then loaded it"
  assert already_there.look(
      away,
      because: "this test filled away before the load, and the load returned in this process after its five probes took theirs",
    )
    == Error(Nil)
    as "it was told five times that the database was away"
  assert dict.size(content_spawn.world(key:, world_id: 3460).by_id)
    == 27 + 12 + 4 + 6
    as "the 27 stored spawns, the 16 kill-placed ones and the 6 talk, use and receiver stands that start"
}

pub fn a_database_whose_migrations_differ_stops_the_load_with_the_difference_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "delete from schema_migration where name = '0008_spawn'",
  )
  let #(loaded, _key) = content_support.load(database:)
  assert loaded
    == Error(content.MigrationsDiffer(migration.NotApplied(name: "0008_spawn")))
    as "the database has not run the migration 0008_spawn"
}

pub fn two_refused_rows_are_both_logged_with_table_id_and_rule_and_stop_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(database:, sql: bad_row(row: 1, creature: 200_001))
  content_support.change(database:, sql: bad_row(row: 2, creature: 200_002))
  content_support.change(
    database:,
    sql: "update dungeon_pad set landing_location_id = 999999 where creature_id = 42801",
  )
  let lines = process.new_subject()
  let capture = log_capture.start_all(into: lines)
  let #(loaded, _key) = content_support.load(database:)
  log_capture.stop(capture)
  let assert Error(content.Refused(refusals:)) = loaded
    as "bad rows stop the load"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.rule) })
    == [
      #("spawn", "Creature2 200001 has no row"),
      #("spawn", "Creature2 200002 has no row"),
      #("dungeon_pad", "WorldLocation2 999999 has no row"),
    ]
    as "every bad row is refused, each naming the table and the rule: a refused dungeon hides no other row"
  assert list.all(refusals, fn(refused) {
    case refused.row {
      refusal.RowId(id:) -> id > 0
      refusal.RowName(name:) -> name == "1271/42801"
    }
  })
  let logged =
    already_there.drained(
      lines,
      because: "content.load logged in this process, and it has returned",
    )
    |> list.map(fn(line) { line.1 })
    |> list.filter(string.contains(_, "is refused"))
  assert list.length(logged) == 3
    && list.all(refusals, fn(refused) {
      list.contains(logged, refusal.describe(refused))
    })
    as "every refusal is logged before the start stops"
  assert refusal.describe(Refusal(
      table: "spawn",
      row: refusal.RowId(5),
      rule: "a rule",
    ))
    == "the table spawn row 5 is refused: a rule"
}

pub fn a_stored_spawn_at_the_first_placed_id_stops_the_load_naming_it_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("serial")
  // The spawns the server places for a quest take the ids from 1,000,000,000 up, so a stored
  // row at that id could be taken for one (`objective_spawn`). The row is a copy of a
  // migrated one, so the id is the only thing wrong with it.
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "insert into spawn (id, source, source_row, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) overriding system value select 1000000000, 'world_database', 999999999, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id from spawn order by id limit 1",
  )
  let lines = process.new_subject()
  let capture = log_capture.start_all(into: lines)
  let #(loaded, _key) = content_support.load(database:)
  log_capture.stop(capture)
  let assert Error(content.Refused(refusals:)) = loaded
    as "a stored spawn at the first placed id stops the start"
  assert refusals
    == [
      Refusal(
        table: "spawn",
        row: refusal.RowId(1_000_000_000),
        rule: "its id is at or above 1000000000, where the spawns the server places begin",
      ),
    ]
    as "the refusal names the table, the row's id and the rule"
  assert list.any(
    already_there.drained(
      lines,
      because: "content.load logged in this process, and it has returned",
    ),
    fn(line) {
      line.1
      == "the table spawn row 1000000000 is refused: its id is at or above 1000000000, where the spawns the server places begin"
    },
  )
    as "the refusal is logged before the start stops"
}

pub fn the_load_places_a_collect_creature_in_a_world_that_holds_a_stored_row_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 3503's objective 4511 (a type 4 collect objective, marker 7751 in World 22) is linked
  // by Creature2 11277. The migrated database holds no row in World 22 until this one: then
  // the load places the creature there, and its id is in the ids term.
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: row_in(world: 22, row: 1, creature: 73_464),
  )
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "the database loads"
  let world = content_spawn.world(key:, world_id: 22)
  let standing =
    list.append(
      list.map(dict.values(world.by_id), fn(one) { one.creature_id }),
      list.map(dict.values(world.objects), fn(one) { one.creature_id }),
    )
  assert list.count(standing, fn(creature) { creature == Creature2Id(11_277) })
    == 1
    as "the collect creature stands in World 22's term"
  let ids = content_spawn.loaded_spawns(key:).ids
  assert list.all(dict.keys(world.objects), fn(id) { set.contains(ids, id) })
    as "the objects of World 22 have their ids in the ids term"
  assert list.any(set.to_list(ids), fn(id) {
    let SpawnId(number) = id
    number >= 1_000_000_000
  })
    as "a placed id is in the term"
}

/// The spawns of World 51 the load holds when the migrated database also holds these rows.
fn world_51_after(
  sql sql: String,
) -> dict.Dict(spawn_id.SpawnId, creature_spawn.Spawn) {
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(database:, sql:)
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "the database loads"
  content_spawn.world(key:, world_id: 51).by_id
}

pub fn a_stored_row_of_another_source_wins_over_a_computed_receiver_stand_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 4961's receiver is Creature2 17946, and its circle (WorldLocation2 13029) is in
  // World 51 at (5211.09961, -884.20428, -2336.36914). The migrated database holds no row of
  // World 51: one row of a creature that serves no quest there makes the world a held one, and
  // the load computes the receiver's stand at the circle. A row of the receiver itself, whose
  // source is a retail record and not the world database, serves it, and the load computes no
  // stand beside it.
  let holding = row_in(world: 51, row: 1, creature: 73_464)
  let retail =
    "insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) values ('retail_record', 0, 17946, 51, 0, 0, 0, 0, 0, 0, 0, 27877, 0, 1441, 1441, 0, 0)"
  let computed = world_51_after(sql: holding)
  let assert [stand] =
    list.filter(dict.values(computed), fn(one) {
      one.creature_id == Creature2Id(17_946)
    })
    as "with no row of it the receiver stands once in World 51"
  assert float.absolute_value(start_place.x(stand.place) -. 5211.09961) <. 0.01
    as "at its circle's centre, x"
  assert float.absolute_value(start_place.z(stand.place) -. -2336.36914) <. 0.01
    as "at its circle's centre, z"
  let served = world_51_after(sql: holding <> "; " <> retail)
  let assert [stored] =
    list.filter(dict.values(served), fn(one) {
      one.creature_id == Creature2Id(17_946)
    })
    as "with a retail row of it the receiver stands once, and only once, in World 51"
  assert start_place.x(stored.place) == 0.0
    && start_place.z(stored.place) == 0.0
    as "at the retail row's place, not at the circle"
}

pub fn the_load_puts_every_stored_and_placed_spawn_id_in_the_ids_term_test() -> Nil {
  use <- owned_test.run(10_000)
  // The migrated database holds the 27 Virtual Defense Daguns of World 3460 and the Coldburrow
  // Xenobreeder of World 426; the load places the creatures of the quest markers in those two
  // worlds that no stored row serves, and every placed row there starts
  // (`a_database_that_answers_late_is_waited_for_and_loaded_from_test` counts the started); it
  // places the talk, use and choice stands and the checklist units of other worlds' circles
  // too, which start nowhere.
  // The ids term holds every stored row's id and every placed row's, started or not, so a
  // quest's used objects of either are kept. The fixture holds the whole PublicEvent table and the
  // rows it reaches, so marker 9200 (World 426, the anchor of PublicEvent 154) is read and
  // objective 4535 places Creature2 12526 there, one of the started rows.
  let database = database_support.new_database(on: database_support.shared())
  content_support.empty_later_places(database:)
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  let ids = content_spawn.loaded_spawns(key:).ids
  let stored = content_support.stored_spawns(database:)
  assert stored != []
  assert list.all(stored, fn(row) { set.contains(ids, row.id) })
    as "every stored row's id is in the term"
  let started =
    list.flat_map([426, 3460], fn(world_id) {
      let world = content_spawn.world(key:, world_id:)
      list.append(dict.keys(world.by_id), dict.keys(world.objects))
    })
  assert list.all(started, fn(id) { set.contains(ids, id) })
    as "every spawn and object of the two worlds' terms has its id in the ids term"
  let above_the_stored = fn(ids: List(spawn_id.SpawnId)) {
    list.filter(ids, fn(id) {
      let SpawnId(number) = id
      number >= 1_000_000_000
    })
    |> list.sort(fn(a, b) {
      let SpawnId(a) = a
      let SpawnId(b) = b
      int.compare(a, b)
    })
  }
  let placed_ids = above_the_stored(set.to_list(ids))
  assert list.all(above_the_stored(started), fn(id) {
    list.contains(placed_ids, id)
  })
    as "each placed row the two worlds' terms hold is in the term"
  assert list.length(placed_ids) > list.length(above_the_stored(started))
    as "the term also holds the placed ids of the other worlds' circles, which start in no term of these two"
  assert above_the_stored(started) != []
    as "the load places rows in the migrated database's worlds"
}

pub fn a_query_that_fails_stops_the_load_with_the_databases_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "alter table spawn rename column x to east",
  )
  let #(loaded, _key) = content_support.load(database:)
  let assert Error(content.QueryFailed(table: "spawn", reason:)) = loaded
    as "a failed query stops the load"
  assert string.contains(reason, "undefined_column")
    as { "the database's reason is named: " <> reason }
}

/// The spawn table is read in pages, and the page that ran out of time must be told from the
/// import record's read: a log that says only "the query timed out" does not tell a read of the
/// first page from a read of the 40th, nor a 1 ms wait from a 5,000 ms one (the world-data part's
/// failure that no log could place). The wait is cut to 1 ms by Postgres's `lock_timeout` on the
/// load's own pool, with the table locked by another connection, because the query the load runs
/// is generated and takes no timeout of its own. Evidence: the failing job's log (a page of the
/// spawn table gave "the query timed out") and `content_spawn.rows`, which reads page after page.
/// Only page 1 is tested: no seam makes page 2 fail and page 1 not, so the page number's step from
/// one page to the next is read in `content_spawn.rows`, not tested here.
pub fn spawn_load_error_names_the_query_and_the_page_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let assert Error(content.QueryFailed(table: "spawn", reason: page_reason)) =
    content_support.load_while_locked(database:, table: "spawn")
    as "a page that waits past the limit stops the load"
  assert string.starts_with(page_reason, "page 1 after world 0 spawn 0 took ")
    as {
      "the reason names the page and the key it starts after: " <> page_reason
    }
  let #(elapsed_ms, database_reason) = elapsed_in(page_reason)
  assert elapsed_ms >= 1
    as { "the page waited the 1 ms before it failed: " <> page_reason }
  assert string.contains(database_reason, "lock_not_available")
    as { "the database's reason follows: " <> page_reason }
  let assert Error(content.QueryFailed(table: "spawn", reason: import_reason)) =
    content_support.load_while_locked(database:, table: "content_import")
    as "an import record that waits past the limit stops the load"
  assert string.starts_with(import_reason, "the import record took ")
    as { "the reason names the import record: " <> import_reason }
  assert !string.contains(import_reason, "page")
    as { "the import record is not named as a page: " <> import_reason }
  let #(import_ms, _) = elapsed_in(import_reason)
  assert import_ms >= 1
    as {
      "the import record waited the 1 ms before it failed: " <> import_reason
    }
}

/// The milliseconds a reason says its query took, in "... took N ms: REASON", and what follows.
fn elapsed_in(reason: String) -> #(Int, String) {
  let assert Ok(#(_, after)) = string.split_once(reason, " took ")
    as { "the reason says how long the query took: " <> reason }
  let assert Ok(#(milliseconds, database_reason)) =
    string.split_once(after, " ms: ")
    as { "the time is in milliseconds, then the database's reason: " <> reason }
  let assert Ok(elapsed) = int.parse(milliseconds)
    as { "the time is a number: " <> reason }
  #(elapsed, database_reason)
}

/// Pins what pgo's deadline counts, which decides what "the query timed out" means: the time from
/// the start of the connection checkout, the wait for the connection included. A query of 2,000
/// ms is answered inside a deadline of 3,000 ms when the connection is free; the same query,
/// behind a holder that keeps the only connection for 2,000 ms, is cut off at 3,000 ms with
/// `QueryTimeout`, after 1,000 ms of running; had the wait not counted, it would have finished at
/// 4,000 ms. Each side of the deadline is 1,000 ms away, so a slow machine's scheduling does not
/// move the query across it. A reader of the failing job's log would otherwise take the error for
/// a slow query. Evidence: `pgo_pool.erl` (`checkout` reads the clock and `abs_timeout` adds the
/// timeout to it, before the queue is entered; `start_deadline` arms the holder's timer to that
/// time, and `handle_info` closes the connection when it fires, which pog reports as
/// `QueryTimeout`) and pog's `execute`, which passes the query's timeout as the checkout's. A
/// wait that outlasts the deadline is another error, `ConnectionUnavailable`, from the queue; the
/// pool's queue interval (`database_support.config`) is far longer than this wait, so the queue
/// does not give up first.
pub fn page_deadline_counts_the_wait_for_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let db = content_support.connect(database:)
  let deadline_ms = 3000
  let wait_ms = 2000
  let ask = fn() {
    pog.query("select 1 from pg_sleep(2)")
    |> pog.timeout(deadline_ms)
    |> pog.execute(db)
    |> result.replace(Nil)
  }
  assert ask() == Ok(Nil)
    as "a query of 2,000 ms is answered inside a deadline of 3,000 ms when the connection is free"
  let held = content_support.hold(db:, under: fn(_connection) { Nil })
  let _timer =
    process.spawn(fn() {
      process.sleep(wait_ms)
      process.send(held.release, Nil)
    })
  let refused = ask()
  open_wait.received(from: held.ended, what: "the connection to be let go")
  assert refused == Error(pog.QueryTimeout)
    as "the same query is cut off when the wait for the connection has used part of its deadline"
}

pub fn a_missing_and_an_unknown_game_number_stop_the_load_each_named_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "delete from game_number where name = 'leash_range'",
  )
  // The table refuses a name nobody listed, so the name is listed first (a new
  // name is one insert, migration 0014); the server still has no use for it.
  content_support.change(
    database:,
    sql: "insert into game_number_name (name, unit) values ('evade_range', 'units')",
  )
  content_support.change(
    database:,
    sql: "insert into game_number (name, value, unit, source) values ('evade_range', 30, 'units', 'server_choice')",
  )
  let #(loaded, _key) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = loaded
    as "a game number the server does not know, or one it reads and does not find, stops the start (the design of step F, section 2)"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.row) })
    == [
      #("game_number", refusal.RowName("evade_range")),
      #("game_number", refusal.RowName("leash_range")),
    ]
    as "each refusal names the table and the number by its name"
}

pub fn a_missing_armor_refill_time_stops_the_load_named_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "delete from game_number where name = 'interrupt_armor_refill_ms'",
  )
  let #(loaded, _key) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = loaded
    as "a creature that cannot refill its armor stops the start (migration 0016)"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.row) })
    == [#("game_number", refusal.RowName("interrupt_armor_refill_ms"))]
}

pub fn the_load_puts_each_playable_classs_resource_in_a_term_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  let assert Ok(stalker) =
    class_resource.of_class(
      classes: content_class_resource.classes(key:),
      class_id: ClassId(5),
    )
    as "migration 0011 holds the Stalker's rows"
  assert stalker
    == class_resource.Resource(
      slot: 3,
      vitals: [5, 13, 13, 12, 9, 10, 11, 16],
      max: 100.0,
      start: 100.0,
      regen: option.Some(class_resource.Regen(per_tick: 7.0, tick_ms: 1000)),
      refill_after_combat_ms: option.None,
      drain: option.None,
      empty_after_combat_ms: option.None,
      focus: option.None,
    )
    as "the design: Suit Power in slot 3, 100, full at the start, +7 each second"
}

pub fn a_playable_class_with_no_max_row_stops_the_load_naming_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "delete from class_resource where class_id = 3 and name = 'max'",
  )
  let #(loaded, _key) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = loaded
    as "a playable class with no maximum stops the start (the design, test 14)"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.row) })
    == [#("class_resource", refusal.RowName("3 max"))]
}

pub fn a_class_missing_the_rows_of_its_refill_stops_the_load_naming_each_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "delete from class_resource where (class_id = 4 and name = 'refill_after_combat_ms') or (class_id = 5 and name like 'regen%') or (class_id = 7 and name = 'regen_amount')",
  )
  let #(loaded, _key) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = loaded
    as "the Medic's refill, the Stalker's and the Spellslinger's regeneration each need their rows (the design's values table): a class that would never refill stops the start"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.row) })
    == [
      #("class_resource", refusal.RowName("4 refill_after_combat_ms")),
      #("class_resource", refusal.RowName("5 regen_amount")),
      #("class_resource", refusal.RowName("5 regen_period_ms")),
      #("class_resource", refusal.RowName("5 regen_tick_ms")),
      #("class_resource", refusal.RowName("7 regen_amount")),
    ]
    as "each missing row is named by its class and number"
}

pub fn the_load_puts_the_servers_proxies_in_a_term_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  assert server_proxy_support.changes(
    proxies: content_server_proxy.proxies(key:),
    plans: spell_plan.plans(character_tables.content_tables()),
    base: 26_468,
  )
    as "migration 0018's seed row, Pulse Blast's go 1 casting 42148, is selected over the committed spell trees and kept"
}

pub fn the_load_puts_the_zones_welcomes_from_the_seed_in_a_term_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  let welcomes = content_zone_welcome.zone_welcomes(key:)
  assert zone_welcome.on_terrain_loaded(welcomes:, world_zone_id: 648)
    == [Frame(message_id: 0x0179, body: <<0x4c, 0x01, 0x00, 0x00>>)]
    as "migration 0020 seeds WorldZone 35 with Tutorial 332 (the Northern Wilds welcome), and 648 Landing Site's parent is 35; 0x179 carries 332 in 32 bits, least significant byte first"
}

pub fn the_tutorial_chain_loads_from_the_migration_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  let chain = content_tutorial_quest.chain(key:)
  assert tutorial_support.order(chain:, faction_enum: 0)
    == [10_513, 10_527, 10_518, 10_529]
    as "migration 0031's Exile rows, each following the one before: Navigating Nexus part 1 and 2, The Face of the Enemy, and its closing talk to Dorian Walker"
  assert tutorial_support.order(chain:, faction_enum: 1)
    == [10_521, 10_532, 10_524, 10_533]
    as "migration 0031's Dominion rows, the same four quests of the Dominion"
}

pub fn the_projector_landings_load_from_the_migration_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  let landings = content_projector_landing.landings(key:)
  let zone_of = fn(creature, faction) {
    let assert Ok(place) =
      projector.landing(
        landings:,
        creature_id: Creature2Id(creature),
        faction_id: faction,
        link: activate.OpenLink,
      )
      as "migration 0032 seeds a landing for each projector and faction"
    start_place.world_zone_id(place)
  }
  assert [
      zone_of(73_735, faction_level.exile_faction),
      zone_of(73_735, faction_level.dominion_faction),
      zone_of(73_741, faction_level.exile_faction),
      zone_of(73_741, faction_level.dominion_faction),
      zone_of(73_743, faction_level.exile_faction),
      zone_of(73_743, faction_level.dominion_faction),
      zone_of(73_745, faction_level.exile_faction),
      zone_of(73_745, faction_level.dominion_faction),
    ]
    == [5967, 5967, 5969, 5969, 5968, 5968, 5998, 5999]
    as "WorldLocation2 51615, 51617, 51616 and the Exile's 51658 and the Dominion's 51657: the Combat, Housing, Mission and Cryo projectors' zones"
}

pub fn a_server_proxy_row_that_cannot_be_planned_stops_the_load_naming_each_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "insert into server_proxy (spell4_base_id, phase, spell4_id, source) values (99999, 0, 42148, 'server_choice'), (26468, 2, 42148, 'server_choice'), (26468, 0, 99999, 'server_choice')",
  )
  let #(loaded, _key) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = loaded
    as "a row that names no plan, no go or no spell stops the start (the design, tests 10 to 12)"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.row) })
    == [
      #("server_proxy", refusal.RowName("26468 0 99999")),
      #("server_proxy", refusal.RowName("26468 2 42148")),
      #("server_proxy", refusal.RowName("99999 0 42148")),
    ]
    as "each bad row is named by its key, in the table's key order, and the seed row is not"
  // A held tier plays its own plan, so the seed row (Pulse Blast 26468, go 1, spell 42148) must
  // hold in the plan of every tier. Each case edits the rows of tier 2 (Spell4 53409, whose
  // Proxy 126783 starts the damage spell 56145) and the load of the proxies names the row and
  // the tier.
  list.each(
    [
      #(
        "a tier whose plan has no go 1: its second SpellPhase row (10284) belongs to no spell",
        [
          #("SpellPhase", 10_284, [#("spell4IdOwner", planted_table.Integer(0))]),
        ],
        "is not a go",
      ),
      #(
        "a tier whose root starts its damage spell after a delay, so no Proxy starts a child at once for the server's Proxy to go with",
        [
          #("Spell4Effects", 126_783, [#("delayTime", planted_table.Integer(1))]),
        ],
        "starts no spell at once",
      ),
    ],
    fn(case_) {
      let #(why, edits, sentence) = case_
      let refused =
        fixture_tables.changes(edits:, body: fn(tables) {
          server_proxy.select(
            rows: [spell_tables.volatility_row()],
            tables:,
            plans: spell_plan.plans(tables:),
          )
        })
      let assert Error([refused]) = refused as why
      assert refused.row == refusal.RowName("26468 1 42148") as why
      assert string.contains(refused.rule, "tier 2")
        && string.contains(refused.rule, "53409")
        && string.contains(refused.rule, sentence)
        as { why <> ": " <> refused.rule }
    },
  )
}

pub fn the_load_puts_a_manifest_holding_the_content_import_digest_and_row_count_of_the_spawn_file_test() -> Nil {
  use <- owned_test.run(60_000)
  let migrated = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database: migrated)
  assert loaded == Ok(Nil)
  assert manifest.of(key) == None
    as "a database with only the migrations' rows holds no import record of the spawn file, so there is no manifest"
  let imported = database_support.new_database(on: database_support.shared())
  content_support.plant_import(
    database: imported,
    sha256: content_support.planted_sha,
  )
  let #(loaded, key) = content_support.load(database: imported)
  assert loaded == Ok(Nil)
  let assert Some(found) = manifest.of(key)
    as "a database that holds the import record gives a manifest"
  assert found.spawn_sha256 == content_support.planted_sha
    && found.spawn_rows == 77_794
    as "the file's digest and row count are the content_import row's"
  let stored = content_support.stored_spawns(database: imported)
  assert found.rows_sha256 == content_spawn.rows_digest(rows: stored)
    && manifest.is_sha256(found.rows_sha256)
    as "the rows digest is of every row the load's query returned, in the order it returned them"
  let assert Ok(grounds) =
    content_terrain.grounds(
      tables: character_tables.content_tables(),
      rows: stored,
      read: terrain_support.flat_reader(),
    )
    as "the flat ground the load read"
  assert found.ground_sha256
    == content_terrain.digest(
      tables: character_tables.content_tables(),
      grounds:,
    )
    && manifest.is_sha256(found.ground_sha256)
    as "the ground digest is of the files the load read"
  let changed = content_spawn.rows_digest(rows: list.drop(stored, 1))
  assert changed != found.rows_sha256 as "a row fewer is another digest"
  let assert Ok(routes) =
    content_spawn_route.rows(content_support.connect(database: imported))
    as "the route rows read"
  assert found.routes_sha256 == content_spawn_route.rows_digest(rows: routes)
    && manifest.is_sha256(found.routes_sha256)
    as "the routes digest is of every route row the load's query returned"
  let one =
    SpawnRoute(
      spawn_id: 1,
      world_id: 3460,
      spline_id: 7,
      mode: 1,
      speed: 5.0,
      offset: #(0.0, 0.0, 0.0),
    )
  let digests =
    list.map(
      [
        [],
        [one],
        [SpawnRoute(..one, spawn_id: 2)],
        [SpawnRoute(..one, world_id: 51)],
        [SpawnRoute(..one, spline_id: 8)],
        [SpawnRoute(..one, mode: 2)],
        [SpawnRoute(..one, speed: 5.5)],
        [SpawnRoute(..one, offset: #(1.0, 0.0, 0.0))],
        [SpawnRoute(..one, offset: #(0.0, 1.0, 0.0))],
        [SpawnRoute(..one, offset: #(0.0, 0.0, 1.0))],
        [one, one],
      ],
      fn(rows) { content_spawn_route.rows_digest(rows:) },
    )
  assert list.length(list.unique(digests)) == list.length(digests)
    as "a route row added, or any one field of it changed, is another digest"
}

pub fn a_route_row_whose_spline_the_client_lacks_stops_the_load_naming_its_spawn_and_spline_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let spawn_id =
    content_support.count(database:, sql: "select min(id) from spawn")
  content_support.change(
    database:,
    sql: "insert into spawn_route (spawn_id, spline_id, mode, speed, offset_x, offset_y, offset_z) values ("
      <> int.to_string(spawn_id)
      <> ", 999999, 1, 5, 0, 0, 0)",
  )
  let #(loaded, _key) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = loaded
    as "a route over a spline the client's tables lack stops the start"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.row) })
    == [#("spawn_route", refusal.RowId(spawn_id))]
    as "the one refusal names the table and the spawn"
  let assert [refused] = refusals as "one refusal"
  assert string.contains(refused.rule, "999999")
    && string.contains(refused.rule, "no Spline2 row")
    as "and the rule names the spline"
}

pub fn a_route_row_whose_spawn_stands_off_its_spline_stops_the_load_naming_its_spawn_and_spline_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  // A spawn of World 3460 that has no route of the fixture, put on the fixture's spline 22868 (of World 3460), whose
  // nodes are far from it.
  let spawn_id =
    content_support.count(
      database:,
      sql: "select min(id) from spawn where world_id = 3460 and id not in (29113, 29114, 29115)",
    )
  content_support.change(
    database:,
    sql: "insert into spawn_route (spawn_id, spline_id, mode, speed, offset_x, offset_y, offset_z) values ("
      <> int.to_string(spawn_id)
      <> ", 22868, 1, 5, 0, 0, 0)",
  )
  let #(loaded, _key) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = loaded
    as "a spawn off its route stops the start"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.row) })
    == [#("spawn_route", refusal.RowId(spawn_id))]
    as "the one refusal names the table and the spawn"
  let assert [refused] = refusals as "one refusal"
  assert string.contains(refused.rule, "22868")
    && string.contains(refused.rule, "does not stand on its spline")
    as "and the rule names the spline and the distance"
}

pub fn the_real_routes_load_into_the_book_beside_their_spawns_and_the_manifest_holds_their_digest_test() -> Nil {
  // deadline: the import and the load of the whole world, shared with the test above
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_content(),
    whole_data.route_data(),
  ])
  let content = world_content_support.world_content()
  let book = creature_route_book.stored(key: content.key)
  let in_file = list.length(route_world_data.lines_of(file: "spawn_spline.tsv"))
  assert creature_route_book.size(book:) == in_file + 20
    as "every row of spawn_spline.tsv and each of the 20 lifts the migrations add is a route of the book: the load refused none and dropped none"
  let routed_in_426 =
    content_spawn.world(key: content.key, world_id: 426).by_id
    |> dict.keys
    |> list.filter(fn(id) {
      let SpawnId(number) = id
      creature_route_book.route(book:, spawn_id: number) != Error(Nil)
    })
  assert routed_in_426 != []
    as "a creature of World 426 started with a route, so the map finds it by the route's sphere"
  assert manifest.is_sha256(content.manifest.routes_sha256)
    && content.manifest.routes_sha256 != content.manifest.rows_sha256
    as "the manifest holds a digest of the route rows beside the spawn rows' digest"
}

/// The file `session.sh` applies to the run's database before the server starts.
const empty_world_content_sql =
  ".claude/skills/playing-live/scripts/empty_world_content.sql"

pub fn the_run_database_the_script_empties_gives_a_load_with_no_manifest_and_no_spawns_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.plant_import(database:, sha256: content_support.planted_sha)
  assert content_support.count(database:, sql: "select count(*) from spawn") > 0
    as "the migrated database holds spawn rows before the script's file is applied"
  let assert Ok(_) =
    database_support.psql(
      with: database_support.settings(),
      database:,
      arguments: ["-v", "ON_ERROR_STOP=1", "-f", empty_world_content_sql],
    )
    as "the file session.sh applies ran on the database"
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a database with no world content loads"
  assert manifest.of(key) == None
    as "no import record of the spawn file is left, so the recording's game header holds no content manifest the replay would check"
  assert content_support.count(database:, sql: "select count(*) from spawn")
    == 0
    as "no spawn row is left"
  assert dict.size(content_spawn.world(key:, world_id: 3460).by_id) == 0
    as "the load puts no spawn in the world's term"
}

pub fn a_load_whose_spawn_import_changes_between_its_two_reads_of_the_content_import_row_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.plant_import(database:, sha256: content_support.planted_sha)
  // The import record is a view over the planted row whose sha256 is the planted one on
  // its odd reads and the changed one on its even reads (a sequence counts them), so the
  // load's first read of the record gives the old row and its second the new one, with
  // no lock and no wait between them.
  content_support.change(
    database:,
    sql: "alter table content_import rename to content_import_planted;
create sequence content_import_reads;
create view content_import as select file, rows, imported_at, case when nextval('content_import_reads') % 2 = 1 then sha256 else '" <> content_support.changed_sha <> "' end as sha256 from content_import_planted",
  )
  let #(loaded, key) = content_support.load(database:)
  let assert Error(content.SpawnImportChanged(before:, after:)) = loaded
    as "an import that changed while the load read is refused"
  assert before
    == Some(content_spawn.Import(
      sha256: content_support.planted_sha,
      rows: 77_794,
    ))
    && after
    == Some(content_spawn.Import(
      sha256: content_support.changed_sha,
      rows: 77_794,
    ))
    as "the refusal holds both records"
  let sentence = content.describe(content.SpawnImportChanged(before:, after:))
  assert string.contains(sentence, content_support.planted_sha)
    && string.contains(sentence, content_support.changed_sha)
    as "the start stops with both digests"
  assert content_support.terms(key) == [] as "a refused load puts no term"
}

pub fn the_load_holds_every_row_the_giver_import_wrote_test() -> Nil {
  // deadline: this test's own load takes about 27 s; the database it reads is built once for the run
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(retail_giver_support.jabbithole_present())
  // The written rows are counted over the spawn.tsv the pin names, as the test above.
  use <- unitest.guard(
    world_content_support.spawn_file_sha256()
    == world_content_support.pinned_spawn_sha256,
  )
  // The load over the world database after the giver import has written its rows: the counted
  // stands (`retail_giver_support.first_position_stands`).
  let after =
    world_content_support.world_content_over(
      database: retail_giver_support.real_written(),
    )
  let written = retail_giver_support.written_ids(database: after.database)
  assert set.size(written) == retail_giver_support.first_position_stands
    as "the import wrote the counted places the giver creatures stand at"
  assert set.is_subset(
    written,
    of: content_spawn.loaded_spawns(key: after.key).ids,
  )
    as "the load holds every written row"
  let without_a_unit =
    content_support.stored_spawns(database: after.database)
    |> list.filter(fn(row) { set.contains(written, row.id) })
    |> list.filter(fn(row) {
      let world = content_spawn.world(key: after.key, world_id: row.world_id)
      !dict.has_key(world.by_id, row.id) && !dict.has_key(world.objects, row.id)
    })
    |> list.map(fn(row) { #(row.world_id, row.creature_id) })
  assert without_a_unit == []
    as "the load starts every written row or sends it as a static object: #(world, creature)"
}

pub fn the_real_world_database_loaded_over_the_clients_whole_tables_gives_world_426_the_spikes_exact_terms_test() -> Nil {
  // deadline: about 20 s measured: the import, the client's tables and the load over the real ground
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  // The terms below were counted over the spawn.tsv the pin names; a republished file
  // is not checked against them, so this test fails on it until the pin and the terms
  // are redone together.
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_content(),
    whole_data.spawn_file_pin(),
  ])
  let content = world_content_support.world_content()
  let key = content.key
  let world = content_spawn.world(key:, world_id: 426)
  assert dict.size(world.by_id) == 456
    as "the creatures standing in World 426: 534 spawn rows of type 0 of the world database, of which the selection starts 439 (9 of them with a captured health of 0, which stand at full), the Xenobreeder of migration 0072, the 6 receivers placed at their circles, and the 4 stands of Creature2 11070, the use step of QuestObjective 4470, at the circles of the talk, use and choice steps, and 6 checklist units"
  assert dict.size(world.objects) == 212
    as "the static objects standing in World 426: the 206 of the click objectives, the one creature of a collect objective placed there, the 2 receivers placed at their circles as static types, and the 3 talk, use and choice stands placed as static types"
  assert set.size(content_spawn.loaded_spawns(key:).ids) == 81_438
    as "the stored and placed spawns of every world: 79,896 before the Dominion places, the one more is the Xenobreeder, the 6 more are the placed Dominion creatures, the 15 more are the creatures of the collect objectives a creature row links that no stored row serves, in a world that holds a stored row, the one fewer is Pyrius Octavian's click row, which the kill row of the same quest serves, the 255 more are the receivers placed at their circles outside World 3460, one for each world, creature and circle, but none at a circle that lies within one circle's radius of another the creature stands at, and the 618 more are the talk, use and choice stands at the circles beyond World 3460, with the same rule and none where a stored row of the creature is in the circle's world, the 96 more are the stored rows of World 1336 (migration 0102), and the 2 more are placed in that world now that it holds stored rows: Creature2 59545 for the kill objective 18148 and Creature2 47082, which receives Quest2 9446, the one more is the plot's exit pad (migration 0103), which brings no placed creature with it, and the 11 more are the doors of World 1336 (migration 0107), the 724 more are the checklist units, the one more is Darkwitch Gurka in World 1336 (migration 0115), the 192 more are the creatures, doors, exits and teleport pads of Stormtalon's Lair and the Sanctuary of the Swordmaiden (156 of migration 0126 and 36 of 0127), the 44 more are the pads of the hidden caves (migration 0124), and the 2 more are placed in the two dungeons' worlds now that they hold stored rows: Doctor Varen (Creature2 16812), who receives a quest, at the start of the Lair, and Silverblade's click row (Creature2 56800) in the Sanctuary, the 89 more are the creatures, doors, exit and lift console of Skullcano (migration 0129), and the one more is the receiver of Quest2 7598 (Creature2 24285), placed at the start of that dungeon now that it holds stored rows, the 34 more are the creatures, objects, doors and exit of Infestation (31 of migration 0138 and 3 of 0139), and the one more is the receiver of Quest2 5346 and 7583 (Creature2 71764), placed aboard its ship now that it holds stored rows, the 429 more are the creatures, objects, exit and doors of Fragment Zero (423 of migration 0147 and 6 of 0148), the 2 more are the placed creatures that link quest 6440's objectives 9915 and 9916, a use that names no creature (Creature2 29398 and 29400), and the one fewer is the click row of objective 9002's pane creature (Creature2 26436), which migration 0137 takes from the click table, and the 99 more are the crates, eggs, recordings and panels of Fragment Zero's bonus goals (migration 0152), and the 7 more are Captain Hugo and the six Skeech that attack him on his way back (migration 0155), and the 187 more are the units of the optional goals of the four open dungeons (migration 0169), and the 3 more are the Calmwater chanters (migration 0184), and the 20 more are the lifts of Grimvault (migration 0186), and the 33 more are the quest creatures and objects of migration 0191, and the 3 more are the starters of three Soldier holdouts (migration 0195), and the 13 more are the Red Caretaker below and the 12 Memory Core Fragments (migration 0199), and the starter of the Defend event of quest 6421 (Creature2 28632, migration 0201) adds none, since its stored row takes the place of the one placed at the circle of QuestObjective 9866, and the 1,347 fewer are the creatures of kill objectives at markers whose zone holds a stored creature of the same group, and the 4 more are the Caretakers of migration 0204"
  assert set.size(content_spawn.reused_unit_objectives(key:)) == 834
    as "the objectives whose unit counts again: 808 of the unit objectives (types 5, 32, 12 and 23, and the cast types 11, 35 and 36; 61 type 5 objectives that no creature links have as many stored units of their reward pane as they count and are none of them; among the 808 are QuestObjective 12639 and 14497 of type 35 and 15042 of type 36), and the 30 collect objectives of a count above 1 whose linked creatures are stored or placed fewer times than the count. QuestObjective 8491 (type 32, count 6) is not one: migration 0191 stores 12 of its datacube fragments. QuestObjective 12954 (type 32, count 6) is not one: migration 0199 stores 12 of its Memory Core Fragments. QuestObjective 9917 (quest 6440, type 12 with data 0, count 3) is not one: it counts its reward pane's Creature2 29058, which has 6 stored rows in World 22. QuestObjectives 6494, 7081, 7940 and 13784 (type 32) are not: a press counts them and their pressed creatures are stored at least as many times as they count"
  let Manifest(spawn_sha256:, spawn_rows:, ..) = content.manifest
  assert spawn_sha256 == world_content_support.pinned_spawn_sha256
    && spawn_rows == 77_794
    as "the manifest is of the file the terms are pinned to"
}

/// Replaces the database's spawn rows with rows at these `#(world_id, id)` keys, in the
/// order given, one row each (the rest of a row is the same for all).
fn plant_spawns(
  database database: String,
  keys keys: List(#(Int, Int)),
) -> Nil {
  content_support.change(
    database:,
    sql: "delete from spawn_stat; delete from spawn;"
      <> case keys {
      [] -> ""
      _ ->
        "insert into spawn (id, source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) overriding system value values "
        <> string.join(
          list.map(keys, fn(key) {
            "("
            <> int.to_string(key.1)
            <> ", 'server_choice', 0, 1, "
            <> int.to_string(key.0)
            <> ", 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0)"
          }),
          ", ",
        )
    },
  )
}

fn paged_keys(
  database database: String,
  page_size page_size: Int,
) -> List(List(#(Int, Int))) {
  let assert Ok(pages) =
    content_spawn.pages(db: content_support.connect(database:), page_size:)
    as "the pages read"
  list.map(pages, fn(page) {
    list.map(page, fn(row) {
      let SpawnId(id) = row.id
      #(row.world_id, id)
    })
  })
}

pub fn the_spawn_table_is_read_in_pages_of_at_most_the_page_size_and_gives_the_rows_of_one_query_in_the_same_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  // 2 pages and 1 row of 4, over two worlds, planted out of order.
  let keys = [
    #(7, 5),
    #(2, 30),
    #(7, 1),
    #(2, 4),
    #(2, 8),
    #(7, 9),
    #(2, 2),
    #(9, 3),
    #(2, 6),
  ]
  plant_spawns(database:, keys:)
  let pages = paged_keys(database:, page_size: 4)
  assert list.all(pages, fn(page) { list.length(page) <= 4 })
    as "no page holds more rows than the page size"
  assert list.length(pages) == 3 as "9 rows of pages of 4 are 3 pages"
  assert list.flatten(pages)
    == list.sort(keys, by: fn(a, b) {
      case int.compare(a.0, b.0) {
        order.Eq -> int.compare(a.1, b.1)
        other -> other
      }
    })
    as "the pages' rows are the table's rows in world and id order"
  assert list.map(content_support.stored_spawns(database:), fn(row) {
      let SpawnId(id) = row.id
      #(row.world_id, id)
    })
    == list.flatten(pages)
    as "the read the load makes gives the pages' rows row for row"
}

pub fn a_page_boundary_inside_a_world_loses_and_repeats_no_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  // Ids are not dense, and the second world's ids are lower than the first's.
  let in_order = [
    #(1, 3),
    #(1, 9),
    #(1, 10),
    #(1, 40),
    #(1, 41),
    #(2, 1),
    #(2, 2),
    #(2, 50),
    #(2, 60),
  ]
  plant_spawns(database:, keys: list.reverse(in_order))
  // Size 2 puts boundaries between two rows of a world and between the worlds' last
  // and first rows (41 | 1 is inside the page of 41 and 1); size 5 puts one exactly
  // between the two worlds.
  let by_two = paged_keys(database:, page_size: 2)
  assert list.all(by_two, fn(page) { list.length(page) <= 2 })
    as "no page holds more rows than the page size"
  assert list.flatten(by_two) == in_order
    as "boundaries inside a world lose no row and repeat none"
  assert paged_keys(database:, page_size: 5)
    == [
      [#(1, 3), #(1, 9), #(1, 10), #(1, 40), #(1, 41)],
      [#(2, 1), #(2, 2), #(2, 50), #(2, 60)],
    ]
    as "a boundary between two worlds lets the next world's lower ids follow"
  assert list.flatten(paged_keys(database:, page_size: 3)) == in_order
    as "a boundary at the end of a world's third row loses no row"
}

pub fn a_table_of_exactly_one_page_and_an_empty_table_both_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  plant_spawns(database:, keys: [])
  assert paged_keys(database:, page_size: 4) == []
    as "an empty table gives no page"
  plant_spawns(database:, keys: [#(1, 1), #(1, 2), #(2, 3), #(2, 4)])
  assert list.map(paged_keys(database:, page_size: 4), list.length) == [4]
    as "a table of exactly one page gives one page and no empty one"
  plant_spawns(database:, keys: [#(1, 1), #(1, 2), #(2, 3), #(2, 4), #(2, 5)])
  assert list.map(paged_keys(database:, page_size: 4), list.length) == [4, 1]
    as "a table of one page and a row gives two pages"
}

pub fn the_content_load_stores_the_flight_book_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a migrated database loads"
  let book =
    flight_book.stored(tables: table_store.with_content(
      tables: character_tables.shared(),
      key:,
    ))
  // Route 7, node 5 to node 6 in World 51: its path is spline 1435 (`TaxiRoute.spline`).
  let assert Ok(path) = flight_book.path(book:, route_id: 7)
    as "the load's book holds the path of route 7"
  assert path.spline_id == 1435 as "the spline nearest the two pads"
}

pub fn a_content_load_over_unstored_tables_holds_checks_smaller_by_the_route_tables_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let tables = character_tables.content_over(tables: character_tables.shared())
  let #(loaded, key) = content_support.load_over(database:, tables:)
  assert loaded == Ok(Nil) as "a migrated database loads"
  let held = content_spawn.summon_checks(key:)
  let whole =
    spawn_support.summon_checks_over(tables: character_tables.shared())
  // Each table on its own, so the size of what the places store takes no part.
  list.each([spline2.entry(), spline2_node.entry()], fn(route_table) {
    let without = fn(checks) {
      literal_area.flat_size(spawn.without_tables(checks:, of: [route_table]))
    }
    assert without(whole) < literal_area.flat_size(whole)
      as "checks that hold a route table shrink when it is dropped"
    assert without(held) == literal_area.flat_size(held)
      as "the checks of the load hold neither, so there is none to drop"
  })
}

/// A stored spawn of Creature2 27669, the staff holder, at faction 1441, showing the one
/// display of its group (Creature2DisplayGroupEntry 22987: group 25561, display 22974).
fn staff_holder_row() -> String {
  row_showing(world: 3460, row: 900, creature: 27_669, display: 22_974)
}

pub fn the_load_gives_a_creature_with_a_weapon_and_no_row_its_shared_attack_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 27669 holds a staff (ItemDisplay 144, Item2Type 50, slot 20) and has no row of
  // any kind in the migrated database; `row_in` stands it at faction 1441, Hostile to Exile
  // (Faction2Relationship 2943). Spell4 34062 is the staff's shared attack.
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(database:, sql: staff_holder_row())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a database with the staff holder's spawn loads"
  let kind =
    creature_kind.kind_of(
      kinds: content_creature_kind.kinds(key:),
      creature2_id: 27_669,
    )
  assert kind.attack_spell4_id == Spell4Id(34_062)
    && kind.alternate_spell4_ids == []
    as "the staff holder strikes with the staff's shared attack, one spell and no alternate"
  assert creature_kind.kind_of(
      kinds: content_creature_kind.kinds(key:),
      creature2_id: 73_465,
    ).attack_spell4_id
    == Spell4Id(5649)
    as "a creature with no weapon keeps the default punch"
  // The same creature with a retail row keeps the row's set.
  let with_rows = database_support.new_database(on: database_support.shared())
  content_support.change(database: with_rows, sql: staff_holder_row())
  list.each([#(5649, 0), #(5652, 1)], fn(row) {
    content_support.change(
      database: with_rows,
      sql: "insert into creature_auto_attack (creature_id, spell4_id, order_index, source, import_id) values (27669, "
        <> int.to_string(row.0)
        <> ", "
        <> int.to_string(row.1)
        <> ", 'retail_record', (select max(id) from retail_record_import))",
    )
  })
  let #(loaded, key) = content_support.load(database: with_rows)
  assert loaded == Ok(Nil) as "a database with the creature's retail rows loads"
  let kept =
    creature_kind.kind_of(
      kinds: content_creature_kind.kinds(key:),
      creature2_id: 27_669,
    )
  assert kept.attack_spell4_id == Spell4Id(5649)
    && kept.alternate_spell4_ids == [Spell4Id(5652)]
    as "a creature with a retail row keeps the row's set, not the guess"
}

pub fn the_load_writes_no_guess_to_the_database_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(database:, sql: staff_holder_row())
  let rows = fn() {
    #(
      content_support.count(
        database:,
        sql: "select count(*) from creature_auto_attack",
      ),
      content_support.count(
        database:,
        sql: "select count(*) from creature_kind",
      ),
    )
  }
  let before = rows()
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "the database loads"
  assert creature_kind.kind_of(
      kinds: content_creature_kind.kinds(key:),
      creature2_id: 27_669,
    ).attack_spell4_id
    == Spell4Id(34_062)
    as "the guess is in the kinds the load put"
  assert rows() == before
    as "and no row of creature_auto_attack or creature_kind was written for it"
}

/// A stored spawn of Creature2 11710, which holds nothing, at faction 1441 (Hostile to Exile),
/// showing a display of its look group 28300 (Creature2DisplayGroupEntry 26392: display 25987).
/// The fixture's Creature2 12487, 12537 and 13277 hold the same group; no row of any kind
/// names any of them in a migrated database.
fn look_candidate_row() -> String {
  row_showing(world: 3460, row: 901, creature: 11_710, display: 25_987)
}

/// One stored retail record row of the creature_auto_attack table for a creature: a live
/// one, or one a run of the import wrote and retired.
fn insert_retail_row(
  database database: String,
  creature creature: Int,
  spell4 spell4: Int,
  order order: Int,
  retired retired: Bool,
) -> Nil {
  insert_import_row(
    database:,
    creature:,
    spell4:,
    order:,
    source: "retail_record",
    retired:,
  )
}

/// One row of the creature_auto_attack table that an import wrote, of the source: a live
/// one, or one a later run retired.
fn insert_import_row(
  database database: String,
  creature creature: Int,
  spell4 spell4: Int,
  order order: Int,
  source source: String,
  retired retired: Bool,
) -> Nil {
  let values =
    int.to_string(creature)
    <> ", "
    <> int.to_string(spell4)
    <> ", "
    <> int.to_string(order)
    <> ", '"
    <> source
    <> "'"
  content_support.change(database:, sql: case retired {
    False ->
      "insert into creature_auto_attack (creature_id, spell4_id, order_index, source) values ("
      <> values
      <> ")"
    True ->
      "with run as (insert into retail_record_import (input_sha256, auto_attacks_added, auto_attacks_retired, auto_attacks_kept, specials_added, specials_retired, specials_kept) values (repeat('a', 64), 0, 1, 0, 0, 0, 0) returning id) "
      <> "insert into creature_auto_attack (creature_id, spell4_id, order_index, source, import_id, retired_by_import) select "
      <> values
      <> ", run.id, run.id from run"
  })
}

/// The spells the kind of a creature loads with, the first and then the alternates.
fn spells_of_load(
  key key: table_store.Key,
  creature creature: Int,
) -> List(Int) {
  let kind =
    creature_kind.kind_of(
      kinds: content_creature_kind.kinds(key:),
      creature2_id: creature,
    )
  [
    kind.attack_spell4_id.value,
    ..list.map(kind.alternate_spell4_ids, fn(spell) { spell.value })
  ]
}

pub fn the_load_gives_a_creature_the_set_its_look_mates_hold_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 12487, 12537 and 13277 hold look group 28300 and the claws' pair in three
  // stored retail rows each; 11710 of the group holds nothing and has no row.
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(database:, sql: look_candidate_row())
  list.each([12_487, 12_537, 13_277], fn(creature) {
    insert_retail_row(
      database:,
      creature:,
      spell4: 2605,
      order: 0,
      retired: False,
    )
    insert_retail_row(
      database:,
      creature:,
      spell4: 2607,
      order: 1,
      retired: False,
    )
  })
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a database with the group's retail rows loads"
  assert spells_of_load(key:, creature: 11_710) == [2605, 2607]
    as "the creature strikes with the claws' pair its look-mates hold, in order"
  // The same creature with a row of its own keeps that row.
  let with_row = database_support.new_database(on: database_support.shared())
  content_support.change(database: with_row, sql: look_candidate_row())
  list.each([12_487, 12_537, 13_277], fn(creature) {
    insert_retail_row(
      database: with_row,
      creature:,
      spell4: 2605,
      order: 0,
      retired: False,
    )
  })
  insert_retail_row(
    database: with_row,
    creature: 11_710,
    spell4: 5649,
    order: 0,
    retired: False,
  )
  insert_retail_row(
    database: with_row,
    creature: 11_710,
    spell4: 5652,
    order: 1,
    retired: False,
  )
  let #(loaded, key) = content_support.load(database: with_row)
  assert loaded == Ok(Nil) as "a database with the creature's own rows loads"
  assert spells_of_load(key:, creature: 11_710) == [5649, 5652]
    as "a creature with a row of its own keeps it, not the look-mates' set"
}

pub fn the_load_writes_no_look_share_guess_to_the_database_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(database:, sql: look_candidate_row())
  insert_retail_row(
    database:,
    creature: 12_487,
    spell4: 2605,
    order: 0,
    retired: False,
  )
  let rows = fn() {
    #(
      content_support.count(
        database:,
        sql: "select count(*) from creature_auto_attack",
      ),
      content_support.count(
        database:,
        sql: "select count(*) from creature_kind",
      ),
    )
  }
  let before = rows()
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "the database loads"
  assert spells_of_load(key:, creature: 11_710) == [2605]
    as "the guess is in the kinds the load put"
  assert rows() == before
    as "and no row of creature_auto_attack or creature_kind was written for it"
}

pub fn a_retail_row_retired_by_an_import_does_not_feed_the_look_share_test() -> Nil {
  use <- owned_test.run(60_000)
  // `load_creature_auto_attacks_of_source.sql` leaves out the rows an import retired, so a retired
  // row is never one a creature's look-mates hold (the real databases hold none, so only a test
  // shows the path).
  let all_retired = database_support.new_database(on: database_support.shared())
  content_support.change(database: all_retired, sql: look_candidate_row())
  list.each([12_487, 12_537], fn(creature) {
    insert_retail_row(
      database: all_retired,
      creature:,
      spell4: 2605,
      order: 0,
      retired: True,
    )
  })
  let #(loaded, key) = content_support.load(database: all_retired)
  assert loaded == Ok(Nil)
    as "a database whose group rows are all retired loads"
  assert spells_of_load(key:, creature: 11_710) == [5649]
    as "with every row of the group retired the creature keeps the punch"
  let one_live = database_support.new_database(on: database_support.shared())
  content_support.change(database: one_live, sql: look_candidate_row())
  insert_retail_row(
    database: one_live,
    creature: 12_487,
    spell4: 2605,
    order: 0,
    retired: False,
  )
  insert_retail_row(
    database: one_live,
    creature: 12_537,
    spell4: 5649,
    order: 0,
    retired: True,
  )
  let #(loaded, key) = content_support.load(database: one_live)
  assert loaded == Ok(Nil) as "a database with a live and a retired row loads"
  assert spells_of_load(key:, creature: 11_710) == [2605]
    as "the live row's set is the group's: the retired row of another set is no mate's"
}

pub fn a_stored_row_of_another_source_does_not_feed_the_look_share_test() -> Nil {
  use <- owned_test.run(60_000)
  // A `world_database` row is a stored row the creature it names keeps, but the look share
  // is a guess from the retail record: only `retail_record` rows feed it.
  let world_row = fn(database) {
    content_support.change(
      database:,
      sql: "insert into creature_auto_attack (creature_id, spell4_id, order_index, source, source_row) values (12487, 5649, 0, 'world_database', 1)",
    )
  }
  let alone = database_support.new_database(on: database_support.shared())
  content_support.change(database: alone, sql: look_candidate_row())
  world_row(alone)
  let #(loaded, key) = content_support.load(database: alone)
  assert loaded == Ok(Nil) as "a database with a world database row loads"
  assert spells_of_load(key:, creature: 12_487) == [5649]
    as "the creature the row names keeps it"
  assert spells_of_load(key:, creature: 11_710) == [5649]
    as "its look-mate takes nothing from it: the punch"
  let with_retail = database_support.new_database(on: database_support.shared())
  content_support.change(database: with_retail, sql: look_candidate_row())
  world_row(with_retail)
  insert_retail_row(
    database: with_retail,
    creature: 12_537,
    spell4: 2605,
    order: 0,
    retired: False,
  )
  let #(loaded, key) = content_support.load(database: with_retail)
  assert loaded == Ok(Nil) as "a database with both sources loads"
  assert spells_of_load(key:, creature: 11_710) == [2605]
    as "the retail creature's set is the group's: the world database row does not make it two sets"
}

/// The load over these tables, with the lines it logs.
fn load_logging(
  database database: String,
  tables tables: table_store.Tables,
) -> #(Result(Nil, content.LoadError), table_store.Key, List(String)) {
  use <- log_capture.at_level(atom.create("info"))
  let lines = process.new_subject()
  let capture = log_capture.start_all(into: lines)
  let #(loaded, key) = content_support.load_over(database:, tables:)
  log_capture.stop(capture)
  let logged =
    already_there.drained(
      lines,
      because: "content.load logged in this process, and it has returned",
    )
    |> list.map(fn(line) { line.1 })
  #(loaded, key, logged)
}

/// How many creatures the load's lines count for this reason with no stored spawn (as
/// punching, except a creature that has an attack row of its own, which the report lists
/// apart from the punches): 0 when no line does.
fn punching_with_no_spawn(
  lines lines: List(String),
  reason reason: creature_attack_guess.Reason,
) -> Int {
  let start = case reason {
    creature_attack_guess.HasRow -> "attack guess, "
    _ -> "attack guess, still punching, "
  }
  let wanted =
    start
    <> creature_attack_guess.describe_reason(reason:)
    <> ", with no stored spawn: "
  case list.find(lines, string.starts_with(_, wanted)) {
    Ok(line) -> content_support.creatures_counted_in(line:)
    Error(Nil) -> 0
  }
}

/// A stored spawn in world 22, the world of the kill objective 10256 whose marker is 40836
/// and whose creature is Creature2 51440 (a staff holder of faction 170, no stored spawn, no
/// row of any kind in a migrated database), so the world holds a spawn and the kill places it.
fn the_world_of_the_kill() -> String {
  row_in(world: 22, row: 1, creature: 73_464)
}

pub fn a_kill_placed_creature_with_a_family_weapon_loads_with_the_guess_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(database:, sql: the_world_of_the_kill())
  let #(loaded, key, lines) =
    load_logging(database:, tables: character_tables.content_tables())
  assert loaded == Ok(Nil) as "the database loads"
  let kind =
    creature_kind.kind_of(
      kinds: content_creature_kind.kinds(key:),
      creature2_id: 51_440,
    )
  assert kind.attack_spell4_id == Spell4Id(34_062)
    && kind.alternate_spell4_ids == []
    as "Creature2 51440 holds a staff and no stored spawn stands it, but the kill objective 10256 places it, so it strikes with the staff's shared attack"
  assert creature_kind.kind_of(
      kinds: content_creature_kind.kinds(key:),
      creature2_id: 73_465,
    ).attack_spell4_id
    == Spell4Id(5649)
    as "a creature no objective names keeps the default punch"
  assert list.any(lines, string.contains(_, "guessed from the held weapon"))
    as "the load reports the guesses"
}

/// How many creatures the load's lines count as never striking, over every class: 0 when no
/// line does.
fn never_striking_in(lines lines: List(String)) -> Int {
  list.filter(lines, string.starts_with(_, "attack guess, no strike"))
  |> list.map(content_support.creatures_counted_in(line: _))
  |> int.sum
}

pub fn the_load_gives_the_kinds_the_creatures_the_plan_judges_no_strike_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  // Creature2 1939 is a Jabbit (race 259) holding nothing the guess reads, with no row of any
  // kind in a migrated database; `row_showing` stands it at faction 1441, Hostile to Exile, so
  // the plan judges it to never strike.
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: row_showing(world: 3460, row: 902, creature: 1939, display: 21_502),
  )
  let #(loaded, key, lines) =
    load_logging(database:, tables: character_tables.content_tables())
  assert loaded == Ok(Nil) as "a database with the Jabbit's spawn loads"
  let kinds = content_creature_kind.kinds(key:)
  assert creature_kind.never_strikes(kinds:, creature2_id: 1939)
    as "the Jabbit the plan judges to never strike is in the kinds the load puts"
  assert set.size(kinds.no_strike) == never_striking_in(lines:)
    as "the kinds hold as many creatures as the load's lines count as never striking"
  assert creature_kind.never_strikes(kinds:, creature2_id: 24_680)
  assert never_striking_in(lines:) == 4
    as "the lines count the Jabbit once, Fragment Zero's two Xenobite eggs (Creature2 68811 and 68812, migration 0152) and Skullcano's lava node (Creature2 24680, migration 0169), and the content tables hold no other creature that never strikes"
}

pub fn the_kill_table_names_a_creature_to_the_start_and_the_attack_guess_alike_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  let tables = character_tables.content_tables()
  // QuestObjectives 14676 and 14681 are kill rows whose reward pane names Creature2 28256: a
  // creature with flags bit 0, faction 962 and no attack row, so it fights only as kill-named.
  // Their marker 32650 is in World 22, which the stored spawn makes a world with spawns.
  let without_the_kills = {
    let database = database_support.new_database(on: database_support.shared())
    content_support.change(database:, sql: the_world_of_the_kill())
    content_support.change(
      database:,
      sql: "delete from kill_objective where objective_id in (14676, 14681)",
    )
    let #(loaded, _, lines) = load_logging(database:, tables:)
    assert loaded == Ok(Nil) as "the database without the two rows loads"
    punching_with_no_spawn(
      lines:,
      reason: creature_attack_guess.TakesNoPartInCombat,
    )
  }
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(database:, sql: the_world_of_the_kill())
  let #(loaded, key, lines) = load_logging(database:, tables:)
  assert loaded == Ok(Nil) as "the database loads"
  let placed =
    list.filter(
      dict.values(content_spawn.world(key:, world_id: 22).by_id),
      fn(one) { one.creature_id == Creature2Id(28_256) },
    )
  assert list.map(placed, fn(one) { one.combat.fights }) == [True]
    as "the kill row's pane names the creature, so the start places it as fighting"
  assert punching_with_no_spawn(
      lines:,
      reason: creature_attack_guess.TakesNoPartInCombat,
    )
    == without_the_kills
    as "and the attack guess reads the same set: the creature is not left to punch as taking no part"
}

pub fn a_creature_with_a_retail_page_keeps_its_retail_attack_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  let tables = character_tables.content_tables()
  let before = {
    let database = database_support.new_database(on: database_support.shared())
    content_support.change(database:, sql: the_world_of_the_kill())
    let #(_, _, lines) = load_logging(database:, tables:)
    punching_with_no_spawn(lines:, reason: creature_attack_guess.HasRow)
  }
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(database:, sql: the_world_of_the_kill())
  list.each([#(5649, 0), #(5652, 1)], fn(row) {
    content_support.change(
      database:,
      sql: "insert into creature_auto_attack (creature_id, spell4_id, order_index, source, import_id) values (51440, "
        <> int.to_string(row.0)
        <> ", "
        <> int.to_string(row.1)
        <> ", 'retail_record', (select max(id) from retail_record_import))",
    )
  })
  let #(loaded, key, lines) = load_logging(database:, tables:)
  assert loaded == Ok(Nil) as "a database with the creature's retail rows loads"
  let kept =
    creature_kind.kind_of(
      kinds: content_creature_kind.kinds(key:),
      creature2_id: 51_440,
    )
  assert kept.attack_spell4_id == Spell4Id(5649)
    && kept.alternate_spell4_ids == [Spell4Id(5652)]
    as "a named creature with no stored spawn keeps its retail rows, not the staff's guess"
  assert punching_with_no_spawn(lines:, reason: creature_attack_guess.HasRow)
    == before + 1
    as "the load counts it as a creature with an attack row of its own and no stored spawn"
}

pub fn a_summoned_creature_stays_punching_and_is_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  let counted = fn(tables) {
    let database = database_support.new_database(on: database_support.shared())
    let #(loaded, key, lines) = load_logging(database:, tables:)
    assert loaded == Ok(Nil) as "the database loads"
    #(
      creature_kind.kind_of(
        kinds: content_creature_kind.kinds(key:),
        creature2_id: 27_669,
      ).attack_spell4_id,
      punching_with_no_spawn(lines:, reason: creature_attack_guess.Summoned),
    )
  }
  let #(_, before) = counted(character_tables.content_tables())
  // Spell4Effects 84518 is a SummonPet effect (effectType 98) of Creature2 35141; it now
  // summons the staff holder 27669, which no objective names and no stored spawn stands.
  let #(attack, summoned) = {
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: 84_518,
      with: [#("dataBits00", planted_table.Integer(27_669))],
    )
    counted(character_tables.content_over(tables:))
  }
  assert attack == Spell4Id(5649)
    as "a summoned pet keeps the punch: its real attack is a class spell, not a weapon guess"
  assert summoned == before + 1
    as "and the load counts it by its reason, summoned with no stored spawn"
}

pub fn a_stored_auto_attack_worth_nothing_does_not_stop_the_start_and_the_creature_strikes_with_its_guess_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 18917 (Corporal Bridgewater) holds a Rifle_2H (ItemDisplay 149) at difficulty 12
  // and shows a display of its look group 29794 (Creature2DisplayGroupEntry 28630: display
  // 25726). The stored retail row Spell4 7504 is worth 0 to every caster (Spell4Effects 13347:
  // base 0, no stat); a refusal of it would stop the start, so the load sets it aside, and the
  // creature strikes with the rifle's shared attack, Spell4 2764.
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: row_showing(world: 3460, row: 902, creature: 18_917, display: 25_726),
  )
  insert_retail_row(
    database:,
    creature: 18_917,
    spell4: 7504,
    order: 0,
    retired: False,
  )
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
    as "a database with a stored auto-attack worth nothing loads"
  assert spells_of_load(key:, creature: 18_917) == [2764]
    as "the creature strikes with the rifle's guess, Spell4 2764"
  let kinds = content_creature_kind.kinds(key:)
  assert !list.any([kinds.default, ..dict.values(kinds.by_creature)], fn(kind) {
    kind.attack_spell4_id == Spell4Id(7504)
    || list.contains(kind.alternate_spell4_ids, Spell4Id(7504))
  })
    as "no kind row names Spell4 7504"
}

pub fn a_species_word_creature_and_a_turret_with_no_row_start_with_their_family_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 51597 (Augmented Spiderling, race 149, archetype 11; its description holds
  // "Spider"), 24066 (Outbreak Squirg, a critter) and 26068 (Seismic Suppression Emitter, race
  // 267, archetype 14; no weapon, no stored row) each have one spawn a player can attack. Their
  // names are the client's text (en-US.bin), which the start hands the load.
  let database = database_support.new_database(on: database_support.shared())
  list.each(
    [
      row_showing(world: 3460, row: 911, creature: 51_597, display: 27_105),
      row_showing(world: 3460, row: 912, creature: 24_066, display: 29_052),
      row_showing(world: 3460, row: 913, creature: 26_068, display: 26_001),
    ],
    fn(sql) { content_support.change(database:, sql:) },
  )
  let names = [
    #(51_597, "Augmented Spiderling"),
    #(24_066, "Outbreak Squirg{p:Outbreak Squirg}"),
    #(26_068, "Seismic Suppression Emitter"),
  ]
  let #(loaded, key) = content_support.load_named(database:, names:)
  assert loaded == Ok(Nil) as "a database with the three spawns loads"
  assert spells_of_load(key:, creature: 51_597) == [35_002]
    as "the Augmented Spiderling strikes with the ranged spider attack, not the punch 5649"
  assert spells_of_load(key:, creature: 24_066) == [32_651]
    as "the Squirg critter strikes with the Squirg's attack"
  assert spells_of_load(key:, creature: 26_068) == [23_121]
    as "the turret strikes with the turret attack"
}

pub fn a_name_only_the_language_file_holds_gives_the_species_attack_at_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 24051 (a Venombite Hatchling, race 149, archetype 10) holds no species word in its
  // description and no weapon, and no retail creature shares its look; its name text, "Venombite
  // Spider", is the client's (en-US.bin). One spawn of it a player can attack.
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: row_showing(world: 3460, row: 914, creature: 24_051, display: 21_687),
  )
  let #(unnamed, unnamed_key) = content_support.load_named(database:, names: [])
  assert unnamed == Ok(Nil) as "a database with the spawn loads"
  assert spells_of_load(key: unnamed_key, creature: 24_051) == [5649]
    as "with no name, the creature keeps the default punch"
  let #(named, named_key) =
    content_support.load_named(database:, names: [#(24_051, "Venombite Spider")])
  assert named == Ok(Nil) as "the same database loads with the name"
  assert spells_of_load(key: named_key, creature: 24_051) == [6651, 6652]
    as "with the name the file gives, it strikes with the Spider's attack"
}

pub fn a_missing_language_file_stops_the_load_with_its_path_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, _) =
    content_support.load_language(
      database:,
      language_file: "/nonexistent/folder/en-US.bin",
    )
  let assert Error(
    content.NamesFailed(creature_names.File(language_file.Unreadable(file:, ..))) as error,
  ) = loaded
    as "the load stops with the unreadable file"
  assert file == "/nonexistent/folder/en-US.bin"
  assert string.contains(
    content.describe(error:),
    "/nonexistent/folder/en-US.bin is unreadable",
  )
    as "the start's message names the file"
}

pub fn the_load_refuses_with_the_file_named_when_the_name_read_times_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let error =
    content.NamesFailed(creature_names.TimedOut(
      file: "/folder/en-US.bin",
      within_ms: creature_names.reader_deadline_ms,
    ))
  assert string.contains(content.describe(error:), "/folder/en-US.bin")
    as "the start's message names the file"
  assert string.contains(content.describe(error:), "60.0 seconds")
    as "and the deadline"
}

pub fn a_refused_language_file_stops_the_load_with_the_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, _) = {
    use file <- language_file_support.with_bytes(bytes: <<
      "XETX":utf8,
      0:size(8000),
    >>)
    content_support.load_language(database:, language_file: file)
  }
  assert loaded
    == Error(
      content.NamesFailed(
        creature_names.File(language_file.Refused(language_file.WrongMagic)),
      ),
    )
    as "a file with another magic stops the load"
  let assert Error(error) = loaded as "the load failed"
  assert string.contains(content.describe(error:), "does not start with XETL")
    as "the start's message says why"
}

pub fn the_attack_load_reads_a_by_name_row_and_the_look_share_reader_does_not_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 11710, 12487 and 12537 hold no row of any kind in a migrated database. 11710
  // holds a live by-name row, 12487 a live retail record row and 12537 a by-name row an
  // import retired.
  let database = database_support.new_database(on: database_support.shared())
  insert_import_row(
    database:,
    creature: 11_710,
    spell4: 2605,
    order: 0,
    source: "retail_page_by_name",
    retired: False,
  )
  insert_import_row(
    database:,
    creature: 12_487,
    spell4: 2607,
    order: 0,
    source: "retail_record",
    retired: False,
  )
  insert_import_row(
    database:,
    creature: 12_537,
    spell4: 2605,
    order: 0,
    source: "retail_page_by_name",
    retired: True,
  )
  let connection = content_support.connect(database:)
  let of_the_three = fn(read: Result(List(Row), _)) {
    let assert Ok(rows) = read as "the query ran"
    list.filter(rows, fn(row) {
      list.contains([11_710, 12_487, 12_537], row.creature_id)
    })
  }
  assert of_the_three(content_creature_auto_attack.rows(db: connection))
    == [
      Row(creature_id: 11_710, spell4_id: 2605, order_index: 0),
      Row(creature_id: 12_487, spell4_id: 2607, order_index: 0),
    ]
    as "the attack load reads the by-name row and the retail row, and not the retired one"
  assert of_the_three(content_creature_auto_attack.retail_rows(db: connection))
    == [Row(creature_id: 12_487, spell4_id: 2607, order_index: 0)]
    as "the look share reads the retail record's row alone"
  assert of_the_three(content_creature_auto_attack.by_name_rows(db: connection))
    == [Row(creature_id: 11_710, spell4_id: 2605, order_index: 0)]
    as "the by-name reader holds the live by-name row alone"
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a database with a by-name row loads"
  assert spells_of_load(key:, creature: 11_710) == [2605]
    as "the creature the by-name row names strikes with it, as with a stored row"
}

pub fn the_store_tables_refuse_a_broken_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "insert into store_category values (27, 26, 1, true, 'n', 'd', 'server_choice'); insert into store_group values (1, 'n', 'd', 0, 0, '{27}', '{1}', 'server_choice')",
  )
  let category =
    "insert into store_category values (28, 26, 1, true, 'n', 'd', "
  let group = "insert into store_group values (2, 'n', 'd', 0, 0, "
  let offer = "insert into store_offer values (1, 1, 'n', 'd', 0, "
  let priced = offer <> "1, 1, null, null, null, null, "
  [
    #(
      "an offer with no price",
      offer
        <> "null, null, null, null, null, null, '{28}', '{1}', 'server_choice')",
      "store_offer_has_a_price",
    ),
    #(
      "more places than categories",
      group <> "'{27}', '{1,2}', 'server_choice')",
      "store_group_place_per_category",
    ),
    #(
      "a tile in no category",
      group <> "'{}', '{}', 'server_choice')",
      "store_group_place_per_category",
    ),
    #(
      "an offer with no thing",
      priced <> "'{}', '{}', 'server_choice')",
      "store_offer_count_per_item",
    ),
    #(
      "more counts than things",
      priced <> "'{28}', '{1,1}', 'server_choice')",
      "store_offer_count_per_item",
    ),
    #(
      "a category of no known source",
      category <> "'nobody')",
      "store_category_source_is_a_content_source",
    ),
    #(
      "a tile of no known source",
      group <> "'{27}', '{1}', 'nobody')",
      "store_group_source_is_a_content_source",
    ),
    #(
      "an offer of no known source",
      priced <> "'{28}', '{1}', 'nobody')",
      "store_offer_source_is_a_content_source",
    ),
  ]
  |> list.each(fn(row) {
    let #(name, sql, constraint) = row
    assert string.contains(
      content_support.refused(database:, statement: sql),
      constraint,
    )
      as { name <> ": the refusal names the constraint " <> constraint }
  })
}

pub fn the_store_catalog_loads_as_it_was_written_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  assert content_store_catalog.catalog(key:) == store_catalog.none()
    as "a database no list was imported into gives a store with nothing"
  content_support.change(
    database:,
    sql: "insert into store_category values (28, 27, 5, false, 'Under', 'Second', 'server_choice'), (27, 26, 3, true, 'Top', 'First', 'server_choice');
      insert into store_group values (1, 'Tile', 'Words', 8, 159, '{27,28}', '{4,6}', 'server_choice');
      insert into store_offer values (11, 1, 'Second offer', 'Two', 1, null, null, null, 900, 1200, 25.0, '{726,85}', '{2,3}', 'server_choice'), (10, 1, 'First offer', 'One', 4, 5, 8, 12.5, null, null, null, '{28}', '{1}', 'server_choice')",
  )
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  let written =
    Rows(
      categories: [
        CategoryRow(27, 26, 3, True, "Top", "First"),
        CategoryRow(28, 27, 5, False, "Under", "Second"),
      ],
      groups: [GroupRow(1, "Tile", "Words", 8, 159, [27, 28], [4, 6])],
      offers: [
        OfferRow(
          10,
          1,
          "First offer",
          "One",
          4,
          CostRow(Some(5), Some(8), Some(12.5)),
          CostRow(None, None, None),
          [28],
          [1],
        ),
        OfferRow(
          11,
          1,
          "Second offer",
          "Two",
          1,
          CostRow(None, None, None),
          CostRow(Some(900), Some(1200), Some(25.0)),
          [726, 85],
          [2, 3],
        ),
      ],
    )
  let assert Ok(expected) =
    store_catalog.select(
      rows: written,
      tables: character_tables.content_tables(),
    )
    as "the written rows pass the check"
  assert expected.listed == 2
  assert content_store_catalog.catalog(key:) == expected
}
