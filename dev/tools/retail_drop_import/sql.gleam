//// This module contains the code to run the sql queries defined in
//// `./dev/tools/retail_drop_import/sql`.
//// > 🐿️ This module was generated automatically using v4.7.0 of
//// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
////

import gleam/dynamic/decode
import pog

/// A row you get from running the `active_lists` query
/// defined in `./dev/tools/retail_drop_import/sql/active_lists.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type ActiveListsRow {
  ActiveListsRow(
    id: Int,
    creature_id: Int,
    page_url: String,
    captured: String,
    version: String,
    kills: Int,
    rank_guess: Bool,
    rows_signature: String,
  )
}

/// The drop lists the import owns: every list of source `retail_record` that no run has
/// retired, with the signature of its rows and whether it is a rank guess (each item and its drops, in item order, as
/// `item:drops` joined by commas), so the import can tell a list it would write again from
/// one it would change. Lists of any other source are not returned.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn active_lists(
  db: pog.Connection,
) -> Result(pog.Returned(ActiveListsRow), pog.QueryError) {
  let decoder = {
    use id <- decode.field(0, decode.int)
    use creature_id <- decode.field(1, decode.int)
    use page_url <- decode.field(2, decode.string)
    use captured <- decode.field(3, decode.string)
    use version <- decode.field(4, decode.string)
    use kills <- decode.field(5, decode.int)
    use rank_guess <- decode.field(6, decode.bool)
    use rows_signature <- decode.field(7, decode.string)
    decode.success(ActiveListsRow(
      id:,
      creature_id:,
      page_url:,
      captured:,
      version:,
      kills:,
      rank_guess:,
      rows_signature:,
    ))
  }

  "-- The drop lists the import owns: every list of source `retail_record` that no run has
-- retired, with the signature of its rows and whether it is a rank guess (each item and its drops, in item order, as
-- `item:drops` joined by commas), so the import can tell a list it would write again from
-- one it would change. Lists of any other source are not returned.
select
  l.id,
  l.creature_id,
  l.page_url,
  l.captured,
  coalesce(l.version, '') as version,
  l.kills,
  l.rank_guess,
  coalesce((
    select string_agg(d.item2_id::text || ':' || d.drops::text, ',' order by d.item2_id)
    from creature_drop as d
    where d.list_id = l.id
  ), '') as rows_signature
from creature_drop_list as l
where l.source = 'retail_record' and l.retired_by_import is null
order by l.creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `held_by_another_source` query
/// defined in `./dev/tools/retail_drop_import/sql/held_by_another_source.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type HeldByAnotherSourceRow {
  HeldByAnotherSourceRow(creature_id: Int)
}

/// The creatures that hold an active list of a source other than `retail_record`. The import
/// neither writes nor retires such a list, and the table holds one active list for each
/// creature, so it writes none of its own for them.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn held_by_another_source(
  db: pog.Connection,
) -> Result(pog.Returned(HeldByAnotherSourceRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    decode.success(HeldByAnotherSourceRow(creature_id:))
  }

  "-- The creatures that hold an active list of a source other than `retail_record`. The import
-- neither writes nor retires such a list, and the table holds one active list for each
-- creature, so it writes none of its own for them.
select creature_id
from creature_drop_list
where source <> 'retail_record' and retired_by_import is null
order by creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Writes the rows of the lists the run `$1` wrote (`$2` to `$4` are the columns of the
/// rows: the creature, the item and its drops), each with its list's kills and source.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_list_rows(
  db: pog.Connection,
  l_import_id: Int,
  arg_2: List(Int),
  arg_3: List(Int),
  arg_4: List(Int),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Writes the rows of the lists the run `$1` wrote (`$2` to `$4` are the columns of the
-- rows: the creature, the item and its drops), each with its list's kills and source.
insert into creature_drop (list_id, kills, source, item2_id, drops)
select l.id, l.kills, l.source, incoming.item2_id, incoming.drops
from unnest($2::int[], $3::int[], $4::int[]) as incoming (creature_id, item2_id, drops)
join creature_drop_list as l
  on l.creature_id = incoming.creature_id
  and l.import_id = $1
  and l.retired_by_import is null;
"
  |> pog.query
  |> pog.parameter(pog.int(l_import_id))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Writes the lists the import wants (`$1` is the run that writes them; `$2` to the last
/// parameter are the columns of the lists: creature, page address, capture stamp, version
/// with an empty text for a list that names none, kills and whether the list is a rank guess) as retail-record lists. A
/// creature that another list holds, one no run has retired, is refused by the table's
/// unique index on the creature.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_lists(
  db: pog.Connection,
  arg_1: Int,
  arg_2: List(Int),
  arg_3: List(String),
  arg_4: List(String),
  arg_5: List(String),
  arg_6: List(Int),
  arg_7: List(Bool),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Writes the lists the import wants (`$1` is the run that writes them; `$2` to the last
-- parameter are the columns of the lists: creature, page address, capture stamp, version
-- with an empty text for a list that names none, kills and whether the list is a rank guess) as retail-record lists. A
-- creature that another list holds, one no run has retired, is refused by the table's
-- unique index on the creature.
insert into creature_drop_list (creature_id, kills, page_url, captured, version, rank_guess, source, import_id)
select creature_id, kills, page_url, captured, nullif(version, ''), rank_guess, 'retail_record', $1
from unnest($2::int[], $3::text[], $4::text[], $5::text[], $6::int[], $7::bool[])
  as incoming (creature_id, page_url, captured, version, kills, rank_guess);
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.bool(value) }, arg_7))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Retires the retail-record lists named by id (`$1` is the run that retires them, `$2` the
/// ids). A list of another source is never retired, whatever the ids say.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn retire_lists(
  db: pog.Connection,
  retired_by_import: Int,
  arg_2: List(Int),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Retires the retail-record lists named by id (`$1` is the run that retires them, `$2` the
-- ids). A list of another source is never retired, whatever the ids say.
update creature_drop_list
set retired_by_import = $1
where id = any($2::bigint[])
  and source = 'retail_record'
  and retired_by_import is null;
"
  |> pog.query
  |> pog.parameter(pog.int(retired_by_import))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `start_import` query
/// defined in `./dev/tools/retail_drop_import/sql/start_import.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type StartImportRow {
  StartImportRow(id: Int)
}

/// Records a run of the drop import with the counts the run will make and the SHA-256 of its
/// input, and gives the run's id: `$1` the digest, then the added, retired and kept lists.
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

  "-- Records a run of the drop import with the counts the run will make and the SHA-256 of its
-- input, and gives the run's id: `$1` the digest, then the added, retired and kept lists.
insert into retail_drop_import (input_sha256, lists_added, lists_retired, lists_kept)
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
