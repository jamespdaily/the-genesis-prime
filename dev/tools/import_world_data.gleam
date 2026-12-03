//// Imports the world database into the content tables (genesis_prime/root/content/content):
//// one importer for each file, all sharing one reader and one writer. The spawn
//// importer reads `spawn.tsv` and `spawn_spline.tsv` (a spawn's route) in the one
//// transaction: the route file's ids must be rows of the spawn file, a route
//// is upserted on its spawn, and the routes the file no longer holds are deleted.
////
//// `gleam run -m tools/import_world_data`
////
//// The folder is `$GENESIS_WORLD_DATA` (a line of `~/.genesis-prime/env.sh`, never
//// committed); the database is the one the server uses, from PGHOST, PGPORT,
//// PGUSER, PGPASSWORD and PGDATABASE. It refuses to run with the variable unset.
////
//// ```
//// file ─▶ reader: the exact header, the field count of each line, each field's
////                 type, finite numbers, ids that repeat, stat arrays of unequal
////                 length; a refusal names the line, the column and the value,
////                 and nothing is written
////      ─▶ writer, one transaction:
////           batches of 5,000 rows through unnest, upserted on `source_row`
////             (a changed row keeps its id; a row that is the same is left alone)
////           each row's stats made the file's
////           the world-database rows no longer in the file deleted, every other
////             source left alone
////           the file's SHA-256 and row count recorded in `content_import`
//// ```
////
//// - **Every range rule is the schema's** (migration 0008): the reader parses and
////   never judges a value, so a unit type of 37 or a faction of 16384 is written
////   to the database, which refuses it. A refusal is reported under its
////   constraint's name with the failing `source_row`, read from the error's
////   detail, and nothing is written (the transaction rolls back).
//// - **The transaction's deadline is sized for the file** (`transaction_deadline_ms`):
////   the pool drops a connection held past its deadline, and the default of 5,000
////   ms is shorter than the whole world database's transaction.
//// - **It is idempotent.** A second run of the same file changes nothing, and
////   prints the counts inserted, changed, removed and unchanged.

import argv
import envoy
import genesis_prime/platform/digest
import gleam/bit_array
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string
import pog
import simplifile
import tools/dev_database
import tools/import_world_data/sql

/// The columns of `spawn.tsv`, in order.
const spawn_columns = [
  "id", "entity_type", "creature_id", "world_id", "area_id", "x", "y", "z",
  "rotation_x", "rotation_y", "rotation_z", "display_info", "outfit_info",
  "faction1", "faction2", "quest_checklist_index", "active_prop_id",
  "world_socket_id", "stat_ids", "stat_values",
]

/// The columns of `spawn_spline.tsv`, in order.
const route_columns = ["id", "spline_id", "mode", "speed", "fx", "fy", "fz"]

/// How many rows one statement writes.
const batch_size = 5000

