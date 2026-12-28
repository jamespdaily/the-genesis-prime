//// What the server holds of a dungeon's event beside the client's rows
//// (`genesis_prime/data/world/dungeon_event`), checked against those rows and the stored
//// spawns. Expected values come from these places.
//// - The PublicEventObjective rows of event 161 (Kel Voreth), 24 of them: 445, 444, 446 and
////   449 are the steps, 3202 the timer bonus, 1695 has a count of -1 and 18 are not run.
////   PublicEvent 401 is another event.
//// - Those of event 145 (Stormtalon's Lair): 312, 313 and 314 are the steps, 3201 the
////   timer bonus, 1692 has a count of -1 and 22 are not run.
//// - Those of event 166 (the Sanctuary of the Swordmaiden): 479, then 480, 483 and 486,
////   then 492 are the steps, 3204 the timer bonus, 1700 has a count of -1 and 42 are not
////   run.
//// - Those of event 148 (Skullcano): 322, 323 and 324 are the steps, 3203 the timer bonus,
////   1989 has a count of -1 and 28 are not run.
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
  type Creature2Id, Creature2Id, Faction2Id, PublicEventId,
  PublicEventObjectiveId, TargetGroupId, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/public_event
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/table/target_group as target_group_rows
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/dungeon_event.{
  type DungeonEvent, type Goal, AfterGoals, AfterUse, Arrived, AtEnd, AtPause,
  Counted, Named, Pause, PropDoor, Spline, Straight, Used, UsedOf, Walked,
}
import genesis_prime/data/world/public_event as event_rows
import genesis_prime/data/world/start_place
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event as event_rule
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/step/step.{OwnEvent, Started}
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/public_event/news.{Joined}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/set
import gleam/string
import map/map_support
import simplifile
import support/character_tables
import support/client_tables
import support/content_support
import support/database_support
import support/fixture_tables
import support/map_spawn_support as spawns
import support/place_support
import support/planted_table
import support/public_event_support
import tools/coverage/gaps
import tools/owned_test
import unitest

fn goal_objective(goal: Goal) -> Int {
  goal.objective.value
}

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
    let named = [
      record.timer.objective.value,
      ..list.append(
        list.map(dungeon_event.goals(record), goal_objective),
        list.map(record.unrun, fn(objective) { objective.value }),
      )
    ]
    list.each(named, fn(id) {
      assert list.contains(rows, id) as int.to_string(id)
    })
    list.each(dungeon_event.goals(record), fn(goal) {
      case goal {
        Counted(..) | Used(..) | Arrived(..) | Walked(..) -> Nil
        Named(creatures:, ..) | UsedOf(creatures:, ..) ->
          are_creatures(tables, creatures)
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
        Counted(..) | Named(..) | UsedOf(..) | Used(..) | Arrived(..) ->
          Error(Nil)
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

pub fn every_row_of_a_run_dungeon_event_is_a_step_a_bonus_a_named_gap_or_never_completes_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  use <- unitest.guard(client_tables.present())
  let measured = list.map(gaps.registry(), fn(entry) { entry.missing })
  // Each run event, and the rows of it that are not run.
  list.each(
    [
      #(161, [
        447, 448, 450, 451, 453, 456, 457, 459, 461, 845, 846, 847, 869, 975,
        976, 977, 5178, 5344,
      ]),
      #(95, [231, 1006, 4698, 4699]),
      #(680, [4684, 4686, 4693]),
      #(145, [
        464, 539, 540, 554, 555, 556, 557, 558, 559, 561, 562, 828, 842, 843,
        844, 2380, 2381, 2382, 2487, 4867, 5177, 5343,
      ]),
      #(166, [
        481, 482, 493, 494, 495, 496, 497, 499, 500, 501, 502, 503, 504, 505,
        613, 614, 615, 627, 628, 629, 630, 639, 641, 655, 661, 662, 1366, 1468,
        1469, 1470, 1503, 1504, 1506, 2211, 2212, 2383, 2384, 2385, 2386, 2387,
        5180, 5346,
      ]),
      #(148, [
        321, 328, 329, 333, 334, 335, 336, 337, 338, 339, 340, 362, 364, 365,
        372, 376, 440, 820, 838, 839, 840, 841, 941, 942, 943, 944, 5179, 5345,
      ]),
    ],
    fn(expected) {
      let #(event_id, not_run) = expected
      let why = "PublicEvent " <> int.to_string(event_id)
      let assert Ok(record) =
        dungeon_event.of_event(
          tables: client_tables.shared(),
          event_id: PublicEventId(event_id),
        )
        as why
      let steps = list.map(dungeon_event.goals(record), goal_objective)
      let unrun = list.map(record.unrun, fn(objective) { objective.value })
      list.each(rows_of(record), fn(row) {
        let classes =
          list.count(
            [
              list.contains(steps, row.id),
              record.timer.objective == PublicEventObjectiveId(row.id),
              list.contains(unrun, row.id),
              row.count == -1,
            ],
            fn(in) { in },
          )
        assert classes == 1 as int.to_string(row.id)
      })
      assert list.sort(unrun, int.compare) == not_run as why
      // The measure lists how many goals are not run, and each gap of the record.
      let count =
        int.to_string(list.length(not_run))
        <> " goals of "
        <> record.name
        <> "'s event are not run"
      assert list.any(measured, string.starts_with(_, count)) as count
      assert record.gaps != [] as why
      list.each(record.gaps, fn(missing) {
        assert list.contains(measured, missing) as missing
      })
    },
  )
}

