//// This module contains the code to run the sql queries defined in
//// `./dev/tools/retail_giver_import/sql`.
//// > 🐿️ This module was generated automatically using v4.7.0 of
//// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
////

import gleam/dynamic/decode
import gleam/option.{type Option}
import pog

/// A row you get from running the `active_rows` query
/// defined in `./dev/tools/retail_giver_import/sql/active_rows.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ActiveRowsRow {
  ActiveRowsRow(
    id: Int,
    creature_id: Int,
    entity_type: Int,
    world_id: Int,
    area_id: Int,
    x: Float,
    y: Float,
    z: Float,
    display_info_id: Int,
    outfit_info_id: Int,
    faction_id: Int,
    base_faction_id: Int,
    page_url: String,
    captured: String,
    facing_guess: Bool,
    location_guess_of: Option(Int),
  )
}

/// The rows the import owns: every row a run of the quest giver import wrote that no run has
/// retired, with the values the import compares to tell a row it would write again from one it
/// would change. A row of another source, or of `retail_record` that no run wrote, is not returned.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn active_rows(
  db: pog.Connection,
) -> Result(pog.Returned(ActiveRowsRow), pog.QueryError) {
  let decoder = {
    use id <- decode.field(0, decode.int)
    use creature_id <- decode.field(1, decode.int)
    use entity_type <- decode.field(2, decode.int)
    use world_id <- decode.field(3, decode.int)
    use area_id <- decode.field(4, decode.int)
    use x <- decode.field(5, decode.float)
    use y <- decode.field(6, decode.float)
    use z <- decode.field(7, decode.float)
    use display_info_id <- decode.field(8, decode.int)
    use outfit_info_id <- decode.field(9, decode.int)
    use faction_id <- decode.field(10, decode.int)
    use base_faction_id <- decode.field(11, decode.int)
    use page_url <- decode.field(12, decode.string)
    use captured <- decode.field(13, decode.string)
    use facing_guess <- decode.field(14, decode.bool)
    use location_guess_of <- decode.field(15, decode.optional(decode.int))
    decode.success(ActiveRowsRow(
      id:,
      creature_id:,
      entity_type:,
      world_id:,
      area_id:,
      x:,
      y:,
      z:,
      display_info_id:,
      outfit_info_id:,
      faction_id:,
      base_faction_id:,
      page_url:,
      captured:,
      facing_guess:,
      location_guess_of:,
    ))
  }

  "-- The rows the import owns: every row a run of the quest giver import wrote that no run has
-- retired, with the values the import compares to tell a row it would write again from one it
-- would change. A row of another source, or of `retail_record` that no run wrote, is not returned.
select
  id,
  creature_id,
  entity_type,
  world_id,
  area_id,
  x,
  y,
  z,
  display_info_id,
  outfit_info_id,
  faction_id,
  base_faction_id,
  coalesce(page_url, '') as page_url,
  coalesce(captured, '') as captured,
  facing_guess,
  location_guess_of
from spawn
where import_id is not null and retired_by_import is null
order by creature_id, world_id, x, z;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Writes one row that the run `import_id` stands, with no source row; the page's address and
/// capture stamp are the retail page's, `facing_guess` says whether the facing is the import's
/// own and `location_guess_of` is how many locations the page lists when the row stands at the
/// first of several (`$22` is 0 for a page of one, which the row stores as none). The table's
/// checks refuse a source other than `retail_record` for a row of a run.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_row(
  db: pog.Connection,
  arg_1: String,
  arg_2: Int,
  arg_3: Int,
  arg_4: Int,
  arg_5: Int,
  arg_6: Int,
  arg_7: Float,
  arg_8: Float,
  arg_9: Float,
  arg_10: Float,
  arg_11: Float,
  arg_12: Float,
  arg_13: Int,
  arg_14: Int,
  arg_15: Int,
  arg_16: Int,
  arg_17: Int,
  arg_18: Int,
  arg_19: String,
  arg_20: String,
  arg_21: Bool,
  arg_22: Int,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Writes one row that the run `import_id` stands, with no source row; the page's address and
-- capture stamp are the retail page's, `facing_guess` says whether the facing is the import's
-- own and `location_guess_of` is how many locations the page lists when the row stands at the
-- first of several (`$22` is 0 for a page of one, which the row stores as none). The table's
-- checks refuse a source other than `retail_record` for a row of a run.
insert into spawn (
  source, import_id, entity_type, creature_id, world_id, area_id, x, y, z,
  rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id,
  base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess,
  location_guess_of
)
values (
  $1, $2, $3, $4, $5, $6, $7, $8, $9,
  $10, $11, $12, $13, $14, $15,
  $16, $17, $18, $19, $20, $21,
  nullif($22, 0)
);
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.float(arg_7))
  |> pog.parameter(pog.float(arg_8))
  |> pog.parameter(pog.float(arg_9))
  |> pog.parameter(pog.float(arg_10))
  |> pog.parameter(pog.float(arg_11))
  |> pog.parameter(pog.float(arg_12))
  |> pog.parameter(pog.int(arg_13))
  |> pog.parameter(pog.int(arg_14))
  |> pog.parameter(pog.int(arg_15))
  |> pog.parameter(pog.int(arg_16))
  |> pog.parameter(pog.int(arg_17))
  |> pog.parameter(pog.int(arg_18))
  |> pog.parameter(pog.text(arg_19))
  |> pog.parameter(pog.text(arg_20))
  |> pog.parameter(pog.bool(arg_21))
  |> pog.parameter(pog.int(arg_22))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Retires the rows of the import named by id (`$1` is the run that retires them, `$2` the ids).