/// One row of `spawn.tsv`, typed.
type SpawnRecord {
  SpawnRecord(
    source_row: Int,
    entity_type: Int,
    creature_id: Int,
    world_id: Int,
    area_id: Int,
    x: Float,
    y: Float,
    z: Float,
    rotation_x: Float,
    rotation_y: Float,
    rotation_z: Float,
    display_info_id: Int,
    outfit_info_id: Int,
    faction_id: Int,
    base_faction_id: Int,
    active_prop_id: Int,
    world_socket_id: Int,
    stats: List(#(Int, Float)),
  )
}

/// One row of `spawn_spline.tsv`, typed: the route of the spawn whose row in
/// `spawn.tsv` is `source_row`.
type RouteRecord {
  RouteRecord(
    source_row: Int,
    spline_id: Int,
    mode: Int,
    speed: Float,
    offset_x: Float,
    offset_y: Float,
    offset_z: Float,
  )
}

/// Why the reader refuses a file: the line (the header is line 1), the column and
/// the value where there is one.
pub type Refusal {
  WrongHeader(found: String)
  WrongFieldCount(line: Int, found: Int)
  BadField(line: Int, column: String, value: String, wanted: String)
  RepeatedId(line: Int, id: Int)
  UnequalStats(line: Int, ids: Int, values: Int)
}

/// What an import did.
pub type Counts {
  Counts(
    inserted: Int,
    changed: Int,
    unchanged: Int,
    removed: Int,
    stats_written: Int,
    stats_deleted: Int,
    routes_written: Int,
    routes_deleted: Int,
  )
}

/// Why an import did not finish.
pub type Failure {
  /// `GENESIS_WORLD_DATA` is not set.
  NoWorldData
  /// The file could not be read.
  Unreadable(file: String, reason: String)
  /// The reader refused the file; nothing was written.
  FileRefused(refusal: Refusal)
  /// The reader refused `spawn_spline.tsv`; nothing was written.
  RouteFileRefused(refusal: Refusal)
  /// The schema refused a row: the constraint's name, and the row's id in the
  /// file when the error's detail names it. Nothing was written.
  RowRefused(constraint: String, source_row: Option(Int))
  /// The database failed in another way.
  Database(failure: dev_database.Failure)
}

pub fn main() -> Nil {
  dev_database.finish(result: run(), describe:)
}

fn run() -> Result(String, Failure) {
  let _arguments = argv.load().arguments
  use folder <- result.try(
    envoy.get("GENESIS_WORLD_DATA") |> result.replace_error(NoWorldData),
  )
  use db <- result.try(dev_database.connect() |> result.map_error(Database))
  use counts <- result.map(import_spawns(db:, folder:))
  describe_counts(file: "spawn.tsv and spawn_spline.tsv", counts:)
}

/// The spawn importer: reads `spawn.tsv` and `spawn_spline.tsv` in the folder
/// and imports both on the database, in one transaction, or gives why it did
/// not.
pub fn import_spawns(
  db db: pog.Connection,
  folder folder: String,
) -> Result(Counts, Failure) {
  use #(spawn_bytes, spawn_text) <- result.try(read_text(
    folder:,
    name: "spawn.tsv",
  ))
  use #(route_bytes, route_text) <- result.try(read_text(
    folder:,
    name: "spawn_spline.tsv",
  ))
  use records <- result.try(
    parse_spawns(text: spawn_text) |> result.map_error(FileRefused),
  )
  use routes <- result.try(
    parse_routes(
      text: route_text,
      spawns: set.from_list(list.map(records, fn(record) { record.source_row })),
    )
    |> result.map_error(RouteFileRefused),
  )
  write_spawns(
    db:,
    records:,
    routes:,
    spawn_sha256: digest.sha256(spawn_bytes),
    route_sha256: digest.sha256(route_bytes),
  )
}

/// A file of the folder: its bytes and its text.
fn read_text(
  folder folder: String,
  name name: String,
) -> Result(#(BitArray, String), Failure) {
  use bytes <- result.try(
    simplifile.read_bits(folder <> "/" <> name)
    |> result.map_error(fn(error) {
      Unreadable(file: name, reason: simplifile.describe_error(error))
    }),
  )
  use text <- result.map(
    bit_array.to_string(bytes)
    |> result.replace_error(Unreadable(
      file: name,
      reason: "it is not UTF-8 text",
    )),
  )
  #(bytes, text)
}

/// Parses the text of `spawn.tsv`: the header, then one record for each line.
fn parse_spawns(text text: String) -> Result(List(SpawnRecord), Refusal) {
  parse_file(
    text:,
    columns: spawn_columns,
    parse_line:,
    id_of: fn(record: SpawnRecord) { record.source_row },
    check: fn(_line, _record) { Ok(Nil) },
  )
}

/// Parses the text of a world database file: the header, which must be `columns`, then one record for each line
/// (`parse_line` reads a line and gives its record), a record's id (`id_of`) held by no other, and `check` of each
/// record in line order. The first refusal wins.
fn parse_file(
  text text: String,
  columns columns: List(String),
  parse_line parse_line: fn(String, Int) -> Result(record, Refusal),
  id_of id_of: fn(record) -> Int,
  check check: fn(Int, record) -> Result(Nil, Refusal),
) -> Result(List(record), Refusal) {
  case string.split(text, "\n") {
    [header, ..lines] ->
      case string.split(header, "\t") == columns {
        False -> Error(WrongHeader(found: header))
        True ->
          parse_lines(
            lines:,
            line: 2,
            seen: dict.new(),
            parsed: [],
            parse_line:,
            id_of:,
            check:,
          )
      }
    [] -> Error(WrongHeader(found: ""))
  }
}

