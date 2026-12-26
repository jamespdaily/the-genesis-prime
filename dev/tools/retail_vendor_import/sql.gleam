//// This module contains the code to run the sql queries defined in
//// `./dev/tools/retail_vendor_import/sql`.
//// > 🐿️ This module was generated automatically using v4.7.0 of
//// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
////

import gleam/dynamic/decode
import pog

/// Deletes every retail-record item of the vendors, so the rows the import writes next are the
/// whole record. An item of another source is never deleted.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_vendor_items(
  db: pog.Connection,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Deletes every retail-record item of the vendors, so the rows the import writes next are the
-- whole record. An item of another source is never deleted.
delete from vendor_item
where source = 'retail_record';
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Deletes every vendor the import owns, those of source retail_record or client. A vendor of
/// another source is never deleted; one that still holds an item of another source makes the
/// delete refuse by the items' foreign key.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn delete_vendors(
  db: pog.Connection,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Deletes every vendor the import owns, those of source retail_record or client. A vendor of
-- another source is never deleted; one that still holds an item of another source makes the
-- delete refuse by the items' foreign key.
delete from vendor
where source in ('retail_record', 'client');
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Writes the items the import wants as retail-record rows, one for each position of the lists
/// `$1` to `$3`: the vendor's creature, the item's place in the window and the item. A place or
/// item another source holds is refused by the table's keys.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_vendor_items(
  db: pog.Connection,
  arg_1: List(Int),
  arg_2: List(Int),
  arg_3: List(Int),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Writes the items the import wants as retail-record rows, one for each position of the lists
-- `$1` to `$3`: the vendor's creature, the item's place in the window and the item. A place or
-- item another source holds is refused by the table's keys.
insert into vendor_item (creature_id, position, item_id, source)
select creature_id, position, item_id, 'retail_record'
from unnest($1::int[], $2::int[], $3::int[])
  as incoming (creature_id, position, item_id);
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Writes a vendor for each position of the lists `$1` and `$2`: the creature and the source of
/// its row. A creature another source already holds keeps that row. The multipliers are the
/// table's defaults.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_vendors(
  db: pog.Connection,
  arg_1: List(Int),
  arg_2: List(String),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Writes a vendor for each position of the lists `$1` and `$2`: the creature and the source of
-- its row. A creature another source already holds keeps that row. The multipliers are the
-- table's defaults.
insert into vendor (creature_id, source)
select creature_id, source
from unnest($1::int[], $2::text[]) as incoming (creature_id, source)
on conflict (creature_id) do nothing;
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_2))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `owned_rows` query
/// defined in `./dev/tools/retail_vendor_import/sql/owned_rows.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type OwnedRowsRow {
  OwnedRowsRow(vendors: Int, items: Int)
}

/// How many rows of each vendor table the vendor import owns: the vendors of source
/// retail_record or client and the items of source retail_record.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn owned_rows(
  db: pog.Connection,
) -> Result(pog.Returned(OwnedRowsRow), pog.QueryError) {
  let decoder = {
    use vendors <- decode.field(0, decode.int)
    use items <- decode.field(1, decode.int)
    decode.success(OwnedRowsRow(vendors:, items:))
  }

  "-- How many rows of each vendor table the vendor import owns: the vendors of source
-- retail_record or client and the items of source retail_record.
select
  (select count(*)::int from vendor where source in ('retail_record', 'client')) as vendors,
  (select count(*)::int from vendor_item where source = 'retail_record') as items;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}
