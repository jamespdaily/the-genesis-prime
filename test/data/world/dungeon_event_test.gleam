//// What the server holds of a dungeon's event beside the client's rows
//// (`genesis_prime/data/world/dungeon_event`), checked against those rows and the stored
//// spawns. Expected values come from these places.
//// - The PublicEventObjective rows of event 161 (Kel Voreth), 24 of them: 445, 444, 446 and
////   449 are the steps, 3202 the timer bonus, 450, 451, 453, 456 and 461 stand beside them,
////   1695 has a count of -1 and 13 are not run.
////   PublicEvent 401 is another event.
//// - Those of event 145 (Stormtalon's Lair): 312, 313 and 314 are the steps, 3201 the
////   timer bonus, 464, 554, 555, 556 and 557 stand beside them, 1692 has a count of -1 and
////   17 are not run.
//// - Those of event 166 (the Sanctuary of the Swordmaiden): 479, then 480, 483 and 486,
////   then 492 are the steps, 3204 the timer bonus, 493, 494, 495, 496, 499, 500, 501, 502,
////   503, 504, 505, 629, 630, 639, 641 and 1366 stand beside them, 1700 has a count of -1
////   and 26 are not run.
//// - Those of event 148 (Skullcano): 322, 323 and 324 are the steps, 3203 the timer bonus,
////   321, 333, 334, 335, 338, 365 and 440 stand beside them, 1989 has a count of -1 and 21
////   are not run.
//// - The stored places of the units of the optional goals: the client's WorldLocation2 rows
////   50953 to 50960 (the treasures and missile panels of Skullcano), 23256 and 23254 (the
////   Demon and the Ravager of the Sanctuary, at the rows their goals 504 and 639 name),
////   another server's places for its Guardian and two of its totems, and retail sightings
////   for the others.
//// - Those of event 95 (Infestation): 1005, 228, 1007, 1438, 230, then 229 and 1500 are the
////   steps, 4703 the timer bonus, 231, 1006, 4699 and 4698 are not run. Its rows give no
////   medal points. TargetGroups 2324 (Creature2 22493), 4516 (36844) and 2323 (22489) name
////   what goals 228, 1007 and 230 are finished with.
//// - The props a door claims: the scan's list (scripts/data/dungeon_scan.py) of every prop
////   of a built dungeon whose model holds more than one collision shape; that such a model
////   can open is this project's guess from the files.
//// - Those of event 680 (Fragment Zero, World 3180): twenty goals are steps, ten stand
////   beside them as bonus goals, 4690 is the timer bonus and 3 are not run. Which Creature2 finishes each goal is its row's
////   TargetGroup; the eight ambushers of 4425 are 67999 and 68000, each within 10 of
////   WorldLocation2 49225 (9894.7, -6032.5), where retail records see them (this project's
////   spread). The Skeech 67991 walks beside no goal. Creature2 65769 is the airlocks' iris
////   door, and which of the client's six door props it claims is this project's guess.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, Creature2Id, PublicEventId, TargetGroupId, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/public_event
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/table/target_group as target_group_rows
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/dungeon_event.{
  type DungeonEvent, AfterGoals, AfterUse, Arrived, AtEnd, AtPause, Counted,
  Named, Pause, PropDoor, Spline, Straight, Unhit, Used, UsedOf, Walked,
}
import genesis_prime/data/world/public_event as event_rows
import genesis_prime/data/world/start_place
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event as event_rule
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/step/step.{OwnEvent, Started}
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/public_event/news.{Joined}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/set
import gleam/string
import map/map_support
import shared/creature/spawn_support
import simplifile
import support/character_tables
import support/client_tables
import support/content_support
import support/database_support
import support/fixture_tables
import support/map_spawn_support as spawns
import support/place_support
import support/public_event_support
import tools/coverage/dungeon_unrun
import tools/owned_test
import unitest

fn rows_of(
  record: DungeonEvent,
) -> List(public_event_objective.PublicEventObjective) {
  public_event_objective.all(client_tables.shared())
  |> list.filter(fn(row) { row.public_event_id == record.event_id.value })
}

fn are_creatures(tables: store.Tables, creatures: List(Creature2Id)) -> Nil {
  assert creatures != []
  list.each(creatures, fn(creature) {
    let assert Ok(_) = creature2.get(tables:, id: creature)
      as int.to_string(creature.value)
    Nil
  })
}

pub fn every_dungeon_event_row_named_by_the_table_is_a_row_of_its_event_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let assert [_, ..] = dungeon_event.all(tables:) as "a dungeon's event is run"
  list.each(dungeon_event.all(tables:), fn(record) {
    let rows = list.map(rows_of(record), fn(row) { row.id })
    let named =
      list.map(dungeon_event.objectives_run(record), fn(id) { id.value })
    list.each(named, fn(id) {
      assert list.contains(rows, id) as int.to_string(id)
    })
    list.each(dungeon_event.goals(record), fn(goal) {
      case goal {
        Counted(..) | Used(..) | Arrived(..) | Walked(..) | Unhit(..) -> Nil
        Named(creatures:, ..) ->
          are_creatures(tables, list.map(creatures, fn(one) { one.creature }))
        UsedOf(creatures:, ..) -> are_creatures(tables, creatures)
      }
    })
    case record.medals {
      Some(medals) -> {
        assert 0 < medals.bronze
          && medals.bronze < medals.silver
          && medals.silver < medals.gold
      }
      None -> Nil
    }
  })
}