fn parse_lines(
  lines lines: List(String),
  line line: Int,
  seen seen: dict.Dict(Int, Nil),
  parsed parsed: List(record),
  parse_line parse_line: fn(String, Int) -> Result(record, Refusal),
  id_of id_of: fn(record) -> Int,
  check check: fn(Int, record) -> Result(Nil, Refusal),
) -> Result(List(record), Refusal) {
  case lines {
    [] | [""] -> Ok(list.reverse(parsed))
    [text, ..rest] -> {
      use record <- result.try(parse_line(text, line))
      let id = id_of(record)
      use <- bool.guard(
        when: dict.has_key(seen, id),
        return: Error(RepeatedId(line:, id:)),
      )
      use _ <- result.try(check(line, record))
      parse_lines(
        lines: rest,
        line: line + 1,
        seen: dict.insert(seen, id, Nil),
        parsed: [record, ..parsed],
        parse_line:,
        id_of:,
        check:,
      )
    }
  }
}

fn parse_line(text: String, line: Int) -> Result(SpawnRecord, Refusal) {
  case string.split(text, "\t") {
    [
      id,
      entity_type,
      creature_id,
      world_id,
      area_id,
      x,
      y,
      z,
      rotation_x,
      rotation_y,
      rotation_z,
      display_info,
      outfit_info,
      faction1,
      faction2,
      _quest_checklist_index,
      active_prop_id,
      world_socket_id,
      stat_ids,
      stat_values,
    ] -> {
      let integer = fn(column, value) { whole(line:, column:, value:) }
      let real = fn(column, value) { finite(line:, column:, value:) }
      use source_row <- result.try(integer("id", id))
      use entity_type <- result.try(integer("entity_type", entity_type))
      use creature_id <- result.try(integer("creature_id", creature_id))
      use world_id <- result.try(integer("world_id", world_id))
      use area_id <- result.try(integer("area_id", area_id))
      use x <- result.try(real("x", x))
      use y <- result.try(real("y", y))
      use z <- result.try(real("z", z))
      use rotation_x <- result.try(real("rotation_x", rotation_x))
      use rotation_y <- result.try(real("rotation_y", rotation_y))
      use rotation_z <- result.try(real("rotation_z", rotation_z))
      use display_info_id <- result.try(integer("display_info", display_info))
      use outfit_info_id <- result.try(integer("outfit_info", outfit_info))
      use faction_id <- result.try(integer("faction1", faction1))
      use base_faction_id <- result.try(integer("faction2", faction2))
      use active_prop_id <- result.try(integer("active_prop_id", active_prop_id))
      use world_socket_id <- result.try(integer(
        "world_socket_id",
        world_socket_id,
      ))
      use ids <- result.try(array(line:, column: "stat_ids", value: stat_ids))
      use values <- result.try(array(
        line:,
        column: "stat_values",
        value: stat_values,
      ))
      use stats <- result.try(stats_of(line:, ids:, values:))
      Ok(SpawnRecord(
        source_row:,
        entity_type:,
        creature_id:,
        world_id:,
        area_id:,
        x:,
        y:,
        z:,
        rotation_x:,
        rotation_y:,
        rotation_z:,
        display_info_id:,
        outfit_info_id:,
        faction_id:,
        base_faction_id:,
        active_prop_id:,
        world_socket_id:,
        stats:,
      ))
    }
    fields -> Error(WrongFieldCount(line:, found: list.length(fields)))
  }
}

/// Parses the text of `spawn_spline.tsv`: the header, then one record for each
/// line. `spawns` is the row ids of `spawn.tsv`: a route of a row the file does
/// not hold is refused.
fn parse_routes(
  text text: String,
  spawns spawns: Set(Int),
) -> Result(List(RouteRecord), Refusal) {
  parse_file(
    text:,
    columns: route_columns,
    parse_line: parse_route_line,
    id_of: fn(record: RouteRecord) { record.source_row },
    check: fn(line, record) {
      case set.contains(spawns, record.source_row) {
        True -> Ok(Nil)
        False ->
          Error(BadField(
            line:,
            column: "id",
            value: int.to_string(record.source_row),
            wanted: "the id of a row of spawn.tsv",
          ))
      }
    },
  )
}

