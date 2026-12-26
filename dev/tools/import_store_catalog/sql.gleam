//// This module contains the code to run the sql queries defined in
//// `./dev/tools/import_store_catalog/sql`.
//// > 🐿️ This module was generated automatically using v4.7.0 of
//// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
////

import gleam/dynamic/decode
import gleam/json.{type Json}
import pog

/// Removes every row the import wrote. One statement, so an offer and its tile go together.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn clear_store_catalog(
  db: pog.Connection,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Removes every row the import wrote. One statement, so an offer and its tile go together.
with offers as (
  delete from store_offer where source = 'reported_retail_record'
), tiles as (
  delete from store_group where source = 'reported_retail_record'
)
delete from store_category where source = 'reported_retail_record'
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Runs the `insert_store_categories` query
/// defined in `./dev/tools/import_store_catalog/sql/insert_store_categories.sql`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_store_categories(
  db: pog.Connection,
  arg_1: Json,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "insert into store_category
  (category_id, parent_id, position, visible, name, description, source)
select category_id, parent_id, position, visible, name, description,
  'reported_retail_record'
from jsonb_to_recordset($1) as given(
  category_id integer, parent_id integer, position integer, visible boolean,
  name text, description text)
"
  |> pog.query
  |> pog.parameter(pog.text(json.to_string(arg_1)))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Runs the `insert_store_groups` query
/// defined in `./dev/tools/import_store_catalog/sql/insert_store_groups.sql`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_store_groups(
  db: pog.Connection,
  arg_1: Json,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "insert into store_group
  (group_id, name, description, display_flags, display_info_id, category_ids, positions, source)
select group_id, name, description, display_flags, display_info_id, category_ids, positions,
  'reported_retail_record'
from jsonb_to_recordset($1) as given(
  group_id integer, name text, description text, display_flags integer,
  display_info_id integer, category_ids integer[], positions integer[])
"
  |> pog.query
  |> pog.parameter(pog.text(json.to_string(arg_1)))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Runs the `insert_store_offers` query
/// defined in `./dev/tools/import_store_catalog/sql/insert_store_offers.sql`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_store_offers(
  db: pog.Connection,
  arg_1: Json,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "insert into store_offer
  (offer_id, group_id, name, description, display_flags,
   omnibits, omnibits_list, omnibits_off, protobucks, protobucks_list, protobucks_off,
   account_item_ids, counts, source)
select offer_id, group_id, name, description, display_flags,
  omnibits, omnibits_list, omnibits_off, protobucks, protobucks_list, protobucks_off,
  account_item_ids, counts, 'reported_retail_record'
from jsonb_to_recordset($1) as given(
  offer_id integer, group_id integer, name text, description text, display_flags integer,
  omnibits integer, omnibits_list integer, omnibits_off real,
  protobucks integer, protobucks_list integer, protobucks_off real,
  account_item_ids integer[], counts integer[])
"
  |> pog.query
  |> pog.parameter(pog.text(json.to_string(arg_1)))
  |> pog.returning(decoder)
  |> pog.execute(db)
}
