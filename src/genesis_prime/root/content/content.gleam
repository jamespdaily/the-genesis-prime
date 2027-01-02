//// The content tables: data the server owns, kept in Postgres and loaded once at
//// start into persistent terms. Behaviour stays in code (rules, the client's
//// formulas, message layouts, client facts); `spawn` is the first content table
//// (genesis_prime/root/content/spawn), `creature_kind` the second
//// (genesis_prime/root/content/creature_kind), `game_number` the third
//// (genesis_prime/root/content/game_number), `class_resource` the fourth
//// (genesis_prime/root/content/class_resource), `server_proxy` the fifth
//// (genesis_prime/root/content/server_proxy), and every later one follows the same
//// pattern; `creature_faction` (genesis_prime/root/content/creature_faction) is read
//// beside the kinds, and the spawns, the placed objective creatures and the summons
//// are checked with it. `creature_special` (genesis_prime/root/content/creature_special) is
//// read beside the kinds too, and each creature's specials go into its kind, as its
//// `creature_auto_attack` rows (genesis_prime/root/content/creature_auto_attack) do its attacks.
//// A boss's kit, the `boss_ability` rows (genesis_prime/root/content/boss_ability), takes the
//// place of both in its kind.
//// The kinds are selected before the spawns, since a spawn's attack is its kind's
//// spell.
//// A creature with no attack row of its own is given the shared attack of the weapon it
//// holds before the kinds are selected (genesis_prime/shared/creature/creature_attack_guess),
//// as auto-attack rows built in memory, so the guess is never stored.
////
//// - **Where a row comes from.** Every content table has `source` (a row of the
////   `content_source` table: `world_database`, `retail_record`, `server_choice`,
////   `game_master`, `client`) and `source_row` (the row's id in its source file),
////   and the check that a world-database row names its source row (migration 0008).
//// - **How rows get in.** A world-database row comes through the import tool
////   (`tools/import_world_data`), which has one importer for each file
////   and records each import in `content_import`; a server choice is seeded by a
////   migration. CI seeds planted rows the same ways.
//// - **One load at start, before the tree.** `load` runs in `main`, once the
////   client's tables are loaded and before the supervision tree starts, so the
////   listeners open after it.
//// - **Each table's pure check** turns a row into a typed record or a refusal
////   naming the table, the id and the rule; the client's tables are the
////   reference. Nothing queries a content table during play.
////
//// ```
//// main ─▶ load_content ─▶ content.load(tables, migrations, pool, ask settings, key)
////           tables: the content-only ones, loaded beside the server's own (which hold the creatures)
////           starts a pool of its own: one connection, not the tree's
////           waits for the database as readiness does (readiness.await with no tree):
////             attempts of attempt_ms, pause_ms between them, a warning each within_ms
////           compares the migrations the database recorded with the files (genesis_prime/platform/migration)
////           for each table, in order:
////             its one query ─▶ rows ─▶ its pure check ─▶ typed records and refusals
////           the ground: the terrain reader ─▶ each World row's asset files, a file for every spawn's square
////           every refusal of every table logged; any ─▶ Error(Refused(all of them))
////           else each table's terms put under key; the coverage logged
////           ends its pool
////        ─▶ Ok: starts the tree (pool, store, ..., listeners) ─▶ readiness ask ─▶ ready line
////        ─▶ Error: main stops with the sentences; no tree, no listener, status 1
//// ```
////
//// - **Why before the tree.** A map reads its world's term when it starts, and
////   the first player can arrive when the listeners open, so the term must exist
////   by then. The tree's own pool starts inside the tree, so the load has a pool
////   of its own and the tree starts clean after it.
//// - **The manifest** of what the load read (genesis_prime/data/content/manifest) is put with
////   the terms: the spawn file's import record (`content_import`, read before and after the
////   spawn rows, and an import that ran between the two stops the start), the digest of the
////   spawn rows the query returned, the digest of the route rows the query returned and the digest of the ground files the load read. A
////   sitting records it in its game header and a replay loads the same content or refuses.
//// - **The wait is readiness's** (genesis_prime/platform/readiness), with no tree to watch:
////   attempts of 2 s with 250 ms between them, a warning each 30 s, and then the
////   same again, so a database that comes up late works. With the database down
////   at start nothing listens until it answers, where the tree used to start first
////   and answer `Unavailable` meanwhile. The migration comparison is readiness's
////   too (`migration.check`): a database that ran other migrations stops the
////   start with the difference, as the ready line's does.
//// - **Every refusal is collected.** One bad row shows its neighbours: all are
////   logged, then the start stops, as a client table that fails to load does.
//// - **The built dungeons** (genesis_prime/root/content/dungeon) are put first, from the
////   dungeon tables, and the load reads its own `tables` as ones that name `key`, so each
////   reader of a dungeon takes it from the load. A dungeon row the client's rows or the
////   other rows deny is refused.
//// - **The terms** are put once under `key`, one for each table and world; the worlds of
////   the client's World table with nothing in them share one empty term for each table,
////   so a world that was not put is a bug and crashes its reader.
//// - **The ground** is read beside the spawns (genesis_prime/root/content/terrain): each World
////   row's asset has its `.heights` files read through the terrain reader the load is given,
////   and a spawn standing in a square with no file is refused, so the start never serves a
////   spawn with no ground to ask. A world with no spawn holds an empty ground.
//// - **The server's Proxies** are planned over the ability trees the tables' load derived
////   (genesis_prime/shared/spell/server_proxy), so a row naming a base, a go or a spell those trees
////   lack is refused with the plan's reason.
//// - **The zones' welcomes** are checked against the client's WorldZone and Tutorial rows
////   (genesis_prime/shared/player/zone_welcome): a row naming a zone or a Tutorial row the tables
////   lack, a Tutorial row that is not of category 29, or a parent chain that is a cycle
////   is refused.
//// - **The tutorial quests** are checked against the client's Quest2, QuestObjective and
////   Creature2 rows (genesis_prime/character/quest/tutorial): a row naming a quest or an objective the
////   tables lack, a quest a creature gives or receives, or a faction whose rows are not one
////   chain from one start is refused.
//// - **The held objectives** are checked against the client's Quest2 and QuestObjective rows
////   (genesis_prime/character/quest/held_objective): a row naming an objective the table lacks or no
////   quest lists, or one that is not a visible scripted objective the server would complete,
////   is refused.
//// - **The arrival objectives** are checked against the same rows
////   (genesis_prime/character/quest/arrival_objective): a row naming an objective the table lacks or
////   no quest lists, one that is not a visible scripted objective, one with no marker row,
////   or one a spell effect or an item names is refused.
//// - **The kill objectives** are checked against the same rows
////   (genesis_prime/character/quest/kill_objective): a row naming an objective the table lacks or no
////   quest lists, one that is not a visible scripted objective, one with no marker row, one
////   whose reward pane lists no creature the server fights, or one a spell effect or an item
////   names is refused, but for the goals that Spell4 66449 alone advances. The creatures of
////   its pane stand at its marker
////   (genesis_prime/map/objective_spawn).
//// - **The click objectives** are checked against the same rows
////   (genesis_prime/character/quest/click_objective): a row naming an objective the table lacks or no
////   quest lists, one that is not a visible scripted objective, one with no marker row, one
////   whose reward pane lists no creature the client offers a click on whose activate spell
////   the server builds, or one a spell effect or an item names is refused. The creatures of
////   its pane the client offers a click on stand at its marker
////   (genesis_prime/map/objective_spawn).
//// - **The projector landings** are checked against the client's Creature2, WorldLocation2,
////   QuestObjective, Quest2 and WorldZone rows (genesis_prime/unit/movement/projector): a creature
////   that does not cast the projector spell, a landing outside World 3460, an objective that
////   is not the creature's use or a zone the landing lies in, or one of the other faction's
////   quests is refused.
//// - **The zone exits** are checked against the client's Creature2, Spell4,
////   ClientSideInteraction, WorldLocation2, Quest2 and TargetGroup rows
////   (genesis_prime/shared/player/zone_exit): an exit whose creature asks no yes or no, whose
////   landing has no row, or whose objective no quest lists or does not list the creature is
////   refused.
//// - **The cave entrances** are checked against the client's PublicEvent and WorldLocation2
////   rows (genesis_prime/unit/movement/pad): a cave whose event or arrival marker the tables
////   lack, or whose pads and marker are not in the event's world, is refused. A teleporter
////   pad whose two WorldLocation2 rows are missing or of different worlds is refused too.
////   So is a creature a player steps on whose Creature2 or Spell4 row is missing, whose
////   spell throws nobody or changes no property for a time, or whose change the server
////   cannot read.
//// - **The vendors** are checked against the client's Creature2 and Item2 rows
////   (genesis_prime/character/vendor/vendor): a vendor naming a creature, an item naming an Item2 row
////   the tables lack, or an item of a creature with no vendor row is refused.
//// - **The item store's rows** are checked against the client's AccountItem and
////   StoreDisplayInfo tables (genesis_prime/character/item_store/store_catalog): a category
////   the client would not show, a tile or offer that names a missing row, or a price the
////   client cannot be sent is refused. An offer the server cannot hand over is left out and
////   counted in the log.
//// - **The flight paths** (genesis_prime/root/content/flight_path) are paired from the client's
////   splines and put with the other terms; a route with no path is named in the log and refuses
////   nothing at start.
//// - **Content-only tables.** The faction, outfit and world tables the selection
////   reads are read beside the server's own tables on the caller's heap
////   (`server_table.load_content_tables`: the creature tables are read where they
////   already are, so nothing loads twice), and stored nowhere: they are not in the
////   server's tables, whose digest a recording's header holds. The summon checks the load
////   keeps are made without them (`spawn.without_tables`), since a persistent term holds
////   every table its value holds, and the route tables alone take 111 MiB.
////
//// What happens at each failure point of the load:
////
//// | Point | What happens |
//// |---|---|
//// | the database answers late | the load waits and warns each 30 s, and asks again; the tree starts after it |
//// | the migrations differ | the start stops with the difference |
//// | a row is refused | the start stops with the reason |
//// | several rows are refused | every refusal is logged, then the start stops |
//// | a spawn's combat values are refused in a later world | the worlds before it are put already, no world after it is; every refusal is logged, then the start stops |
//// | a query fails | the start stops with the database's reason |
//// | the spawn file's import record changes during the load | the start stops with both records |