/// A goal or a wait that reads a walk its record lacks, or a pause the walk lacks, would never
/// be done. Two ambushes with one creature would both hold a walker for the spawns of the
/// other, and let them stand at the first.
pub fn every_mark_is_on_a_walk_of_its_record_and_an_ambusher_lies_in_one_ambush_test() -> Nil {
  use <- owned_test.run(5000)
  use record <- list.each(dungeon_event.all(tables: fixture_tables.shared()))
  let marks =
    list.filter_map(dungeon_event.goals(record), fn(goal) {
      case goal {
        Walked(creature:, mark:, ..) -> Ok(#(creature, mark))
        Counted(..)
        | Named(..)
        | UsedOf(..)
        | Used(..)
        | Arrived(..)
        | Unhit(..) -> Error(Nil)
      }
    })
    |> list.append(
      list.map(record.waits, fn(wait) { #(wait.creature, wait.mark) }),
    )
  list.each(marks, fn(entry) {
    let #(creature, mark) = entry
    let assert Ok(walk) =
      list.find(record.walks, fn(walk) { walk.creature == creature })
      as int.to_string(creature.value)
    let pauses =
      list.any(walk.parts, fn(part) {
        case part {
          Pause(..) -> True
          Spline(..) | Straight(..) -> False
        }
      })
    assert mark == AtEnd || { mark == AtPause && pauses }
      as int.to_string(creature.value)
  })
  let ambushers = {
    use walk <- list.flat_map(record.walks)
    use part <- list.flat_map(walk.parts)
    case part {
      Spline(ambushes:, ..) ->
        list.flat_map(ambushes, fn(ambush) { ambush.creatures })
      Straight(..) | Pause(..) -> []
    }
  }
  assert ambushers == list.unique(ambushers)
}

/// A goal or the timer bonus is run once and has no count of -1, so every other row of its
/// event is one that never completes or one the coverage measure counts as not run.
pub fn every_row_of_a_run_dungeon_event_is_run_once_never_completes_or_is_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let database = database_support.new_database(on: database_support.shared())
  let tables =
    content_support.with_stored_dungeons(
      database:,
      tables: client_tables.shared(),
    )
  let events = dungeon_event.all(tables:)
  assert events != [] as "an event is stored"
  let counts = dungeon_unrun.counts(events:, tables:)
  list.each(events, fn(record) {
    let why = "PublicEvent " <> int.to_string(record.event_id.value)
    let run =
      list.map(dungeon_event.objectives_run(record), fn(id) { id.value })
    let never =
      rows_of(record)
      |> list.filter(fn(row) { row.count == -1 })
      |> list.map(fn(row) { row.id })
    let classed = list.append(run, never)
    assert list.unique(classed) == classed as why
    let assert Ok(count) =
      list.find(counts, fn(count) { count.event_id == record.event_id.value })
      as why
    assert count.rows == list.length(rows_of(record)) as why
    assert count.rows == list.length(classed) + count.unrun as why
  })
}

/// What a model of the scan's list is: a door a unit claims or that is named as shut, or
/// not a door, with the reason.
type Sorted {
  Door
  NotADoor(why: String)
}

/// Every model of the scan's list, sorted. The reasons read the models' names.
const models = [
  #("prp_door_osun_a_000.m3", Door),
  #("prp_door_generic_forcefield_001.m3", Door),
  #("prp_door_torineboss_000.m3", Door),
  #("prp_door_iriseldanmicro_000.m3", Door),
  #("prp_door_moodie_000.m3", Door),
  #("prp_shiphand_door_000.m3", Door),
  #("prp_alarmlight_rmc_red_000.m3", NotADoor("an alarm light")),
  #("prp_speaker_radiobookbottle_wood_000.m3", NotADoor("a speaker")),
  #("prp_tank_vindgas_grey_000.m3", NotADoor("a gas tank")),
  #("prp_turret_defiancetripod_000.m3", NotADoor("a turret")),
  #("prp_natural_vine_vinedoor_000.m3", Door),
  #("prp_walls_generic_bossindicator_hexagon_001.m3", Door),
  #("prp_artifact_eldan_002.m3", NotADoor("an Eldan artifact")),
  #("prp_banner_pelltech_life_000.m3", NotADoor("a banner")),
  #("prp_banner_pelltech_wind_000.m3", NotADoor("a banner")),
  #(
    "prp_cage_generic_rusty_door_001.m3",
    NotADoor("the door of a cage, which shuts no passage"),
  ),
  #("prp_cage_sunfishtrap_brown_002.m3", NotADoor("a fish trap")),
  #("prp_controlpanel_pell_000.m3", NotADoor("a control panel")),
  #("prp_controlpanels_eldanexolab_000.m3", NotADoor("control panels")),
  #("prp_machinery_eldan_projector_large_000.m3", NotADoor("a projector")),
  #("prp_machinery_pell_incubator_000.m3", NotADoor("an incubator")),
  #("prp_marauders_slavecage_000.m3", NotADoor("a prisoners' cage")),
  #("prp_mushroom_tanspotted_000.m3", NotADoor("a mushroom")),
  #("prp_mushroom_tanspotted_001.m3", NotADoor("a mushroom")),
  #("prp_relic_statue_torine_000.m3", NotADoor("a statue")),
  #("prp_strain_lonelyheart_000.m3", NotADoor("a growth of the Strain")),
  #("prp_strain_marrowtubes_001.m3", NotADoor("a growth of the Strain")),
  #("prp_strain_spawner_000.m3", NotADoor("a growth of the Strain")),
  #("prp_strain_tubeslarge_000.m3", NotADoor("a growth of the Strain")),
  #("prp_tools_ladder_tan_000.m3", NotADoor("a ladder")),
  #("prp_totem_eyeballclawbark_greenyellow_002.m3", NotADoor("a totem")),
  #("prp_tree_twisted_climbing_moss_gray_000.m3", NotADoor("a tree")),
  #("prp_vent_hinged_shiphand_000.m3", NotADoor("a hinged vent")),
  #("prp_weaponrack_osun_001.m3", NotADoor("a weapon rack")),
  #("prp_barrel_kegmetal_silverwhite_000.m3", NotADoor("a barrel")),
  #("prp_bomb_scrocketbomb_000.m3", NotADoor("a bomb")),
  #(
    "prp_container_marauder_shippingcontainer_000.m3",
    NotADoor("a shipping container"),
  ),
  #("prp_crate_maraudercrate_000.m3", NotADoor("a crate")),
  #(
    "prp_eldan_terraformer_skullcano_000.m3",
    NotADoor("the terraformer, a machine"),
  ),
  #(
    "prp_fence_protostarspacegeneric_010.m3",
    NotADoor("a fence whose other shape is narrower, so it opens no way"),
  ),
  #("prp_goodiebag_skeetch_yellowgreen_000.m3", NotADoor("a bag")),
  #(
    "prp_junk_sanctuarycommonmachineontable_brownrust_000.m3",
    NotADoor("a machine on a table"),
  ),
  #("prp_light_hoverlamp_000.m3", NotADoor("a lamp")),
  #("prp_machinery_rockloader_clean_001.m3", NotADoor("a rock loader")),
  #("prp_marauder_surgebarrel_000.m3", NotADoor("a barrel")),
  #(
    "prp_medicalstation_defiancemilitary_white_000.m3",
    NotADoor("a medical station"),
  ),
  #(
    "prp_natural_chasmjagged_island_small_explorer_001.m3",
    NotADoor("an island of rock"),
  ),
  #(
    "prp_natural_chasmjagged_island_small_explorer_002.m3",
    NotADoor("an island of rock"),
  ),
  #(
    "prp_natural_chasmjagged_island_small_explorer_003.m3",
    NotADoor("an island of rock"),
  ),
  #("prp_oceanic_clamoystercase_blue_000.m3", NotADoor("a clam")),
  #("prp_ship_maraudership_000.m3", NotADoor("a ship")),
  #("prp_traintrack_genericrepulsorelevated_000.m3", NotADoor("a track")),
  #("prp_traintrack_genericrepulsorelevated_001.m3", NotADoor("a track")),
  #(
    "prp_window_shiphand_large_000.m3",
    NotADoor("a window a walk passes beside"),
  ),
  #("prp_banner_pelltech_earth_000.m3", NotADoor("a banner")),
  #("prp_banner_pelltech_fire_000.m3", NotADoor("a banner")),
  #("prp_beacon_defianceship_000.m3", NotADoor("a ship's beacon")),
  #("prp_camera_generic_001.m3", NotADoor("a camera")),
  #("prp_communicationtower_ikthian_001.m3", NotADoor("a tower")),
  #(
    "prp_controlpanel_metaltechmonitor_yellow_000.m3",
    NotADoor("a control panel"),
  ),
  #("prp_crabcrawler_ikthian_000.m3", NotADoor("a walking machine")),
  #("prp_crate_smugglerweaponopen_brown_000.m3", NotADoor("a crate")),
  #("prp_crystal_loftiteformation_gray_broken_003.m3", NotADoor("a crystal")),
  #("prp_defiancemilitary_largegenerator_000.m3", NotADoor("a generator")),
  #("prp_eldan_datacore_sphere_000.m3", NotADoor("a data core")),
  #(
    "prp_fence_ikthian_fence_000.m3",
    NotADoor("a fence whose other shape is only taller, so it opens no way"),
  ),
  #(
    "prp_fence_ikthian_fence_001.m3",
    NotADoor("a fence whose other shape is only taller, so it opens no way"),
  ),
  #(
    "prp_fence_protostarspacegeneric_011.m3",
    NotADoor("a fence whose other shape is as wide, so it opens no way"),
  ),
  #("prp_floor_pod_energyswitch_000.m3", NotADoor("a switch")),
  #(
    "prp_floor_pod_forcefieldgenerator_000.m3",
    NotADoor("a force field's generator"),
  ),
  #("prp_floor_pod_powersource_000.m3", NotADoor("a power source")),
  #("prp_floor_pod_prison_000.m3", NotADoor("a prison pod")),
  #("prp_floor_pod_spawner_000.m3", NotADoor("a spawner")),
  #("prp_floor_pod_teleport_002.m3", NotADoor("a teleport pad")),
  #("prp_generator_ikthian_000.m3", NotADoor("a generator")),
  #(
    "prp_geothermalmonitoringstation_grey_002.m3",
    NotADoor("a monitoring station"),
  ),
  #("prp_goodiebag_skeetch_redorange_000.m3", NotADoor("a bag")),
  #(
    "prp_ikthian_controlpanel_genesequencer_000.m3",
    NotADoor("a control panel"),
  ),
  #(
    "prp_imperium_cage_small_000.m3",
    NotADoor("a cage, which shuts no passage"),
  ),
  #("prp_imperiummilitary_largegenerator_000.m3", NotADoor("a generator")),
  #("prp_machinery_eldan_holo_panel_000.m3", NotADoor("a holographic panel")),
  #("prp_machinery_eldan_killswitch_000.m3", NotADoor("a switch")),
  #(
    "prp_machinery_freebotcodetransmitter_orangegreen_000.m3",
    NotADoor("a transmitter"),
  ),
  #("prp_machinery_ikthian_extractor_000.m3", NotADoor("an extractor")),
  #("prp_plant_jellient_000.m3", NotADoor("a plant")),
  #("prp_plant_jellient_001.m3", NotADoor("a plant")),
  #("prp_plant_jellient_002.m3", NotADoor("a plant")),
  #(
    "prp_playerpaths_explorer_eldanplatform_001.m3",
    NotADoor("an explorer's platform"),
  ),
  #("prp_rmt_choppa_trashchutering_000.m3", NotADoor("a ring of a trash chute")),
  #("prp_roboticarm_ikthian_grabber_001.m3", NotADoor("a robot arm")),
  #("prp_ship_defiancetransport_000.m3", NotADoor("a ship")),
  #("prp_ship_exilefighter_000.m3", NotADoor("a ship")),
  #("prp_ship_ikthian_000.m3", NotADoor("a ship")),
  #("prp_ship_imperium_transport_000.m3", NotADoor("a ship")),
  #("prp_ship_imperium_transport_001.m3", NotADoor("a ship")),
  #("prp_ship_smugglerfighter_darkspur_000.m3", NotADoor("a ship")),
  #("prp_ship_smugglerfighter_rustbrown_000.m3", NotADoor("a ship")),
  #("prp_ship_topmidengine_brown_000.m3", NotADoor("a ship")),
  #("prp_tank_defiance_001.m3", NotADoor("a tank")),
  #("prp_tank_imperium_001.m3", NotADoor("a tank")),
  #("prp_totem_skeetch_dragonhead_000.m3", NotADoor("a totem")),
  #("prp_tramcars_protostartour_007.m3", NotADoor("a tram car")),
  #("prp_tramcars_protostartour_008.m3", NotADoor("a tram car")),
  #("prp_tramcars_protostartour_009.m3", NotADoor("a tram car")),
]