/// The fixture's rows as edited, loaded with the dungeons' and their events' requirements.
fn loaded(
  rows: Result(fixture_tables.Rows, fixture_tables.Refusal),
) -> Result(store.Tables, store.LoadError) {
  held_to(
    rows,
    list.append(dungeon_event.requirements(), dungeon.requirements()),
  )
}

/// The fixture's rows as edited, loaded with `requirements`.
fn held_to(
  rows: Result(fixture_tables.Rows, fixture_tables.Refusal),
  requirements: List(store.Requirement),
) -> Result(store.Tables, store.LoadError) {
  let assert Ok(rows) = rows as "the edited row is the fixture's"
  fixture_tables.edited(
    rows:,
    entries: [
      public_event_objective.entry(),
      creature2.entry(),
      world_location2.entry(),
    ],
    requirements:,
    derivations: [],
  )
}

pub fn a_dungeon_event_row_that_is_missing_or_another_events_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = fixture_tables.rows()
  let table = "PublicEventObjective"
  let removed = fn(id) { fixture_tables.remove(rows:, table:, id:) }
  let gone = fn(id) { fixture_tables.remove(rows:, table: "Creature2", id:) }
  let objective = fn(id) { Some(#(table, id)) }
  let creature = fn(id) { Some(#("Creature2", id)) }
  let moved =
    fixture_tables.change(rows:, table:, id: 444, with: [
      #("publicEventId", planted_table.Integer(401)),
    ])
  list.each(
    [
      #("the committed rows load", Ok(rows), None),
      #("a step's row is missing", removed(445), objective(445)),
      #("the timer bonus's row is missing", removed(3202), objective(3202)),
      #("a row that is not run is missing", removed(447), objective(447)),
      #("a step's row is another event's", moved, objective(444)),
      #("a goal's creature is missing", gone(17_163), creature(17_163)),
      #("a door's creature is missing", gone(29_894), creature(29_894)),
      #("an entrance's creature is missing", gone(23_700), creature(23_700)),
      #("a pad's creature is missing", gone(42_801), creature(42_801)),
      #("a bystander is missing", gone(67_991), creature(67_991)),
    ],
    fn(row) {
      let #(reason, edited, refused) = row
      case refused {
        None -> {
          let assert Ok(_) = loaded(edited) as reason
          Nil
        }
        Some(missing) -> {
          let assert Error(store.RowMissing(to_table:, id: named, ..)) =
            loaded(edited)
            as reason
          assert #(to_table, named) == missing as reason
        }
      }
    },
  )
  // The events' requirements name the goal's row too, so the dungeons' are held alone.
  assert held_to(removed(323), dungeon.requirements())
    == Error(store.RowMissing(
      from_table: "dungeons",
      column: "PublicEventObjective id",
      to_table: "PublicEventObjective",
      id: 323,
    ))
    as "the goal the lift waits for is missing"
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
  let tables = character_tables.shared()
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

  // Every model the scan found is sorted, and the scan covers every built dungeon.
  let scanned = scanned()
  assert list.map(scanned, fn(prop) { prop.0 })
    |> list.unique
    |> list.sort(int.compare)
    == list.sort(dungeon.worlds(tables), int.compare)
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

/// The entity types of a stored creature, of a static object a player uses and of one a
/// player collects.
const creature_entity = 0

const static_entity = 10

const collectible_entity = 8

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
  let tables = character_tables.shared()
  let built = [382, 1232, 1263, 1271, 1336, 3180]
  list.each(built, fn(world_id) {
    let units =
      list.filter(rows, fn(row) {
        row.world_id == world_id
        && list.contains(
          [creature_entity, static_entity, collectible_entity],
          row.entity_type,
        )
      })
      |> list.map(fn(row) {
        let assert Ok(creature) =
          creature2.get(tables:, id: Creature2Id(row.creature_id))
          as int.to_string(row.creature_id)
        target_group.Unit(
          creature_id: Creature2Id(row.creature_id),
          faction_id: Faction2Id(row.faction_id),
          unit_race_id: creature2.unit_race_id(creature),
          set_id: 0,
        )
      })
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
  assert list.sort(dungeon.worlds(tables), int.compare) == built
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "the content loads"
  infestation_has_what_its_goals_need(rows, key)
  fragment_zero_has_what_its_goals_need(key)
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
  let indexes =
    dict.values(world.objects)
    |> list.filter(fn(one) { one.creature_id == Creature2Id(68_856) })
    |> list.map(fn(one) { one.checklist_index })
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
      Counted(..) | Named(..) | UsedOf(..) | Walked(..) -> Nil
    }
  })
  let assert [panel] =
    dict.values(content_spawn.world(key:, world_id: 1232).by_id)
    |> list.filter(fn(one) { one.creature_id == Creature2Id(22_662) })
    as "the panel has one spawn"
  assert !panel.combat.attackable.exile && !panel.combat.attackable.dominion
}
