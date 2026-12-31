//// The spawn table as the server reads it at start: one query for every row, the
//// rows handed to the pure selection (genesis_prime/shared/creature/spawn), and the
//// spawns that start put into one persistent term for each world that has any, under
//// the load's key.
////
//// ```
//// content.load ─▶ rows(db) ─▶ spawn.plan_routed ─▶ put_each(key, worlds, judge): one world judged, put, dropped, the next
//// a map's start ─▶ world(key, its world id) ─▶ WorldSpawns: no copy, no query
//// the same load  ─▶ spawn.summon_checks(tables, formulas, kinds) ─▶ put_summon_checks(key, checks)
//// a map's start, a creature's start ─▶ summon_checks(key): what a run-only spawn is checked with
//// the same load  ─▶ each world's visibility ─▶ put_visibility (after the worlds)
//// the connection's settings ─▶ visibility(key): each world's visibility prerequisites, loaded
//// the same load  ─▶ counts(rows) ─▶ objective_units.reused ─▶ put_reused_unit_objectives(key)
//// the connection's settings ─▶ reused_unit_objectives(key): the objectives whose unit counts again
//// the same load  ─▶ loaded_spawns(stored and placed rows) ─▶ put_loaded_spawns(key)
//// the connection's settings ─▶ loaded_spawns(key): the stored and placed spawns, which a saved quest's used objects are kept against
//// the same load  ─▶ bind_creature.landings(tables, stored rows) ─▶ put_bind_places(key)
//// the connection's settings ─▶ bind_places(key): where a recall lands a player, by BindPoint id
//// ```
////
//// - **The term** of a world is `WorldSpawns(by_id, objects, cells)`, put once for every
////   row of the client's World table that has a spawn that starts; the rows with none
////   share one empty term.
//// - **The summon checks** are one term (id 0 of table `spawn_summon_checks`),
////   put with the worlds' terms, so a map answers a development summon and a
////   creature's start builds the same run-only spawn from them, with no table
////   read during play.
//// - **The visibility prerequisites** are one term (id 0 of table `spawn_visibility`),
////   put with the worlds' terms: for each world with any, the loaded prerequisites
////   its started spawns and sent objects hide behind, so the connection works out
////   what a player sees with no table read during play.
//// - **The reused unit objectives** are one term (id 0 of table `spawn_reused_unit_objectives`),
////   put with the worlds' terms: the objectives, of every type that counts a use of a unit
////   or a cast at one, whose creatures have fewer spawn rows than the objective's count
////   (genesis_prime/character/quest/objective_units `reused`), so the connection counts each other
////   objective's unit once with no table read during play.
//// - **The query** is `sql/load_spawn_page.sql`, run page by page (`page_size` rows, after the key of the last row) by the load's own pool before
////   the tree starts; nothing queries the table during play.