/// The door props no unit claims, which so stand shut: Kel Voreth's third Osun door, whose
/// creature is not known, Infestation's three doors in the map's layouts, which bar no way,
/// and of World 3180's files an iris door and 26 doors of a part that lies far from
/// Fragment Zero (x 3330 to 4754, where its run's floors lie at x 9200 to 10650).
const named_as_shut = [
  #(1232, 10_428_181_576_375),
  #(1232, 10_432_476_543_671),
  #(1232, 10_436_771_510_967),
  #(1336, 1_376_281),
  #(3180, 9_521_947_921_635),
  #(3180, 1_241_226),
  #(3180, 1_241_227),
  #(3180, 1_241_237),
  #(3180, 1_241_239),
  #(3180, 1_241_242),
  #(3180, 1_241_243),
  #(3180, 1_284_196_462_752),
  #(3180, 1_288_491_430_048),
  #(3180, 5_123_901_410_482),
  #(3180, 5_128_196_377_778),
  #(3180, 5_132_491_345_074),
  #(3180, 5_136_786_312_370),
  #(3180, 5_141_081_279_666),
  #(3180, 5_145_376_246_962),
  #(3180, 6_163_279_307_202),
  #(3180, 6_163_279_310_998),
  #(3180, 6_167_574_274_498),
  #(3180, 6_167_574_278_294),
  #(3180, 6_171_869_241_794),
  #(3180, 6_171_869_245_590),
  #(3180, 6_184_754_143_682),
  #(3180, 6_184_754_147_478),
  #(3180, 6_189_049_110_978),
  #(3180, 6_189_049_114_774),
  #(3180, 6_193_344_078_274),
  #(3180, 6_193_344_082_070),
]