import genesis_prime/character/item_store/store_catalog
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/objective_units
import genesis_prime/character/quest/place_goal_marker
import genesis_prime/character/quest/place_objective
import genesis_prime/character/quest/standing_creature
import genesis_prime/character/quest/tutorial
import genesis_prime/character/quest/virtual_pane
import genesis_prime/character/vendor/vendor
import genesis_prime/data/content/manifest.{Manifest}
import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/data/table/quest_objective.{type QuestObjective}
import genesis_prime/data/world/combatant
import genesis_prime/data/world/dungeon_rows
import genesis_prime/data/world/game_number
import genesis_prime/data/world/public_event
import genesis_prime/data/world/soldier_event
import genesis_prime/data/world/spawn_id
import genesis_prime/data/world/start_place
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/data/world/touch_goal
import genesis_prime/map/objective_spawn
import genesis_prime/map/objective_spawn_report
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/migration.{type Migration}
import genesis_prime/platform/readiness
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step
import genesis_prime/platform/store/worker
import genesis_prime/root/content/boss_ability as content_boss_ability
import genesis_prime/root/content/cave_entrance as content_cave_entrance
import genesis_prime/root/content/class_resource as content_class_resource
import genesis_prime/root/content/creature_auto_attack as content_creature_auto_attack
import genesis_prime/root/content/creature_drop as content_creature_drop
import genesis_prime/root/content/creature_faction as content_creature_faction
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/content/creature_names
import genesis_prime/root/content/creature_set as content_creature_set
import genesis_prime/root/content/creature_special as content_creature_special
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/root/content/event_walks
import genesis_prime/root/content/flight_path as content_flight_path
import genesis_prime/root/content/game_number as content_game_number
import genesis_prime/root/content/harvest as content_harvest
import genesis_prime/root/content/loot_bag_content as content_loot_bag_content
import genesis_prime/root/content/objective_set
import genesis_prime/root/content/place_goal_marker as content_place_goal_marker
import genesis_prime/root/content/projector_landing as content_projector_landing
import genesis_prime/root/content/public_event as content_public_event
import genesis_prime/root/content/server_proxy as content_server_proxy
import genesis_prime/root/content/soldier_event as content_soldier_event
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/content/spawn_route as content_spawn_route
import genesis_prime/root/content/standing_creature as content_standing_creature
import genesis_prime/root/content/store_catalog as content_store_catalog
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/root/content/tutorial_quest as content_tutorial_quest
import genesis_prime/root/content/vendor as content_vendor
import genesis_prime/root/content/zone_exit as content_zone_exit
import genesis_prime/root/content/zone_welcome as content_zone_welcome
import genesis_prime/root/table_loader/server_table
import genesis_prime/shared/combat/rating
import genesis_prime/shared/creature/bind_creature
import genesis_prime/shared/creature/boss_ability
import genesis_prime/shared/creature/creature_attack_guess
import genesis_prime/shared/creature/creature_drop
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/flight/flight_book
import genesis_prime/shared/item/loot_bag_content
import genesis_prime/shared/player/zone_exit
import genesis_prime/shared/player/zone_welcome
import genesis_prime/shared/public_event/records as event_records
import genesis_prime/shared/quest/unit_standing
import genesis_prime/shared/quest/visibility
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/server_proxy
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/tradeskill/harvest_yield
import genesis_prime/shared/unit/sight
import genesis_prime/unit/movement/pad
import genesis_prime/unit/movement/projector
import gleam/bool
import gleam/dict
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import gleam/string
import pog

