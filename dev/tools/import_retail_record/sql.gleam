//// This module contains the code to run the sql queries defined in
//// `./dev/tools/import_retail_record/sql`.
//// > 🐿️ This module was generated automatically using v4.7.0 of
//// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
////

import gleam/dynamic/decode
import pog

/// A row you get from running the `count_auto_attacks` query
/// defined in `./dev/tools/import_retail_record/sql/count_auto_attacks.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type CountAutoAttacksRow {
  CountAutoAttacksRow(inserted: Int, retired: Int, changed: Int, unchanged: Int)
}

/// Compares the rows of one source of `creature_auto_attack` with the rows the import
/// would write for it (`$1` is the source, `$2` to the last parameter are the columns of
/// those rows, in the order of the table's columns): how many of the rows are new, how many
/// are the same row of a creature and spell with another order, how many are the same, and
/// how many rows of the table the import would no longer write, which a run retires.
/// A row is the same when its creature, spell and order are. Rows of any other
/// source and rows a run has retired are not counted.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn count_auto_attacks(
  db: pog.Connection,
  source: String,
  arg_2: List(Int),
  arg_3: List(Int),
  arg_4: List(Int),
) -> Result(pog.Returned(CountAutoAttacksRow), pog.QueryError) {
  let decoder = {
    use inserted <- decode.field(0, decode.int)
    use retired <- decode.field(1, decode.int)
    use changed <- decode.field(2, decode.int)
    use unchanged <- decode.field(3, decode.int)
    decode.success(CountAutoAttacksRow(
      inserted:,
      retired:,
      changed:,
      unchanged:,
    ))
  }

  "-- Compares the rows of one source of `creature_auto_attack` with the rows the import
-- would write for it (`$1` is the source, `$2` to the last parameter are the columns of
-- those rows, in the order of the table's columns): how many of the rows are new, how many
-- are the same row of a creature and spell with another order, how many are the same, and
-- how many rows of the table the import would no longer write, which a run retires.
-- A row is the same when its creature, spell and order are. Rows of any other
-- source and rows a run has retired are not counted.
with incoming as (
  select * from unnest($2::int[], $3::int[], $4::smallint[])
    as t (creature_id, spell4_id, order_index)
),
existing as (
  select creature_id, spell4_id, order_index
  from creature_auto_attack
  where source = $1 and retired_by_import is null
)
select
  (count(*) filter (where existing.creature_id is null))::int as inserted,
  (count(*) filter (where incoming.creature_id is null))::int as retired,
  (count(*) filter (
    where existing.creature_id is not null
      and incoming.creature_id is not null
      and existing.order_index is distinct from incoming.order_index
  ))::int as changed,
  (count(*) filter (
    where existing.creature_id is not null
      and incoming.creature_id is not null
      and existing.order_index is not distinct from incoming.order_index
  ))::int as unchanged
from incoming
full join existing
  on existing.creature_id = incoming.creature_id
  and existing.spell4_id = incoming.spell4_id;
"
  |> pog.query
  |> pog.parameter(pog.text(source))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `count_specials` query
/// defined in `./dev/tools/import_retail_record/sql/count_specials.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type CountSpecialsRow {
  CountSpecialsRow(inserted: Int, retired: Int, changed: Int, unchanged: Int)
}

/// Compares the rows of one source of `creature_special` with the rows the import
/// would write for it (`$1` is the source, `$2` to the last parameter are the columns of
/// those rows, in the order of the table's columns): how many of the rows are new, how many are the
/// same row of a creature and spell with another order, cooldown or cooldown source, how many
/// are the same, and how many rows of the table the import would no longer write, which a run
/// retires. A row is the same when its creature, spell, order, cooldown and cooldown source are
/// (a cooldown of 10000 ms the client's own and one the server guessed are two rows). Rows of any
/// other source and rows a run has retired are not counted.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn count_specials(
  db: pog.Connection,
  source: String,
  arg_2: List(Int),
  arg_3: List(Int),
  arg_4: List(Int),
  arg_5: List(Int),
  arg_6: List(String),
) -> Result(pog.Returned(CountSpecialsRow), pog.QueryError) {
  let decoder = {
    use inserted <- decode.field(0, decode.int)
    use retired <- decode.field(1, decode.int)
    use changed <- decode.field(2, decode.int)
    use unchanged <- decode.field(3, decode.int)
    decode.success(CountSpecialsRow(inserted:, retired:, changed:, unchanged:))
  }

  "-- Compares the rows of one source of `creature_special` with the rows the import
-- would write for it (`$1` is the source, `$2` to the last parameter are the columns of
-- those rows, in the order of the table's columns): how many of the rows are new, how many are the
-- same row of a creature and spell with another order, cooldown or cooldown source, how many
-- are the same, and how many rows of the table the import would no longer write, which a run
-- retires. A row is the same when its creature, spell, order, cooldown and cooldown source are
-- (a cooldown of 10000 ms the client's own and one the server guessed are two rows). Rows of any
-- other source and rows a run has retired are not counted.
with incoming as (
  select * from unnest($2::int[], $3::int[], $4::smallint[], $5::int[], $6::text[])
    as t (creature_id, spell4_id, order_index, cooldown_ms, cooldown_source)
),
existing as (
  select creature_id, spell4_id, order_index, cooldown_ms, cooldown_source
  from creature_special
  where source = $1 and retired_by_import is null
)
select
  (count(*) filter (where existing.creature_id is null))::int as inserted,
  (count(*) filter (where incoming.creature_id is null))::int as retired,
  (count(*) filter (
    where existing.creature_id is not null
      and incoming.creature_id is not null
      and (existing.order_index, existing.cooldown_ms, existing.cooldown_source)
        is distinct from (incoming.order_index, incoming.cooldown_ms, incoming.cooldown_source)
  ))::int as changed,
  (count(*) filter (
    where existing.creature_id is not null
      and incoming.creature_id is not null
      and (existing.order_index, existing.cooldown_ms, existing.cooldown_source)
        is not distinct from (incoming.order_index, incoming.cooldown_ms, incoming.cooldown_source)
  ))::int as unchanged
from incoming
full join existing
  on existing.creature_id = incoming.creature_id
  and existing.spell4_id = incoming.spell4_id;
"
  |> pog.query
  |> pog.parameter(pog.text(source))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `held_auto_attacks` query
/// defined in `./dev/tools/import_retail_record/sql/held_auto_attacks.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type HeldAutoAttacksRow {
  HeldAutoAttacksRow(creature_id: Int)
}

/// The creatures that hold an auto-attack row no run has retired of a source other than
/// `retail_record` and `retail_page_by_name`: the world database, the server's own choice or
/// a game master. A creature planned by name leaves these rows alone. The retail-record rows
/// are not here: the same run retires those of a creature that no stored spawn places, so a
/// creature planned by name holds none after it.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn held_auto_attacks(
  db: pog.Connection,
) -> Result(pog.Returned(HeldAutoAttacksRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    decode.success(HeldAutoAttacksRow(creature_id:))
  }

  "-- The creatures that hold an auto-attack row no run has retired of a source other than
-- `retail_record` and `retail_page_by_name`: the world database, the server's own choice or
-- a game master. A creature planned by name leaves these rows alone. The retail-record rows
-- are not here: the same run retires those of a creature that no stored spawn places, so a
-- creature planned by name holds none after it.
select distinct creature_id
from creature_auto_attack
where retired_by_import is null
  and source not in ('retail_record', 'retail_page_by_name')
order by creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `held_specials` query
/// defined in `./dev/tools/import_retail_record/sql/held_specials.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type HeldSpecialsRow {
  HeldSpecialsRow(creature_id: Int)
}

/// The creatures that hold a special row no run has retired of a source other than
/// `retail_record` and `retail_page_by_name`: the world database, the server's own choice or
/// a game master. A creature planned by name leaves these rows alone. The retail-record rows
/// are not here: the same run retires those of a creature that no stored spawn places, so a
/// creature planned by name holds none after it.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn held_specials(
  db: pog.Connection,
) -> Result(pog.Returned(HeldSpecialsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    decode.success(HeldSpecialsRow(creature_id:))
  }

  "-- The creatures that hold a special row no run has retired of a source other than
-- `retail_record` and `retail_page_by_name`: the world database, the server's own choice or
-- a game master. A creature planned by name leaves these rows alone. The retail-record rows
-- are not here: the same run retires those of a creature that no stored spawn places, so a
-- creature planned by name holds none after it.
select distinct creature_id
from creature_special
where retired_by_import is null
  and source not in ('retail_record', 'retail_page_by_name')
order by creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Writes the rows the import wants (`$1` is the run that writes them, `$2` their source,
/// `$3` to the last parameter their columns) that the table has no unretired row of that
/// source for, as rows of that source with no source row. A row of another source with the
/// same creature and spell, or the same place in the creature's list, is refused by the
/// table's own keys.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_new_auto_attacks(
  db: pog.Connection,
  arg_1: Int,
  existing_source: String,
  arg_3: List(Int),
  arg_4: List(Int),
  arg_5: List(Int),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Writes the rows the import wants (`$1` is the run that writes them, `$2` their source,
-- `$3` to the last parameter their columns) that the table has no unretired row of that
-- source for, as rows of that source with no source row. A row of another source with the
-- same creature and spell, or the same place in the creature's list, is refused by the
-- table's own keys.
insert into creature_auto_attack (creature_id, spell4_id, order_index, source, import_id)
select creature_id, spell4_id, order_index, $2, $1
from unnest($3::int[], $4::int[], $5::smallint[])
  as incoming (creature_id, spell4_id, order_index)
where not exists (
  select 1
  from creature_auto_attack as existing
  where existing.creature_id = incoming.creature_id
    and existing.spell4_id = incoming.spell4_id
    and existing.source = $2
    and existing.retired_by_import is null
);
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.text(existing_source))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Writes the rows the import wants (`$1` is the run that writes them, `$2` their source,
/// `$3` to the last parameter their columns) that the table has no unretired row of that
/// source for, as rows of that source with no source row. A row of another source with the
/// same creature and spell, or the same place in the creature's list, is refused by the
/// table's own keys.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_new_specials(
  db: pog.Connection,
  arg_1: Int,
  existing_source: String,
  arg_3: List(Int),
  arg_4: List(Int),
  arg_5: List(Int),
  arg_6: List(Int),
  arg_7: List(String),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Writes the rows the import wants (`$1` is the run that writes them, `$2` their source,
-- `$3` to the last parameter their columns) that the table has no unretired row of that
-- source for, as rows of that source with no source row. A row of another source with the
-- same creature and spell, or the same place in the creature's list, is refused by the
-- table's own keys.
insert into creature_special (creature_id, spell4_id, order_index, cooldown_ms, cooldown_source, source, import_id)
select creature_id, spell4_id, order_index, cooldown_ms, cooldown_source, $2, $1
from unnest($3::int[], $4::int[], $5::smallint[], $6::int[], $7::text[])
  as incoming (creature_id, spell4_id, order_index, cooldown_ms, cooldown_source)
where not exists (
  select 1
  from creature_special as existing
  where existing.creature_id = incoming.creature_id
    and existing.spell4_id = incoming.spell4_id
    and existing.source = $2
    and existing.retired_by_import is null
);
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.text(existing_source))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_7))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Retires the rows of one source of `creature_auto_attack` that no run has retired and that
/// are not one of the rows the import would write for it, whole (`$1` is the run that
/// retires them, `$2` the source; `$3` to the last parameter are the columns of the rows to
/// write). Rows of any other source are left alone.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn retire_stale_auto_attacks(
  db: pog.Connection,
  retired_by_import: Int,
  source: String,
  arg_3: List(Int),
  arg_4: List(Int),
  arg_5: List(Int),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Retires the rows of one source of `creature_auto_attack` that no run has retired and that