/// A row no run wrote is never retired, whatever the ids say.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn retire_rows(
  db: pog.Connection,
  retired_by_import: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Retires the rows of the import named by id (`$1` is the run that retires them, `$2` the ids).
-- A row no run wrote is never retired, whatever the ids say.
update spawn
set retired_by_import = $1
where id = any($2::int[])
  and import_id is not null
  and retired_by_import is null;
"
  |> pog.query
  |> pog.parameter(pog.int(retired_by_import))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `start_import` query
/// defined in `./dev/tools/retail_giver_import/sql/start_import.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type StartImportRow {
  StartImportRow(id: Int)
}

/// Records a run of the quest giver import with the counts the run will make and the SHA-256 of
/// its input, and gives the run's id: `$1` the digest, then the added, retired and kept rows.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn start_import(
  db: pog.Connection,
  arg_1: String,
  arg_2: Int,
  arg_3: Int,
  arg_4: Int,
) -> Result(pog.Returned(StartImportRow), pog.QueryError) {
  let decoder = {
    use id <- decode.field(0, decode.int)
    decode.success(StartImportRow(id:))
  }

  "-- Records a run of the quest giver import with the counts the run will make and the SHA-256 of
-- its input, and gives the run's id: `$1` the digest, then the added, retired and kept rows.
insert into retail_giver_import (input_sha256, rows_added, rows_retired, rows_kept)
values ($1, $2, $3, $4)
returning id;
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `stored_rows` query
/// defined in `./dev/tools/retail_giver_import/sql/stored_rows.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type StoredRowsRow {
  StoredRowsRow(
    creature_id: Int,
    entity_type: Int,
    world_id: Int,
    x: Float,
    z: Float,
  )
}

/// The spawn rows the import reads to know who a world already stands and which maps a world
/// holds: every row that no run of the quest giver import wrote, of any source and unit type, with
/// its creature, world and place on the ground.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn stored_rows(
  db: pog.Connection,
) -> Result(pog.Returned(StoredRowsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use entity_type <- decode.field(1, decode.int)
    use world_id <- decode.field(2, decode.int)
    use x <- decode.field(3, decode.float)
    use z <- decode.field(4, decode.float)
    decode.success(StoredRowsRow(creature_id:, entity_type:, world_id:, x:, z:))
  }

  "-- The spawn rows the import reads to know who a world already stands and which maps a world
-- holds: every row that no run of the quest giver import wrote, of any source and unit type, with
-- its creature, world and place on the ground.
select
  creature_id,
  entity_type::int as entity_type,
  world_id,
  x,
  z
from spawn
where import_id is null
order by world_id, id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}