/// The scan's list as #(world, prop, model).
fn scanned() -> List(#(Int, Int, String)) {
  let assert Ok(text) = simplifile.read("test/fixture/dungeon_props.tsv")
    as "the scan's list is committed"
  let assert [_header, ..lines] = string.split(string.trim_end(text), "\n")
  list.map(lines, fn(line) {
    let assert [world, prop, model, ..] = string.split(line, "\t") as line
    let assert Ok(world) = int.parse(world) as line
    let assert Ok(prop) = int.parse(prop) as line
    #(world, prop, model)
  })
}

pub fn every_stored_door_of_a_dungeon_has_a_rule_and_a_map_object_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let rows = content_support.stored_spawns(database:)
  let tables =
    content_support.with_stored_dungeons(
      database:,
      tables: character_tables.shared(),
    )
  // A door is unit type 4 (`opcode.0x262.type_data`).
  let stored =
    list.filter(rows, fn(row) {
      row.entity_type == 4
      && dungeon.is_dungeon(tables:, world_id: row.world_id)
    })
  // Each door is matched in the world its own event runs in (PublicEvent.worldId).
  let ruled =
    list.flat_map(dungeon_event.all(tables:), fn(record) {
      let assert Ok(event) = public_event.get(tables:, id: record.event_id)
        as "the record's event is a row"
      list.map(record.doors, fn(door) { #(event.world_id, door.creature.value) })
    })
  let placed = list.map(stored, fn(row) { #(row.world_id, row.creature_id) })
  assert set.from_list(placed) == set.from_list(ruled)
    as "each stored door has a rule of its own dungeon's event, and each rule a stored door"
  list.each(dungeon_event.all(tables:), fn(record) {
    let steps =
      list.map(record.steps, fn(step) {
        list.map(step, fn(goal) { goal.objective })
      })
    list.each(record.doors, fn(door) {
      case door {
        dungeon_event.Door(opened_by: goals, ..)
        | PropDoor(opens: AfterGoals(goals), ..) -> {
          assert goals == [] || list.contains(steps, goals)
            as "a door opens on a whole step, which a finished run has done"
        }
        PropDoor(opens: AfterUse(used), ..) -> {
          let assert Ok(event) = public_event.get(tables:, id: record.event_id)
          assert list.any(rows, fn(row) {
            row.world_id == event.world_id && row.creature_id == used.value
          })
            as "the creature whose use opens a door is stored in its world"
        }
      }
    })
  })

  // The scan, the shut props and the claims below are of the six places of the records: a
  // later place's unclaimed doors are listed by the report of its import.
  let six = content_support.six_places()
  let stored = list.filter(stored, fn(row) { list.contains(six, row.world_id) })

  // Every model the scan found is sorted, and the scan covers each of the six.
  let scanned = scanned()
  assert list.map(scanned, fn(prop) { prop.0 })
    |> list.unique
    |> list.sort(int.compare)
    == list.sort(six, int.compare)
  let found = set.from_list(list.map(scanned, fn(prop) { prop.2 }))
  assert set.to_list(found) |> list.sort(string.compare)
    == list.map(models, fn(model) { model.0 }) |> list.sort(string.compare)
    as "each model of the list is sorted, and no other"
  let doors =
    list.filter_map(scanned, fn(prop) {
      case list.key_find(models, prop.2) {
        Ok(Door) -> Ok(#(prop.0, prop.1))
        Ok(NotADoor(..)) | Error(Nil) -> Error(Nil)
      }
    })
  let claimed =
    list.map(stored, fn(row) { #(row.world_id, row.world_object_id) })
  assert list.sort(doors, by_world_and_prop)
    == list.sort(list.append(claimed, named_as_shut), by_world_and_prop)
    as "each door prop is claimed by one stored door or named as shut, and each door claims one"

  // Which creature stands at which prop (the doors are on the world's own socket 0). Each pair
  // is a guess, read from the creature's name and the prop's model.
  assert list.all(stored, fn(row) { row.world_socket_id == 0 })
  let claims = fn(creature: Int) {
    list.filter(stored, fn(row) { row.creature_id == creature })
    |> list.map(fn(row) { row.world_object_id })
    |> list.sort(int.compare)
  }
  list.each(
    [
      #(22_494, [1_070_889, 1_070_904, 2_209_465]),
      #(32_778, [1_376_282]),
      #(32_779, [1_382_663]),
      #(32_942, [1_138_004, 1_138_023]),
      #(32_943, [1_383_494]),
      #(54_221, [4_709_293]),
      #(34_155, [
        2_697_115, 2_697_119, 2_697_123, 2_697_132, 2_697_135, 2_697_136,
        2_697_141, 2_697_142,
      ]),
      #(35_180, [23_557_895_667_907]),
      #(40_735, [23_678_154_752_195]),
      #(36_078, [23_656_679_915_715]),
      #(36_079, [23_652_384_948_419]),
      #(65_769, [
        16_071_773_869_041, 16_316_587_004_913, 46_269_688_927_220,
        46_372_768_142_324, 52_694_960_002_010, 52_798_039_217_114,
      ]),
      #(29_894, [1_294_653]),
      #(39_856, [
        2_368_434, 2_368_444, 2_368_456, 2_368_457, 2_368_468, 2_368_469,
        2_368_471, 2_368_637, 2_368_641, 2_368_642, 2_368_644, 2_368_645,
      ]),
      #(44_332, [
        2_692_636, 2_692_637, 2_692_640, 2_695_905, 2_695_909, 2_695_910,
        2_695_961, 2_695_968, 2_695_975, 2_695_987, 2_695_989, 2_696_034,
        2_699_142, 7_050_329, 7_050_330,
      ]),
    ],
    fn(door) {
      assert claims(door.0) == door.1 as int.to_string(door.0)
    },
  )
}

