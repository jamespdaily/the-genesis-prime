//// This module contains the code to run the sql queries defined in
//// `./dev/tools/import_loot_bags/sql`.
//// > 🐿️ This module was generated automatically using v4.7.0 of
//// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
////

import gleam/dynamic/decode
import pog

/// Deletes every retail-record row of the loot bags' contents, so the rows the import writes
/// next are the whole record. A row of another source is never deleted.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn clear_loot_bag_contents(
  db: pog.Connection,
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Deletes every retail-record row of the loot bags' contents, so the rows the import writes
-- next are the whole record. A row of another source is never deleted.
delete from loot_bag_content
where source = 'retail_record';
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// Writes the contents the import wants as retail-record rows, one for each position of the
/// lists `$1` to `$6`: the bag's Item2, the item it gave, the recorded openings (kills), how many
/// gave the item (drops), the page's address and its capture stamp. A bag that another source
/// holds an item of is refused by the table's primary key.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_loot_bag_contents(
  db: pog.Connection,
  arg_1: List(Int),
  arg_2: List(Int),
  arg_3: List(Int),
  arg_4: List(Int),
  arg_5: List(String),
  arg_6: List(String),
) -> Result(pog.Returned(Nil), pog.QueryError) {
  let decoder = decode.map(decode.dynamic, fn(_) { Nil })

  "-- Writes the contents the import wants as retail-record rows, one for each position of the
-- lists `$1` to `$6`: the bag's Item2, the item it gave, the recorded openings (kills), how many
-- gave the item (drops), the page's address and its capture stamp. A bag that another source
-- holds an item of is refused by the table's primary key.
insert into loot_bag_content (bag_item2_id, item2_id, kills, drops, page_url, captured, source)
select bag_item2_id, item2_id, kills, drops, page_url, captured, 'retail_record'
from unnest($1::int[], $2::int[], $3::int[], $4::int[], $5::text[], $6::text[])
  as incoming (bag_item2_id, item2_id, kills, drops, page_url, captured);
"
  |> pog.query
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_1))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_2))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_3))
  |> pog.parameter(pog.array(fn(value) { pog.int(value) }, arg_4))
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_5))
  |> pog.parameter(pog.array(fn(value) { pog.text(value) }, arg_6))
  |> pog.returning(decoder)
  |> pog.execute(db)
}