-- are not one of the rows the import would write for it, whole (`$1` is the run that
-- retires them, `$2` the source; `$3` to the last parameter are the columns of the rows to
-- write). Rows of any other source are left alone.
update creature_auto_attack
set retired_by_import = $1
where source = $2
  and retired_by_import is null
  and not exists (
    select 1
    from unnest($3::int[], $4::int[], $5::smallint[])
      as incoming (creature_id, spell4_id, order_index)
    where incoming.creature_id = creature_auto_attack.creature_id
      and incoming.spell4_id = creature_auto_attack.spell4_id
      and incoming.order_index = creature_auto_attack.order_index
  );
"
  |> pog.query
  |> pog.parameter(pog.int(retired_by_import))
  |> pog.parameter(pog.text(source))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Retires the rows of one source of `creature_special` that no run has retired and that
/// are not one of the rows the import would write for it, whole (`$1` is the run that
/// retires them, `$2` the source; `$3` to the last parameter are the columns of the rows to
/// write). Rows of any other source are left alone.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn retire_stale_specials(
  db: pog.Connection,
  retired_by_import: Int,
  source: String,
  arg_3: List(Int),
  arg_4: List(Int),
  arg_5: List(Int),
  arg_6: List(Int),
  arg_7: List(String),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Retires the rows of one source of `creature_special` that no run has retired and that
