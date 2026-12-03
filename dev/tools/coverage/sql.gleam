//// This module contains the code to run the sql queries defined in
//// `./dev/tools/coverage/sql`.
//// > 🐿️ This module was generated automatically using v4.7.0 of
//// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
////

import gleam/dynamic/decode
import pog

/// A row you get from running the `loot_creatures` query
/// defined in `./dev/tools/coverage/sql/loot_creatures.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LootCreaturesRow {
  LootCreaturesRow(
    creature_id: Int,
    entity_type: Int,
    has_list: Bool,
    has_guess: Bool,
  )
}

/// The creatures that have a spawn of a unit type, with whether an unretired drop list
/// names them and whether that list is a rank guess: one row for each creature and entity type. The measure keeps the types the
/// server fights with in code (genesis_prime/shared/creature/creature_unit_type).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn loot_creatures(
  db: pog.Connection,
) -> Result(pog.Returned(LootCreaturesRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use entity_type <- decode.field(1, decode.int)
    use has_list <- decode.field(2, decode.bool)
    use has_guess <- decode.field(3, decode.bool)
    decode.success(LootCreaturesRow(
      creature_id:,
      entity_type:,
      has_list:,
      has_guess:,
    ))
  }

  "-- The creatures that have a spawn of a unit type, with whether an unretired drop list
-- names them and whether that list is a rank guess: one row for each creature and entity type. The measure keeps the types the
-- server fights with in code (genesis_prime/shared/creature/creature_unit_type).
select
  s.creature_id,
  s.entity_type,
  exists (
    select 1
    from creature_drop_list as l
    where l.creature_id = s.creature_id and l.retired_by_import is null
  ) as has_list,
  exists (
    select 1
    from creature_drop_list as l
    where l.creature_id = s.creature_id and l.retired_by_import is null and l.rank_guess
  ) as has_guess
from spawn as s
group by s.creature_id, s.entity_type
order by s.creature_id, s.entity_type;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}