fn by_world_and_prop(first: #(Int, Int), second: #(Int, Int)) -> order.Order {
  order.break_tie(
    int.compare(first.0, second.0),
    int.compare(first.1, second.1),
  )
}

/// Each step of each built dungeon can be finished by the creatures and objects the world
/// stores, so the event runs: a dungeon's dead do not come back (genesis_prime/map/public_event
/// `new`).
pub fn every_step_of_a_built_dungeon_has_the_creatures_it_needs_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let database = database_support.new_database(on: database_support.shared())
  let rows = content_support.stored_spawns(database:)
  let tables =
    content_support.with_stored_dungeons(
      database:,
      tables: character_tables.shared(),
    )
  assert dungeon.worlds(tables) != [] as "a dungeon is stored"
  list.each(dungeon.worlds(tables), fn(world_id) {
    let units = content_support.units_of_world(rows:, tables:, world_id:)
    let state =
      event_rule.new(
        tables:,
        events: event_rows.of_world(tables:, world_id:),
        records: [],
        stored: public_event_support.stored(units),
        found: set.new(),
      )
    assert !event_rule.is_empty(state) as int.to_string(world_id)
  })
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "the content loads"
  infestation_has_what_its_goals_need(rows, key)
  fragment_zero_has_what_its_goals_need(key)
}

/// The optional goals of the four open dungeons that stored units finish, each with its row's
/// count and the stored units that count for it, as the load starts them: for a goal of deaths
/// the creatures both player factions can attack, for a goal of uses every unit. A dungeon's
/// dead do not come back, so a goal with too few stays closed. Each unit of a goal of type 4
/// has its own checklist index, the bit its use sets.
pub fn each_ready_goal_has_the_creatures_it_needs_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let database = database_support.new_database(on: database_support.shared())
  let rows = content_support.stored_spawns(database:)
  let tables =
    content_support.with_stored_dungeons(
      database:,
      tables: character_tables.shared(),
    )
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "the content loads"
  let worlds =
    list.map([382, 1263, 1271, 1336], fn(world_id) {
      #(world_id, content_spawn.world(key:, world_id:))
    })
    |> dict.from_list
  // The goal, its event, the World, the row's count and the stored units that count.
  list.each(
    [
      #(453, 161, 1336, 1, 1),
      #(450, 161, 1336, 18, 27),
      #(451, 161, 1336, 10, 21),
      #(456, 161, 1336, 6, 12),
      #(461, 161, 1336, 6, 6),
      #(556, 145, 382, 1, 1),
      #(464, 145, 382, 5, 5),
      #(554, 145, 382, 15, 31),
      #(555, 145, 382, 1, 1),
      #(557, 145, 382, 19, 36),
      #(493, 166, 1271, 1, 1),
      #(494, 166, 1271, 1, 1),
      #(500, 166, 1271, 1, 1),
      #(1366, 166, 1271, 1, 1),
      #(495, 166, 1271, 8, 19),
      #(501, 166, 1271, 5, 23),
      #(502, 166, 1271, 6, 21),
      #(503, 166, 1271, 4, 13),
      #(630, 166, 1271, 5, 10),
      #(641, 166, 1271, 4, 10),
      #(496, 166, 1271, 3, 3),
      #(499, 166, 1271, 8, 8),
      #(504, 166, 1271, 1, 1),
      #(505, 166, 1271, 10, 15),
      #(629, 166, 1271, 1, 1),
      #(639, 166, 1271, 1, 1),
      #(321, 148, 1263, 1, 1),
      #(440, 148, 1263, 1, 1),
      #(334, 148, 1263, 35, 53),
      #(333, 148, 1263, 5, 5),
      #(335, 148, 1263, 8, 12),
      #(338, 148, 1263, 10, 21),
      #(365, 148, 1263, 3, 3),
    ],
    fn(wanted) {
      let #(objective, event_id, world_id, needed, stored) = wanted
      let why = "goal " <> int.to_string(objective)
      let #(goal, row) = bonus_goal(tables:, event_id:, objective:)
      let assert Ok(world) = dict.get(worlds, world_id) as why
      let counted = counted_by(tables:, goal:, row:)
      let found = units(rows:, tables:, world_id:, world:, counted:)
      assert #(why, row.count, list.length(found)) == #(why, needed, stored)
      case
        row.public_event_objective_type_enum == dungeon_event.activate_checklist
      {
        True -> {
          let creatures = list.map(found, fn(unit) { unit.creature_id })
          let indexes = checklist_indexes(world:, creatures:)
          assert #(why, list.length(list.unique(indexes))) == #(why, stored)
          assert list.all(indexes, fn(index) { index < 32 }) as why
        }
        False -> Nil
      }
    },
  )
  // The goals that have units to spare, and the spare's reason: a group that misses one of
  // them can still reach the count. Goal 505 never needs Selene (Creature2 28735), and the
  // challenge goal 843 of the Lair needs 27 Pell without the two bosses (17160, 24474).
  let without = fn(objective, event_id, world_id, left_out) {
    let #(goal, row) = bonus_goal(tables:, event_id:, objective:)
    let assert Ok(world) = dict.get(worlds, world_id)
    let counts = counted_by(tables:, goal:, row:).1
    let counted = #(False, fn(unit: target_group.Unit) {
      counts(unit) && !list.contains(left_out, unit.creature_id.value)
    })
    list.length(units(rows:, tables:, world_id:, world:, counted:))
  }
  assert without(450, 161, 1336, []) > 18
  assert without(505, 166, 1271, [28_735]) == 14
  assert without(557, 145, 382, [17_160, 24_474]) == 34
}

