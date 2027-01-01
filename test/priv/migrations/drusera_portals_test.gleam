//// The portals of Drusera's ten story quests, as the migrations and the place file store
//// them: where each one lands, who is shown it, the way back and what counts the last goal.
//// Expected values come from these places.
//// - Creature2 50377, 50402, 50431, 50439, 50853, 50854, 56259, 56258, 56261 and 56260, each
////   a portal with no activate spell (InstancePortal 78 to 81, 100, 101 and 107 to 110, type
////   1). Each row's `description` names its world and its side; its
////   `prerequisiteIdVisibility` (20634, 20645, 23605, 26094, 26095) passes while either quest
////   of its pair is accepted.
//// - The landings are WorldLocation2 38712, 38927, 39878 and 42563, each the
////   `worldLocation2IdExit` of a WorldZone of its world, and 48762, the circle World 2967's
////   last goals are pointed at (QuestDirection 2317), as its zones name no exit.
//// - The goals: Quest2 8869, 8870, 8872, 8873, 9084, 9085, 9086, 9089, 9088 and 9090. Their
////   second goal asks for a zone (type 17) except 8872's and 8873's, which ask for the
////   capital's marker.
//// - The portals stand at WorldLocation2 40023 in Thayd and 40027 in Illium, the marker of
////   each quest's first goal. The client's map has a floor at -817.67 under 40023 and
////   -851.32 under 40027.
//// - The calls CommunicatorMessages 4983, 4984, 4998, 4999, 5268, 5279 and 5425 to 5428
////   give the quests at their level.
//// - Quest state 1 is accepted, 2 achieved and 3 completed.

import genesis_prime/character/quest/communicator
import genesis_prime/character/quest/quest.{Asker}
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/data/table/communicator_messages
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  CommunicatorMessagesId, Creature2Id, PrerequisiteId, Quest2Id,
}
import genesis_prime/data/table/quest2
import genesis_prime/data/world/start_place
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/player/zone_exit
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/visibility
import genesis_prime/unit/movement/pad
import genesis_prime/unit/state as unit_state
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import shared/quest/prerequisite_support
import support/achievement_support
import support/character_tables
import support/collect_placement_support as collect
import support/content_support
import support/database_support
import support/dungeon_scene_support
import support/exo_lab_support
import support/fixture_tables
import support/portal_support
import support/quest_plan_support
import support/quest_support
import support/zone_exit_support
import tools/owned_test
import unit/life/player_life_support
import unit/movement/pad_support

const exile = 167

const dominion = 166

/// The marker the portals of a side stand on, and the way back arrives at.
const thayd_marker = 40_023

const illium_marker = 40_027

/// One side's portal of a quest pair, with the quest it is shown for, and the world its
/// landing is in.
type Portal {
  Portal(
    creature: Int,
    quest_id: Int,
    faction: Int,
    landing: Int,
    world_id: Int,
    world_zone_id: Int,
    gate: Int,
  )
}

const portals = [
  Portal(50_377, 8869, exile, 38_712, 2173, 2598, 20_634),
  Portal(50_402, 8870, dominion, 38_712, 2173, 2598, 20_634),
  Portal(50_431, 8872, exile, 38_927, 2189, 2661, 20_645),
  Portal(50_439, 8873, dominion, 38_927, 2189, 2661, 20_645),
  Portal(50_853, 9084, exile, 39_878, 2352, 2763, 23_605),
  Portal(50_854, 9085, dominion, 39_878, 2352, 2763, 23_605),
  Portal(56_259, 9086, exile, 48_762, 2967, 2899, 26_094),
  Portal(56_258, 9089, dominion, 48_762, 2967, 2899, 26_094),
  Portal(56_261, 9088, exile, 42_563, 2988, 3004, 26_095),
  Portal(56_260, 9090, dominion, 42_563, 2988, 3004, 26_095),
]

/// The five landings.
const landings = [38_712, 38_927, 39_878, 48_762, 42_563]

/// The exit teleporters' creature, Creature2 48308 ("W2173 - Instance Exit Teleporter").
const exit_teleporter = 48_308

fn capital_marker(faction faction: Int) -> Int {
  case faction == exile {
    True -> thayd_marker
    False -> illium_marker
  }
}