-- are not one of the rows the import would write for it, whole (`$1` is the run that
-- retires them, `$2` the source; `$3` to the last parameter are the columns of the rows to
-- write). Rows of any other source are left alone.
update creature_special
set retired_by_import = $1
where source = $2
  and retired_by_import is null
  and not exists (
    select 1
    from unnest($3::int[], $4::int[], $5::smallint[], $6::int[], $7::text[])
      as incoming (creature_id, spell4_id, order_index, cooldown_ms, cooldown_source)
    where incoming.creature_id = creature_special.creature_id
      and incoming.spell4_id = creature_special.spell4_id
      and incoming.order_index = creature_special.order_index
      and incoming.cooldown_ms = creature_special.cooldown_ms
      and incoming.cooldown_source = creature_special.cooldown_source
  );
"
  |> pog.query
  |> pog.parameter(pog.int(retired_by_import))
  |> pog.parameter(pog.text(source))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_6))
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_7))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `spawned_creatures` query
/// defined in `./dev/tools/import_retail_record/sql/spawned_creatures.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type SpawnedCreaturesRow {
  SpawnedCreaturesRow(
    entity_type: Int,
    creature_id: Int,
    world_id: Int,
    area_id: Int,
    spawns: Int,
  )
}

/// Where each creature has spawns: one row for each creature, world, area and unit
/// type, with how many spawn rows stand there. The import chooses the unit types the
/// server fights with in code (genesis_prime/shared/creature/creature_unit_type).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn spawned_creatures(
  db: pog.Connection,
) -> Result(pog.Returned(SpawnedCreaturesRow), pog.QueryError) {
  let decoder = {
    use entity_type <- decode.field(0, decode.int)
    use creature_id <- decode.field(1, decode.int)
    use world_id <- decode.field(2, decode.int)
    use area_id <- decode.field(3, decode.int)
    use spawns <- decode.field(4, decode.int)
    decode.success(SpawnedCreaturesRow(
      entity_type:,
      creature_id:,
      world_id:,
      area_id:,
      spawns:,
    ))
  }

  "-- Where each creature has spawns: one row for each creature, world, area and unit
-- type, with how many spawn rows stand there. The import chooses the unit types the
-- server fights with in code (genesis_prime/shared/creature/creature_unit_type).
select
  entity_type,
  creature_id,
  world_id,
  area_id,
  count(*)::int as spawns
from spawn
where retired_by_import is null
group by entity_type, creature_id, world_id, area_id
order by creature_id, world_id, area_id, entity_type;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `start_import` query
/// defined in `./dev/tools/import_retail_record/sql/start_import.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type StartImportRow {
  StartImportRow(id: Int)
}

/// Records a run of the import with the counts the run will make and the SHA-256 of its
/// input, and gives the run's id: `$1` the digest, then the added, retired and kept counts of
/// the auto-attacks and of the specials.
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
  arg_5: Int,
  arg_6: Int,
  arg_7: Int,
) -> Result(pog.Returned(StartImportRow), pog.QueryError) {
  let decoder = {
    use id <- decode.field(0, decode.int)
    decode.success(StartImportRow(id:))
  }

  "-- Records a run of the import with the counts the run will make and the SHA-256 of its
-- input, and gives the run's id: `$1` the digest, then the added, retired and kept counts of
-- the auto-attacks and of the specials.
insert into retail_record_import (
  input_sha256,
  auto_attacks_added, auto_attacks_retired, auto_attacks_kept,
  specials_added, specials_retired, specials_kept
)
values ($1, $2, $3, $4, $5, $6, $7)
returning id;
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.parameter(pog.int(arg_4))
  |> pog.parameter(pog.int(arg_5))
  |> pog.parameter(pog.int(arg_6))
  |> pog.parameter(pog.int(arg_7))
  |> pog.returning(decoder)
  |> pog.execute(db)
}
