//// What the tests of the tutorial bot's planner (`bots/quest_plan`) share: its sources over
//// the client's fixture tables, the frames a server tells quests in, and logs made of them.

import bots/game_client
import bots/quest_plan.{
  type Action, type Family, type Log, type Scripts, type Sources, Family, Press,
  Scripts, Sources, UseUnit,
}
import bots/route_bot
import bots/route_bot/doors
import bots/row_data
import genesis_prime/character/quest/arrival_objective
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/held_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/tool_objective
import genesis_prime/data/message/enter_world.{EnterWorld}
import genesis_prime/data/message/float32
import genesis_prime/data/message/unit_stat_change
import genesis_prime/data/message/unit_stat_changed.{UnitStatChanged}
import genesis_prime/data/message/unit_stat_level.{UnitStatLevel}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  ClassId, Creature2Id, Faction2Id, RaceId, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/cave_pads
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/item/loadout
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/unit/movement/projector
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set.{type Set}
import support/content_support
import support/database_support
import support/fixture_tables
import support/message_support
import support/zone_exit_support
import unit/movement/pad_support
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
      boss_rows: [],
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
    scripts: scripts(),
    reused: set.new(),
    teleporters: [],
    holdouts: [],
    doors: doors.none(),
    here: None,
    story: set.new(),
    only: None,
    presser: quest_plan.holding_no_effect(),
  )
}

/// The sets the server loads at its start to choose a type 5 slot's rule, as the migrations
/// hold them (the load refuses a row that breaks its table's rule, so the rows are the sets),
/// read once for the run.
pub fn scripts() -> Scripts {
  database_support.once("quest_plan_scripts", fn() {
    Scripts(
      arrivals: content_support.objective_ids(table: arrival_objective.table),
      held: content_support.objective_ids(table: held_objective.table),
      rows: objective.ScriptRows(
        kills: content_support.objective_ids(table: kill_objective.table),
        clicks: content_support.objective_ids(table: click_objective.table),
        tools: content_support.objective_ids(table: tool_objective.table),
        virtual_panes: set.new(),
        virtual_presses: set.new(),
        uncountable_hidden: set.new(),
        stored_places: dict.new(),
        touches: [],
      ),
    )
  })
}

/// The sources with these type 32 objectives (QuestObjective ids) in the set the server counts
/// by a kill of a creature of their reward pane (`virtual_pane.objectives`): the set is built
/// from the stored spawns at the load, which the plan's tests do not have.
pub fn counting(sources sources: Sources, panes panes: List(Int)) -> Sources {
  Sources(
    ..sources,
    scripts: Scripts(
      ..sources.scripts,
      rows: objective.ScriptRows(
        ..sources.scripts.rows,
        virtual_panes: set.from_list(panes),
      ),
    ),
  )
}

/// The sources with the hidden goals nothing can count, as the load derives them
/// (`objective.uncountable_hidden`) where the Creature2 ids of `standing` have a spawn.
pub fn finishing_hidden(
  sources sources: Sources,
  standing standing: Set(Int),
) -> Sources {
  Sources(
    ..sources,
    scripts: Scripts(
      ..sources.scripts,
      rows: objective.ScriptRows(
        ..sources.scripts.rows,
        uncountable_hidden: objective.uncountable_hidden(
          tables: sources.tables,
          standing:,
          touches: [],
        ),
      ),
    ),
  )
}

/// The Exile's Faction2 id, as the CharacterCreation rows hold it.
pub const exile = 167

/// The Dominion's Faction2 id.
pub const dominion = 166

/// The planner's sources of a Dominion Cassian: the fixture's, with the Veteran landing of
/// that faction and race (WorldLocation2 42148, the Levian Bay start).
pub fn dominion_sources() -> Sources {
  dominion_sources_over(tables: fixture_tables.shared())
}