pub fn each_drusera_portal_lands_in_the_zone_its_quest_asks_for_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = zone_exit_support.migrated(tables: fixture_tables.shared())
  let no_quests = quest_support.view_of(rows: [])
  list.each(portals, fn(portal) {
    let name = "Creature2 " <> int.to_string(portal.creature)
    let assert Ok(place) =
      zone_exit.landing(
        tables:,
        quests: no_quests,
        creature_id: Creature2Id(portal.creature),
      )
      as { name <> " is an exit" }
    assert place == quest_plan_support.place_of(location_id: portal.landing)
      as name
    assert #(start_place.world_id(place), start_place.world_zone_id(place))
      == #(portal.world_id, portal.world_zone_id)
      as name
    let assert Ok(quest) = quest_row.quest_of(tables:, id: portal.quest_id)
      as name
    let assert [_, second, ..] = quest.objectives as name
    case portal.quest_id {
      // Their second goal is the capital's marker: the world of the portal's own name.
      8872 | 8873 -> {
        assert start_place.world_id(place) == 2189 as name
      }
      _ -> {
        assert list.contains(
          top_zone.chain(tables, start_place.world_zone_id(place)),
          second.data,
        )
          as { name <> " lands in the zone its second goal asks for" }
      }
    }
  })
}

// ---- who is shown a portal ----

fn stored_stands() -> List(Row) {
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  content_support.stored_spawns(database:)
}

/// Whether the player who holds this log is shown the creature.
fn shown(creature creature: Int, log log: QuestLog) -> Bool {
  let tables = character_tables.shared()
  let assert Ok(row) = creature2.get(tables, Creature2Id(creature))
    as "the fixture holds the portal"
  let assert Ok(gate) =
    prerequisite.load(
      id: PrerequisiteId(row.prerequisite_id_visibility),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "the fixture holds the visibility prerequisite"
  let subject =
    prerequisite.Subject(
      ..prerequisite_support.holding(held: [], second_unit: None),
      quests: Some(quest_log.view(log:)),
    )
  visibility.hidden([gate], subject) == set.new()
}

pub fn a_portal_shows_only_while_its_quest_is_accepted_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let stored = stored_stands()
  list.each(portals, fn(portal) {
    let name = "Creature2 " <> int.to_string(portal.creature)
    let assert [_] = collect.of_creature(stored, portal.creature)
      as { name <> " stands once" }
    let assert Ok(row) = creature2.get(tables, Creature2Id(portal.creature))
      as name
    assert row.prerequisite_id_visibility == portal.gate as name
    let held = fn(quest_id) {
      quest_support.logged(tables:, quest_id:, done: [])
    }
    let pair =
      list.filter_map(portals, fn(other) {
        case other.gate == portal.gate {
          True -> Ok(other.quest_id)
          False -> Error(Nil)
        }
      })
    assert !shown(portal.creature, quest_support.log_of(rows: []))
      as { name <> " is hidden with no quest" }
    list.each(pair, fn(quest_id) {
      assert shown(portal.creature, held(quest_id))
        as { name <> " is shown while a quest of its pair is accepted" }
      assert !shown(
        portal.creature,
        quest_support.log_of(rows: [
          quest_support.active(
            quest_id:,
            state: 2,
            placeholder: 0,
            tracked: False,
            done_mask: 7,
            progress: [1, 1, 1],
          ),
        ]),
      )
        as { name <> " is hidden once the quest is achieved" }
    })
    let assert Ok(other) =
      list.find(portals, fn(other) { other.gate != portal.gate })
    assert !shown(portal.creature, held(other.quest_id))
      as { name <> " is hidden by another pair's quest" }
  })
}

// ---- the way back ----

pub fn every_story_world_leads_each_side_to_its_own_capital_test() -> Nil {
  use <- owned_test.run(60_000)
  let pads = pad_support.stored_teleporters()
  list.each(landings, fn(landing) {
    let on = quest_plan_support.place_of(landing)
    let off = pad_support.off(place: on, x: 5.0, y: 0.0, z: 0.0)
    list.each([exile, dominion], fn(faction) {
      let player = portal_support.player_of(faction:, level: 45)
      assert pad_support.walked(entered: player, pads:, from: off, to: on)
        == Some(
          pad.ToAnotherMap(
            place: quest_plan_support.place_of(capital_marker(faction)),
          ),
        )
        as {
          "the pad at "
          <> int.to_string(landing)
          <> " for Faction2 "
          <> int.to_string(faction)
        }
    })
  })
}