import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/data/world/spawn_id.{type LoadedSpawns, SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/platform/digest
import genesis_prime/platform/step/runtime
import genesis_prime/platform/store/worker
import genesis_prime/root/content/sql
import genesis_prime/shared/creature/spawn.{
  type Row, type SummonChecks, type WorldSpawns, Row,
}
import genesis_prime/shared/quest/prerequisite.{type Prerequisite}
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/set.{type Set}
import gleam/string
import pog

/// The table's name in the log and in a term.
pub const table = "spawn"

/// One read of the spawn table.
pub type Read {
  /// The spawn file's import record.
  ImportRecord
  /// The page `number` (the first is 1): the rows after the key `after` (world id, id).
  Page(number: Int, after: #(Int, Int))
}

/// A read that failed: which one, the milliseconds from the start of its call to its failure (the
/// wait for the connection included, as pgo's deadline counts it), and what pog said.
pub type ReadFailure {
  ReadFailure(read: Read, elapsed_ms: Int, error: pog.QueryError)
}

/// The failure as a sentence for the log: the read, its time and the database's reason.
pub fn describe_failure(failure failure: ReadFailure) -> String {
  let read = case failure.read {
    ImportRecord -> "the import record"
    Page(number:, after:) ->
      "page "
      <> int.to_string(number)
      <> " after world "
      <> int.to_string(after.0)
      <> " spawn "
      <> int.to_string(after.1)
  }
  read
  <> " took "
  <> int.to_string(failure.elapsed_ms)
  <> " ms: "
  <> worker.describe_query_error(failure.error)
}

/// Runs the query of `read`; a failure says which read it was and how long the call took.
fn timed(
  read read: Read,
  query query: fn() -> Result(value, pog.QueryError),
) -> Result(value, ReadFailure) {
  let started = runtime.monotonic_ms()
  use error <- result.map_error(query())
  ReadFailure(read:, elapsed_ms: runtime.monotonic_ms() - started, error:)
}

/// Every row of the spawn table, in world and id order, or the read that failed.
pub fn rows(db db: pog.Connection) -> Result(List(Row), ReadFailure) {
  pages(db:, page_size:) |> result.map(list.flatten)
}

/// The most rows one query of the spawn table returns.
pub const page_size = 5000

/// The rows of the spawn table in world and id order, in pages of at most `page_size`
/// rows; an empty table gives no page.
pub fn pages(
  db db: pog.Connection,
  page_size page_size: Int,
) -> Result(List(List(Row)), ReadFailure) {
  next_pages(db:, page_size:, after: #(0, 0), read: [])
}

/// The pages after the key `after` (world id, id), each one query of at most `page_size` rows; `read` is the pages so far, last first.
fn next_pages(
  db db: pog.Connection,
  page_size page_size: Int,
  after after: #(Int, Int),
  read read: List(List(Row)),
) -> Result(List(List(Row)), ReadFailure) {
  use returned <- result.try(
    timed(Page(number: list.length(read) + 1, after:), fn() {
      sql.load_spawn_page(db, after.0, after.1, page_size)
    }),
  )
  let page = list.map(returned.rows, row_of)
  case list.last(page) {
    Error(Nil) -> Ok(list.reverse(read))
    Ok(last) -> {
      let SpawnId(id) = last.id
      case list.length(page) < page_size {
        True -> Ok(list.reverse([page, ..read]))
        False ->
          next_pages(db:, page_size:, after: #(last.world_id, id), read: [
            page,
            ..read
          ])
      }
    }
  }
}

fn row_of(row: sql.LoadSpawnPageRow) -> Row {
  Row(
    id: SpawnId(row.id),
    entity_type: row.entity_type,
    creature_id: row.creature_id,
    world_id: row.world_id,
    area_id: row.area_id,
    x: row.x,
    y: row.y,
    z: row.z,
    rotation_x: row.rotation_x,
    rotation_y: row.rotation_y,
    rotation_z: row.rotation_z,
    display_info_id: row.display_info_id,
    outfit_info_id: row.outfit_info_id,
    faction_id: row.faction_id,
    base_faction_id: row.base_faction_id,
    world_object_id: row.active_prop_id,
    world_socket_id: row.world_socket_id,
    health: row.health,
    level: row.level,
  )
}

/// The spawn file's import record: the SHA-256 and row count of the file the import
/// tool read, as `content_import` holds them.
pub type Import {
  Import(sha256: String, rows: Int)
}

/// The import record of `spawn.tsv`, or `None` when the database holds none.
pub fn import_row(
  db db: pog.Connection,
) -> Result(option.Option(Import), ReadFailure) {
  timed(ImportRecord, fn() { sql.load_spawn_import(db) })
  |> result.map(fn(returned) {
    case returned.rows {
      [row] -> option.Some(Import(sha256: row.sha256, rows: row.rows))
      _ -> option.None
    }
  })
}

/// The SHA-256 of the rows as the query returned them, in order: each row's fields
/// as text, in the record's order, one row to a line, so a row changed, added or
/// dropped changes it.
pub fn rows_digest(rows rows: List(Row)) -> String {
  digest.of_lines(list.map(rows, row_text))
}

fn row_text(row: Row) -> String {
  let SpawnId(id) = row.id
  let optional = fn(value) {
    case value {
      option.Some(number) -> float.to_string(number)
      option.None -> "-"
    }
  }
  string.join(
    [
      int.to_string(id),
      int.to_string(row.entity_type),
      int.to_string(row.creature_id),
      int.to_string(row.world_id),
      int.to_string(row.area_id),
      float.to_string(row.x),
      float.to_string(row.y),
      float.to_string(row.z),
      float.to_string(row.rotation_x),
      float.to_string(row.rotation_y),
      float.to_string(row.rotation_z),
      int.to_string(row.display_info_id),
      int.to_string(row.outfit_info_id),
      int.to_string(row.faction_id),
      int.to_string(row.base_faction_id),
      int.to_string(row.world_object_id),
      int.to_string(row.world_socket_id),
      optional(row.health),
      optional(row.level),
    ],
    ",",
  )
}

/// The table name of the visibility prerequisites in a term.
const visibility_table = "spawn_visibility"

/// Judges each world in turn and puts its term under the key before the next world is judged, so
/// no more than one world's spawns are held at once; `judge` is given what the last call returned
/// (`start` for the first) and gives the world's term, `None` for a world that has none, and what
/// the next call is given. The worlds with no spawn share one term, put after the last world is
/// judged. Returns what the last call returned.
pub fn put_each(
  key key: Key,
  worlds worlds: List(Int),
  start start: so_far,
  judge judge: fn(Int, so_far) -> #(option.Option(WorldSpawns), so_far),
) -> so_far {
  let none = spawn.no_spawns()
  let #(so_far, empty) =
    list.fold(worlds, #(start, set.new()), fn(folded, world_id) {
      let #(so_far, empty) = folded
      let #(spawns, so_far) = judge(world_id, so_far)
      case spawns {
        option.Some(spawns) if spawns == none -> #(
          so_far,
          set.insert(empty, world_id),
        )
        option.Some(spawns) -> {
          put_world(key:, world_id:, spawns:)
          #(so_far, empty)
        }
        option.None -> #(so_far, empty)
      }
    })
  store.put_shared_content(key:, table:, ids: empty, value: none)
  so_far
}

