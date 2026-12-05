//// What the tests of the tutorial bot's planner (`bots/quest_plan`) share: its sources over
//// the client's fixture tables, the frames a server tells quests in, and logs made of them.

import bots/quest_plan.{type Log, type Sources, Family, Sources}
import genesis_prime/character/character_state
import genesis_prime/data/message/unit_stat_change
import genesis_prime/data/message/unit_stat_changed.{UnitStatChanged}
import genesis_prime/data/message/unit_stat_level.{UnitStatLevel}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{ClassId, RaceId, WorldLocation2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/unit/movement/projector
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set.{type Set}
import support/fixture_tables
import support/message_support
import unit/movement/projector_support

/// The creature_kind rows the migrations 0010, 0029 and 0030 seed that the tutorial reads: the
/// default and the two Sim-Turrets, each with its charge, the 3000 ms interval and the guard
/// pair 85474 and 85472.
pub fn kind_rows(interval_ms interval_ms: Int) -> List(creature_kind.Row) {
  [
    creature_kind.Row(
      creature_id: 0,
      respawn_ms: 60_000,
      attack_spell4_id: 5649,
      attack_interval_ms: 1500,
      guard: None,
    ),
    turret_row(creature_id: 73_494, charge: 85_469, interval_ms:),
    turret_row(creature_id: 74_862, charge: 86_978, interval_ms:),
  ]
}

fn turret_row(
  creature_id creature_id: Int,
  charge charge: Int,
  interval_ms interval_ms: Int,
) -> creature_kind.Row {
  creature_kind.Row(
    creature_id:,
    respawn_ms: 60_000,
    attack_spell4_id: charge,
    attack_interval_ms: interval_ms,
    guard: Some(creature_kind.GuardSpells(
      guard_spell4_id: 85_474,
      opening_spell4_id: 85_472,
    )),
  )
}

/// The kinds of `kind_rows` over the tables.
pub fn kinds_over(
  tables tables: table_store.Tables,
  interval_ms interval_ms: Int,
) -> creature_kind.Kinds {
  let assert Ok(kinds) =
    creature_kind.select(
      no_strike: set.new(),
      rows: kind_rows(interval_ms:),
      special_rows: [],
      auto_attack_rows: [],
      tables:,
    )
    as "the default row and the turrets' rows are ones the fixture's Spell4 rows hold"
  kinds
}

/// The planner's sources over these tables: the migration's projector landings and the
/// turrets' kinds.
pub fn sources_over(tables tables: table_store.Tables) -> Sources {
  let assert Ok(landings) =
    projector.select(rows: projector_support.rows(), tables:)
    as "each landing row names a creature, a place in world 3460 and an objective the tables hold"
  let assert Ok(veteran_landing) =
    start_place.of(
      tables:,
      faction_id: exile,
      race_id: RaceId(1),
      start: start_place.Veteran,
    )
    as "the tables hold the Exile Human's Veteran start"
  Sources(
    tables:,
    landings:,
    kinds: kinds_over(tables:, interval_ms: 3000),
    veteran_landing:,
    zone_family: None,
  )
}

/// The Exile's Faction2 id, as the CharacterCreation rows hold it.
pub const exile = 167

/// The Dominion's Faction2 id.
pub const dominion = 166

/// The planner's sources of a Dominion Cassian: the fixture's, with the Veteran landing of
/// that faction and race (WorldLocation2 42148, the Levian Bay start).
pub fn dominion_sources() -> Sources {
  let tables = fixture_tables.shared()
  let assert Ok(veteran_landing) =
    start_place.of(
      tables:,
      faction_id: dominion,
      race_id: RaceId(1),
      start: start_place.Veteran,
    )
    as "the tables hold the Dominion Cassian's Veteran start"
  Sources(..sources_over(tables:), veteran_landing:)
}

/// The planner's sources over the client's fixture tables.
pub fn sources() -> Sources {
  sources_over(tables: fixture_tables.shared())
}

/// A 0x35C telling the quest's state.
pub fn told(quest quest: Int, state state: Int) -> Frame {
  let #(message_id, body) = message_support.quest_state_frame(quest:, state:)
  Frame(message_id:, body:)
}

/// A 0x361 telling a slot's stored progress.
pub fn credited(
  quest quest: Int,
  slot slot: Int,
  progress progress: Int,
) -> Frame {
  let #(message_id, body) =
    message_support.quest_progress_frame(quest:, index: slot, progress:)
  Frame(message_id:, body:)
}

/// A 0x00AD, the server's entry into a world; the planner reads only that it came.
pub fn entered_world() -> Frame {
  Frame(message_id: 0x00AD, body: <<>>)
}

/// The log after these frames, heard in one read.
pub fn heard(frames frames: List(Frame)) -> Log {
  quest_plan.hear(log: quest_plan.new(), frames:)
}

/// The log after these frames, each in a read of its own.
pub fn heard_one_by_one(frames frames: List(Frame)) -> Log {
  list.fold(frames, quest_plan.new(), fn(log, frame) {
    quest_plan.hear(log:, frames: [frame])
  })
}

/// The place of a WorldLocation2 row of the fixture, as the server's reader makes it.
pub fn place_of(location_id location_id: Int) -> Place {
  let assert Ok(row) =
    world_location2.get(
      tables: fixture_tables.shared(),
      id: WorldLocation2Id(location_id),
    )
    as "the fixture holds the WorldLocation2 row"
  let assert Ok(place) = start_place.of_row(row:)
    as "the row is one the server can place a unit at"
  place
}

/// The sources of an Exile that goes on past the landing: the fixture's, with the starting
/// zone's family (WorldZone 648 and its parent 35) and the creatures that have a spawn in the
/// landing world.
pub fn zone_sources_over(
  tables tables: table_store.Tables,
  spawned spawned: Set(Int),
) -> Sources {
  Sources(
    ..sources_over(tables:),
    zone_family: Some(Family(
      zones: top_zone.chain_or_zone(tables:, world_zone_id: 648),
      spawned:,
      player: prerequisite.player_of(
        tables:,
        race_id: RaceId(1),
        class_id: ClassId(4),
        path: 1,
        gender: 0,
        world_id: 426,
        zone: 648,
        level: 1,
      ),
      factions: prerequisite.Factions(current: exile, base: exile),
      item_proficiencies: character_state.item_proficiencies(
        tables:,
        class_id: ClassId(4),
      ),
    )),
  )
}

/// Every creature of Creature2 as spawned in the landing world: the family's givers are
/// then never the reason a quest is refused.
pub fn everyone_spawned(tables tables: table_store.Tables) -> Set(Int) {
  creature2.all(tables)
  |> list.map(fn(row) { { creature2.id(row) }.value })
  |> set.from_list
}

/// A 0x938 telling the unit's level.
pub fn level_told(unit unit: Int, level level: Int) -> Frame {
  let assert Ok(body) =
    unit_stat_changed.encode(UnitStatChanged(
      unit_id: unit,
      change: unit_stat_change.Level(UnitStatLevel(value: level)),
    ))
    as "a 0x938 of stat 10 encodes"
  Frame(message_id: 0x0938, body:)
}

/// The progress that makes a slot done as the client counts it (`quest_row.needed`,
/// `quest_row.in_log_progress`): all bits of a checklist, 1000 thousandths of a kill
/// objective counted by percent, else the count.
pub fn done_progress(quest quest: Int, slot slot: Int) -> Int {
  let assert Ok(row) =
    quest_row.quest_of(tables: fixture_tables.shared(), id: quest)
    as "the fixture holds the quest"
  let assert Ok(objective) = list.drop(row.objectives, slot) |> list.first
    as "the quest has the slot"
  case objective.checklist, quest_row.is_thousandths(objective:) {
    True, _ -> int.bitwise_shift_left(1, objective.count) - 1
    False, True -> 1000
    False, False -> objective.count
  }
}