pub fn a_player_who_lands_in_a_story_world_stays_until_a_step_off_and_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let pads = pad_support.stored_teleporters()
  let player = portal_support.player_of(faction: exile, level: 45)
  let dead = unit_state.State(..player, life: player_life_support.dead())
  list.each(landings, fn(landing) {
    let on = quest_plan_support.place_of(landing)
    let near = fn(x) { pad_support.off(place: on, x:, y: 0.0, z: 0.0) }
    let leaving =
      unit_state.State(
        ..player,
        departing: Some(quest_plan_support.place_of(thayd_marker)),
      )
    let home =
      Some(pad.ToAnotherMap(place: quest_plan_support.place_of(thayd_marker)))
    // #(what, who, from, to, where they are carried)
    [
      #("the first move after the landing", player, on, near(0.5), None),
      #("a login on the pad", player, near(0.5), near(1.0), None),
      #("a step off the pad", player, on, near(5.0), None),
      #("and on again", player, near(5.0), on, home),
      #("dead", dead, near(5.0), on, None),
      #("leaving the map already", leaving, near(5.0), on, None),
    ]
    |> list.each(fn(row) {
      let #(what, who, from, to, carried) = row
      assert pad_support.walked(entered: who, pads:, from:, to:) == carried
        as { int.to_string(landing) <> ": " <> what }
    })
  })
}

// ---- the last goal ----

/// The zones the client reports at the WorldLocation2 row.
fn reported_at(location: Int) -> List(Int) {
  top_zone.chain_or_zone(
    tables: fixture_tables.shared(),
    world_zone_id: start_place.world_zone_id(quest_plan_support.place_of(
      location,
    )),
  )
}

pub fn a_last_goal_of_drusera_waits_for_the_arrival_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let scripts = exo_lab_support.scripts(database:, tables:)
  list.each(portals, fn(portal) {
    let name = "Quest2 " <> int.to_string(portal.quest_id)
    let last_done = fn(log) {
      exo_lab_support.done(log:, tables:, quest_id: portal.quest_id, index: 2)
    }
    let settled = fn(log, location, x, zones) {
      let at = quest_plan_support.place_of(location)
      exo_lab_support.settled_at(
        log:,
        tables:,
        scripts:,
        place: pad_support.off(place: at, x:, y: 0.0, z: 0.0),
        zones:,
      ).log
    }
    let accepted =
      quest_support.logged(tables:, quest_id: portal.quest_id, done: [])
    assert !last_done(accepted) as { name <> " at the accept" }
    let capital = capital_marker(portal.faction)
    let beside = settled(accepted, capital, 0.0, reported_at(capital))
    let beside = settled(beside, capital, 0.0, reported_at(capital))
    assert exo_lab_support.done(
      log: beside,
      tables:,
      quest_id: portal.quest_id,
      index: 0,
    )
      as { name <> ": the first goal counts at the marker" }
    assert !last_done(beside) as { name <> " beside the portal" }
    // The zone the client is in arrives with the landing, or one report late, by which time
    // the player has walked 1.5 m off.
    let at_once =
      settled(beside, portal.landing, 0.0, reported_at(portal.landing))
    assert last_done(at_once) as { name <> " at the landing" }
    let first = settled(beside, portal.landing, 0.0, [])
    let late = settled(first, portal.landing, 1.5, reported_at(portal.landing))
    assert last_done(late) as { name <> " when the zone is told late" }
  })
}

// ---- a death ----

pub fn a_death_in_a_story_world_wakes_where_the_stay_began_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(landings, fn(landing) {
    let on = quest_plan_support.place_of(landing)
    let away = fn(x) { pad_support.off(place: on, x:, y: 0.0, z: 0.0) }
    // #(what, where the stay began, where the body lies)
    [#("the landing", on, away(20.0)), #("a login", away(40.0), away(60.0))]
    |> list.each(fn(row) {
      let #(what, began, body) = row
      let unit =
        unit_state.State(
          ..dungeon_scene_support.unit_at(place: body, dead: True),
          entered_at: began,
        )
      let #(_, outs) =
        dungeon_scene_support.chose(
          unit:,
          choice: dungeon_scene_support.holocrypt,
        )
      assert dungeon_scene_support.moved_to(outs:) == began
        as { int.to_string(landing) <> ": " <> what }
    })
  })
}