/// The checklist index of each started unit of the creatures.
fn checklist_indexes(
  world world: spawn.WorldSpawns,
  creatures creatures: List(Creature2Id),
) -> List(Int) {
  list.append(
    list.map(dict.values(world.by_id), fn(one) {
      #(one.creature_id, one.checklist_index)
    }),
    list.map(dict.values(world.objects), fn(one) {
      #(one.creature_id, one.checklist_index)
    }),
  )
  |> list.filter_map(fn(one) {
    case list.contains(creatures, one.0) {
      True -> Ok(one.1)
      False -> Error(Nil)
    }
  })
}

/// The goal beside the steps of the event, with its row.
fn bonus_goal(
  tables tables: store.Tables,
  event_id event_id: Int,
  objective objective: Int,
) -> #(dungeon_event.Goal, public_event_objective.PublicEventObjective) {
  let why = "goal " <> int.to_string(objective)
  let assert Ok(record) =
    dungeon_event.of_event(tables:, event_id: PublicEventId(event_id))
    as why
  let assert Ok(goal) =
    list.find(record.bonus, fn(beside) {
      beside.goal.objective.value == objective
    })
    as { why <> " stands beside the steps" }
  let assert Ok(row) =
    public_event_objective.get(tables:, id: goal.goal.objective)
    as why
  #(goal.goal, row)
}

/// Whether the goal is one of uses, and which units count for it: the creatures its record
/// names, or those its row's TargetGroup holds.
fn counted_by(
  tables tables: store.Tables,
  goal goal: dungeon_event.Goal,
  row row: public_event_objective.PublicEventObjective,
) -> #(Bool, fn(target_group.Unit) -> Bool) {
  let group =
    target_group.load(group: row.object_id, rows: target_group.rows_of(tables:))
  let listed = fn(unit) { target_group.holds(group, unit) }
  case goal {
    Named(creatures:, ..) -> #(False, fn(unit: target_group.Unit) {
      list.any(creatures, fn(one) { one.creature == unit.creature_id })
    })
    Counted(..) -> #(False, listed)
    Used(..) -> #(True, listed)
    UsedOf(..) | Arrived(..) | Walked(..) | Unhit(..) ->
      panic as { "goal " <> int.to_string(row.id) <> " is of deaths or uses" }
  }
}

/// The started units of the world that count: for a goal of uses every creature and object
/// of the load, each with a checklist index of its own, else the creatures both player
/// factions can attack.
fn units(
  rows rows: List(spawn.Row),
  tables tables: store.Tables,
  world_id world_id: Int,
  world world: spawn.WorldSpawns,
  counted counted: #(Bool, fn(target_group.Unit) -> Bool),
) -> List(target_group.Unit) {
  let #(used, counts) = counted
  let started =
    list.filter(rows, fn(row) {
      case dict.get(world.by_id, row.id), used {
        Ok(one), False ->
          one.combat.attackable.exile && one.combat.attackable.dominion
        Ok(_), True -> True
        Error(Nil), True -> dict.has_key(world.objects, row.id)
        Error(Nil), False -> False
      }
    })
  content_support.units_of_world(rows: started, tables:, world_id:)
  |> list.filter(counts)
}

/// The limits are the server's choice, worked out from the goals that run: Bronze is the
/// steps' goals and every optional goal that is no challenge, Silver adds the time bonus and
/// Gold the challenges, the rows of category 3. A goal pays its row's `medalPointValue`
/// (`0x140690e80`).
pub fn the_medal_limits_follow_the_goals_that_run_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let tables =
    content_support.with_stored_dungeons(
      database:,
      tables: character_tables.shared(),
    )
  let row = fn(objective) {
    let assert Ok(row) = public_event_objective.get(tables:, id: objective)
    row
  }
  let points = fn(goals: List(dungeon_event.Goal)) {
    list.map(goals, fn(goal) { row(goal.objective).medal_point_value })
    |> int.sum
  }
  list.each(
    [
      #(161, dungeon_event.Medals(bronze: 3500, silver: 6000, gold: 6800)),
      #(145, dungeon_event.Medals(bronze: 3125, silver: 5625, gold: 6425)),
      #(166, dungeon_event.Medals(bronze: 6800, silver: 9000, gold: 9600)),
      #(148, dungeon_event.Medals(bronze: 4000, silver: 6500, gold: 7100)),
    ],
    fn(wanted) {
      let #(event_id, medals) = wanted
      let why = "PublicEvent " <> int.to_string(event_id)
      let assert Ok(record) =
        dungeon_event.of_event(tables:, event_id: PublicEventId(event_id))
        as why
      let #(challenges, optional) =
        list.map(record.bonus, fn(beside) { beside.goal })
        |> list.partition(fn(goal) {
          row(goal.objective).public_event_objective_category_enum == 3
        })
      let assert Some(timer) = record.timer as why
      let bronze = points(list.flatten(record.steps)) + points(optional)
      let silver = bronze + row(timer.objective).medal_point_value
      let given =
        dungeon_event.Medals(
          bronze:,
          silver:,
          gold: silver + points(challenges),
        )
      assert #(why, given) == #(why, medals)
      assert #(why, record.medals) == #(why, Some(medals))
    },
  )
}

/// The spell the attack casts and those of every follow-up it starts.
fn casts_of(attack: creature_combat.Attack) -> List(Int) {
  [
    attack.spell4_id.value,
    ..list.flat_map(creature_combat.gos_of(cast: attack.cast), fn(go) {
      list.flat_map(go.starts, fn(child) { casts_of(child.attack) })
    })
  ]
}

