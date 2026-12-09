//// The data the row bot plays by besides its connection and its clock: the rows it
//// chooses its fighting abilities by, the creatures and places of the spawns a world
//// loaded, and what the plan reads of the tables and the server's settings. It lives in
//// `dev/` so the measure's test, the real-start node and the tutorial bot's tests build
//// the same values from the same loaded settings instead of each writing its own.
////
//// ```
//// settings ─┬─ rows ────────────▶ Env.rows
////           ├─ creatures_in ────▶ Env.spawns (the worlds the bot plays in, joined)
////           ├─ places_in ───────▶ Env.places (the world the bot lands in)
////           └─ sources ─────────▶ Env.sources
//// ```
////
//// Each function reads what the server's load put under the settings' keys and decides
//// nothing: the hooks (`advance`, `settled`, `reading`) stay with the caller.

import bots/bot_measure.{type Row}
import bots/fight_plan
import bots/quest_plan
import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/content/game_number as content_game_number
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/server
import genesis_prime/shared/creature/spawn.{type WorldSpawns}
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{None}
import gleam/set.{type Set}

/// The rows a bot chooses its fighting abilities by: the plans and areas of the tables
/// the server runs on, and the ring of its creatures' aggro (`GameNumbers.aggro_range` of
/// the world's content).
pub fn rows(
  tables tables: table_store.Tables,
  settings settings: server.Settings,
) -> fight_plan.Rows {
  rows_over(
    tables:,
    aggro_range_metres: content_game_number.numbers(settings.world.spawns).aggro_range,
  )
}

/// The rows of the tables' plans and areas with the aggro ring given, for a caller with no
/// settings.
pub fn rows_over(
  tables tables: table_store.Tables,
  aggro_range_metres aggro_range_metres: Float,
) -> fight_plan.Rows {
  fight_plan.Rows(
    plans: spell_plan.plans(tables:),
    areas: spell_area.areas(tables:),
    aggro_range_metres:,
  )
}

/// What the tutorial bot plans its quests from on this server: the tables, the projector
/// landings the server serves and the creature kinds it loaded (the turrets' guards).
pub fn sources(
  tables tables: table_store.Tables,
  settings settings: server.Settings,
  veteran_landing veteran_landing: Place,
) -> quest_plan.Sources {
  quest_plan.Sources(
    tables:,
    landings: settings.game.settings.projector_landings,
    kinds: content_creature_kind.kinds(settings.world.spawns),
    veteran_landing:,
    zone_family: None,
    scripts: quest_plan.Scripts(
      arrivals: settings.game.settings.arrival_objectives,
      held: settings.game.settings.held_objectives,
      rows: settings.game.settings.script_rows,
    ),
  )
}

/// The Creature2 ids of the spawns the server loaded in a world: its creatures and its
/// static objects, the rows of the file and the creatures the server places for a quest
/// objective.
pub fn creatures_in(
  settings settings: server.Settings,
  world_id world_id: Int,
) -> Set(Int) {
  creatures_of(world: content_spawn.world(key: settings.world.spawns, world_id:))
}

/// The Creature2 ids of the spawns a world holds: its creatures and its static objects.
pub fn creatures_of(world world: WorldSpawns) -> Set(Int) {
  set.union(
    set.from_list(
      list.map(dict.values(world.by_id), fn(spawn) { spawn.creature_id.value }),
    ),
    set.from_list(
      list.map(dict.values(world.objects), fn(object) {
        object.creature_id.value
      }),
    ),
  )
}

/// Where the spawns the server loaded in a world stand, by creature: the places of its
/// creatures and of its static objects.
pub fn places_in(
  settings settings: server.Settings,
  world_id world_id: Int,
) -> Dict(Int, List(#(Float, Float, Float))) {
  places_of(world: content_spawn.world(key: settings.world.spawns, world_id:))
}

/// Where the spawns of a world stand, by creature: the places of its creatures and of its
/// static objects, a creature's spawns first and then its static objects.
pub fn places_of(
  world world: WorldSpawns,
) -> Dict(Int, List(#(Float, Float, Float))) {
  let standing = fn(creature_id: Creature2Id, place) {
    #(creature_id.value, [
      #(start_place.x(place), start_place.y(place), start_place.z(place)),
    ])
  }
  list.append(
    list.map(dict.values(world.by_id), fn(spawn) {
      standing(spawn.creature_id, spawn.place)
    }),
    list.map(dict.values(world.objects), fn(object) {
      standing(object.creature_id, object.place)
    }),
  )
  |> list.fold(dict.new(), fn(places, entry) {
    dict.upsert(places, entry.0, fn(held) {
      list.append(option.unwrap(held, []), entry.1)
    })
  })
}

/// The customisation labels a row's create request asks for.
pub fn labels(row _row: Row) -> List(Int) {
  [2, 22]
}
