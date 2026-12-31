//// This module contains the code to run the sql queries defined in
//// `./dev/tools/import_zone/sql`.
//// > 🐿️ This module was generated automatically using v4.7.0 of
//// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
////

import gleam/dynamic/decode
import pog

/// A row you get from running the `load_stored_stands` query
/// defined in `./dev/tools/import_zone/sql/load_stored_stands.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadStoredStandsRow {
  LoadStoredStandsRow(
    source: String,
    creature_id: Int,
    world_id: Int,
    area_id: Int,
    x: Float,
    y: Float,
    z: Float,
  )
}

/// The stored stands a zone's rows are compared with, in every world: all but those
/// a run of the retail stands import wrote (`import_id`) and those of the place
/// being written ($1, its file's name; the empty string names no place).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_stored_stands(
  db: pog.Connection,
  arg_1: String,
) -> Result(pog.Returned(LoadStoredStandsRow), pog.QueryError) {
  let decoder = {
    use source <- decode.field(0, decode.string)
    use creature_id <- decode.field(1, decode.int)
    use world_id <- decode.field(2, decode.int)
    use area_id <- decode.field(3, decode.int)
    use x <- decode.field(4, decode.float)
    use y <- decode.field(5, decode.float)
    use z <- decode.field(6, decode.float)
    decode.success(LoadStoredStandsRow(
      source:,
      creature_id:,
      world_id:,
      area_id:,
      x:,
      y:,
      z:,
    ))
  }

  "-- The stored stands a zone's rows are compared with, in every world: all but those
-- a run of the retail stands import wrote (`import_id`) and those of the place
-- being written ($1, its file's name; the empty string names no place).
select source, creature_id, world_id, area_id, x, y, z
from spawn
where import_id is null and (place = '' or place <> $1)
order by id;
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.returning(decoder)
  |> pog.execute(db)
}