fn parse_route_line(text: String, line: Int) -> Result(RouteRecord, Refusal) {
  case string.split(text, "\t") {
    [id, spline_id, mode, speed, fx, fy, fz] -> {
      use source_row <- result.try(whole(line:, column: "id", value: id))
      use spline_id <- result.try(whole(
        line:,
        column: "spline_id",
        value: spline_id,
      ))
      use mode_number <- result.try(whole(line:, column: "mode", value: mode))
      use <- bool.guard(
        when: mode_number < 0 || mode_number > 15,
        return: Error(BadField(
          line:,
          column: "mode",
          value: mode,
          wanted: "a mode from 0 to 15",
        )),
      )
      use speed_number <- result.try(finite(
        line:,
        column: "speed",
        value: speed,
      ))
      use <- bool.guard(
        when: speed_number != -1.0 && speed_number <=. 0.0,
        return: Error(BadField(
          line:,
          column: "speed",
          value: speed,
          wanted: "-1 or a number above 0",
        )),
      )
      use offset_x <- result.try(finite(line:, column: "fx", value: fx))
      use offset_y <- result.try(finite(line:, column: "fy", value: fy))
      use offset_z <- result.try(finite(line:, column: "fz", value: fz))
      Ok(RouteRecord(
        source_row:,
        spline_id:,
        mode: mode_number,
        speed: speed_number,
        offset_x:,
        offset_y:,
        offset_z:,
      ))
    }
    fields -> Error(WrongFieldCount(line:, found: list.length(fields)))
  }
}

fn whole(
  line line: Int,
  column column: String,
  value value: String,
) -> Result(Int, Refusal) {
  int.parse(value)
  |> result.replace_error(BadField(
    line:,
    column:,
    value:,
    wanted: "a whole number",
  ))
}

/// A number that is not NaN or infinite: the reader refuses what does not parse
/// as a finite float.
fn finite(
  line line: Int,
  column column: String,
  value value: String,
) -> Result(Float, Refusal) {
  number(value)
  |> result.replace_error(BadField(
    line:,
    column:,
    value:,
    wanted: "a finite number",
  ))
}

