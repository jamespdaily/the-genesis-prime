//// The data the row bot plays by besides its connection and its clock: the rows it
//// chooses its fighting abilities by, the creatures and places of the spawns a world
//// loaded, and what the plan reads of the tables and the server's settings. It lives in
//// `dev/` so the measure's test, the boot test's node and the tutorial bot's tests build
//// the same values from the same loaded settings instead of each writing its own.
////
//// ```
//// settings ─┬─ rows ────────────▶ Env.rows
////           └─ setup (a row) ───┬─ spawns ──▶ Env.spawns (the worlds the bot plays in, joined)
////                               ├─ places ──▶ Env.places (the world the bot lands in)
////                               ├─ sources ─▶ Env.sources (with the zone family of the landing)
////                               └─ start_zone ▶ the zone the bot reports leaving
//// ```
////
//// Each function reads what the server's load put under the settings' keys and decides
//// nothing: the hooks (`advance`, `settled`, `reading`) stay with the caller.

import bots/bot_measure.{type Row}
import bots/fight_plan
import bots/quest_plan
import bots/route_bot
import bots/route_bot/doors
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/character_creation as creation_table
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, CharacterCreationId, ClassId, PathSoldierEventId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_soldier_event
import genesis_prime/data/world/soldier_event
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/content/game_number as content_game_number
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/server
import genesis_prime/shared/creature/spawn.{type WorldSpawns}
import genesis_prime/shared/item/loadout
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/player/zone_exit
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import load/load_player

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
    plans: spell_plan.plans_with_later(tables:),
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
    landings: settings.game.settings().projector_landings,
    kinds: content_creature_kind.kinds(settings.world.spawns),
    veteran_landing:,
    zone_family: None,
    presser: quest_plan.holding_no_effect(),
    scripts: quest_plan.Scripts(
      arrivals: settings.game.settings().arrival_objectives,
      held: settings.game.settings().held_objectives,
      rows: settings.game.settings().script_rows,
    ),
    reused: settings.game.settings().reused_unit_objectives,
    teleporters: settings.game.settings().cave_pads.by_place,
    holdouts: holdouts(tables:, key: settings.world.spawns),
    doors: doors.none(),
    here: None,
    story: set.new(),
    only: None,
  )
}