/// Why the load did not finish.
pub type LoadError {
  /// The database recorded other migrations than the files.
  MigrationsDiffer(refusal: migration.Refusal)
  /// A query failed, for the reason the database gave.
  QueryFailed(table: String, reason: String)
  /// These rows are refused, all of them from every table.
  Refused(refusals: List(Refusal))
  /// The import record of the spawn file changed while the load read the spawn
  /// rows, so the rows and the record may be of two imports.
  SpawnImportChanged(
    before: Option(content_spawn.Import),
    after: Option(content_spawn.Import),
  )
  /// The client's text file is missing or refused, so the creature names the species word is
  /// read from are unknown.
  NamesFailed(failure: creature_names.Failure)
}

/// How the load asks its pool whether the database answers: the probe of the
/// store's worker, run on the pool (`worker.probe_pool`). A test passes a probe of
/// its own to script a database that answers late.
pub fn pool_probe(db db: pog.Connection) -> readiness.Probe {
  fn(reply) { worker.probe_pool(pool: db, reply:) }
}

/// Loads every content table into persistent terms under `key`, as the
/// sequence above gives: waits for the database as `ask` says, compares the
/// migrations with `migrations`, checks every row against the client's `tables`,
/// logs every refusal and puts the terms only when there is none (but for the built dungeons'
/// two, which the judging reads and which are put before it, empty when a dungeon row is
/// refused). `pool` is the
/// configuration of the load's own pool, which it makes one connection. `probe`
/// asks that pool whether the database answers (`pool_probe`). `terrain` reads each
/// asset's ground files (`content_terrain.folder_reader`). `language_file` is the client's text
/// file `en-US.bin`: the load reads the names of the creatures the attack plan can judge from it
/// (`creature_names.read`; the tables hold only the text id) and refuses a file that is missing
/// or refused (`NamesFailed`). `tables` are only read: the load stores none of them.
pub fn load(
  tables tables: store.Tables,
  migrations migrations: List(Migration),
  pool pool: pog.Config,
  ask ask: readiness.Settings,
  probe probe: fn(pog.Connection) -> readiness.Probe,
  terrain terrain: content_terrain.Reader,
  language_file language_file: String,
  key key: Key,
) -> Result(Nil, LoadError) {
  let assert Ok(started) = pog.start(pog.pool_size(pool, 1))
    as "the content load's database pool started"
  process.unlink(started.pid)
  let loaded =
    read(
      tables:,
      migrations:,
      db: started.data,
      ask:,
      probe:,
      terrain:,
      language_file:,
      key:,
    )
  process.send_abnormal_exit(started.pid, runtime.Shutdown)
  loaded
}