/// The kits are the stored rows of `content.boss_ability`. Thunderfoot's holds no 36437
/// itself: 36283 and 36341 start it.
pub fn each_watched_spell_is_cast_by_its_boss_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let tables =
    content_support.with_stored_dungeons(
      database:,
      tables: character_tables.shared(),
    )
  let watched =
    list.flat_map([161, 145, 166, 148], fn(event_id) {
      let assert Ok(record) =
        dungeon_event.of_event(tables:, event_id: PublicEventId(event_id))
      list.filter_map(record.bonus, fn(beside) {
        case beside.goal {
          dungeon_event.Unhit(objective:, spells:, ..) ->
            Ok(#(objective.value, list.map(spells, fn(spell) { spell.value })))
          _ -> Error(Nil)
        }
      })
    })
  assert watched
    == [
      #(976, [39_342]),
      #(2382, [39_596]),
      #(2385, [43_316]),
      #(942, [36_437]),
    ]
  let kits = content_support.boss_ability_rows(database:)
  // Drokk, Stormtalon, Ondu and Thunderfoot.
  [#(976, 32_536), #(2382, 17_163), #(2385, 28_721), #(942, 24_475)]
  |> list.each(fn(boss) {
    let #(goal, creature_id) = boss
    let spawn =
      spawn_support.boss_started(
        tables: character_tables.content_tables(),
        rows: list.filter(kits, fn(row) { row.creature_id == creature_id }),
      )
    let cast =
      list.flat_map(spawn.combat.specials, fn(special) {
        casts_of(special.attack)
      })
    let assert Ok(spells) = list.key_find(watched, goal)
    assert list.all(spells, list.contains(cast, _))
      as { "goal " <> int.to_string(goal) <> ": its boss casts its spell" }
  })
}

/// The stored units of each creature of the optional goals' new units: how many there are in
/// the dungeon, one place of them and what that place is taken from. The eight treasures and
/// missile panels of Skullcano stand at the client's WorldLocation2 rows that its
/// QuestDirection rows 2436 and 2437 name, and both player factions can destroy the 21 lava
/// nodes.
pub fn each_new_unit_stands_where_its_source_says_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let rows = content_support.stored_spawns(database:)
  // The World, the creature, its stored units, one place's x and z and that row's source.
  list.each(
    [
      #(1336, 32_621, 27, "463", "820", "retail_record"),
      #(1336, 33_334, 21, "48", "745", "retail_record"),
      #(1336, 33_155, 12, "540", "789", "retail_record"),
      #(1336, 33_302, 6, "213", "709", "retail_record"),
      #(382, 17_191, 5, "-230", "130", "retail_record"),
      #(382, 24_307, 31, "-130", "183", "retail_record"),
      #(382, 24_314, 1, "-95", "158", "retail_record"),
      #(382, 34_697, 8, "161", "316", "retail_record"),
      #(382, 36_758, 8, "158", "183", "retail_record"),
      #(382, 36_796, 11, "176", "230", "retail_record"),
      #(382, 36_862, 7, "36", "130", "retail_record"),
      #(1271, 43_171, 3, "4315", "-2533", "retail_record"),
      #(1271, 43_173, 8, "4853.98", "-3264.65", "bezgelor_guess"),
      #(1271, 29_254, 1, "4877.32", "-3318.37", "client"),
      #(1271, 29_303, 6, "4037", "-3706", "retail_record"),
      #(1271, 29_222, 2, "4197", "-3443", "retail_record"),
      #(1271, 29_266, 2, "4208", "-3452", "retail_record"),
      #(1271, 28_774, 1, "4278.82", "-2668.5", "bezgelor_guess"),
      #(1271, 29_198, 1, "3614.76", "-3067.82", "client"),
      #(1263, 24_675, 5, "-1105.26", "-425.68", "client"),
      #(1263, 24_679, 12, "310.65", "-403.65", "retail_record"),
      #(1263, 24_680, 21, "-334", "-472", "retail_record"),
      #(1263, 25_230, 3, "-1244.41", "-459.49", "client"),
    ],
    fn(wanted) {
      let #(world_id, creature_id, stored, x, z, source) = wanted
      let why = "Creature2 " <> int.to_string(creature_id)
      let where =
        " from content.spawn where world_id = "
        <> int.to_string(world_id)
        <> " and creature_id = "
        <> int.to_string(creature_id)
      assert #(
          why,
          content_support.count(database:, sql: "select count(*)" <> where),
        )
        == #(why, stored)
      let at =
        where <> " and x = '" <> x <> "'::real and z = '" <> z <> "'::real"
      assert #(why, content_support.psql(database:, sql: "select source" <> at))
        == #(why, source)
    },
  )
  let tables = character_tables.shared()
  // The World, the creature and the client's WorldLocation2 row it stands at.
  list.each(
    [
      #(1271, 29_254, 23_256),
      #(1271, 29_198, 23_254),
      #(1263, 24_675, 50_956),
      #(1263, 24_675, 50_957),
      #(1263, 24_675, 50_958),
      #(1263, 24_675, 50_959),
      #(1263, 24_675, 50_960),
      #(1263, 25_230, 50_953),
      #(1263, 25_230, 50_954),
      #(1263, 25_230, 50_955),
    ],
    fn(wanted) {
      let #(world_id, creature_id, location) = wanted
      let why = "WorldLocation2 " <> int.to_string(location)
      let assert Ok(row) =
        world_location2.get(tables:, id: WorldLocation2Id(location))
        as why
      let there =
        list.filter(rows, fn(spawn) {
          spawn.world_id == world_id
          && spawn.creature_id == creature_id
          && float.loosely_equals(spawn.x, row.position0, tolerating: 0.01)
          && float.loosely_equals(spawn.z, row.position2, tolerating: 0.01)
        })
      assert #(why, list.length(there)) == #(why, 1)
    },
  )
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "the content loads"
  let nodes =
    dict.values(content_spawn.world(key:, world_id: 1263).by_id)
    |> list.filter(fn(one) { one.creature_id == Creature2Id(24_680) })
  assert list.length(nodes) == 21
  list.each(nodes, fn(node) {
    assert node.combat.attackable.exile && node.combat.attackable.dominion
    assert !node.combat.fights as "a lava node never strikes"
  })
}