/// A number as Postgres writes it: a whole number (`0`), a decimal (`-1.5`) or one
/// with an exponent (`3.43e+06`, `1e-05`); Gleam's float parser wants a point
/// before an exponent and refuses a whole number.
pub fn number(text: String) -> Result(Float, Nil) {
  case int.parse(text) {
    Ok(whole) -> Ok(int.to_float(whole))
    Error(Nil) ->
      case string.split_once(string.lowercase(text), "e") {
        Ok(#(mantissa, exponent)) ->
          case string.contains(mantissa, ".") {
            True -> float.parse(mantissa <> "e" <> exponent)
            False -> float.parse(mantissa <> ".0e" <> exponent)
          }
        Error(Nil) -> float.parse(text)
      }
  }
}

/// The elements of an array written as `{a,b,c}`, as text.
fn array(
  line line: Int,
  column column: String,
  value value: String,
) -> Result(List(String), Refusal) {
  use <- bool.guard(
    when: !{ string.starts_with(value, "{") && string.ends_with(value, "}") },
    return: Error(BadField(line:, column:, value:, wanted: "an array in braces")),
  )
  case string.slice(value, 1, string.length(value) - 2) {
    "" -> Ok([])
    inside -> Ok(string.split(inside, ","))
  }
}

fn stats_of(
  line line: Int,
  ids ids: List(String),
  values values: List(String),
) -> Result(List(#(Int, Float)), Refusal) {
  use <- bool.guard(
    when: list.length(ids) != list.length(values),
    return: Error(UnequalStats(
      line:,
      ids: list.length(ids),
      values: list.length(values),
    )),
  )
  list.zip(ids, values)
  |> list.try_map(fn(pair) {
    use stat <- result.try(whole(line:, column: "stat_ids", value: pair.0))
    use value <- result.map(finite(line:, column: "stat_values", value: pair.1))
    #(stat, value)
  })
}

/// How long the import's transaction may keep its connection for this many rows
/// of `spawn.tsv`: each statement it runs is allowed pog's own query timeout,
/// 5,000 ms. Each batch of spawns runs four statements (the spawns, the
/// savepoint, the stats, the release of the savepoint), and two more end the
/// spawns (the delete of the removed rows and the record of the import). The
/// route file has a row only for a row of the spawn file, so its batches are no
/// more than the spawn file's, each with three statements (the savepoint, the
/// routes, the release) and the same two at the end. The transaction grows with
/// the file, so a deadline that did not would end it under load.
pub fn transaction_deadline_ms(rows rows: Int) -> Int {
  let batches = { rows + batch_size - 1 } / batch_size
  { batches * 7 + 4 } * dev_database.default_timeout_ms
}

/// Writes the records in one transaction: the spawns, the routes, the removals
/// and the record of each file.
fn write_spawns(
  db db: pog.Connection,
  records records: List(SpawnRecord),
  routes routes: List(RouteRecord),
  spawn_sha256 spawn_sha256: String,
  route_sha256 route_sha256: String,
) -> Result(Counts, Failure) {
  dev_database.transaction(
    db:,
    deadline_ms: transaction_deadline_ms(rows: list.length(records)),
    work: fn(tx) {
      use batches <- result.try(
        list.sized_chunk(records, batch_size)
        |> list.try_fold(Counts(0, 0, 0, 0, 0, 0, 0, 0), fn(counts, batch) {
          write_batch(tx:, batch:, counts:)
        }),
      )
      let ids = list.map(records, fn(record) { record.source_row })
      use removed <- result.try(
        sql.delete_removed_spawns(tx, ids) |> result.map_error(database_failure),
      )
      use routes_written <- result.try(
        list.sized_chunk(routes, batch_size)
        |> list.try_fold(0, fn(written, batch) {
          use more <- result.map(write_route_batch(tx:, batch:))
          written + more
        }),
      )
      use routes_removed <- result.try(
        sql.delete_removed_routes(
          tx,
          list.map(routes, fn(route) { route.source_row }),
        )
        |> result.map_error(database_failure),
      )
      use _recorded <- result.try(
        sql.record_import(tx, "spawn.tsv", spawn_sha256, list.length(records))
        |> result.map_error(database_failure),
      )
      use _recorded_routes <- result.map(
        sql.record_import(
          tx,
          "spawn_spline.tsv",
          route_sha256,
          list.length(routes),
        )
        |> result.map_error(database_failure),
      )
      Counts(
        ..batches,
        removed: first_of(removed.rows, fn(row) { row.removed }),
        unchanged: list.length(records) - batches.inserted - batches.changed,
        routes_written:,
        routes_deleted: first_of(routes_removed.rows, fn(row) { row.removed }),
      )
    },
  )
  |> result.map_error(fn(error) {
    case error {
      dev_database.Undone(failure) -> failure
      dev_database.NoConnection -> Database(dev_database.DatabaseDown)
      dev_database.Failed(error) -> database_failure(error)
      dev_database.NotAPool ->
        Database(dev_database.NotChanged(
          "the import needs a pool of connections, not one connection",
        ))
    }
  })
}

/// Writes one batch of routes behind a savepoint, so that a route the schema
/// refuses is named by its row in the route file.
fn write_route_batch(
  tx tx: pog.Connection,
  batch batch: List(RouteRecord),
) -> Result(Int, Failure) {
  let column = fn(read: fn(RouteRecord) -> a) { list.map(batch, read) }
  use written <- result.map(
    behind_savepoint(tx:, attempt: fn() {
      sql.upsert_spawn_routes(
        tx,
        column(fn(r) { r.source_row }),
        column(fn(r) { r.spline_id }),
        column(fn(r) { r.mode }),
        column(fn(r) { r.speed }),
        column(fn(r) { r.offset_x }),
        column(fn(r) { r.offset_y }),
        column(fn(r) { r.offset_z }),
      )
    }),
  )
  first_of(written.rows, fn(row) { row.written })
}

/// A failed query that is not a refused row.
fn database_failure(error: pog.QueryError) -> Failure {
  Database(dev_database.failure_of(error:))
}

/// A failed write of spawn rows: a refused row is named by its constraint and its
/// row in the file, read from the detail's `source_row`.
fn spawn_failure(error: pog.QueryError) -> Failure {
  case error {
    pog.ConstraintViolated(constraint:, detail:, ..) ->
      RowRefused(constraint:, source_row: source_row_of(detail))
    pog.PostgresqlError(..)
    | pog.UnexpectedArgumentCount(..)
    | pog.UnexpectedArgumentType(..)
    | pog.UnexpectedResultType(..)
    | pog.QueryTimeout
    | pog.ConnectionUnavailable -> database_failure(error)
  }
}

fn write_batch(
  tx tx: pog.Connection,
  batch batch: List(SpawnRecord),
  counts counts: Counts,
) -> Result(Counts, Failure) {
  let column = fn(read: fn(SpawnRecord) -> a) { list.map(batch, read) }
  use written <- result.try(
    sql.upsert_spawns(
      tx,
      column(fn(r) { r.source_row }),
      column(fn(r) { r.entity_type }),
      column(fn(r) { r.creature_id }),
      column(fn(r) { r.world_id }),
      column(fn(r) { r.area_id }),
      column(fn(r) { r.x }),
      column(fn(r) { r.y }),
      column(fn(r) { r.z }),
      column(fn(r) { r.rotation_x }),
      column(fn(r) { r.rotation_y }),
      column(fn(r) { r.rotation_z }),
      column(fn(r) { r.display_info_id }),
      column(fn(r) { r.outfit_info_id }),
      column(fn(r) { r.faction_id }),
      column(fn(r) { r.base_faction_id }),
      column(fn(r) { r.active_prop_id }),
      column(fn(r) { r.world_socket_id }),
    )
    |> result.map_error(spawn_failure),
  )
  let triples =
    list.flat_map(batch, fn(record) {
      list.map(record.stats, fn(stat) { #(record.source_row, stat.0, stat.1) })
    })
  use stats <- result.map(write_stats(tx:, triples:, batch:))
  Counts(
    ..counts,
    inserted: counts.inserted + first_of(written.rows, fn(row) { row.inserted }),
    changed: counts.changed + first_of(written.rows, fn(row) { row.changed }),
    stats_written: counts.stats_written
      + first_of(stats.rows, fn(row) { row.written }),
    stats_deleted: counts.stats_deleted
      + first_of(stats.rows, fn(row) { row.deleted }),
  )
}

/// Writes the stats of a batch behind a savepoint.
fn write_stats(
  tx tx: pog.Connection,
  triples triples: List(#(Int, Int, Float)),
  batch batch: List(SpawnRecord),
) -> Result(pog.Returned(sql.UpsertSpawnStatsRow), Failure) {
  behind_savepoint(tx:, attempt: fn() {
    sql.upsert_spawn_stats(
      tx,
      list.map(triples, fn(triple) { triple.0 }),
      list.map(triples, fn(triple) { triple.1 }),
      list.map(triples, fn(triple) { triple.2 }),
      list.map(batch, fn(record) { record.source_row }),
    )
  })
}

/// Runs a write of rows behind a savepoint: a row the schema refuses rolls back
/// to it, which leaves the transaction able to look up the refused row's spawn
/// by its id and name its row in the file. (pog's own nested transaction begins
/// no savepoint and would roll the whole import back.)
fn behind_savepoint(
  tx tx: pog.Connection,
  attempt attempt: fn() -> Result(pog.Returned(row), pog.QueryError),
) -> Result(pog.Returned(row), Failure) {
  use _saved <- result.try(execute(tx, "savepoint rows"))
  case attempt() {
    Ok(written) -> {
      use _released <- result.map(execute(tx, "release savepoint rows"))
      written
    }
    Error(pog.ConstraintViolated(constraint:, detail:, ..)) -> {
      use _rolled_back <- result.try(execute(tx, "rollback to savepoint rows"))
      use source_row <- result.try(row_of_refused(tx:, detail:))
      Error(RowRefused(constraint:, source_row:))
    }
    Error(error) -> Error(database_failure(error))
  }
}

/// One statement with no rows and no parameters.
fn execute(tx: pog.Connection, statement: String) -> Result(Nil, Failure) {
  pog.query(statement)
  |> pog.execute(tx)
  |> result.replace(Nil)
  |> result.map_error(database_failure)
}

/// The row in the file of the spawn a refused stat or route belongs to, from the
/// detail `Failing row contains (spawn_id, ...)`: the first value is the spawn's
/// id in the table, which the table maps to its row in the file. A detail that does
/// not read gives no row; a lookup the database fails is that failure.
fn row_of_refused(
  tx tx: pog.Connection,
  detail detail: String,
) -> Result(Option(Int), Failure) {
  let spawn_id =
    string.split_once(detail, "Failing row contains (")
    |> result.try(fn(split) { string.split(split.1, ", ") |> list.first })
    |> result.try(int.parse)
  case spawn_id {
    Error(Nil) -> Ok(None)
    Ok(spawn_id) ->
      case sql.source_row_of_spawn(tx, spawn_id) {
        Ok(pog.Returned(rows: [row, ..], ..)) -> Ok(row.source_row)
        Ok(pog.Returned(rows: [], ..)) -> Ok(None)
        Error(error) -> Error(database_failure(error))
      }
  }
}

/// The one row an aggregate query gives, read by `read`; 0 when it gave none.
fn first_of(rows: List(row), read: fn(row) -> Int) -> Int {
  case rows {
    [row, ..] -> read(row)
    [] -> 0
  }
}

/// The row id in the file of the row a constraint refused, from the detail
/// `Failing row contains (id, source, source_row, ...)`, the third value.
fn source_row_of(detail: String) -> Option(Int) {
  case string.split_once(detail, "Failing row contains (") {
    Ok(#(_, rest)) ->
      case string.split(rest, ", ") {
        [_, _, source_row, ..] ->
          case int.parse(source_row) {
            Ok(source_row) -> Some(source_row)
            Error(Nil) -> None
          }
        _ -> None
      }
    Error(Nil) -> None
  }
}

/// A sentence for a refusal of the reader.
pub fn describe_refusal(refusal refusal: Refusal) -> String {
  describe_in(file: "spawn.tsv", columns: spawn_columns, refusal:)
}

fn describe_in(
  file file: String,
  columns columns: List(String),
  refusal refusal: Refusal,
) -> String {
  case refusal {
    WrongHeader(found:) ->
      file
      <> " line 1: the header is not the "
      <> int.to_string(list.length(columns))
      <> " columns "
      <> string.join(columns, ", ")
      <> ", it is: "
      <> found
    WrongFieldCount(line:, found:) ->
      file
      <> " line "
      <> int.to_string(line)
      <> ": "
      <> int.to_string(found)
      <> " fields, not "
      <> int.to_string(list.length(columns))
    BadField(line:, column:, value:, wanted:) ->
      file
      <> " line "
      <> int.to_string(line)
      <> ", column "
      <> column
      <> ": "
      <> value
      <> " is not "
      <> wanted
    RepeatedId(line:, id:) ->
      file
      <> " line "
      <> int.to_string(line)
      <> ", column id: "
      <> int.to_string(id)
      <> " is in the file twice"
    UnequalStats(line:, ids:, values:) ->
      file
      <> " line "
      <> int.to_string(line)
      <> ", columns stat_ids and stat_values: "
      <> int.to_string(ids)
      <> " ids and "
      <> int.to_string(values)
      <> " values"
  }
}

/// A sentence for a refusal of the reader of the route file.
pub fn describe_route_refusal(refusal refusal: Refusal) -> String {
  describe_in(file: "spawn_spline.tsv", columns: route_columns, refusal:)
}

fn describe(failure failure: Failure) -> String {
  case failure {
    NoWorldData ->
      "GENESIS_WORLD_DATA is not set: it names the folder of the world database, a line of ~/.genesis-prime/env.sh"
    Unreadable(file:, reason:) ->
      "the file " <> file <> " could not be read: " <> reason
    FileRefused(refusal:) -> describe_refusal(refusal:)
    RouteFileRefused(refusal:) -> describe_route_refusal(refusal:)
    RowRefused(constraint:, source_row:) ->
      "the database refused row "
      <> case source_row {
        Some(row) -> int.to_string(row)
        None -> "?"
      }
      <> " of the world database's files, under the constraint "
      <> constraint
      <> ": nothing was written"
    Database(failure:) -> dev_database.describe(failure, "import spawn.tsv")
  }
}

/// What an import printed: the counts.
fn describe_counts(file file: String, counts counts: Counts) -> String {
  file
  <> ": inserted "
  <> int.to_string(counts.inserted)
  <> ", changed "
  <> int.to_string(counts.changed)
  <> ", removed "
  <> int.to_string(counts.removed)
  <> ", unchanged "
  <> int.to_string(counts.unchanged)
  <> "; stats written "
  <> int.to_string(counts.stats_written)
  <> ", deleted "
  <> int.to_string(counts.stats_deleted)
  <> "; routes written "
  <> int.to_string(counts.routes_written)
  <> ", deleted "
  <> int.to_string(counts.routes_deleted)
}