/// The load itself, on the pool: the wait, the migrations, the query, the
/// selection, the log and the terms.
fn read(
  tables tables: store.Tables,
  migrations migrations: List(Migration),
  db db: pog.Connection,
  ask ask: readiness.Settings,
  probe probe: fn(pog.Connection) -> readiness.Probe,
  terrain terrain: content_terrain.Reader,
  language_file language_file: String,
  key key: Key,
) -> Result(Nil, LoadError) {
  use _ready <- result.try(
    wait(db:, migrations:, ask:, probe:) |> result.map_error(MigrationsDiffer),
  )
  let spawn_failed = fn(failure) {
    QueryFailed(
      table: content_spawn.table,
      reason: content_spawn.describe_failure(failure),
    )
  }
  // The spawn file's import record is read before and after the rows, and an import that
  // ran between the two is refused: the manifest holds one import's digest with its rows.
  use import_before <- result.try(
    content_spawn.import_row(db) |> result.map_error(spawn_failed),
  )
  use rows <- result.try(
    content_spawn.rows(db) |> result.map_error(spawn_failed),
  )
  use import_after <- result.try(
    content_spawn.import_row(db) |> result.map_error(spawn_failed),
  )
  use <- bool.guard(
    when: import_before != import_after,
    return: Error(SpawnImportChanged(before: import_before, after: import_after)),
  )
  use route_rows <- result.try(
    content_spawn_route.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_spawn_route.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use kind_rows <- result.try(
    content_creature_kind.rows(db)
    |> result.map_error(fn(error) {
      case error {
        content_creature_kind.QueryFailed(reason:) ->
          QueryFailed(
            table: content_creature_kind.table,
            reason: worker.describe_query_error(reason),
          )
        content_creature_kind.RowsRefused(refusals:) -> Refused(refusals:)
      }
    }),
  )
  use special_rows <- result.try(
    content_creature_special.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_creature_special.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use boss_rows <- result.try(
    content_boss_ability.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_boss_ability.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use auto_attack_rows <- result.try(
    content_creature_auto_attack.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_creature_auto_attack.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use retail_rows <- result.try(
    content_creature_auto_attack.retail_rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_creature_auto_attack.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use faction_rows <- result.try(
    content_creature_faction.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_creature_faction.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use set_rows <- result.try(
    content_creature_set.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_creature_set.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use number_rows <- result.try(
    content_game_number.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_game_number.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use class_rows <- result.try(
    content_class_resource.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_class_resource.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use proxy_rows <- result.try(
    content_server_proxy.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_server_proxy.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use welcome_rows <- result.try(
    content_zone_welcome.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_zone_welcome.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use tutorial_rows <- result.try(
    content_tutorial_quest.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_tutorial_quest.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use objective_rows <- result.try(
    objective_set.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: objective_set.query_name,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use projector_rows <- result.try(
    content_projector_landing.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_projector_landing.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use exit_rows <- result.try(
    content_zone_exit.rows(db)
    |> result.map_error(query_failed(zone_exit.table)),
  )
  use place_rows <- result.try(
    content_place_goal_marker.rows(db)
    |> result.map_error(query_failed(place_goal_marker.table)),
  )
  use standing_rows <- result.try(
    content_standing_creature.rows(db)
    |> result.map_error(query_failed(standing_creature.table)),
  )
  use #(soldier_rows, attacker_rows, defended_rows) <- result.try(
    content_soldier_event.rows(db:)
    |> result.map_error(query_failed(soldier_event.content_table)),
  )
  use cave_rows <- result.try(
    content_cave_entrance.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_cave_entrance.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use teleporter_rows <- result.try(
    content_cave_entrance.teleporter_rows(db)
    |> result.map_error(query_failed(pad.teleporter_table)),
  )
  use step_on_rows <- result.try(
    content_cave_entrance.step_on_rows(db)
    |> result.map_error(query_failed(pad.step_on_table)),
  )
  use vendor_rows <- result.try(
    content_vendor.vendor_rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_vendor.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use vendor_item_rows <- result.try(
    content_vendor.item_rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: content_vendor.table <> "_item",
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use drop_rows <- result.try(
    content_creature_drop.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: creature_drop.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use bag_rows <- result.try(
    content_loot_bag_content.rows(db)
    |> result.map_error(fn(error) {
      QueryFailed(
        table: loot_bag_content.table,
        reason: worker.describe_query_error(error),
      )
    }),
  )
  use harvest_rows <- result.try(harvest_queried(db))
  use event_rows <- result.try(events_queried(db))
  use dungeon_row_sets <- result.try(content_dungeon.rows(
    db:,
    failed: query_failed,
  ))
  use store_rows <- result.try(content_store_catalog.rows(
    db:,
    failed: query_failed,
  ))
  // The first term put, before any reader below: the selections, the placement and the
  // judging of the spawns read the dungeons through these tables. A query that fails stops
  // the load with no term put; a row refused below leaves these two, which nothing reads. A
  // refused dungeon row leaves every dungeon out of the rest of the load, so the other
  // tables' bad rows are named with it.
  let dungeons =
    dungeon_rows.select_with_splines(rows: dungeon_row_sets, tables:)
  content_dungeon.put(
    key:,
    selected: result.unwrap(dungeons, or: dungeon_rows.none),
  )
  let tables = store.with_content(tables:, key:)
  let classes = class_resource.select(rows: class_rows, tables:)
  let class_refusals = case classes {
    Ok(..) -> []
    Error(refusals) -> refusals
  }
  let proxies =
    server_proxy.select(
      rows: proxy_rows,
      tables:,
      plans: spell_plan.plans_with_later(tables:),
    )
  let proxy_refusals = case proxies {
    Ok(..) -> []
    Error(refusals) -> refusals
  }
  let welcomes = zone_welcome.select(rows: welcome_rows, tables:)
  let welcome_refusals = case welcomes {
    Ok(..) -> []
    Error(refusals) -> refusals
  }
  let tutorials = tutorial.select(rows: tutorial_rows, tables:)
  let tutorial_refusals = result.unwrap_error(tutorials, or: [])
  let objectives = objective_set.check(rows: objective_rows, tables:)
  let kills =
    objective_set.accepted(checked: objectives, table: kill_objective.table)
  let projectors = projector.select(rows: projector_rows, tables:)
  let projector_refusals = result.unwrap_error(projectors, or: [])
  let exits = zone_exit.select(rows: exit_rows, tables:)
  let exit_refusals = result.unwrap_error(exits, or: [])
  let places =
    place_goal_marker.select(
      rows: place_rows,
      tables:,
      exit_goals: exit_rows
        |> list.filter_map(fn(row) { option.to_result(row.objective_id, Nil) })
        |> set.from_list,
      elsewhere: objective_set.held_elsewhere(
        rows: objective_rows,
        table: place_goal_marker.table,
      ),
    )
  let place_refusals = result.unwrap_error(places, or: [])
  let standing = standing_creature.select(rows: standing_rows, tables:)
  let standing_refusals = result.unwrap_error(standing, or: [])
  let touches = standing_creature.touch_goals(rows: standing_rows, tables:)
  let cave_pads =
    pad.with_step_ons(
      pads: pad.with_teleporters(
        caves: pad.select(rows: cave_rows, tables:),
        teleporters: pad.select_teleporters(rows: teleporter_rows, tables:),
      ),
      step_ons: pad.select_step_ons(rows: step_on_rows, tables:),
    )
  let cave_refusals = result.unwrap_error(cave_pads, or: [])
  let drops = creature_drop.select(rows: drop_rows, tables:)
  let drop_refusals = result.unwrap_error(drops, or: [])
  let bags = loot_bag_content.select(rows: bag_rows, tables:)
  let bag_refusals = result.unwrap_error(bags, or: [])
  let #(yield_rows, step_rows, grant_rows) = harvest_rows
  let harvest =
    harvest_yield.select(
      yields: yield_rows,
      steps: step_rows,
      grants: grant_rows,
      tables:,
    )
  let harvest_refusals = result.unwrap_error(harvest, or: [])
  let #(run_rows, goal_rows, unit_rows) = event_rows
  let events =
    event_records.select(
      runs: run_rows,
      goals: goal_rows,
      units: unit_rows,
      tables:,
    )
  let event_refusals = result.unwrap_error(events, or: [])
  let shop = store_catalog.select(rows: store_rows, tables:)
  let shop_refusals = result.unwrap_error(shop, or: [])
  let vendors =
    vendor.select(vendors: vendor_rows, items: vendor_item_rows, tables:)
  let vendor_refusals = case vendors {
    Ok(..) -> []
    Error(refusals) -> refusals
  }
  // With a vendor row refused, the spawns are checked as if no creature sold, so the
  // start names a bad spawn too and the vendor refusals stop it.
  let vendor_creatures = case vendors {
    Ok(vendors) -> set.from_list(vendor.creatures(vendors:))
    Error(..) -> set.new()
  }
  let numbers = game_number.select(rows: number_rows, sight_range: sight.range)
  let number_refusals = case numbers {
    Ok(..) -> []
    Error(refusals) -> refusals
  }
  let factions = creature_faction.select(rows: faction_rows, tables:)
  let faction_refusals = result.unwrap_error(factions, or: [])
  // With a faction row refused, the spawns are checked with the factions the load
  // took, so the start names a bad spawn too.
  let factions_for_spawns = case factions {
    Ok(factions) -> factions
    Error(..) -> creature_faction.taken_of(rows: faction_rows, tables:)
  }
  let sets = creature_set.select(rows: set_rows, tables:)
  let set_refusals = result.unwrap_error(sets, or: [])
  // With a set row refused, the spawns are started with the sets the load took, so the
  // start names a bad spawn too.
  let sets_for_spawns = case sets {
    Ok(sets) -> sets
    Error(..) -> creature_set.taken_of(rows: set_rows, tables:)
  }
  // A creature with no attack row of its own, that fights and has a spawn a player can
  // attack, strikes with the shared attack of the weapon it holds, else the one set the retail
  // rows of its look hold: a guess built here from the tables and the retail rows, handed to
  // the kinds as auto-attack rows after the table's and never stored. A stored row that gives
  // every caster nothing is left out of the kinds' rows, and its creature is guessed the same.
  let named_creatures =
    objective_set.named_creatures(checked: objectives, tables:, stored: rows)
  use names <- result.try(
    creature_names.read(
      file: language_file,
      tables:,
      named: named_creatures,
      spawn_rows: rows,
    )
    |> result.map_error(NamesFailed),
  )
  let guessed =
    creature_attack_guess.plan_of_rows(
      names: names.named,
      tables:,
      kills:,
      kind_rows:,
      special_rows: boss_ability.with_armed(special_rows:, boss_rows:),
      auto_attack_rows:,
      retail_rows:,
      spawn_rows: rows,
      named: named_creatures,
      factions: factions_for_spawns,
    )
  let auto_attack_rows =
    creature_attack_guess.attack_rows(
      stored: auto_attack_rows,
      derived: guessed,
      tables:,
    )
  let kinds =
    creature_kind.select(
      boss_rows:,
      rows: kind_rows,
      special_rows:,
      auto_attack_rows:,
      no_strike: creature_attack_guess.no_strike_ids(derived: guessed),
      tables:,
    )
  let kind_refusals = case kinds {
    Ok(..) -> []
    Error(refusals) -> refusals
  }
  // With a kind row refused, the spawns are checked with the kinds the load took,
  // so the start names a bad spawn too; with the default row missing or refused no
  // spawn has a kind, and that refusal alone stops the start.
  let kinds_for_spawns = case kinds {
    Ok(kinds) -> Ok(kinds)
    Error(..) ->
      creature_kind.taken(
        boss_rows:,
        rows: kind_rows,
        special_rows:,
        auto_attack_rows:,
        no_strike: creature_attack_guess.no_strike_ids(derived: guessed),
        tables:,
      )
  }
  // The routes are built against the client's splines before the spawns are selected: a creature that walks a
  // route is found by the sphere that holds its route, which the worlds' cell index is built with.
  let routes =
    content_spawn_route.select(
      rows: route_rows,
      places: dict.from_list(
        list.map(rows, fn(row) {
          let spawn_id.SpawnId(number) = row.id
          #(number, #(row.x, row.y, row.z))
        }),
      ),
      tables:,
    )
  let route_refusals = result.unwrap_error(routes, or: [])
  // The ground of each world, read for the stored rows' squares; the placed rows stand
  // on it where their marker does.
  let grounds = content_terrain.grounds(tables:, rows:, read: terrain)
  // A kill objective's creature with no stored spawn in its marker's world stands in
  // the marker's circle; the placed rows are checked with the stored ones.
  // With no kinds taken the load has refusals and starts nothing, so nothing is placed.
  let placed = case kinds_for_spawns {
    Ok(kinds) ->
      objective_spawn.place(
        tables:,
        stored: rows,
        factions: factions_for_spawns,
        kinds:,
        kills:,
        clicks: objective_set.accepted(
          checked: objectives,
          table: click_objective.table,
        ),
        grounds: result.unwrap(grounds, or: dict.new()),
      )
    Error(..) ->
      objective_spawn.Placed(
        rows: [],
        skipped: [],
        click_rows: [],
        click_skipped: [],
        unread_links: [],
        stand_rows: [],
        stand_skipped: [],
        checklist_rows: [],
        checklist_skipped: [],
      )
  }
  let spawn_rows = list.append(rows, objective_spawn.rows_of(placed))
  let refusals_before =
    list.flatten([route_refusals, objective_spawn.refusals(stored: rows)])
  // What the summons of a map's creatures are checked with, when the kinds were taken.
  let summons =
    result.map(kinds_for_spawns, fn(kinds) {
      spawn.summon_checks(
        tables:,
        kills:,
        formulas: rating.formulas(tables:),
        kinds:,
        factions: factions_for_spawns,
        vendor_creatures:,
      )
    })
  let soldiers =
    soldier_event.select(
      events: soldier_rows,
      attackers: attacker_rows,
      defended: defended_rows,
      tables:,
    )
  let soldier_refusals = case soldiers {
    Ok(events) ->
      list.flatten([
        case summons {
          Ok(checks) ->
            list.append(
              unmade_attackers(events:, checks:),
              unmade_defended(events:, checks:),
            )
          Error(Nil) -> []
        },
        // Numbers that did not load are refused under `number_refusals`.
        numbers
          |> result.map(fn(numbers) {
            soldier_event.beyond_leash(
              events:,
              leash_range: numbers.leash_range,
            )
          })
          |> result.unwrap(or: []),
      ])
    Error(refusals) -> refusals
  }
  let refusals_after =
    list.flatten([
      result.unwrap_error(grounds, or: []),
      kind_refusals,
      faction_refusals,
      set_refusals,
      number_refusals,
      class_refusals,
      proxy_refusals,
      welcome_refusals,
      tutorial_refusals,
      objective_set.refusals(checked: objectives),
      projector_refusals,
      exit_refusals,
      place_refusals,
      standing_refusals,
      soldier_refusals,
      cave_refusals,
      vendor_refusals,
      drop_refusals,
      bag_refusals,
      harvest_refusals,
      event_refusals,
      result.unwrap_error(dungeons, or: []),
      shop_refusals,
    ])
  // The worlds are judged and put one at a time (`judge_spawns`), so the spawns of every world are
  // never held at once. With a refusal already known, no world is put; the worlds are still judged,
  // so the start names every bad spawn.
  let judged = case kinds_for_spawns {
    Ok(kinds) ->
      judge_spawns(
        tables:,
        key:,
        rows: spawn_rows,
        kills:,
        kinds:,
        factions: factions_for_spawns,
        sets: sets_for_spawns,
        standing_creatures: content_standing_creature.that_must_stand(
          standing: result.unwrap(standing, or: set.new()),
          step_ons: step_on_rows,
        ),
        vendor_creatures:,
        routes:,
        grounds: result.unwrap(grounds, or: dict.new()),
        refused: list.append(refusals_before, refusals_after) != [],
      )
    Error(Nil) -> nothing_judged()
  }
  case
    list.flatten([
      refusals_before,
      objective_spawn_report.labelled(refusals: judged.refusals, placed:),
      refusals_after,
    ])
  {
    [] -> {
      list.each(judged.coverage, fn(coverage) {
        runtime.log(
          step.LogInfo,
          spawn.describe_coverage(coverage:),
          step.no_one,
        )
      })
      list.each(objective_spawn_report.report(placed:), fn(line) {
        runtime.log(step.LogInfo, line, step.no_one)
      })
      list.each(
        creature_attack_guess.fights_on_sight_report(
          tables:,
          kills:,
          rows:,
          factions: factions_for_spawns,
        ),
        fn(line) { runtime.log(step.LogInfo, line, step.no_one) },
      )
      list.each(
        creature_attack_guess.report(
          derived: guessed,
          kill_named: combatant.kill_named(tables:, kills:),
          class_of: creature_attack_guess.punch_class_reader(
            tables:,
            spawns: creature_attack_guess.nonplayer_spawns(rows:),
            factions: factions_for_spawns,
          ),
        ),
        fn(line) { runtime.log(step.LogInfo, line, step.no_one) },
      )
      log_levels_out_of_range(judged.out_of_range_levels)
      log_place_objectives(
        tables:,
        stored: result.unwrap(places, or: dict.new()),
        standings: judged.standings,
      )
      content_spawn.put_visibility(key:, visibility: judged.visibility)
      case routes {
        Ok(book) -> content_spawn_route.put(key:, book:)
        Error(..) -> Nil
      }
      let flights = content_flight_path.put(key:, tables:)
      runtime.log(
        step.LogInfo,
        flight_book.describe(book: flights),
        step.no_one,
      )
      manifest.put(
        key:,
        manifest: option.map(import_before, fn(held) {
          Manifest(
            spawn_sha256: held.sha256,
            spawn_rows: held.rows,
            rows_sha256: content_spawn.rows_digest(rows:),
            routes_sha256: content_spawn_route.rows_digest(rows: route_rows),
            ground_sha256: content_terrain.digest(
              tables:,
              grounds: result.unwrap(grounds, or: dict.new()),
            ),
          )
        }),
      )
      case grounds {
        Ok(grounds) -> content_terrain.put(key:, grounds:)
        Error(..) -> Nil
      }
      content_spawn.put_loaded_spawns(
        key:,
        loaded: spawn.loaded_spawns(tables:, rows: spawn_rows),
      )
      content_spawn.put_bind_places(
        key:,
        places: bind_creature.landings(tables:, rows:),
      )
      content_standing_creature.put_touch_goals(key:, goals: touches)
      let virtual_slots =
        virtual_pane.counted(
          tables:,
          standing: content_spawn.standing(rows),
          sets: sets_for_spawns,
          touched: touch_goal.objectives(goals: touches),
        )
      content_spawn.put_reused_unit_objectives(
        key:,
        objectives: set.difference(
          objective_units.reused(
            tables:,
            spawn_counts: content_spawn.counts(rows),
            placed_counts: content_spawn.counts(objective_spawn.rows_of(placed)),
            touches:,
          ),
          virtual_pane.supplied_presses(
            tables:,
            slots: virtual_slots,
            spawn_counts: content_spawn.counts(rows),
            sets: sets_for_spawns,
          ),
        ),
      )
      content_spawn.put_virtual_pane_objectives(
        key:,
        objectives: virtual_pane.objectives(slots: virtual_slots),
      )
      content_spawn.put_virtual_press_objectives(
        key:,
        objectives: virtual_pane.presses(slots: virtual_slots),
      )
      objective_set.put(
        key:,
        table: objective.uncountable_hidden_table,
        objectives: objective.uncountable_hidden(
          tables:,
          standing: content_spawn.standing(spawn_rows),
          touches:,
        ),
      )
      let assert Ok(summons) = summons
        as "no kinds were taken, which refuses the kind rows, so the load has refusals and does not reach here"
      content_spawn.put_summon_checks(
        key:,
        checks: spawn.without_tables(
          summons,
          of: server_table.content_entries(),
        ),
      )
      case soldiers {
        Ok(events) ->
          content_soldier_event.put(
            key:,
            events: soldier_event.indexed(events:),
          )
        Error(..) -> Nil
      }
      case kinds {
        Ok(kinds) -> content_creature_kind.put(key:, kinds:)
        Error(..) -> Nil
      }
      case numbers {
        Ok(numbers) -> content_game_number.put(key:, numbers:)
        Error(..) -> Nil
      }
      case classes {
        Ok(classes) -> content_class_resource.put(key:, classes:)
        Error(..) -> Nil
      }
      case proxies {
        Ok(proxies) -> content_server_proxy.put(key:, proxies:)
        Error(..) -> Nil
      }
      case welcomes {
        Ok(welcomes) -> content_zone_welcome.put(key:, welcomes:)
        Error(..) -> Nil
      }
      case tutorials {
        Ok(chain) -> content_tutorial_quest.put(key:, chain:)
        Error(..) -> Nil
      }
      objective_set.put_accepted(key:, checked: objectives)
      case projectors {
        Ok(landings) -> content_projector_landing.put(key:, landings:)
        Error(..) -> Nil
      }
      case exits {
        Ok(exits) -> zone_exit.put(key:, exits:)
        Error(..) -> Nil
      }
      case places {
        Ok(places) -> content_place_goal_marker.put(key:, places:)
        Error(..) -> Nil
      }
      case cave_pads {
        Ok(pads) -> content_cave_entrance.put(key:, pads:)
        Error(..) -> Nil
      }
      case vendors {
        Ok(vendors) -> content_vendor.put(key:, vendors:)
        Error(..) -> Nil
      }
      case drops {
        Ok(lists) -> content_creature_drop.put(key:, lists:)
        Error(..) -> Nil
      }
      case bags {
        Ok(contents) -> content_loot_bag_content.put(key:, contents:)
        Error(..) -> Nil
      }
      case harvest {
        Ok(harvest) -> content_harvest.put(key:, harvest:)
        Error(..) -> Nil
      }
      case events {
        Ok(records) -> content_public_event.put(key:, records:)
        Error(..) -> Nil
      }
      case shop {
        Ok(catalog) -> {
          runtime.log(
            step.LogInfo,
            store_catalog.coverage(catalog:),
            step.no_one,
          )
          content_store_catalog.put(key:, catalog:)
        }
        Error(..) -> Nil
      }
      case sets {
        Ok(sets) -> content_creature_set.put(key:, sets:)
        Error(..) -> Nil
      }
      Ok(Nil)
    }
    refusals -> {
      list.each(refusals, fn(refused) {
        runtime.log(step.LogError, refusal.describe(refused), step.no_one)
      })
      Error(Refused(refusals:))
    }
  }
}

/// The load's failure for a query of the table that fails.
fn query_failed(table: String) -> fn(pog.QueryError) -> LoadError {
  fn(error) { QueryFailed(table:, reason: worker.describe_query_error(error)) }
}

/// The rows of the three harvest tables.
fn harvest_queried(
  db: pog.Connection,
) -> Result(
  #(
    List(harvest_yield.YieldRow),
    List(harvest_yield.StepRow),
    List(harvest_yield.GrantRow),
  ),
  LoadError,
) {
  use yields <- result.try(
    content_harvest.yields(db)
    |> result.map_error(query_failed(harvest_yield.yield_table)),
  )
  use steps <- result.try(
    content_harvest.steps(db)
    |> result.map_error(query_failed(harvest_yield.step_table)),
  )
  use grants <- result.map(
    content_harvest.grants(db)
    |> result.map_error(query_failed(harvest_yield.grant_table)),
  )
  #(yields, steps, grants)
}

/// The rows of the three public event tables.
fn events_queried(
  db: pog.Connection,
) -> Result(
  #(
    List(event_records.RunRow),
    List(event_records.GoalRow),
    List(event_records.UnitRow),
  ),
  LoadError,
) {
  use runs <- result.try(
    content_public_event.runs(db)
    |> result.map_error(query_failed(public_event.run_table)),
  )
  use goals <- result.try(
    content_public_event.goals(db)
    |> result.map_error(query_failed("public_event_goal")),
  )
  use units <- result.map(
    content_public_event.units(db)
    |> result.map_error(query_failed("public_event_unit")),
  )
  #(runs, goals, units)
}

/// What judging the worlds' spawn rows one at a time leaves behind: the parts of a
/// `spawn.Selection` the load reads after the puts, but not the worlds' terms, which are put as
/// each world is judged and kept nowhere.
type Judged {
  Judged(
    refusals: List(Refusal),
    out_of_range_levels: List(spawn_id.SpawnId),
    coverage: List(spawn.WorldCoverage),
    visibility: dict.Dict(Int, List(visibility.Gate)),
    /// Every unit the put worlds stand, for `place_objective.places_without_unit`.
    standings: List(unit_standing.Standing),
  )
}

/// The result when no spawn is judged.
fn nothing_judged() -> Judged {
  Judged(
    refusals: [],
    out_of_range_levels: [],
    coverage: [],
    visibility: dict.new(),
    standings: [],
  )
}

/// Plans the spawn rows (the checklist indexes over every world), then judges each world in turn
/// and puts its term under the key before the next is judged (`content_spawn.put_each`). The terms
/// are put only while no refusal is known: `refused` says one is, and the first refusal of a world
/// stops the puts after it. A row whose combat values are refused is found only when its world is
/// judged, so the worlds before it are put already; the load then fails and the start stops, so
/// those terms are never read.
fn judge_spawns(
  tables tables: store.Tables,
  key key: Key,
  rows rows: List(spawn.Row),
  kills kills: set.Set(Int),
  kinds kinds: creature_kind.Kinds,
  factions factions: creature_faction.Factions,
  sets sets: creature_set.Sets,
  standing_creatures standing_creatures: set.Set(Int),
  vendor_creatures vendor_creatures: set.Set(id.Creature2Id),
  routes routes: Result(creature_route_book.RouteBook, List(Refusal)),
  grounds grounds: dict.Dict(Int, Ground),
  refused refused: Bool,
) -> Judged {
  runtime.log(step.LogInfo, "planning the spawn rows", step.no_one)
  let plan =
    spawn.plan_routed(
      rows:,
      tables:,
      kills:,
      formulas: rating.formulas(tables:),
      kinds:,
      factions:,
      sets:,
      standing_creatures:,
      vendor_creatures:,
      bound_of: case routes {
        Ok(book) -> content_spawn_route.bound_of(book:)
        Error(..) -> spawn.no_bound
      },
      grounds:,
    )
  let worlds = spawn.world_ids(plan:)
  runtime.log(
    step.LogInfo,
    "the spawn rows are planned; judging "
      <> int.to_string(list.length(worlds))
      <> " worlds one at a time",
    step.no_one,
  )
  let planned = spawn.planned_refusals(plan:)
  let judged =
    content_spawn.put_each(
      key:,
      worlds:,
      start: Judged(..nothing_judged(), refusals: planned),
      judge: fn(world_id, judged) {
        let world = spawn.judge_world(plan:, world_id:)
        let #(walked, walk_refusals) = case world.spawns {
          option.None -> #(option.None, [])
          option.Some(spawns) ->
            case event_walks.added(tables:, world_id:, spawns:) {
              Ok(spawns) -> #(option.Some(spawns), [])
              Error(refusals) -> #(option.None, refusals)
            }
        }
        let held = !refused && judged.refusals == []
        let world_refusals = list.append(world.refusals, walk_refusals)
        let refusals = list.append(judged.refusals, world_refusals)
        let put = case held && world_refusals == [] {
          True -> walked
          False -> option.None
        }
        #(
          put,
          Judged(
            refusals:,
            out_of_range_levels: list.append(
              judged.out_of_range_levels,
              world.out_of_range_levels,
            ),
            coverage: case world.coverage {
              option.Some(coverage) -> [coverage, ..judged.coverage]
              option.None -> judged.coverage
            },
            visibility: case world.visibility {
              [] -> judged.visibility
              prerequisites ->
                dict.insert(judged.visibility, world_id, prerequisites)
            },
            standings: case put {
              option.Some(spawns) ->
                list.append(
                  place_objective.standings(tables:, spawns:),
                  judged.standings,
                )
              option.None -> judged.standings
            },
          ),
        )
      },
    )
  runtime.log(step.LogInfo, "the spawns of the worlds are judged", step.no_one)
  Judged(..judged, coverage: list.reverse(judged.coverage))
}

/// The info line of the spawns whose level lies outside their creature's range.
fn log_levels_out_of_range(levels: List(spawn_id.SpawnId)) -> Nil {
  case levels {
    [] -> Nil
    levels ->
      runtime.log(
        step.LogInfo,
        "spawns started with a level outside their creature's range: "
          <> string.join(
          list.map(levels, fn(id) {
            let spawn_id.SpawnId(number) = id
            int.to_string(number)
          }),
          ", ",
        ),
        step.no_one,
      )
  }
}

/// The refusal of each Soldier event's attacker the map could not bring, by the check the wave
/// takes (`spawn.brought`), and of each one it would bring that takes no part in combat.
fn unmade_attackers(
  events events: List(soldier_event.Event),
  checks checks: spawn.SummonChecks,
) -> List(Refusal) {
  use event <- list.flat_map(events)
  use wave <- list.flat_map(event.waves)
  use attacker <- list.filter_map(wave.attackers)
  let refused = fn(rule) {
    Ok(refusal.Refusal(
      soldier_event.attacker_table,
      refusal.RowId(event.id.value),
      rule,
    ))
  }
  let summoned =
    event_summoned(attacker.creature_id, attacker.level, attacker.place)
  case spawn.brought(checks:, summoned:, duty: spawn_source.Attacker) {
    Ok(built) ->
      case built.combat.fights {
        True -> Error(Nil)
        False ->
          refused(
            "its attacker Creature2 "
            <> int.to_string(attacker.creature_id.value)
            <> " takes no part in combat, whatever brings it",
          )
      }
    Error(refusal) ->
      refused(
        "its attacker cannot be made: " <> spawn.describe_refusal(refusal:),
      )
  }
}

/// The refusal of each defended unit the load's checks cannot make.
fn unmade_defended(
  events events: List(soldier_event.Event),
  checks checks: spawn.SummonChecks,
) -> List(Refusal) {
  use event <- list.flat_map(events)
  use unit <- list.filter_map(event.defended)
  case
    spawn.brought(
      checks:,
      summoned: event_summoned(unit.creature_id, unit.level, unit.place),
      duty: spawn_source.Defended(unit.health_share),
    )
  {
    Ok(_) -> Error(Nil)
    Error(refusal) ->
      Ok(refusal.Refusal(
        soldier_event.defended_table,
        refusal.RowId(event.id.value),
        "its defended unit cannot be made: " <> spawn.describe_refusal(refusal:),
      ))
  }
}

/// The run-only spawn an event brings a creature as, for the load to try.
fn event_summoned(
  creature_id: id.Creature2Id,
  level: Int,
  place: start_place.Place,
) -> spawn_source.Summoned {
  spawn_source.Summoned(
    id: spawn_source.first_run_only_id,
    creature_id:,
    level: Some(level),
    place:,
  )
}

/// The info lines of the type 22 objectives with no marker or, with one, a count above 1,
/// which an arrival does not complete, and of the place-counted checklist objectives with
/// a place where no spawn of their group stands, where reaching the place counts nothing.
fn log_place_objectives(
  tables tables: store.Tables,
  stored stored: dict.Dict(Int, List(place_objective.StoredPlace)),
  standings standings: List(unit_standing.Standing),
) -> Nil {
  log_objective_ids(
    place_objective.unmarked(tables:, stored:),
    "type 22 objectives with no place, which no arrival completes",
  )
  log_objective_ids(
    place_objective.repeated(tables:),
    "type 22 objectives with a count above 1, which an arrival does not complete",
  )
  list.each(place_objective.places_without_unit(tables:, standings:), fn(empty) {
    let #(objective_id, places) = empty
    runtime.log(
      step.LogInfo,
      "objective "
        <> int.to_string(objective_id)
        <> " counts nothing at its places "
        <> string.join(list.map(places, int.to_string), ", ")
        <> ", where no spawn of its group stands",
      step.no_one,
    )
  })
}

/// An info line of the objectives' ids after the text, none for no objectives.
fn log_objective_ids(objectives: List(QuestObjective), what: String) -> Nil {
  case objectives {
    [] -> Nil
    _ ->
      runtime.log(
        step.LogInfo,
        what
          <> ": "
          <> string.join(
          list.map(objectives, fn(objective) { int.to_string(objective.id) }),
          ", ",
        ),
        step.no_one,
      )
  }
}

/// Asks the database through the load's pool until it answers, as readiness
/// does at start, warning each window that passes with no answer.
fn wait(
  db db: pog.Connection,
  migrations migrations: List(Migration),
  ask ask: readiness.Settings,
  probe probe: fn(pog.Connection) -> readiness.Probe,
) -> Result(Nil, migration.Refusal) {
  case
    readiness.await(
      probe: probe(db),
      tree: None,
      settings: ask,
      files: migrations,
    )
  {
    readiness.Ready -> Ok(Nil)
    readiness.MigrationsRefused(refusal:) -> Error(refusal)
    readiness.DatabaseUnreachable -> {
      runtime.log(step.LogWarning, "the database is unreachable", step.no_one)
      wait(db:, migrations:, ask:, probe:)
    }
    readiness.TreeEnded(..) ->
      panic as "the content load watches no tree, so none ended"
  }
}

/// A sentence for each way the load can fail, for the message the start stops
/// with: the migrations' difference, the query's reason, or one line for each
/// refused row.
pub fn describe(error error: LoadError) -> String {
  case error {
    MigrationsDiffer(refusal:) -> migration.describe(refusal)
    QueryFailed(table:, reason:) ->
      "the query of the table " <> table <> " failed: " <> reason
    Refused(refusals:) ->
      string.join(list.map(refusals, refusal.describe), "\n")
    SpawnImportChanged(before:, after:) ->
      "the spawn file's import record changed while the spawn rows were read: it was "
      <> describe_import(before)
      <> " before and "
      <> describe_import(after)
      <> " after, so another import ran during the load"
    NamesFailed(failure:) ->
      "the creature names cannot be read: " <> creature_names.describe(failure:)
  }
}

fn describe_import(held: Option(content_spawn.Import)) -> String {
  case held {
    Some(content_spawn.Import(sha256:, rows:)) ->
      sha256 <> " with " <> int.to_string(rows) <> " rows"
    None -> "absent"
  }
}