/// `dominion_sources` over these tables.
pub fn dominion_sources_over(tables tables: table_store.Tables) -> Sources {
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

/// The sources with these units in the landing world: the zone family is the Exile's when
/// the sources have none.
pub fn with_units(
  sources sources: Sources,
  units units: List(target_group.Unit),
) -> Sources {
  let family = family_in(sources:)
  Sources(..sources, zone_family: Some(Family(..family, units:)))
}

/// The sources with the zone family in this world, where the bot stands: the Exile's family
/// when the sources have none.
pub fn in_world(sources sources: Sources, world_id world_id: Int) -> Sources {
  let family = family_in(sources:)
  Sources(..sources, zone_family: Some(Family(..family, world_id:)))
}

/// The sources' zone family, or the Exile's at its Veteran landing when they have none.
fn family_in(sources sources: Sources) -> Family {
  case sources.zone_family {
    Some(family) -> family
    None ->
      family_over(
        tables: sources.tables,
        spawned: set.new(),
        faction: exile,
        world_id: 426,
        zone: 648,
      )
  }
}

/// The sources with the zone family of this WorldZone and its parents.
pub fn in_zone(sources sources: Sources, zone zone: Int) -> Sources {
  let assert Some(family) = sources.zone_family as "the sources have a family"
  Sources(
    ..sources,
    zone_family: Some(
      Family(
        ..family,
        zones: top_zone.chain_or_zone(
          tables: sources.tables,
          world_zone_id: zone,
        ),
        zone:,
      ),
    ),
  )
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

/// A 0x00AD, the server's entry into World 870; the planner reads only that it came.
pub fn entered_world() -> Frame {
  message_support.encoded_frame(
    enter_world.message_id,
    enter_world.encode(EnterWorld(
      world_id: 870,
      position_x: 0,
      position_y: 0,
      position_z: 0,
      unread_5: 0,
      unread_6: 0,
    )),
  )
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
  place_in(tables: fixture_tables.shared(), location_id:)
}

/// `place_of` over these tables.
pub fn place_in(
  tables tables: table_store.Tables,
  location_id location_id: Int,
) -> Place {
  let assert Ok(row) =
    world_location2.get(tables:, id: WorldLocation2Id(location_id))
    as "the tables hold the WorldLocation2 row"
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
    zone_family: Some(family_over(
      tables:,
      spawned:,
      faction: exile,
      world_id: 426,
      zone: 648,
    )),
  )
}

/// The sources of a Dominion Cassian that goes on past the landing: `dominion_sources`, with
/// the family of the Veteran landing's zone and the creatures that have a spawn in the
/// landing world.
pub fn dominion_zone_sources_over(
  tables tables: table_store.Tables,
  spawned spawned: Set(Int),
) -> Sources {
  let sources = dominion_sources_over(tables:)
  Sources(
    ..sources,
    zone_family: Some(family_over(
      tables:,
      spawned:,
      faction: dominion,
      world_id: start_place.world_id(sources.veteran_landing),
      zone: start_place.world_zone_id(sources.veteran_landing),
    )),
  )
}

/// The family of a level 1 Human Warrior (class 4) of the faction at a landing in this zone
/// of this world.
fn family_over(
  tables tables: table_store.Tables,
  spawned spawned: Set(Int),
  faction faction: Int,
  world_id world_id: Int,
  zone zone: Int,
) -> Family {
  let assert Ok(held_loadout) =
    loadout.of(tables:, class_id: ClassId(4), faction_id: faction)
    as "the fixture holds a loadout for the class and faction"
  Family(
    zones: top_zone.chain_or_zone(tables:, world_zone_id: zone),
    spawned:,
    past_exit: set.new(),
    units: [],
    race_id: RaceId(1),
    class_id: ClassId(4),
    path: 1,
    gender: 0,
    world_id:,
    zone:,
    loadout: held_loadout,
    factions: prerequisite.Factions(current: faction, base: faction),
  )
}

/// Every creature of Creature2 as spawned in the landing world: the family's givers are
/// then never the reason a quest is refused.
pub fn everyone_spawned(tables tables: table_store.Tables) -> Set(Int) {
  creature2.all(tables)
  |> list.map(fn(row) { { creature2.id(row) }.value })
  |> set.from_list
}

/// The quest, the slot and the creature of a use or a press, none for another action.
pub fn used_creature(action action: Action) -> Result(#(Int, Int, Int), Nil) {
  case action {
    UseUnit(quest_id:, slot:, creature:)
    | Press(quest_id:, slot:, creature:, ..) -> Ok(#(quest_id, slot, creature))
    _ -> Error(Nil)
  }
}

/// The frames of a held quest: its 0x35C (Accepted) and each slot's 0x361.
pub fn holding(
  quest quest: Int,
  credits credits: List(#(Int, Int)),
) -> List(Frame) {
  [
    told(quest:, state: 1),
    ..list.map(credits, fn(credit) {
      credited(quest:, slot: credit.0, progress: credit.1)
    })
  ]
}

/// The frames of a held quest whose slots before `slot` are done
/// (`done_progress`) and whose `slot` holds this stored progress.
pub fn holding_at(
  quest quest: Int,
  slot slot: Int,
  progress progress: Int,
) -> List(Frame) {
  let before =
    int.range(from: 0, to: slot, with: [], run: fn(done, earlier) {
      [#(earlier, done_progress(quest:, slot: earlier)), ..done]
    })
    |> list.reverse
  holding(quest:, credits: list.append(before, [#(slot, progress)]))
}

/// The plan's next action over these sources for a held quest whose slots before `slot` are
/// done and whose `slot` is open.
pub fn plan_at(
  sources sources: Sources,
  quest quest: Int,
  slot slot: Int,
) -> Action {
  quest_plan.next(
    sources:,
    log: heard(frames: holding_at(quest:, slot:, progress: 0)),
  )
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
  done_progress_in(tables: fixture_tables.shared(), quest:, slot:)
}

/// `done_progress` over these tables.
pub fn done_progress_in(
  tables tables: table_store.Tables,
  quest quest: Int,
  slot slot: Int,
) -> Int {
  let assert Ok(row) = quest_row.quest_of(tables:, id: quest)
    as "the tables hold the quest"
  let assert Ok(objective) = list.drop(row.objectives, slot) |> list.first
    as "the quest has the slot"
  case objective.checklist, quest_row.is_thousandths(objective:) {
    True, _ -> int.bitwise_shift_left(1, objective.count) - 1
    False, True -> 1000
    False, False -> objective.count
  }
}

/// The unit a spawn of the creature is for the groups that count it: its Creature2 id, its
/// faction and its race.
pub fn unit_of(
  tables tables: table_store.Tables,
  creature creature: Int,
) -> target_group.Unit {
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(creature))
    as "the creature is one of the tables"
  target_group.Unit(
    creature_id: Creature2Id(creature),
    faction_id: Faction2Id(row.faction_id),
    unit_race_id: creature2.unit_race_id(row),
    set_id: 0,
  )
}

/// The stored exits over the fixture tables, each its creature and where it lands, read once
/// for the run.
pub fn stored_exits() -> List(#(Int, Place)) {
  database_support.once("quest_plan_exits", fn() {
    row_data.exits(
      tables: zone_exit_support.migrated(tables: fixture_tables.shared()),
    )
  })
}

/// The stored teleporter pads over the fixture tables, read once for the run.
pub fn stored_pads() -> List(cave_pads.PlacePad) {
  database_support.once("quest_plan_pads", fn() {
    pad_support.stored_teleporters().by_place
  })
}

/// The creatures that stand in Flamedancer Enclave (World 1061) for the lab's quests: the
/// Flame-Watcher, the Unstable Ground and Dorian Walker.
pub const ground_stands = [35_945, 36_236, 42_670]

/// The creatures the lab's place file stands in Exo-Lab XC42 (World 1833): the Augmented
/// Human, Kevo and the constructs.
pub const lab_stands = [36_606, 36_265, 35_924, 35_925, 35_926, 35_927, 35_928]

/// The doors of the stored exits and pads, with `ground_stands` and `lab_stands`.
pub fn lab_doors() -> doors.Doors {
  doors_standing(lab: lab_stands)
}

/// The doors of World 1061 for an Exile, of the stored exits and pads, with `ground_stands`
/// and these creatures in the lab.
pub fn doors_standing(lab lab: List(Int)) -> doors.Doors {
  doors.of(
    side: exile,
    exits: stored_exits(),
    pads: stored_pads(),
    stands: dict.from_list([
      #(doors.ground(1061), set.from_list(ground_stands)),
      #(doors.ground(1833), set.from_list(lab)),
    ]),
    rooms: rooms(),
    legs: route_bot.door_legs(),
  )
  |> doors.standing_in(world: 1061)
}

/// The rooms under the capitals, their landings read from the fixture tables.
pub fn rooms() -> doors.Rooms {
  let assert Ok(rooms) = doors.rooms(tables: fixture_tables.shared())
    as "the fixture tables hold each room's landing"
  rooms
}

/// A position x, y, z.
fn at(x: Float, y: Float, z: Float) -> #(Float, Float, Float) {
  #(x, y, z)
}

/// A WorldLocation2's position.
pub fn position_of(location_id location_id: Int) -> #(Float, Float, Float) {
  game_client.point_of(place: place_of(location_id))
}

/// Where the creatures of the capitals' doors and receivers stand, by world and creature:
/// 62142, 62159, 62188 and 61412 are rows of the world database, 62186, 62187, 62189 and
/// 61415 of the place file `receiver_rooms`, and the portals of `drusera_portals` stand at
/// WorldLocation2 40023 in Thayd and 40027 in Illium.
pub fn capital_places() -> Dict(Int, Dict(Int, List(#(Float, Float, Float)))) {
  dict.from_list([
    #(
      22,
      dict.from_list([
        #(62_188, [at(-3458.512, -879.9229, -1054.016)]),
        #(62_186, [at(-3153.83, -1034.367, -1781.568)]),
        #(62_187, [at(-3253.91, -1026.505, -1791.011)]),
        #(62_189, [at(-3156.048, -1037.313, -1760.541)]),
        #(61_415, [at(-3251.606, -1026.71, -1827.412)]),
        #(50_402, [position_of(40_027)]),
        #(50_439, [position_of(40_027)]),
      ]),
    ),
    #(
      51,
      dict.from_list([
        #(62_142, [at(3871.625, -892.5154, -3067.943)]),
        #(62_159, [at(3769.559, -1104.244, -1346.852)]),
        #(61_412, [at(3757.754, -1108.519, -1251.891)]),
        #(50_377, [position_of(40_023)]),
        #(50_431, [position_of(40_023)]),
      ]),
    ),
  ])
}

/// The doors of the stored exits and pads for a side, with the capitals' stands.
pub fn capital_doors(side side: Int) -> doors.Doors {
  doors.of(
    side:,
    exits: stored_exits(),
    pads: stored_pads(),
    stands: doors.stands(rooms: rooms(), places: capital_places()),
    rooms: rooms(),
    legs: route_bot.door_legs(),
  )
}

/// The sources of a character of the faction on a leg of a capital's world and zone: the
/// creatures of the capital's open ground spawned, its doors and the side's story quests.
pub fn capital_sources(
  faction faction: Int,
  world_id world_id: Int,
  zone zone: Int,
) -> Sources {
  let tables = fixture_tables.shared()
  let doors = doors.standing_in(doors: capital_doors(faction), world: world_id)
  let spawned = doors.stands_in(doors:, area: doors.ground(world_id))
  let base = case faction == dominion {
    True -> dominion_zone_sources_over(tables:, spawned:)
    False -> zone_sources_over(tables:, spawned:)
  }
  let base = base |> in_world(world_id:) |> in_zone(zone:)
  Sources(
    ..base,
    doors:,
    story: set.from_list(
      route_bot.story_quests(side: route_bot.side_of(faction_id: faction)),
    ),
    scripts: Scripts(
      ..base.scripts,
      rows: objective.ScriptRows(
        ..base.scripts.rows,
        stored_places: goal_places(),
      ),
    ),
  )
}

/// The 0xAD that puts the bot in the world of a WorldLocation2, at its place.
pub fn landed(location_id location_id: Int) -> Frame {
  let place = place_of(location_id)
  message_support.encoded_frame(
    enter_world.message_id,
    enter_world.encode(EnterWorld(
      world_id: start_place.world_id(place),
      position_x: float32.to_bits(start_place.x(place)),
      position_y: float32.to_bits(start_place.y(place)),
      position_z: float32.to_bits(start_place.z(place)),
      unread_5: 0,
      unread_6: 0,
    )),
  )
}

/// The goal places the migrations store, read once for the run.
fn goal_places() {
  database_support.once("quest_plan_goal_places", fn() {
    content_support.stored_goal_places_in(
      database: database_support.new_database(on: database_support.shared()),
      tables: fixture_tables.shared(),
    )
  })
}

/// The sources of a character of the faction in Malgrave (World 1061, WorldZone 1928) with
/// these creatures spawned there, the lab's doors and the stored goal places.
pub fn malgrave_sources(
  faction faction: Int,
  spawned spawned: List(Int),
) -> Sources {
  let tables = fixture_tables.shared()
  let spawned = set.from_list(spawned)
  let base = case faction == dominion {
    True -> dominion_zone_sources_over(tables:, spawned:)
    False -> zone_sources_over(tables:, spawned:)
  }
  let base = base |> in_world(world_id: 1061) |> in_zone(zone: 1928)
  Sources(
    ..base,
    doors: lab_doors(),
    scripts: Scripts(
      ..base.scripts,
      rows: objective.ScriptRows(
        ..base.scripts.rows,
        stored_places: goal_places(),
      ),
    ),
  )
}

/// The zones the client reports at the WorldLocation2 row of the fixture.
pub fn zones_reported_at(location_id location_id: Int) -> List(Int) {
  top_zone.chain_or_zone(
    tables: fixture_tables.shared(),
    world_zone_id: start_place.world_zone_id(place_of(location_id)),
  )
}