/// Writes the visibility prerequisites of the worlds under the key, once: a world
/// with none has no entry.
pub fn put_visibility(
  key key: Key,
  visibility visibility: Dict(Int, List(Prerequisite)),
) -> Nil {
  store.put_content(key:, table: visibility_table, id: 0, value: visibility)
}

/// The visibility prerequisites of each world as the load put them under the key:
/// a world with none has no entry. The load puts the term before the tree starts,
/// so a reader that finds none is a bug and crashes.
pub fn visibility(key key: Key) -> Dict(Int, List(Prerequisite)) {
  store.content(key:, table: visibility_table, id: 0)
}

/// The number of spawn rows of each Creature2 id, in every world: a creature with no row
/// has no entry.
pub fn counts(rows rows: List(Row)) -> Dict(Int, Int) {
  list.fold(rows, dict.new(), fn(counts, row) {
    dict.upsert(counts, row.creature_id, fn(counted) {
      option.unwrap(counted, 0) + 1
    })
  })
}

/// The Creature2 ids that stand: those with a spawn row in any world.
pub fn standing(rows rows: List(Row)) -> Set(Int) {
  set.from_list(list.map(rows, fn(row) { row.creature_id }))
}

/// The table name of the reused unit objectives in a term.
const reused_unit_objectives_table = "spawn_reused_unit_objectives"

/// Writes the QuestObjective ids of the objectives whose unit counts again
/// (`objective_units.reused`) under the key, once.
pub fn put_reused_unit_objectives(
  key key: Key,
  objectives objectives: Set(Int),
) -> Nil {
  store.put_content(
    key:,
    table: reused_unit_objectives_table,
    id: 0,
    value: objectives,
  )
}

/// The reused unit objectives the load put under the key. The load puts the term before
/// the tree starts, so a reader that finds none is a bug and crashes.
pub fn reused_unit_objectives(key key: Key) -> Set(Int) {
  store.content(key:, table: reused_unit_objectives_table, id: 0)
}

/// The table name of the virtual pane objectives in a term.
const virtual_pane_objectives_table = "spawn_virtual_pane_objectives"