// ---- the stands ----

/// The one stored stand of the creature in the world.
fn stand(
  stored stored: List(Row),
  creature creature: Int,
  world_id world_id: Int,
) -> Row {
  let assert [row] =
    collect.of_creature(stored, creature)
    |> list.filter(fn(row) { row.world_id == world_id })
    as { "one stand of " <> int.to_string(creature) }
  row
}

pub fn the_portals_and_exit_teleporters_stand_on_the_clients_floor_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let stored = stored_stands()
  let on_floor = fn(row: Row, location, floor) {
    let marker = collect.circle_of(tables:, circle_id: location)
    assert collect.close(row.x, marker.position0) as "x at the marker"
    assert collect.close(row.z, marker.position2) as "z at the marker"
    assert float.absolute_value(row.y -. floor) <=. 0.1
      as { "on the floor " <> float.to_string(floor) }
    assert row.area_id == marker.world_zone_id as "the marker's zone"
  }
  list.each(portals, fn(portal) {
    let #(marker, world_id, floor) = case portal.faction == exile {
      True -> #(thayd_marker, 51, -817.67)
      False -> #(illium_marker, 22, -851.32)
    }
    on_floor(
      stand(stored:, creature: portal.creature, world_id:),
      marker,
      floor,
    )
  })
  // The client's map draws no pod at these two landings. The floor there is within 0.1 of
  // the marker's height.
  list.each([#(2352, 39_878), #(2967, 48_762)], fn(row) {
    let #(world_id, location) = row
    let marker = collect.circle_of(tables:, circle_id: location)
    on_floor(
      stand(stored:, creature: exit_teleporter, world_id:),
      location,
      marker.position1,
    )
  })
}

// ---- the chain ----

/// A call of the chain: its row, the quest it gives, the quest that must be completed and the
/// level it rings at.
type Call {
  Call(row_id: Int, quest_id: Int, after: Int, level: Int, faction: Int)
}

const calls = [
  Call(4984, 8869, 10_096, 22, exile),
  Call(4983, 8870, 10_097, 22, dominion),
  Call(4999, 8872, 8869, 28, exile),
  Call(4998, 8873, 8870, 28, dominion),
  Call(5268, 9084, 8872, 34, exile),
  Call(5279, 9085, 8873, 34, dominion),
  Call(5425, 9086, 9084, 40, exile),
  Call(5426, 9089, 9085, 40, dominion),
  Call(5427, 9088, 9086, 45, exile),
  Call(5428, 9090, 9089, 45, dominion),
]

pub fn the_drusera_chain_opens_quest_by_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each(calls, fn(call) {
    let name = "Quest2 " <> int.to_string(call.quest_id)
    let assert Ok(quest) = quest2.get(tables:, id: Quest2Id(call.quest_id))
      as name
    assert #(quest.preq_level, quest.preq_quest0) == #(call.level, call.after)
      as name
    let assert Ok(row) =
      communicator_messages.get(
        tables:,
        id: CommunicatorMessagesId(call.row_id),
      )
      as name
    assert row.quest_id_delivered == call.quest_id as name
    let rings = fn(level, log) {
      let asker = case call.faction == exile {
        True -> achievement_support.exile(level:)
        False -> achievement_support.dominion(level:)
      }
      communicator.conditions(row:, asker: Asker(..asker, log:), tables:)
      == communicator.Holds
    }
    let completed =
      quest_support.log_of(rows: [
        quest_support.completed(quest_id: call.after, at: 1000),
      ])
    assert rings(call.level, completed) as { name <> " rings" }
    assert !rings(call.level - 1, completed)
      as { name <> " does not ring one level earlier" }
    assert !rings(
      call.level,
      quest_support.logged(tables:, quest_id: call.after, done: []),
    )
      as { name <> " does not ring while the quest before it is only held" }
  })
}