/// Fragment Zero (World 3180): the load starts the creature of every goal and the Skeech,
/// each boss and ambusher attackable by both factions and no unit a player uses or talks
/// with by either, the eight ambushers stand by the ambush, and its event runs in a map of
/// what the load starts.
fn fragment_zero_has_what_its_goals_need(key: store.Key) -> Nil {
  let world = content_spawn.world(key:, world_id: 3180)
  let creatures = dict.values(world.by_id)
  let objects = dict.values(world.objects)
  let started =
    set.from_list(list.append(
      list.map(creatures, fn(one) { one.creature_id.value }),
      list.map(objects, fn(one) { one.creature_id.value }),
    ))
  let fought = [67_999, 68_000, 67_526, 67_527, 67_528, 69_088, 67_522]
  let used = [67_966, 67_931, 67_961, 68_886, 68_860, 68_854]
  list.each(list.flatten([fought, used, [67_991]]), fn(creature) {
    assert set.contains(started, creature) as int.to_string(creature)
  })
  list.each(creatures, fn(one) {
    let id = one.creature_id.value
    let attackable = one.combat.attackable
    case list.contains(fought, id), list.contains(used, id) {
      True, _ -> {
        assert attackable.exile && attackable.dominion as int.to_string(id)
      }
      False, True -> {
        assert !attackable.exile && !attackable.dominion as int.to_string(id)
      }
      False, False -> Nil
    }
  })
  let ambushers =
    list.filter(creatures, fn(one) {
      list.contains([67_999, 68_000], one.creature_id.value)
    })
  assert list.length(ambushers) == 8
  list.each(ambushers, fn(one) {
    let east = start_place.x(one.place) -. 9894.7
    let south = start_place.z(one.place) +. 6032.5
    assert east *. east +. south *. south <. 100.0 as string.inspect(one.id)
  })

  let state =
    map_support.in_map_with_objects(
      map: MapId(world_id: 3180, instance: 7),
      spawns: creatures,
      objects:,
    )
  let #(state, _) = spawns.feed(state:, at_ms: 5000, event: OwnEvent(Started))
  let #(state, _) =
    spawns.join_hiding_at(
      state:,
      at_ms: 6000,
      connection: 1,
      place: place_support.in_fragment_zero(x: 9856.2, z: -5838.1),
      alive: True,
      hidden: set.new(),
    )
  let #(state, readied) = spawns.ready(state:, at_ms: 6000, connection: 1)
  assert list.any(public_event_support.noticed_to(readied, state, 1), fn(news) {
    case news {
      Joined(snapshot:) -> snapshot.event_id == PublicEventId(680)
      _ -> False
    }
  })
    as "event 680 runs in a map of the load"
}

/// The stored rows and the load of Fragment Zero (World 3180).
fn fragment_zero_loaded() -> #(List(spawn.Row), spawn.WorldSpawns) {
  let database = database_support.new_database(on: database_support.shared())
  let rows =
    content_support.stored_spawns(database:)
    |> list.filter(fn(row) { row.world_id == 3180 })
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "the content loads"
  #(rows, content_spawn.world(key:, world_id: 3180))
}

/// Fragment Zero stores as many units as each of its bonus goals counts, and the load starts
/// them: 200 of the Skeech of TargetGroup 12254 (goal 4586), 10 cargo crates (4431), 30 eggs
/// (4632), 3 control panels (4635) and the 2 recordings (4448). Each panel has a checklist
/// index of its own, the bit goal 4635's count gets for it.
pub fn fragment_zero_stores_enough_units_for_its_bonus_goals_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(rows, world) = fragment_zero_loaded()
  let started =
    list.append(
      list.map(dict.values(world.by_id), fn(one) { one.creature_id.value }),
      list.map(dict.values(world.objects), fn(one) { one.creature_id.value }),
    )
  list.each(
    [
      #([67_516, 67_518, 67_519, 67_520], 200),
      #([67_965], 10),
      #([68_811, 68_812], 30),
      #([68_856], 3),
      #([67_967], 1),
      #([67_968], 1),
    ],
    fn(wanted) {
      let #(creatures, count) = wanted
      let why =
        "the units of Creature2 "
        <> string.join(list.map(creatures, int.to_string), " or ")
      assert list.count(rows, fn(row) {
          list.contains(creatures, row.creature_id)
        })
        >= count
        as why
      assert list.count(started, list.contains(creatures, _)) >= count as why
    },
  )
  let indexes = checklist_indexes(world:, creatures: [Creature2Id(68_856)])
  assert list.length(indexes) == 3
  assert list.length(list.unique(indexes)) == 3
    as "each panel has a checklist index of its own"
}

/// A player can hit a Xenobite egg, and it takes no part in combat: it never strikes and
/// never follows.
pub fn an_egg_never_strikes_and_never_follows_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(_, world) = fragment_zero_loaded()
  let eggs =
    dict.values(world.by_id)
    |> list.filter(fn(one) {
      list.contains([68_811, 68_812], one.creature_id.value)
    })
  assert list.length(eggs) >= 30
  list.each(eggs, fn(egg) {
    let why = "an egg of Creature2 " <> int.to_string(egg.creature_id.value)
    assert egg.combat.attackable.exile && egg.combat.attackable.dominion as why
    assert !egg.combat.fights as why
  })
}

/// Infestation (World 1232): each goal finished by a use has as many stored units of its
/// TargetGroup as it needs, each goal finished by arriving has a place to arrive at, and the
/// control panel that opens its last door is a creature no player can attack.
fn infestation_has_what_its_goals_need(
  rows: List(spawn.Row),
  key: store.Key,
) -> Nil {
  let assert Ok(record) =
    dungeon_event.of_event(
      tables: client_tables.shared(),
      event_id: PublicEventId(95),
    )
    as "Infestation has a record"
  let creatures =
    list.filter(rows, fn(row) { row.world_id == 1232 })
    |> list.map(fn(row) { row.creature_id })
  let objectives = fn(id) {
    let assert Ok(row) =
      public_event_objective.get(tables: client_tables.shared(), id:)
    row
  }
  list.each(dungeon_event.goals(record), fn(goal) {
    case goal {
      Used(objective) -> {
        let row = objectives(objective)
        let assert Ok(group) =
          target_group_rows.get(
            tables: client_tables.shared(),
            id: TargetGroupId(row.object_id),
          )
          as "a use goal names a TargetGroup"
        assert list.count(creatures, fn(one) { one == group.data0 })
          >= row.count
          as int.to_string(row.id)
      }
      Arrived(objective, place, _) -> {
        let row = objectives(objective)
        let location = case place {
          Some(location) -> location.value
          None -> row.world_location2_id
        }
        let assert Ok(anchor) =
          world_location2.get(
            tables: client_tables.shared(),
            id: WorldLocation2Id(location),
          )
          as "an arrival goal has a place"
        assert anchor.world_id == 1232 as int.to_string(row.id)
      }
      Counted(..) | Named(..) | UsedOf(..) | Walked(..) | Unhit(..) -> Nil
    }
  })
  let assert [panel] =
    dict.values(content_spawn.world(key:, world_id: 1232).by_id)
    |> list.filter(fn(one) { one.creature_id == Creature2Id(22_662) })
    as "the panel has one spawn"
  assert !panel.combat.attackable.exile && !panel.combat.attackable.dominion
}
