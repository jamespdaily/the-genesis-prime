//// This module contains the code to run the sql queries defined in
//// `./src/genesis_prime/root/content/sql`.
//// > 🐿️ This module was generated automatically using v4.7.0 of
//// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
////

import gleam/dynamic/decode
import gleam/option.{type Option}
import pog

/// A row you get from running the `load_boss_abilities` query
/// defined in `./src/genesis_prime/root/content/sql/load_boss_abilities.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadBossAbilitiesRow {
  LoadBossAbilitiesRow(
    creature_id: Int,
    spell4_id: Int,
    slot: String,
    order_index: Int,
    first_ms: Int,
    every_ms: Int,
    health_above: Int,
    health_at_most: Int,
  )
}

/// Every row of the boss_ability table, in creature id, slot and list order: the one query the
/// load makes of the table at start (genesis_prime/root/content/boss_ability). The checks run
/// on these rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_boss_abilities(
  db: pog.Connection,
) -> Result(pog.Returned(LoadBossAbilitiesRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use spell4_id <- decode.field(1, decode.int)
    use slot <- decode.field(2, decode.string)
    use order_index <- decode.field(3, decode.int)
    use first_ms <- decode.field(4, decode.int)
    use every_ms <- decode.field(5, decode.int)
    use health_above <- decode.field(6, decode.int)
    use health_at_most <- decode.field(7, decode.int)
    decode.success(LoadBossAbilitiesRow(
      creature_id:,
      spell4_id:,
      slot:,
      order_index:,
      first_ms:,
      every_ms:,
      health_above:,
      health_at_most:,
    ))
  }

  "-- Every row of the boss_ability table, in creature id, slot and list order: the one query the
-- load makes of the table at start (genesis_prime/root/content/boss_ability). The checks run
-- on these rows, not in SQL.
select
  creature_id,
  spell4_id,
  slot,
  order_index,
  first_ms,
  every_ms,
  health_above,
  health_at_most
from boss_ability
order by creature_id, slot, order_index;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_cave_entrances` query
/// defined in `./src/genesis_prime/root/content/sql/load_cave_entrances.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCaveEntrancesRow {
  LoadCaveEntrancesRow(
    public_event_id: Int,
    arrival_world_location2_id: Int,
    surface_spawn_id: Int,
    surface_world_id: Int,
    surface_zone_id: Int,
    surface_x: Float,
    surface_y: Float,
    surface_z: Float,
    cave_spawn_id: Int,
    cave_world_id: Int,
  )
}

/// Every row of the cave_entrance table with the places of its two pads, in event order: the
/// one query the load makes of the table at start (genesis_prime/root/content/cave_entrance).
/// The checks run on these rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_cave_entrances(
  db: pog.Connection,
) -> Result(pog.Returned(LoadCaveEntrancesRow), pog.QueryError) {
  let decoder = {
    use public_event_id <- decode.field(0, decode.int)
    use arrival_world_location2_id <- decode.field(1, decode.int)
    use surface_spawn_id <- decode.field(2, decode.int)
    use surface_world_id <- decode.field(3, decode.int)
    use surface_zone_id <- decode.field(4, decode.int)
    use surface_x <- decode.field(5, decode.float)
    use surface_y <- decode.field(6, decode.float)
    use surface_z <- decode.field(7, decode.float)
    use cave_spawn_id <- decode.field(8, decode.int)
    use cave_world_id <- decode.field(9, decode.int)
    decode.success(LoadCaveEntrancesRow(
      public_event_id:,
      arrival_world_location2_id:,
      surface_spawn_id:,
      surface_world_id:,
      surface_zone_id:,
      surface_x:,
      surface_y:,
      surface_z:,
      cave_spawn_id:,
      cave_world_id:,
    ))
  }

  "-- Every row of the cave_entrance table with the places of its two pads, in event order: the
-- one query the load makes of the table at start (genesis_prime/root/content/cave_entrance).
-- The checks run on these rows, not in SQL.
select
  cave_entrance.public_event_id,
  cave_entrance.arrival_world_location2_id,
  surface.id as surface_spawn_id,
  surface.world_id as surface_world_id,
  surface.area_id as surface_zone_id,
  surface.x as surface_x,
  surface.y as surface_y,
  surface.z as surface_z,
  cave.id as cave_spawn_id,
  cave.world_id as cave_world_id
from cave_entrance
join spawn as surface on surface.id = cave_entrance.surface_spawn_id
join spawn as cave on cave.id = cave_entrance.cave_spawn_id
order by cave_entrance.public_event_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_class_resources` query
/// defined in `./src/genesis_prime/root/content/sql/load_class_resources.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadClassResourcesRow {
  LoadClassResourcesRow(class_id: Int, name: String, value: Float, unit: String)
}

/// Every row of the class_resource table in class and name order: the one query the
/// load makes of the table at start (genesis_prime/root/content/class_resource). The
/// checks run on these rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_class_resources(
  db: pog.Connection,
) -> Result(pog.Returned(LoadClassResourcesRow), pog.QueryError) {
  let decoder = {
    use class_id <- decode.field(0, decode.int)
    use name <- decode.field(1, decode.string)
    use value <- decode.field(2, decode.float)
    use unit <- decode.field(3, decode.string)
    decode.success(LoadClassResourcesRow(class_id:, name:, value:, unit:))
  }

  "-- Every row of the class_resource table in class and name order: the one query the
-- load makes of the table at start (genesis_prime/root/content/class_resource). The
-- checks run on these rows, not in SQL.
select
  class_id,
  name,
  value,
  unit
from class_resource
order by class_id, name;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_creature_auto_attacks` query
/// defined in `./src/genesis_prime/root/content/sql/load_creature_auto_attacks.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCreatureAutoAttacksRow {
  LoadCreatureAutoAttacksRow(creature_id: Int, spell4_id: Int, order_index: Int)
}

/// Every row of the creature_auto_attack table no import has retired, in creature id and turn order: the one
/// query the load makes of the table at start (genesis_prime/root/content/creature_auto_attack).
/// The checks run on these rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_creature_auto_attacks(
  db: pog.Connection,
) -> Result(pog.Returned(LoadCreatureAutoAttacksRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use spell4_id <- decode.field(1, decode.int)
    use order_index <- decode.field(2, decode.int)
    decode.success(LoadCreatureAutoAttacksRow(
      creature_id:,
      spell4_id:,
      order_index:,
    ))
  }

  "-- Every row of the creature_auto_attack table no import has retired, in creature id and turn order: the one
-- query the load makes of the table at start (genesis_prime/root/content/creature_auto_attack).
-- The checks run on these rows, not in SQL.
select
  creature_id,
  spell4_id,
  order_index
from creature_auto_attack
where retired_by_import is null
order by creature_id, order_index;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_creature_auto_attacks_of_source` query
/// defined in `./src/genesis_prime/root/content/sql/load_creature_auto_attacks_of_source.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCreatureAutoAttacksOfSourceRow {
  LoadCreatureAutoAttacksOfSourceRow(
    creature_id: Int,
    spell4_id: Int,
    order_index: Int,
  )
}

/// Every row of the creature_auto_attack table of one source (`$1`) that no import has retired,
/// in creature id and turn order: the second query the load makes of the table
/// (genesis_prime/root/content/creature_auto_attack). The rows of the retail record alone feed
/// the look share of genesis_prime/shared/creature/creature_attack_guess; a row of another
/// source does not. The rows of the retail page by name are read apart for the coverage run.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_creature_auto_attacks_of_source(
  db: pog.Connection,
  source: String,
) -> Result(pog.Returned(LoadCreatureAutoAttacksOfSourceRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use spell4_id <- decode.field(1, decode.int)
    use order_index <- decode.field(2, decode.int)
    decode.success(LoadCreatureAutoAttacksOfSourceRow(
      creature_id:,
      spell4_id:,
      order_index:,
    ))
  }

  "-- Every row of the creature_auto_attack table of one source (`$1`) that no import has retired,
-- in creature id and turn order: the second query the load makes of the table
-- (genesis_prime/root/content/creature_auto_attack). The rows of the retail record alone feed
-- the look share of genesis_prime/shared/creature/creature_attack_guess; a row of another
-- source does not. The rows of the retail page by name are read apart for the coverage run.
select
  creature_id,
  spell4_id,
  order_index
from creature_auto_attack
where source = $1
  and retired_by_import is null
order by creature_id, order_index;
"
  |> pog.query
  |> pog.parameter(pog.text(source))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_creature_drops` query
/// defined in `./src/genesis_prime/root/content/sql/load_creature_drops.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCreatureDropsRow {
  LoadCreatureDropsRow(
    creature_id: Int,
    list_id: Int,
    kills: Int,
    rank_guess: Bool,
    item2_id: Option(Int),
    drops: Option(Int),
  )
}

/// Every drop list no run has retired, with its rows, in creature and item order: one result
/// row for each item of a list, and one with no item for a list that has no row, so the
/// load can refuse it. A list's `kills` is the one the page recorded; `rank_guess` says the list is a guess.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_creature_drops(
  db: pog.Connection,
) -> Result(pog.Returned(LoadCreatureDropsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use list_id <- decode.field(1, decode.int)
    use kills <- decode.field(2, decode.int)
    use rank_guess <- decode.field(3, decode.bool)
    use item2_id <- decode.field(4, decode.optional(decode.int))
    use drops <- decode.field(5, decode.optional(decode.int))
    decode.success(LoadCreatureDropsRow(
      creature_id:,
      list_id:,
      kills:,
      rank_guess:,
      item2_id:,
      drops:,
    ))
  }

  "-- Every drop list no run has retired, with its rows, in creature and item order: one result
-- row for each item of a list, and one with no item for a list that has no row, so the
-- load can refuse it. A list's `kills` is the one the page recorded; `rank_guess` says the list is a guess.
select
  l.creature_id,
  l.id as list_id,
  l.kills,
  l.rank_guess,
  d.item2_id,
  d.drops
from creature_drop_list as l
left join creature_drop as d on d.list_id = l.id
where l.retired_by_import is null
order by l.creature_id, d.item2_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_creature_factions` query
/// defined in `./src/genesis_prime/root/content/sql/load_creature_factions.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCreatureFactionsRow {
  LoadCreatureFactionsRow(creature_id: Int, faction_id: Int)
}

/// Every row of the creature_faction table in creature id order: the one query the
/// load makes of the table at start (genesis_prime/root/content/creature_faction). The
/// checks run on these rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_creature_factions(
  db: pog.Connection,
) -> Result(pog.Returned(LoadCreatureFactionsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use faction_id <- decode.field(1, decode.int)
    decode.success(LoadCreatureFactionsRow(creature_id:, faction_id:))
  }

  "-- Every row of the creature_faction table in creature id order: the one query the
-- load makes of the table at start (genesis_prime/root/content/creature_faction). The
-- checks run on these rows, not in SQL.
select
  creature_id,
  faction_id
from creature_faction
order by creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_creature_kinds` query
/// defined in `./src/genesis_prime/root/content/sql/load_creature_kinds.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCreatureKindsRow {
  LoadCreatureKindsRow(
    creature_id: Int,
    respawn_ms: Int,
    attack_spell4_id: Int,
    attack_interval_ms: Int,
    guard_spell4_id: Option(Int),
    opening_spell4_id: Option(Int),
  )
}

/// Every row of the creature_kind table in creature id order, row 0 the default
/// first: the one query the load makes of the table at start
/// (genesis_prime/root/content/creature_kind). The checks run on these rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_creature_kinds(
  db: pog.Connection,
) -> Result(pog.Returned(LoadCreatureKindsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use respawn_ms <- decode.field(1, decode.int)
    use attack_spell4_id <- decode.field(2, decode.int)
    use attack_interval_ms <- decode.field(3, decode.int)
    use guard_spell4_id <- decode.field(4, decode.optional(decode.int))
    use opening_spell4_id <- decode.field(5, decode.optional(decode.int))
    decode.success(LoadCreatureKindsRow(
      creature_id:,
      respawn_ms:,
      attack_spell4_id:,
      attack_interval_ms:,
      guard_spell4_id:,
      opening_spell4_id:,
    ))
  }

  "-- Every row of the creature_kind table in creature id order, row 0 the default
-- first: the one query the load makes of the table at start
-- (genesis_prime/root/content/creature_kind). The checks run on these rows, not in SQL.
select
  creature_id,
  respawn_ms,
  attack_spell4_id,
  attack_interval_ms,
  guard_spell4_id,
  opening_spell4_id
from creature_kind
order by creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_creature_sets` query
/// defined in `./src/genesis_prime/root/content/sql/load_creature_sets.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCreatureSetsRow {
  LoadCreatureSetsRow(creature_id: Int, set_id: Int)
}

/// Every row of the creature_set table in creature id order: the one query the load makes
/// of the table at start (genesis_prime/root/content/creature_set). The checks run on these
/// rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_creature_sets(
  db: pog.Connection,
) -> Result(pog.Returned(LoadCreatureSetsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use set_id <- decode.field(1, decode.int)
    decode.success(LoadCreatureSetsRow(creature_id:, set_id:))
  }

  "-- Every row of the creature_set table in creature id order: the one query the load makes
-- of the table at start (genesis_prime/root/content/creature_set). The checks run on these
-- rows, not in SQL.
select
  creature_id,
  set_id
from creature_set
order by creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_creature_specials` query
/// defined in `./src/genesis_prime/root/content/sql/load_creature_specials.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadCreatureSpecialsRow {
  LoadCreatureSpecialsRow(
    creature_id: Int,
    spell4_id: Int,
    order_index: Int,
    cooldown_ms: Int,
  )
}

/// Every row of the creature_special table no import has retired, in creature id and list order: the one query
/// the load makes of the table at start (genesis_prime/root/content/creature_special). The
/// checks run on these rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_creature_specials(
  db: pog.Connection,
) -> Result(pog.Returned(LoadCreatureSpecialsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use spell4_id <- decode.field(1, decode.int)
    use order_index <- decode.field(2, decode.int)
    use cooldown_ms <- decode.field(3, decode.int)
    decode.success(LoadCreatureSpecialsRow(
      creature_id:,
      spell4_id:,
      order_index:,
      cooldown_ms:,
    ))
  }

  "-- Every row of the creature_special table no import has retired, in creature id and list order: the one query
-- the load makes of the table at start (genesis_prime/root/content/creature_special). The
-- checks run on these rows, not in SQL.
select
  creature_id,
  spell4_id,
  order_index,
  cooldown_ms
from creature_special
where retired_by_import is null
order by creature_id, order_index;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_dungeon_door_goals` query
/// defined in `./src/genesis_prime/root/content/sql/load_dungeon_door_goals.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadDungeonDoorGoalsRow {
  LoadDungeonDoorGoalsRow(
    event_id: Int,
    creature_id: Int,
    prop: Int,
    objective_id: Int,
  )
}

/// Every goal a door waits for.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_dungeon_door_goals(
  db: pog.Connection,
) -> Result(pog.Returned(LoadDungeonDoorGoalsRow), pog.QueryError) {
  let decoder = {
    use event_id <- decode.field(0, decode.int)
    use creature_id <- decode.field(1, decode.int)
    use prop <- decode.field(2, decode.int)
    use objective_id <- decode.field(3, decode.int)
    decode.success(LoadDungeonDoorGoalsRow(
      event_id:,
      creature_id:,
      prop:,
      objective_id:,
    ))
  }

  "-- Every goal a door waits for.
select event_id, creature_id, prop, objective_id
from content.dungeon_door_goal
order by event_id, creature_id, prop, objective_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_dungeon_doors` query
/// defined in `./src/genesis_prime/root/content/sql/load_dungeon_doors.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadDungeonDoorsRow {
  LoadDungeonDoorsRow(
    event_id: Int,
    creature_id: Int,
    prop: Int,
    used_creature_id: Option(Int),
  )
}

/// Every door rule of the dungeon events.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_dungeon_doors(
  db: pog.Connection,
) -> Result(pog.Returned(LoadDungeonDoorsRow), pog.QueryError) {
  let decoder = {
    use event_id <- decode.field(0, decode.int)
    use creature_id <- decode.field(1, decode.int)
    use prop <- decode.field(2, decode.int)
    use used_creature_id <- decode.field(3, decode.optional(decode.int))
    decode.success(LoadDungeonDoorsRow(
      event_id:,
      creature_id:,
      prop:,
      used_creature_id:,
    ))
  }

  "-- Every door rule of the dungeon events.
select event_id, creature_id, prop, used_creature_id
from content.dungeon_door
order by event_id, creature_id, prop;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_dungeon_entrances` query
/// defined in `./src/genesis_prime/root/content/sql/load_dungeon_entrances.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadDungeonEntrancesRow {
  LoadDungeonEntrancesRow(
    creature_id: Int,
    world_id: Int,
    position: Int,
    return_location_id: Int,
    faction_id: Option(Int),
  )
}

/// Every entrance, in the order of its dungeon's entrances.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_dungeon_entrances(
  db: pog.Connection,
) -> Result(pog.Returned(LoadDungeonEntrancesRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use world_id <- decode.field(1, decode.int)
    use position <- decode.field(2, decode.int)
    use return_location_id <- decode.field(3, decode.int)
    use faction_id <- decode.field(4, decode.optional(decode.int))
    decode.success(LoadDungeonEntrancesRow(
      creature_id:,
      world_id:,
      position:,
      return_location_id:,
      faction_id:,
    ))
  }

  "-- Every entrance, in the order of its dungeon's entrances.
select creature_id, world_id, position, return_location_id, faction_id
from content.dungeon_entrance
order by world_id, position;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_dungeon_events` query
/// defined in `./src/genesis_prime/root/content/sql/load_dungeon_events.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadDungeonEventsRow {
  LoadDungeonEventsRow(
    event_id: Int,
    world_id: Int,
    timer_objective_id: Option(Int),
    timer_within_ms: Option(Int),
    medal_bronze: Option(Int),
    medal_silver: Option(Int),
    medal_gold: Option(Int),
  )
}

/// Every dungeon event, in event order.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_dungeon_events(
  db: pog.Connection,
) -> Result(pog.Returned(LoadDungeonEventsRow), pog.QueryError) {
  let decoder = {
    use event_id <- decode.field(0, decode.int)
    use world_id <- decode.field(1, decode.int)
    use timer_objective_id <- decode.field(2, decode.optional(decode.int))
    use timer_within_ms <- decode.field(3, decode.optional(decode.int))
    use medal_bronze <- decode.field(4, decode.optional(decode.int))
    use medal_silver <- decode.field(5, decode.optional(decode.int))
    use medal_gold <- decode.field(6, decode.optional(decode.int))
    decode.success(LoadDungeonEventsRow(
      event_id:,
      world_id:,
      timer_objective_id:,
      timer_within_ms:,
      medal_bronze:,
      medal_silver:,
      medal_gold:,
    ))
  }

  "-- Every dungeon event, in event order.
select
  event_id, world_id, timer_objective_id, timer_within_ms, medal_bronze, medal_silver,
  medal_gold
from content.dungeon_event
order by event_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_dungeon_goals` query
/// defined in `./src/genesis_prime/root/content/sql/load_dungeon_goals.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadDungeonGoalsRow {
  LoadDungeonGoalsRow(
    objective_id: Int,
    event_id: Int,
    step: Option(Int),
    position: Int,
    kind: String,
    creature_ids: List(Int),
    creature_weights: Option(List(Int)),
    location_id: Option(Int),
    landing_location_id: Option(Int),
    area_zone_id: Option(Int),
    area_x: Option(Float),
    area_z: Option(Float),
    area_radius: Option(Float),
    spent: Bool,
    held: Bool,
    walker_id: Option(Int),
    walk_mark: Option(String),
    opens_with_id: Option(Int),
    opens_after_id: Option(Int),
    spell_ids: List(Int),
    opens_near_radius: Option(Float),
    opens_near_location_id: Option(Int),
    opens_near_x: Option(Float),
    opens_near_z: Option(Float),
  )
}

/// Every goal of the dungeon events, by event and then in the order of its step or of the bonus
/// goals.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_dungeon_goals(
  db: pog.Connection,
) -> Result(pog.Returned(LoadDungeonGoalsRow), pog.QueryError) {
  let decoder = {
    use objective_id <- decode.field(0, decode.int)
    use event_id <- decode.field(1, decode.int)
    use step <- decode.field(2, decode.optional(decode.int))
    use position <- decode.field(3, decode.int)
    use kind <- decode.field(4, decode.string)
    use creature_ids <- decode.field(5, decode.list(decode.int))
    use creature_weights <- decode.field(
      6,
      decode.optional(decode.list(decode.int)),
    )
    use location_id <- decode.field(7, decode.optional(decode.int))
    use landing_location_id <- decode.field(8, decode.optional(decode.int))
    use area_zone_id <- decode.field(9, decode.optional(decode.int))
    use area_x <- decode.field(10, decode.optional(decode.float))
    use area_z <- decode.field(11, decode.optional(decode.float))
    use area_radius <- decode.field(12, decode.optional(decode.float))
    use spent <- decode.field(13, decode.bool)
    use held <- decode.field(14, decode.bool)
    use walker_id <- decode.field(15, decode.optional(decode.int))
    use walk_mark <- decode.field(16, decode.optional(decode.string))
    use opens_with_id <- decode.field(17, decode.optional(decode.int))
    use opens_after_id <- decode.field(18, decode.optional(decode.int))
    use spell_ids <- decode.field(19, decode.list(decode.int))
    use opens_near_radius <- decode.field(20, decode.optional(decode.float))
    use opens_near_location_id <- decode.field(21, decode.optional(decode.int))
    use opens_near_x <- decode.field(22, decode.optional(decode.float))
    use opens_near_z <- decode.field(23, decode.optional(decode.float))
    decode.success(LoadDungeonGoalsRow(
      objective_id:,
      event_id:,
      step:,
      position:,
      kind:,
      creature_ids:,
      creature_weights:,
      location_id:,
      landing_location_id:,
      area_zone_id:,
      area_x:,
      area_z:,
      area_radius:,
      spent:,
      held:,
      walker_id:,
      walk_mark:,
      opens_with_id:,
      opens_after_id:,
      spell_ids:,
      opens_near_radius:,
      opens_near_location_id:,
      opens_near_x:,
      opens_near_z:,
    ))
  }

  "-- Every goal of the dungeon events, by event and then in the order of its step or of the bonus
-- goals.
select
  objective_id, event_id, step, position, kind, creature_ids, creature_weights, location_id,
  landing_location_id, area_zone_id, area_x, area_z, area_radius, spent, held, walker_id,
  walk_mark, opens_with_id, opens_after_id, spell_ids, opens_near_radius,
  opens_near_location_id, opens_near_x, opens_near_z
from content.dungeon_goal
order by event_id, step, position;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_dungeon_pads` query
/// defined in `./src/genesis_prime/root/content/sql/load_dungeon_pads.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadDungeonPadsRow {
  LoadDungeonPadsRow(
    creature_id: Int,
    world_id: Int,
    landing_location_id: Int,
    after_goal_id: Option(Int),
  )
}

/// Every teleport pad and lift.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_dungeon_pads(
  db: pog.Connection,
) -> Result(pog.Returned(LoadDungeonPadsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use world_id <- decode.field(1, decode.int)
    use landing_location_id <- decode.field(2, decode.int)
    use after_goal_id <- decode.field(3, decode.optional(decode.int))
    decode.success(LoadDungeonPadsRow(
      creature_id:,
      world_id:,
      landing_location_id:,
      after_goal_id:,
    ))
  }

  "-- Every teleport pad and lift.
select creature_id, world_id, landing_location_id, after_goal_id
from content.dungeon_pad
order by world_id, creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_dungeon_quest_goals` query
/// defined in `./src/genesis_prime/root/content/sql/load_dungeon_quest_goals.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadDungeonQuestGoalsRow {
  LoadDungeonQuestGoalsRow(
    quest2_id: Int,
    objective_id: Int,
    event_id: Int,
    opens_goal_id: Option(Int),
  )
}

/// The quest goals the moments of the dungeons' events do.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_dungeon_quest_goals(
  db: pog.Connection,
) -> Result(pog.Returned(LoadDungeonQuestGoalsRow), pog.QueryError) {
  let decoder = {
    use quest2_id <- decode.field(0, decode.int)
    use objective_id <- decode.field(1, decode.int)
    use event_id <- decode.field(2, decode.int)
    use opens_goal_id <- decode.field(3, decode.optional(decode.int))
    decode.success(LoadDungeonQuestGoalsRow(
      quest2_id:,
      objective_id:,
      event_id:,
      opens_goal_id:,
    ))
  }

  "-- The quest goals the moments of the dungeons' events do.
select quest2_id, objective_id, event_id, opens_goal_id
from content.dungeon_quest_goal
order by quest2_id, objective_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_dungeon_walk_ambushes` query
/// defined in `./src/genesis_prime/root/content/sql/load_dungeon_walk_ambushes.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadDungeonWalkAmbushesRow {
  LoadDungeonWalkAmbushesRow(
    event_id: Int,
    creature_id: Int,
    position: Int,
    node_event_id: Int,
    ambusher_ids: List(Int),
    at_most_ms: Int,
  )
}

/// Every ambush of the walks, in the order of its part's nodes.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_dungeon_walk_ambushes(
  db: pog.Connection,
) -> Result(pog.Returned(LoadDungeonWalkAmbushesRow), pog.QueryError) {
  let decoder = {
    use event_id <- decode.field(0, decode.int)
    use creature_id <- decode.field(1, decode.int)
    use position <- decode.field(2, decode.int)
    use node_event_id <- decode.field(3, decode.int)
    use ambusher_ids <- decode.field(4, decode.list(decode.int))
    use at_most_ms <- decode.field(5, decode.int)
    decode.success(LoadDungeonWalkAmbushesRow(
      event_id:,
      creature_id:,
      position:,
      node_event_id:,
      ambusher_ids:,
      at_most_ms:,
    ))
  }

  "-- Every ambush of the walks, in the order of its part's nodes.
select event_id, creature_id, position, node_event_id, ambusher_ids, at_most_ms
from content.dungeon_walk_ambush
order by event_id, creature_id, position, node_event_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_dungeon_walk_parts` query
/// defined in `./src/genesis_prime/root/content/sql/load_dungeon_walk_parts.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadDungeonWalkPartsRow {
  LoadDungeonWalkPartsRow(
    event_id: Int,
    creature_id: Int,
    position: Int,
    spline_id: Option(Int),
    location_id: Option(Int),
    pause_ms: Option(Int),
  )
}

/// Every part of the walks, in the order of its walk.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_dungeon_walk_parts(
  db: pog.Connection,
) -> Result(pog.Returned(LoadDungeonWalkPartsRow), pog.QueryError) {
  let decoder = {
    use event_id <- decode.field(0, decode.int)
    use creature_id <- decode.field(1, decode.int)
    use position <- decode.field(2, decode.int)
    use spline_id <- decode.field(3, decode.optional(decode.int))
    use location_id <- decode.field(4, decode.optional(decode.int))
    use pause_ms <- decode.field(5, decode.optional(decode.int))
    decode.success(LoadDungeonWalkPartsRow(
      event_id:,
      creature_id:,
      position:,
      spline_id:,
      location_id:,
      pause_ms:,
    ))
  }

  "-- Every part of the walks, in the order of its walk.
select event_id, creature_id, position, spline_id, location_id, pause_ms
from content.dungeon_walk_part
order by event_id, creature_id, position;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_dungeon_walks` query
/// defined in `./src/genesis_prime/root/content/sql/load_dungeon_walks.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadDungeonWalksRow {
  LoadDungeonWalksRow(
    event_id: Int,
    creature_id: Int,
    opens_goal_id: Int,
    with_group: Bool,
  )
}

/// Every walk of the dungeon events.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_dungeon_walks(
  db: pog.Connection,
) -> Result(pog.Returned(LoadDungeonWalksRow), pog.QueryError) {
  let decoder = {
    use event_id <- decode.field(0, decode.int)
    use creature_id <- decode.field(1, decode.int)
    use opens_goal_id <- decode.field(2, decode.int)
    use with_group <- decode.field(3, decode.bool)
    decode.success(LoadDungeonWalksRow(
      event_id:,
      creature_id:,
      opens_goal_id:,
      with_group:,
    ))
  }

  "-- Every walk of the dungeon events.
select event_id, creature_id, opens_goal_id, with_group
from content.dungeon_walk
order by event_id, creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_dungeon_windows` query
/// defined in `./src/genesis_prime/root/content/sql/load_dungeon_windows.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadDungeonWindowsRow {
  LoadDungeonWindowsRow(
    event_id: Int,
    creature_id: Int,
    from_goal_id: Option(Int),
    until_goal_id: Option(Int),
  )
}

/// Every creature of a dungeon event that stands for a time only.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_dungeon_windows(
  db: pog.Connection,
) -> Result(pog.Returned(LoadDungeonWindowsRow), pog.QueryError) {
  let decoder = {
    use event_id <- decode.field(0, decode.int)
    use creature_id <- decode.field(1, decode.int)
    use from_goal_id <- decode.field(2, decode.optional(decode.int))
    use until_goal_id <- decode.field(3, decode.optional(decode.int))
    decode.success(LoadDungeonWindowsRow(
      event_id:,
      creature_id:,
      from_goal_id:,
      until_goal_id:,
    ))
  }

  "-- Every creature of a dungeon event that stands for a time only.
select event_id, creature_id, from_goal_id, until_goal_id
from content.dungeon_window
order by event_id, creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_dungeons` query
/// defined in `./src/genesis_prime/root/content/sql/load_dungeons.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadDungeonsRow {
  LoadDungeonsRow(
    world_id: Int,
    start_location_id: Int,
    exit_creature_id: Int,
    clicked: Bool,
    circle_x: Option(Float),
    circle_z: Option(Float),
    circle_radius: Option(Float),
    fall_height: Option(Float),
    finder_map_id: Option(Int),
  )
}

/// Every dungeon, in world order.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_dungeons(
  db: pog.Connection,
) -> Result(pog.Returned(LoadDungeonsRow), pog.QueryError) {
  let decoder = {
    use world_id <- decode.field(0, decode.int)
    use start_location_id <- decode.field(1, decode.int)
    use exit_creature_id <- decode.field(2, decode.int)
    use clicked <- decode.field(3, decode.bool)
    use circle_x <- decode.field(4, decode.optional(decode.float))
    use circle_z <- decode.field(5, decode.optional(decode.float))
    use circle_radius <- decode.field(6, decode.optional(decode.float))
    use fall_height <- decode.field(7, decode.optional(decode.float))
    use finder_map_id <- decode.field(8, decode.optional(decode.int))
    decode.success(LoadDungeonsRow(
      world_id:,
      start_location_id:,
      exit_creature_id:,
      clicked:,
      circle_x:,
      circle_z:,
      circle_radius:,
      fall_height:,
      finder_map_id:,
    ))
  }

  "-- Every dungeon, in world order.
select
  world_id, start_location_id, exit_creature_id, clicked, circle_x, circle_z, circle_radius,
  fall_height, finder_map_id
from content.dungeon
order by world_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_game_numbers` query
/// defined in `./src/genesis_prime/root/content/sql/load_game_numbers.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadGameNumbersRow {
  LoadGameNumbersRow(name: String, value: Float, unit: String)
}

/// Every row of the game_number table in name order: the one query the load makes
/// of the table at start (genesis_prime/root/content/game_number). The checks run on
/// these rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_game_numbers(
  db: pog.Connection,
) -> Result(pog.Returned(LoadGameNumbersRow), pog.QueryError) {
  let decoder = {
    use name <- decode.field(0, decode.string)
    use value <- decode.field(1, decode.float)
    use unit <- decode.field(2, decode.string)
    decode.success(LoadGameNumbersRow(name:, value:, unit:))
  }

  "-- Every row of the game_number table in name order: the one query the load makes
-- of the table at start (genesis_prime/root/content/game_number). The checks run on
-- these rows, not in SQL.
select
  name,
  value,
  unit
from game_number
order by name;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_harvest_node_steps` query
/// defined in `./src/genesis_prime/root/content/sql/load_harvest_node_steps.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadHarvestNodeStepsRow {
  LoadHarvestNodeStepsRow(creature_id: Int, level: Int, health_step: Int)
}

/// Every node's health step, in creature and level order.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_harvest_node_steps(
  db: pog.Connection,
) -> Result(pog.Returned(LoadHarvestNodeStepsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use level <- decode.field(1, decode.int)
    use health_step <- decode.field(2, decode.int)
    decode.success(LoadHarvestNodeStepsRow(creature_id:, level:, health_step:))
  }

  "-- Every node's health step, in creature and level order.
select creature_id, level, health_step
from content.harvest_node_step
order by creature_id, level;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_harvest_tool_grants` query
/// defined in `./src/genesis_prime/root/content/sql/load_harvest_tool_grants.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadHarvestToolGrantsRow {
  LoadHarvestToolGrantsRow(quest_objective_id: Int, item2_id: Int)
}

/// Every quest objective that gives a gathering tool, in objective order.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_harvest_tool_grants(
  db: pog.Connection,
) -> Result(pog.Returned(LoadHarvestToolGrantsRow), pog.QueryError) {
  let decoder = {
    use quest_objective_id <- decode.field(0, decode.int)
    use item2_id <- decode.field(1, decode.int)
    decode.success(LoadHarvestToolGrantsRow(quest_objective_id:, item2_id:))
  }

  "-- Every quest objective that gives a gathering tool, in objective order.
select quest_objective_id, item2_id
from content.harvest_tool_grant
order by quest_objective_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_harvest_yields` query
/// defined in `./src/genesis_prime/root/content/sql/load_harvest_yields.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadHarvestYieldsRow {
  LoadHarvestYieldsRow(
    tradeskill_tier_id: Int,
    item2_id: Int,
    role: String,
    drops: Int,
    of_count: Int,
  )
}

/// Every item the nodes of a tradeskill tier give, in tier and item order.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_harvest_yields(
  db: pog.Connection,
) -> Result(pog.Returned(LoadHarvestYieldsRow), pog.QueryError) {
  let decoder = {
    use tradeskill_tier_id <- decode.field(0, decode.int)
    use item2_id <- decode.field(1, decode.int)
    use role <- decode.field(2, decode.string)
    use drops <- decode.field(3, decode.int)
    use of_count <- decode.field(4, decode.int)
    decode.success(LoadHarvestYieldsRow(
      tradeskill_tier_id:,
      item2_id:,
      role:,
      drops:,
      of_count:,
    ))
  }

  "-- Every item the nodes of a tradeskill tier give, in tier and item order.
select tradeskill_tier_id, item2_id, role, drops, \"of\" as of_count
from content.harvest_yield
order by tradeskill_tier_id, item2_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_loot_bag_contents` query
/// defined in `./src/genesis_prime/root/content/sql/load_loot_bag_contents.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadLootBagContentsRow {
  LoadLootBagContentsRow(bag_item2_id: Int, item2_id: Int, drops: Int)
}

/// Every row of the loot bags' contents, in bag and item order: the bag's Item2, an item it gave
/// and how many recorded openings gave it.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_loot_bag_contents(
  db: pog.Connection,
) -> Result(pog.Returned(LoadLootBagContentsRow), pog.QueryError) {
  let decoder = {
    use bag_item2_id <- decode.field(0, decode.int)
    use item2_id <- decode.field(1, decode.int)
    use drops <- decode.field(2, decode.int)
    decode.success(LoadLootBagContentsRow(bag_item2_id:, item2_id:, drops:))
  }

  "-- Every row of the loot bags' contents, in bag and item order: the bag's Item2, an item it gave
-- and how many recorded openings gave it.
select
  bag_item2_id,
  item2_id,
  drops
from loot_bag_content
order by bag_item2_id, item2_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_objective_sets` query
/// defined in `./src/genesis_prime/root/content/sql/load_objective_sets.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadObjectiveSetsRow {
  LoadObjectiveSetsRow(table_name: String, objective_id: Int)
}

/// Every row of the content tables whose rows each name a QuestObjective, in table and key
/// order: the one query the load makes of them at start (genesis_prime/root/content/objective_set).
/// The checks run on these rows, not in SQL. A table of this kind adds one line here.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_objective_sets(
  db: pog.Connection,
) -> Result(pog.Returned(LoadObjectiveSetsRow), pog.QueryError) {
  let decoder = {
    use table_name <- decode.field(0, decode.string)
    use objective_id <- decode.field(1, decode.int)
    decode.success(LoadObjectiveSetsRow(table_name:, objective_id:))
  }

  "-- Every row of the content tables whose rows each name a QuestObjective, in table and key
-- order: the one query the load makes of them at start (genesis_prime/root/content/objective_set).
-- The checks run on these rows, not in SQL. A table of this kind adds one line here.
select 'held_objective' as table_name, objective_id from held_objective
union all
select 'arrival_objective', objective_id from arrival_objective
union all
select 'kill_objective', objective_id from kill_objective
union all
select 'click_objective', objective_id from click_objective
union all
select 'tool_objective', objective_id from tool_objective
order by table_name, objective_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_place_goal_markers` query
/// defined in `./src/genesis_prime/root/content/sql/load_place_goal_markers.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadPlaceGoalMarkersRow {
  LoadPlaceGoalMarkersRow(
    objective_id: Int,
    world_location2_id: Int,
    reach: Option(Float),
  )
}

/// Every row of the place_goal_marker table, in the order of the goal and then the place: the
/// one query the load makes of the table at start (genesis_prime/root/content/place_goal_marker).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_place_goal_markers(
  db: pog.Connection,
) -> Result(pog.Returned(LoadPlaceGoalMarkersRow), pog.QueryError) {
  let decoder = {
    use objective_id <- decode.field(0, decode.int)
    use world_location2_id <- decode.field(1, decode.int)
    use reach <- decode.field(2, decode.optional(decode.float))
    decode.success(LoadPlaceGoalMarkersRow(
      objective_id:,
      world_location2_id:,
      reach:,
    ))
  }

  "-- Every row of the place_goal_marker table, in the order of the goal and then the place: the
-- one query the load makes of the table at start (genesis_prime/root/content/place_goal_marker).
select
  place_goal_marker.objective_id,
  place_goal_marker.world_location2_id,
  place_goal_marker.reach
from place_goal_marker
order by place_goal_marker.objective_id, place_goal_marker.world_location2_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_projector_landings` query
/// defined in `./src/genesis_prime/root/content/sql/load_projector_landings.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadProjectorLandingsRow {
  LoadProjectorLandingsRow(
    creature_id: Int,
    faction_enum: Int,
    objective_id: Int,
    world_location2_id: Int,
  )
}

/// Every row of the projector_landing table in key order: the one query the load makes
/// of the table at start (genesis_prime/root/content/projector_landing). The checks run on
/// these rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_projector_landings(
  db: pog.Connection,
) -> Result(pog.Returned(LoadProjectorLandingsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use faction_enum <- decode.field(1, decode.int)
    use objective_id <- decode.field(2, decode.int)
    use world_location2_id <- decode.field(3, decode.int)
    decode.success(LoadProjectorLandingsRow(
      creature_id:,
      faction_enum:,
      objective_id:,
      world_location2_id:,
    ))
  }

  "-- Every row of the projector_landing table in key order: the one query the load makes
-- of the table at start (genesis_prime/root/content/projector_landing). The checks run on
-- these rows, not in SQL.
select
  creature_id,
  faction_enum,
  objective_id,
  world_location2_id
from projector_landing
order by creature_id, faction_enum;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_public_event_goals` query
/// defined in `./src/genesis_prime/root/content/sql/load_public_event_goals.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadPublicEventGoalsRow {
  LoadPublicEventGoalsRow(
    public_event_id: Int,
    objective_id: Int,
    step: Int,
    needed: Bool,
    may_fail: Bool,
  )
}

/// Every goal a public event runs, in event and objective order.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_public_event_goals(
  db: pog.Connection,
) -> Result(pog.Returned(LoadPublicEventGoalsRow), pog.QueryError) {
  let decoder = {
    use public_event_id <- decode.field(0, decode.int)
    use objective_id <- decode.field(1, decode.int)
    use step <- decode.field(2, decode.int)
    use needed <- decode.field(3, decode.bool)
    use may_fail <- decode.field(4, decode.bool)
    decode.success(LoadPublicEventGoalsRow(
      public_event_id:,
      objective_id:,
      step:,
      needed:,
      may_fail:,
    ))
  }

  "-- Every goal a public event runs, in event and objective order.
select public_event_id, objective_id, step, needed, may_fail
from content.public_event_goal
order by public_event_id, objective_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_public_event_runs` query
/// defined in `./src/genesis_prime/root/content/sql/load_public_event_runs.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadPublicEventRunsRow {
  LoadPublicEventRunsRow(
    public_event_id: Int,
    start_kind: String,
    world_zone_id: Option(Int),
    x: Option(Float),
    z: Option(Float),
    radius: Option(Float),
    first_after_ms: Option(Int),
    every_ms: Option(Int),
    rest_ms: Int,
    reward_type: Int,
  )
}

/// How each open-world public event starts and rests, in event order.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_public_event_runs(
  db: pog.Connection,
) -> Result(pog.Returned(LoadPublicEventRunsRow), pog.QueryError) {
  let decoder = {
    use public_event_id <- decode.field(0, decode.int)
    use start_kind <- decode.field(1, decode.string)
    use world_zone_id <- decode.field(2, decode.optional(decode.int))
    use x <- decode.field(3, decode.optional(decode.float))
    use z <- decode.field(4, decode.optional(decode.float))
    use radius <- decode.field(5, decode.optional(decode.float))
    use first_after_ms <- decode.field(6, decode.optional(decode.int))
    use every_ms <- decode.field(7, decode.optional(decode.int))
    use rest_ms <- decode.field(8, decode.int)
    use reward_type <- decode.field(9, decode.int)
    decode.success(LoadPublicEventRunsRow(
      public_event_id:,
      start_kind:,
      world_zone_id:,
      x:,
      z:,
      radius:,
      first_after_ms:,
      every_ms:,
      rest_ms:,
      reward_type:,
    ))
  }

  "-- How each open-world public event starts and rests, in event order.
select
  public_event_id, start_kind, world_zone_id, x, z, radius, first_after_ms,
  every_ms, rest_ms, reward_type
from content.public_event_run
order by public_event_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_public_event_units` query
/// defined in `./src/genesis_prime/root/content/sql/load_public_event_units.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadPublicEventUnitsRow {
  LoadPublicEventUnitsRow(
    public_event_id: Int,
    unit_number: Int,
    objective_id: Int,
    creature2_id: Int,
    origin: String,
    x: Float,
    y: Float,
    z: Float,
    facing: Float,
    level: Option(Int),
  )
}

/// Every creature a public event brings or uses, in event and unit order.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_public_event_units(
  db: pog.Connection,
) -> Result(pog.Returned(LoadPublicEventUnitsRow), pog.QueryError) {
  let decoder = {
    use public_event_id <- decode.field(0, decode.int)
    use unit_number <- decode.field(1, decode.int)
    use objective_id <- decode.field(2, decode.int)
    use creature2_id <- decode.field(3, decode.int)
    use origin <- decode.field(4, decode.string)
    use x <- decode.field(5, decode.float)
    use y <- decode.field(6, decode.float)
    use z <- decode.field(7, decode.float)
    use facing <- decode.field(8, decode.float)
    use level <- decode.field(9, decode.optional(decode.int))
    decode.success(LoadPublicEventUnitsRow(
      public_event_id:,
      unit_number:,
      objective_id:,
      creature2_id:,
      origin:,
      x:,
      y:,
      z:,
      facing:,
      level:,
    ))
  }

  "-- Every creature a public event brings or uses, in event and unit order.
select
  public_event_id, unit_number, objective_id, creature2_id, origin, x, y, z, facing,
  level
from content.public_event_unit
order by public_event_id, unit_number;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_server_proxies` query
/// defined in `./src/genesis_prime/root/content/sql/load_server_proxies.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadServerProxiesRow {
  LoadServerProxiesRow(spell4_base_id: Int, phase: Int, spell4_id: Int)
}

/// Every row of the server_proxy table in key order: the one query the load makes of
/// the table at start (genesis_prime/root/content/server_proxy). The checks run on these
/// rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_server_proxies(
  db: pog.Connection,
) -> Result(pog.Returned(LoadServerProxiesRow), pog.QueryError) {
  let decoder = {
    use spell4_base_id <- decode.field(0, decode.int)
    use phase <- decode.field(1, decode.int)
    use spell4_id <- decode.field(2, decode.int)
    decode.success(LoadServerProxiesRow(spell4_base_id:, phase:, spell4_id:))
  }

  "-- Every row of the server_proxy table in key order: the one query the load makes of
-- the table at start (genesis_prime/root/content/server_proxy). The checks run on these
-- rows, not in SQL.
select
  spell4_base_id,
  phase,
  spell4_id
from server_proxy
order by spell4_base_id, phase, spell4_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_soldier_event_attackers` query
/// defined in `./src/genesis_prime/root/content/sql/load_soldier_event_attackers.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadSoldierEventAttackersRow {
  LoadSoldierEventAttackersRow(
    event_id: Int,
    wave_index: Int,
    creature_id: Int,
    level: Int,
    world_id: Int,
    world_zone_id: Int,
    x: Float,
    y: Float,
    z: Float,
    boss: Bool,
  )
}

/// Runs the `load_soldier_event_attackers` query
/// defined in `./src/genesis_prime/root/content/sql/load_soldier_event_attackers.sql`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_soldier_event_attackers(
  db: pog.Connection,
) -> Result(pog.Returned(LoadSoldierEventAttackersRow), pog.QueryError) {
  let decoder = {
    use event_id <- decode.field(0, decode.int)
    use wave_index <- decode.field(1, decode.int)
    use creature_id <- decode.field(2, decode.int)
    use level <- decode.field(3, decode.int)
    use world_id <- decode.field(4, decode.int)
    use world_zone_id <- decode.field(5, decode.int)
    use x <- decode.field(6, decode.float)
    use y <- decode.field(7, decode.float)
    use z <- decode.field(8, decode.float)
    use boss <- decode.field(9, decode.bool)
    decode.success(LoadSoldierEventAttackersRow(
      event_id:,
      wave_index:,
      creature_id:,
      level:,
      world_id:,
      world_zone_id:,
      x:,
      y:,
      z:,
      boss:,
    ))
  }

  "select event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss
from content.soldier_event_attacker
order by event_id, wave_index, x, z
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_soldier_event_defended` query
/// defined in `./src/genesis_prime/root/content/sql/load_soldier_event_defended.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadSoldierEventDefendedRow {
  LoadSoldierEventDefendedRow(
    event_id: Int,
    creature_id: Int,
    level: Int,
    world_id: Int,
    world_zone_id: Int,
    x: Float,
    y: Float,
    z: Float,
    health_share: Float,
  )
}

/// Runs the `load_soldier_event_defended` query
/// defined in `./src/genesis_prime/root/content/sql/load_soldier_event_defended.sql`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_soldier_event_defended(
  db: pog.Connection,
) -> Result(pog.Returned(LoadSoldierEventDefendedRow), pog.QueryError) {
  let decoder = {
    use event_id <- decode.field(0, decode.int)
    use creature_id <- decode.field(1, decode.int)
    use level <- decode.field(2, decode.int)
    use world_id <- decode.field(3, decode.int)
    use world_zone_id <- decode.field(4, decode.int)
    use x <- decode.field(5, decode.float)
    use y <- decode.field(6, decode.float)
    use z <- decode.field(7, decode.float)
    use health_share <- decode.field(8, decode.float)
    decode.success(LoadSoldierEventDefendedRow(
      event_id:,
      creature_id:,
      level:,
      world_id:,
      world_zone_id:,
      x:,
      y:,
      z:,
      health_share:,
    ))
  }

  "select event_id, creature_id, level, world_id, world_zone_id, x, y, z, health_share
from content.soldier_event_defended
order by event_id, position
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_soldier_events` query
/// defined in `./src/genesis_prime/root/content/sql/load_soldier_events.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadSoldierEventsRow {
  LoadSoldierEventsRow(
    event_id: Int,
    starter_creature_id: Int,
    pause_ms: Int,
    attacks: String,
  )
}

/// Runs the `load_soldier_events` query
/// defined in `./src/genesis_prime/root/content/sql/load_soldier_events.sql`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_soldier_events(
  db: pog.Connection,
) -> Result(pog.Returned(LoadSoldierEventsRow), pog.QueryError) {
  let decoder = {
    use event_id <- decode.field(0, decode.int)
    use starter_creature_id <- decode.field(1, decode.int)
    use pause_ms <- decode.field(2, decode.int)
    use attacks <- decode.field(3, decode.string)
    decode.success(LoadSoldierEventsRow(
      event_id:,
      starter_creature_id:,
      pause_ms:,
      attacks:,
    ))
  }

  "select event_id, starter_creature_id, pause_ms, attacks
from content.soldier_event
order by event_id
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_spawn_import` query
/// defined in `./src/genesis_prime/root/content/sql/load_spawn_import.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadSpawnImportRow {
  LoadSpawnImportRow(sha256: String, rows: Int)
}

/// The import record of the spawn file: its SHA-256 and row count, when the
/// import tool has run on this database. The load reads it before and after its
/// query of the spawn rows (genesis_prime/root/content/spawn), so an import that
/// ran between the two is seen.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_spawn_import(
  db: pog.Connection,
) -> Result(pog.Returned(LoadSpawnImportRow), pog.QueryError) {
  let decoder = {
    use sha256 <- decode.field(0, decode.string)
    use rows <- decode.field(1, decode.int)
    decode.success(LoadSpawnImportRow(sha256:, rows:))
  }

  "-- The import record of the spawn file: its SHA-256 and row count, when the
-- import tool has run on this database. The load reads it before and after its
-- query of the spawn rows (genesis_prime/root/content/spawn), so an import that
-- ran between the two is seen.
select
  sha256,
  rows
from content_import
where file = 'spawn.tsv';
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_spawn_page` query
/// defined in `./src/genesis_prime/root/content/sql/load_spawn_page.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadSpawnPageRow {
  LoadSpawnPageRow(
    id: Int,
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
    health: Option(Float),
    level: Option(Float),
  )
}

/// One page of the spawn table, with each row's health (stat 0) and level (stat 10)
/// when the row has them: at most $3 rows, in world and id order, that follow the key
/// ($1 world id, $2 id) in that order (0 and 0 for the first page, as no row has either).
/// A row a run of the quest giver import retired is not read.
/// The load reads the table page by page (genesis_prime/root/content/spawn), so no query's
/// time grows with the table. The selection of which rows start runs on the rows, not in SQL.
/// A row's stats are read by their key, once for each row, so the plan does not depend on the
/// table statistics: right after an import they still describe the tables as they were.
/// A row without the stat has no value; squirrel cannot see that, so the column names say it (?).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_spawn_page(
  db: pog.Connection,
  arg_1: Int,
  arg_2: Int,
  arg_3: Int,
) -> Result(pog.Returned(LoadSpawnPageRow), pog.QueryError) {
  let decoder = {
    use id <- decode.field(0, decode.int)
    use entity_type <- decode.field(1, decode.int)
    use creature_id <- decode.field(2, decode.int)
    use world_id <- decode.field(3, decode.int)
    use area_id <- decode.field(4, decode.int)
    use x <- decode.field(5, decode.float)
    use y <- decode.field(6, decode.float)
    use z <- decode.field(7, decode.float)
    use rotation_x <- decode.field(8, decode.float)
    use rotation_y <- decode.field(9, decode.float)
    use rotation_z <- decode.field(10, decode.float)
    use display_info_id <- decode.field(11, decode.int)
    use outfit_info_id <- decode.field(12, decode.int)
    use faction_id <- decode.field(13, decode.int)
    use base_faction_id <- decode.field(14, decode.int)
    use active_prop_id <- decode.field(15, decode.int)
    use world_socket_id <- decode.field(16, decode.int)
    use health <- decode.field(17, decode.optional(decode.float))
    use level <- decode.field(18, decode.optional(decode.float))
    decode.success(LoadSpawnPageRow(
      id:,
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
      health:,
      level:,
    ))
  }

  "-- One page of the spawn table, with each row's health (stat 0) and level (stat 10)
-- when the row has them: at most $3 rows, in world and id order, that follow the key
-- ($1 world id, $2 id) in that order (0 and 0 for the first page, as no row has either).
-- A row a run of the quest giver import retired is not read.
-- The load reads the table page by page (genesis_prime/root/content/spawn), so no query's
-- time grows with the table. The selection of which rows start runs on the rows, not in SQL.
-- A row's stats are read by their key, once for each row, so the plan does not depend on the
-- table statistics: right after an import they still describe the tables as they were.
-- A row without the stat has no value; squirrel cannot see that, so the column names say it (?).
select
  spawn.id,
  spawn.entity_type,
  spawn.creature_id,
  spawn.world_id,
  spawn.area_id,
  spawn.x,
  spawn.y,
  spawn.z,
  spawn.rotation_x,
  spawn.rotation_y,
  spawn.rotation_z,
  spawn.display_info_id,
  spawn.outfit_info_id,
  spawn.faction_id,
  spawn.base_faction_id,
  spawn.active_prop_id,
  spawn.world_socket_id,
  stats.health as \"health?\",
  stats.level as \"level?\"
from spawn
left join lateral (
  select
    max(value) filter (where stat = 0) as health,
    max(value) filter (where stat = 10) as level
  from spawn_stat
  where spawn_id = spawn.id
) as stats on true
where (spawn.world_id, spawn.id) > ($1::int, $2::int)
  and spawn.retired_by_import is null
order by spawn.world_id, spawn.id
limit $3::int;
"
  |> pog.query
  |> pog.parameter(pog.int(arg_1))
  |> pog.parameter(pog.int(arg_2))
  |> pog.parameter(pog.int(arg_3))
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_spawn_routes` query
/// defined in `./src/genesis_prime/root/content/sql/load_spawn_routes.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadSpawnRoutesRow {
  LoadSpawnRoutesRow(
    spawn_id: Int,
    world_id: Int,
    spline_id: Int,
    mode: Int,
    speed: Float,
    offset_x: Float,
    offset_y: Float,
    offset_z: Float,
  )
}

/// Every spawn's route in spawn order, with the world of its spawn: the load builds the route book from these rows
/// and the client's splines (genesis_prime/root/content/spawn_route). The checks run on the rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_spawn_routes(
  db: pog.Connection,
) -> Result(pog.Returned(LoadSpawnRoutesRow), pog.QueryError) {
  let decoder = {
    use spawn_id <- decode.field(0, decode.int)
    use world_id <- decode.field(1, decode.int)
    use spline_id <- decode.field(2, decode.int)
    use mode <- decode.field(3, decode.int)
    use speed <- decode.field(4, decode.float)
    use offset_x <- decode.field(5, decode.float)
    use offset_y <- decode.field(6, decode.float)
    use offset_z <- decode.field(7, decode.float)
    decode.success(LoadSpawnRoutesRow(
      spawn_id:,
      world_id:,
      spline_id:,
      mode:,
      speed:,
      offset_x:,
      offset_y:,
      offset_z:,
    ))
  }

  "-- Every spawn's route in spawn order, with the world of its spawn: the load builds the route book from these rows
-- and the client's splines (genesis_prime/root/content/spawn_route). The checks run on the rows, not in SQL.
select
  spawn_route.spawn_id,
  spawn.world_id,
  spawn_route.spline_id,
  spawn_route.mode,
  spawn_route.speed,
  spawn_route.offset_x,
  spawn_route.offset_y,
  spawn_route.offset_z
from spawn_route
join spawn on spawn.id = spawn_route.spawn_id
where spawn.retired_by_import is null
order by spawn_route.spawn_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_standing_creatures` query
/// defined in `./src/genesis_prime/root/content/sql/load_standing_creatures.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadStandingCreaturesRow {
  LoadStandingCreaturesRow(creature_id: Int, objective_id: Int)
}

/// Every row of the standing_creature table, in creature id order: the one query the load
/// makes of the table at start (genesis_prime/root/content/standing_creature).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_standing_creatures(
  db: pog.Connection,
) -> Result(pog.Returned(LoadStandingCreaturesRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use objective_id <- decode.field(1, decode.int)
    decode.success(LoadStandingCreaturesRow(creature_id:, objective_id:))
  }

  "-- Every row of the standing_creature table, in creature id order: the one query the load
-- makes of the table at start (genesis_prime/root/content/standing_creature).
select
  standing_creature.creature_id,
  standing_creature.objective_id
from standing_creature
order by standing_creature.creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_step_on_spells` query
/// defined in `./src/genesis_prime/root/content/sql/load_step_on_spells.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadStepOnSpellsRow {
  LoadStepOnSpellsRow(
    creature_id: Int,
    spell4_id: Int,
    height: Float,
    radius: Float,
  )
}

/// Every row of the step_on_spell table, in the order of the creature: the one query the load
/// makes of the table at start (genesis_prime/root/content/cave_entrance).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_step_on_spells(
  db: pog.Connection,
) -> Result(pog.Returned(LoadStepOnSpellsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use spell4_id <- decode.field(1, decode.int)
    use height <- decode.field(2, decode.float)
    use radius <- decode.field(3, decode.float)
    decode.success(LoadStepOnSpellsRow(
      creature_id:,
      spell4_id:,
      height:,
      radius:,
    ))
  }

  "-- Every row of the step_on_spell table, in the order of the creature: the one query the load
-- makes of the table at start (genesis_prime/root/content/cave_entrance).
select
  step_on_spell.creature_id,
  step_on_spell.spell4_id,
  step_on_spell.height,
  step_on_spell.radius
from step_on_spell
order by step_on_spell.creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_store_categories` query
/// defined in `./src/genesis_prime/root/content/sql/load_store_categories.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadStoreCategoriesRow {
  LoadStoreCategoriesRow(
    category_id: Int,
    parent_id: Int,
    position: Int,
    visible: Bool,
    name: String,
    description: String,
  )
}

/// Runs the `load_store_categories` query
/// defined in `./src/genesis_prime/root/content/sql/load_store_categories.sql`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_store_categories(
  db: pog.Connection,
) -> Result(pog.Returned(LoadStoreCategoriesRow), pog.QueryError) {
  let decoder = {
    use category_id <- decode.field(0, decode.int)
    use parent_id <- decode.field(1, decode.int)
    use position <- decode.field(2, decode.int)
    use visible <- decode.field(3, decode.bool)
    use name <- decode.field(4, decode.string)
    use description <- decode.field(5, decode.string)
    decode.success(LoadStoreCategoriesRow(
      category_id:,
      parent_id:,
      position:,
      visible:,
      name:,
      description:,
    ))
  }

  "select category_id, parent_id, position, visible, name, description
from store_category
order by category_id
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_store_groups` query
/// defined in `./src/genesis_prime/root/content/sql/load_store_groups.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadStoreGroupsRow {
  LoadStoreGroupsRow(
    group_id: Int,
    name: String,
    description: String,
    display_flags: Int,
    display_info_id: Int,
    category_ids: List(Int),
    positions: List(Int),
  )
}

/// Runs the `load_store_groups` query
/// defined in `./src/genesis_prime/root/content/sql/load_store_groups.sql`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_store_groups(
  db: pog.Connection,
) -> Result(pog.Returned(LoadStoreGroupsRow), pog.QueryError) {
  let decoder = {
    use group_id <- decode.field(0, decode.int)
    use name <- decode.field(1, decode.string)
    use description <- decode.field(2, decode.string)
    use display_flags <- decode.field(3, decode.int)
    use display_info_id <- decode.field(4, decode.int)
    use category_ids <- decode.field(5, decode.list(decode.int))
    use positions <- decode.field(6, decode.list(decode.int))
    decode.success(LoadStoreGroupsRow(
      group_id:,
      name:,
      description:,
      display_flags:,
      display_info_id:,
      category_ids:,
      positions:,
    ))
  }

  "select group_id, name, description, display_flags, display_info_id, category_ids, positions
from store_group
order by group_id
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_store_offers` query
/// defined in `./src/genesis_prime/root/content/sql/load_store_offers.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadStoreOffersRow {
  LoadStoreOffersRow(
    offer_id: Int,
    group_id: Int,
    name: String,
    description: String,
    display_flags: Int,
    omnibits: Option(Int),
    omnibits_list: Option(Int),
    omnibits_off: Option(Float),
    protobucks: Option(Int),
    protobucks_list: Option(Int),
    protobucks_off: Option(Float),
    account_item_ids: List(Int),
    counts: List(Int),
  )
}

/// Runs the `load_store_offers` query
/// defined in `./src/genesis_prime/root/content/sql/load_store_offers.sql`.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_store_offers(
  db: pog.Connection,
) -> Result(pog.Returned(LoadStoreOffersRow), pog.QueryError) {
  let decoder = {
    use offer_id <- decode.field(0, decode.int)
    use group_id <- decode.field(1, decode.int)
    use name <- decode.field(2, decode.string)
    use description <- decode.field(3, decode.string)
    use display_flags <- decode.field(4, decode.int)
    use omnibits <- decode.field(5, decode.optional(decode.int))
    use omnibits_list <- decode.field(6, decode.optional(decode.int))
    use omnibits_off <- decode.field(7, decode.optional(decode.float))
    use protobucks <- decode.field(8, decode.optional(decode.int))
    use protobucks_list <- decode.field(9, decode.optional(decode.int))
    use protobucks_off <- decode.field(10, decode.optional(decode.float))
    use account_item_ids <- decode.field(11, decode.list(decode.int))
    use counts <- decode.field(12, decode.list(decode.int))
    decode.success(LoadStoreOffersRow(
      offer_id:,
      group_id:,
      name:,
      description:,
      display_flags:,
      omnibits:,
      omnibits_list:,
      omnibits_off:,
      protobucks:,
      protobucks_list:,
      protobucks_off:,
      account_item_ids:,
      counts:,
    ))
  }

  "select offer_id, group_id, name, description, display_flags,
  omnibits, omnibits_list, omnibits_off,
  protobucks, protobucks_list, protobucks_off,
  account_item_ids, counts
from store_offer
order by offer_id
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_teleporter_pads` query
/// defined in `./src/genesis_prime/root/content/sql/load_teleporter_pads.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadTeleporterPadsRow {
  LoadTeleporterPadsRow(
    from_world_location2_id: Int,
    to_world_location2_id: Int,
    faction_id: Option(Int),
  )
}

/// Every row of the teleporter_pad table, in the order of the pad's marker and its side: the
/// one query the load makes of the table at start (genesis_prime/root/content/cave_entrance).
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_teleporter_pads(
  db: pog.Connection,
) -> Result(pog.Returned(LoadTeleporterPadsRow), pog.QueryError) {
  let decoder = {
    use from_world_location2_id <- decode.field(0, decode.int)
    use to_world_location2_id <- decode.field(1, decode.int)
    use faction_id <- decode.field(2, decode.optional(decode.int))
    decode.success(LoadTeleporterPadsRow(
      from_world_location2_id:,
      to_world_location2_id:,
      faction_id:,
    ))
  }

  "-- Every row of the teleporter_pad table, in the order of the pad's marker and its side: the
-- one query the load makes of the table at start (genesis_prime/root/content/cave_entrance).
select
  teleporter_pad.from_world_location2_id,
  teleporter_pad.to_world_location2_id,
  teleporter_pad.faction_id
from teleporter_pad
order by teleporter_pad.from_world_location2_id, teleporter_pad.faction_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_tutorial_quests` query
/// defined in `./src/genesis_prime/root/content/sql/load_tutorial_quests.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadTutorialQuestsRow {
  LoadTutorialQuestsRow(quest_id: Int, follows_quest_id: Option(Int))
}

/// Every row of the tutorial_quest table in key order: the one query the load makes of
/// the table at start (genesis_prime/root/content/tutorial_quest). The checks run on these
/// rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_tutorial_quests(
  db: pog.Connection,
) -> Result(pog.Returned(LoadTutorialQuestsRow), pog.QueryError) {
  let decoder = {
    use quest_id <- decode.field(0, decode.int)
    use follows_quest_id <- decode.field(1, decode.optional(decode.int))
    decode.success(LoadTutorialQuestsRow(quest_id:, follows_quest_id:))
  }

  "-- Every row of the tutorial_quest table in key order: the one query the load makes of
-- the table at start (genesis_prime/root/content/tutorial_quest). The checks run on these
-- rows, not in SQL.
select
  quest_id,
  follows_quest_id
from tutorial_quest
order by quest_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_vendor_items` query
/// defined in `./src/genesis_prime/root/content/sql/load_vendor_items.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadVendorItemsRow {
  LoadVendorItemsRow(creature_id: Int, position: Int, item_id: Int)
}

/// Every row of the vendor_item table in creature and position order: the other query the
/// load makes of the vendor tables at start (genesis_prime/root/content/vendor). The checks run
/// on these rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_vendor_items(
  db: pog.Connection,
) -> Result(pog.Returned(LoadVendorItemsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use position <- decode.field(1, decode.int)
    use item_id <- decode.field(2, decode.int)
    decode.success(LoadVendorItemsRow(creature_id:, position:, item_id:))
  }

  "-- Every row of the vendor_item table in creature and position order: the other query the
-- load makes of the vendor tables at start (genesis_prime/root/content/vendor). The checks run
-- on these rows, not in SQL.
select
  creature_id,
  position,
  item_id
from vendor_item
order by creature_id, position;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_vendors` query
/// defined in `./src/genesis_prime/root/content/sql/load_vendors.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadVendorsRow {
  LoadVendorsRow(
    creature_id: Int,
    buy_multiplier: Float,
    sell_multiplier: Float,
  )
}

/// Every row of the vendor table in creature order: one of the two queries the load makes
/// of the vendor tables at start (genesis_prime/root/content/vendor). The checks run on these
/// rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_vendors(
  db: pog.Connection,
) -> Result(pog.Returned(LoadVendorsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use buy_multiplier <- decode.field(1, decode.float)
    use sell_multiplier <- decode.field(2, decode.float)
    decode.success(LoadVendorsRow(
      creature_id:,
      buy_multiplier:,
      sell_multiplier:,
    ))
  }

  "-- Every row of the vendor table in creature order: one of the two queries the load makes
-- of the vendor tables at start (genesis_prime/root/content/vendor). The checks run on these
-- rows, not in SQL.
select
  creature_id,
  buy_multiplier,
  sell_multiplier
from vendor
order by creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_zone_exits` query
/// defined in `./src/genesis_prime/root/content/sql/load_zone_exits.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadZoneExitsRow {
  LoadZoneExitsRow(
    creature_id: Int,
    world_location2_id: Int,
    objective_id: Option(Int),
  )
}

/// Every row of the zone_exit table in key order: the one query the load makes of the table at
/// start (genesis_prime/root/content/zone_exit). The checks run on these rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_zone_exits(
  db: pog.Connection,
) -> Result(pog.Returned(LoadZoneExitsRow), pog.QueryError) {
  let decoder = {
    use creature_id <- decode.field(0, decode.int)
    use world_location2_id <- decode.field(1, decode.int)
    use objective_id <- decode.field(2, decode.optional(decode.int))
    decode.success(LoadZoneExitsRow(
      creature_id:,
      world_location2_id:,
      objective_id:,
    ))
  }

  "-- Every row of the zone_exit table in key order: the one query the load makes of the table at
-- start (genesis_prime/root/content/zone_exit). The checks run on these rows, not in SQL.
select
  creature_id,
  world_location2_id,
  objective_id
from zone_exit
order by creature_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}

/// A row you get from running the `load_zone_welcomes` query
/// defined in `./src/genesis_prime/root/content/sql/load_zone_welcomes.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type LoadZoneWelcomesRow {
  LoadZoneWelcomesRow(world_zone_id: Int, tutorial_id: Int)
}

/// Every row of the zone_welcome table in key order: the one query the load makes of
/// the table at start (genesis_prime/root/content/zone_welcome). The checks run on these
/// rows, not in SQL.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn load_zone_welcomes(
  db: pog.Connection,
) -> Result(pog.Returned(LoadZoneWelcomesRow), pog.QueryError) {
  let decoder = {
    use world_zone_id <- decode.field(0, decode.int)
    use tutorial_id <- decode.field(1, decode.int)
    decode.success(LoadZoneWelcomesRow(world_zone_id:, tutorial_id:))
  }

  "-- Every row of the zone_welcome table in key order: the one query the load makes of
-- the table at start (genesis_prime/root/content/zone_welcome). The checks run on these
-- rows, not in SQL.
select
  world_zone_id,
  tutorial_id
from zone_welcome
order by world_zone_id;
"
  |> pog.query
  |> pog.returning(decoder)
  |> pog.execute(db)
}