/// Writes the QuestObjective ids of the type 32 objectives a kill of a pane creature counts
/// (`virtual_pane.objectives`) under the key, once.
pub fn put_virtual_pane_objectives(
  key key: Key,
  objectives objectives: Set(Int),
) -> Nil {
  store.put_content(
    key:,
    table: virtual_pane_objectives_table,
    id: 0,
    value: objectives,
  )
}

/// The virtual pane objectives the load put under the key. The load puts the term before
/// the tree starts, so a reader that finds none is a bug and crashes.
pub fn virtual_pane_objectives(key key: Key) -> Set(Int) {
  store.content(key:, table: virtual_pane_objectives_table, id: 0)
}

/// The table name of the uncountable hidden objectives in a term.
const uncountable_hidden_objectives_table = "spawn_uncountable_hidden_objectives"

/// Writes the QuestObjective ids of the hidden objectives no creature can count
/// (`objective.uncountable_hidden`) under the key, once.
pub fn put_uncountable_hidden_objectives(
  key key: Key,
  objectives objectives: Set(Int),
) -> Nil {
  store.put_content(
    key:,
    table: uncountable_hidden_objectives_table,
    id: 0,
    value: objectives,
  )
}

/// The uncountable hidden objectives the load put under the key. The load puts the term
/// before the tree starts, so a reader that finds none is a bug and crashes.
pub fn uncountable_hidden_objectives(key key: Key) -> Set(Int) {
  store.content(key:, table: uncountable_hidden_objectives_table, id: 0)
}

/// The table name of the loaded spawns in a term.
const loaded_spawns_table = "loaded_spawns"

/// Writes the loaded spawns under the key, once.
pub fn put_loaded_spawns(key key: Key, loaded loaded: LoadedSpawns) -> Nil {
  store.put_content(key:, table: loaded_spawns_table, id: 0, value: loaded)
}

/// The loaded spawns the load put under the key, the stored rows and the placed ones: what a
/// saved quest's used objects are checked against (genesis_prime/character/quest/quest_log
/// `without_lost_spawns`). The load puts the term before the tree starts, so a reader that
/// finds none is a bug and crashes.
pub fn loaded_spawns(key key: Key) -> LoadedSpawns {
  store.content(key:, table: loaded_spawns_table, id: 0)
}

/// The table name of the bind places in a term.
const bind_places_table = "bind_places"

/// Writes the place a recall lands a player at, by BindPoint id
/// (genesis_prime/shared/creature/bind_creature `landings`), under the key, once.
pub fn put_bind_places(
  key key: Key,
  places places: Dict(Int, start_place.Place),
) -> Nil {
  store.put_content(key:, table: bind_places_table, id: 0, value: places)
}

/// The bind places the load put under the key: what a recall from the Stuck window reads
/// (genesis_prime/character/travel_step `recall_taken`). The load puts the term before the
/// tree starts, so a reader that finds none is a bug and crashes.
pub fn bind_places(key key: Key) -> Dict(Int, start_place.Place) {
  store.content(key:, table: bind_places_table, id: 0)
}

/// Writes one world's spawns under the key, once.
fn put_world(
  key key: Key,
  world_id world_id: Int,
  spawns spawns: WorldSpawns,
) -> Nil {
  store.put_content(key:, table:, id: world_id, value: spawns)
}

/// The spawns that start in the world, as the load put them under the key. The
/// load puts the spawns of every row of the client's World table, empty for a world
/// with none, so a world the load did not put is a bug and crashes the reader.
pub fn world(key key: Key, world_id world_id: Int) -> WorldSpawns {
  store.content(key:, table:, id: world_id)
}

/// The table name of the summon checks in a term.
const summon_checks_table = "spawn_summon_checks"

/// Writes the summon checks under the key, once.
pub fn put_summon_checks(key key: Key, checks checks: SummonChecks) -> Nil {
  store.put_content(key:, table: summon_checks_table, id: 0, value: checks)
}

/// The summon checks the load put under the key. The load puts the term before
/// the tree starts, so a reader that finds none is a bug and crashes.
pub fn summon_checks(key key: Key) -> SummonChecks {
  store.content(key:, table: summon_checks_table, id: 0)
}