/// The exits the content load holds, each its creature and where it lands, as the load's
/// tables name them.
pub fn exits(tables tables: table_store.Tables) -> List(#(Int, Place)) {
  // A character with no quest is at no step an exit waits for (`zone_exit.landing`).
  let no_quests = quest_log.view(log: quest_log.empty())
  use row <- list.filter_map(creature2.all(tables))
  let creature = creature2.id(row)
  use <- bool.guard(
    when: !zone_exit.is_exit(tables:, creature_id: creature),
    return: Error(Nil),
  )
  zone_exit.landing(tables:, quests: no_quests, creature_id: creature)
  |> result.map(fn(place) { #(creature.value, place) })
  |> result.replace_error(Nil)
}

/// The Soldier holdouts the server's content load holds under `key`, each an event of a
/// PathSoldierEvent row.
fn holdouts(
  tables tables: table_store.Tables,
  key key: table_store.Key,
) -> List(soldier_event.Event) {
  let loaded = table_store.with_content(tables:, key:)
  use row <- list.filter_map(path_soldier_event.all(tables))
  soldier_event.of_event(tables: loaded, event_id: PathSoldierEventId(row.id))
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

/// Where the spawns of one area stand, by creature: a room's apart from the open ground's.
pub fn area_places(
  settings settings: server.Settings,
  rooms rooms: doors.Rooms,
  area area: doors.Area,
) -> Dict(Int, List(#(Float, Float, Float))) {
  doors.split(
    rooms:,
    world: area.world,
    places: places_in(settings:, world_id: area.world),
  )
  |> dict.get(area)
  |> result.unwrap(dict.new())
}

/// The units the spawns the server loaded in a world are to a TargetGroup, each once.
pub fn units_in(
  tables tables: table_store.Tables,
  settings settings: server.Settings,
  world_id world_id: Int,
) -> List(target_group.Unit) {
  units_of(
    tables:,
    world: content_spawn.world(key: settings.world.spawns, world_id:),
  )
}

/// The units a world's spawns are to a TargetGroup, each once: its creatures with their
/// faction and creature set, and its static objects with their faction.
pub fn units_of(
  tables tables: table_store.Tables,
  world world: WorldSpawns,
) -> List(target_group.Unit) {
  let unit = fn(creature_id, faction_id, set_id) {
    let creature = spawn.row_of_spawned(tables:, creature_id:)
    target_group.Unit(..spawn.shown_unit(creature:, faction_id:), set_id:)
  }
  list.append(
    list.map(dict.values(world.by_id), fn(spawn) {
      unit(spawn.creature_id, spawn.faction_id, spawn.set_id)
    }),
    list.map(dict.values(world.objects), fn(object) {
      unit(object.creature_id, object.faction_id, 0)
    }),
  )
  |> list.unique
}

/// The customisation labels a row's create request asks for, in the order the server
/// requires (strictly increasing): label 2 (faction 0, any), then the skin label of the row's
/// faction (CharacterCustomizationLabel 21, faction2Id 166, the Dominion; 22, 167, the Exile,
/// which any other faction asks for, `load_player.exile_labels`).
/// A look of race 1, sex 1 holds both at value 1 (CharacterCustomization 603 and 4004).
pub fn labels(row row: Row) -> List(Int) {
  case row.faction_id == bot_measure.dominion_faction {
    True -> [2, 21]
    False -> load_player.exile_labels
  }
}

/// What a row's bot plays by besides its connection, its clock and its fighting rows.
pub type Setup {
  Setup(
    /// The zone of the place the row's character starts in, which the bot reports leaving.
    start_zone: Int,
    /// `sources`, with the zone family of the landing: its zone chain, the creatures spawned
    /// in the landing world and the facts of the player the row makes.
    sources: quest_plan.Sources,
    /// The Creature2 ids the loaded spawns of the training world and the landing world hold.
    spawns: Set(Int),
    /// Where the spawns of the landing world stand, by creature.
    places: Dict(Int, List(#(Float, Float, Float))),
  )
}

/// Why a row has no setup: what the tables lack.
pub type Missing {
  /// The tables hold no CharacterCreation row of this id.
  NoCreationRow(creation_id: Int)
  /// `start_place.of` has no place for the row's faction, race and start.
  NoStartPlace(creation_id: Int)
  /// No CharacterCreation row of the Novice start gives the row's class and faction a loadout.
  NoLoadout(class_id: Int, faction_id: Int)
}

/// The words for what a row's tables lack.
pub fn describe_missing(missing missing: Missing) -> String {
  case missing {
    NoCreationRow(creation_id:) ->
      "the tables hold no CharacterCreation row " <> int.to_string(creation_id)
    NoStartPlace(creation_id:) ->
      "no start place for the faction, race and start of CharacterCreation row "
      <> int.to_string(creation_id)
    NoLoadout(class_id:, faction_id:) ->
      "no loadout for class "
      <> int.to_string(class_id)
      <> " and faction "
      <> int.to_string(faction_id)
  }
}

/// A row's setup over the tables and the settings the server loaded: the landing its faction
/// and race take from the tutorial (`veteran_landing_of`), the start zone, the family of that
/// landing's zones and the facts of the player the row's creation makes (path 1), and the spawns
/// and places of the worlds the bot plays in.
pub fn setup(
  tables tables: table_store.Tables,
  settings settings: server.Settings,
  row row: Row,
) -> Result(Setup, Missing) {
  use creation <- result.try(creation_of(tables:, creation_id: row.creation_id))
  use landing <- result.try(start_of(
    tables:,
    creation:,
    start: Some(start_place.Veteran),
  ))
  use own_start <- result.try(start_of(tables:, creation:, start: None))
  let landing_world = start_place.world_id(landing)
  let landing_zone = start_place.world_zone_id(landing)
  let in_the_landing_world = creatures_in(settings:, world_id: landing_world)
  use held_loadout <- result.try(
    loadout.of(
      tables:,
      class_id: ClassId(row.class_id),
      faction_id: row.faction_id,
    )
    |> result.replace_error(NoLoadout(
      class_id: row.class_id,
      faction_id: row.faction_id,
    )),
  )
  let family =
    quest_plan.Family(
      zones: top_zone.chain_or_zone(tables:, world_zone_id: landing_zone),
      spawned: in_the_landing_world,
      past_exit: set.new(),
      units: units_in(tables:, settings:, world_id: landing_world),
      race_id: creation_table.race_id(creation),
      class_id: ClassId(row.class_id),
      path: 1,
      gender: creation.sex,
      world_id: landing_world,
      zone: landing_zone,
      loadout: held_loadout,
      factions: prerequisite.Factions(
        current: row.faction_id,
        base: row.faction_id,
      ),
    )
  Ok(Setup(
    start_zone: start_place.world_zone_id(own_start),
    sources: quest_plan.Sources(
      ..sources(tables:, settings:, veteran_landing: landing),
      zone_family: Some(family),
      story: set.from_list(
        route_bot.story_quests(side: route_bot.side_of(
          faction_id: row.faction_id,
        )),
      ),
    ),
    spawns: set.union(
      creatures_in(settings:, world_id: start_place.training_world),
      in_the_landing_world,
    ),
    places: places_in(settings:, world_id: landing_world),
  ))
}

/// The zone the character of the CharacterCreation row starts in (the zone of the place
/// `start_place.of` gives its faction, race and start), which the bot reports leaving.
pub fn start_zone_of(
  tables tables: table_store.Tables,
  creation_id creation_id: Int,
) -> Result(Int, Missing) {
  use creation <- result.try(creation_of(tables:, creation_id:))
  result.map(
    start_of(tables:, creation:, start: None),
    start_place.world_zone_id,
  )
}

/// The Veteran landing of the character the CharacterCreation row makes: the place its
/// faction and race start at in Nexus (`start_place`), which the tutorial's departure takes
/// it to.
pub fn veteran_landing_of(
  tables tables: table_store.Tables,
  creation_id creation_id: Int,
) -> Result(Place, Missing) {
  use creation <- result.try(creation_of(tables:, creation_id:))
  start_of(tables:, creation:, start: Some(start_place.Veteran))
}

/// The place the character of the CharacterCreation row `creation` starts at: for `start`, or
/// for the row's own start when none is given.
fn start_of(
  tables tables: table_store.Tables,
  creation creation: creation_table.CharacterCreation,
  start start: Option(start_place.Start),
) -> Result(Place, Missing) {
  start_place.of(
    tables:,
    faction_id: creation.faction_id,
    race_id: creation_table.race_id(creation),
    start: option.unwrap(
      start,
      start_place.start(enum_value: creation.character_creation_start_enum),
    ),
  )
  |> result.replace_error(NoStartPlace(creation_id: creation.id))
}

fn creation_of(
  tables tables: table_store.Tables,
  creation_id creation_id: Int,
) -> Result(creation_table.CharacterCreation, Missing) {
  creation_table.get(tables:, id: CharacterCreationId(creation_id))
  |> result.replace_error(NoCreationRow(creation_id:))
}
