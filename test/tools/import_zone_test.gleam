//// `tools/import_zone`: bezgelor's two files of a zone read into stands, and the rule
//// that says which of them a place file holds, with which creature, floor and source.
//// The fixture in `test/fixture/import_zone` is a few rows of the two files at bezgelor
//// 35b068943 with their prose removed. Creature2 values are the client's rows; a floor
//// is `scripts/data/dungeon_scan.py floors 1421`; a Reaction and a Level are those of
//// Jabbithole's `npcs.jsonl`. A stored stand and a row's place in Worlds 1061 and 22
//// are those of the world database's `spawn.tsv` and of bezgelor at 3211739ae; a zone
//// and an area are the client's WorldZone and WorldLocation2 rows.

import genesis_prime/shared/unit/faction_level
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import simplifile
import support/content_support
import support/database_support
import support/fixture_tables
import tools/import_place/facts.{type Facts, Creature, Facts, Location, Sighting}
import tools/import_place/grade
import tools/import_place/place_file.{type Point, Point, Stand}
import tools/import_zone
import tools/import_zone/stand_rule.{
  type Changed, type Known, type Reason, type Ruled, type Stored, type Zone,
  AnyLevel, BothStand, Circle, CircleKeeps, Known, MadeUnit, Mark, MissionNames,
  NoCreatureRow, NoneFits, PersonBeside, PersonStandsElsewhere,
  PlacedInAnotherWorld, QuestNames, SameName, SeveralFit, StandsAlready, Step,
  StepKeepsCircles, Stored, Swapped, UnderFloors, Zone,
}
import tools/import_zone/zone_file.{type Row, Captured, Designed, Row}
import tools/import_zone/zone_quests.{Asked, Kill}
import tools/owned_test
import unitest

// ---------------------------------------------------------------------------
// Reading the two files

fn fixture(name: String) -> String {
  let assert Ok(text) =
    simplifile.read("test/fixture/import_zone/" <> name <> ".json")
    as name
  text
}

fn changed_text(name: String, from: String, to: String) -> String {
  let text = fixture(name)
  let assert Ok(#(before, after)) = string.split_once(text, from) as from
  before <> to <> after
}

pub fn a_zone_file_is_read_whole_or_refused_by_name_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(captured) =
    zone_file.captured(
      file: "sightings",
      text: fixture("sightings"),
      world_id: 1421,
    )
    as "the sightings file reads"
  assert list.map(captured, fn(row) {
      #(row.origin, row.stand.id, row.stand.creature_id, row.stand.mark)
    })
    == [
      #(Captured, "captured:1", Some(50_803), place_file.Derived),
      #(Captured, "captured:2", Some(38_249), place_file.Derived),
      #(Captured, "captured:3", Some(33_916), place_file.Derived),
    ]
  let assert Ok(designed) =
    zone_file.designed(
      file: "designed",
      text: fixture("designed"),
      world_id: 1421,
    )
    as "the worked-out file reads"
  let assert [row] = designed as "the rows of the world alone"
  assert #(row.origin, row.stand.id, row.stand.creature_id, row.stand.mark)
    == #(Designed, "designed:1", Some(27_957), place_file.Reference)
  assert row.stand.at == Point(3568.64, -737.9, -5403.85)
  // A row's own area; area 0, as every captured row of the world has, is none.
  assert row.area_id == Some(1430)
  assert list.map(captured, fn(row) { row.area_id }) == [None, None, None]
  // Radians in the file, degrees in a stand.
  assert row.stand.yaw <. -89.99 && row.stand.yaw >. -90.01
  // An unknown key, at any level, refuses the file and names the key.
  [
    #("sightings", "\"skipped\": []", "\"skipped\": [], \"new_root\": 1"),
    #(
      "sightings",
      "\"zone_name\": \"Farside\"",
      "\"zone_name\": \"Farside\", \"new_zone\": 1",
    ),
    #(
      "sightings",
      "\"patrol_path_id\": null}",
      "\"patrol_path_id\": null, \"new_spawn\": 1}",
    ),
    #("designed", "\"unplaced\": []", "\"unplaced\": [], \"new_root\": 1"),
    #(
      "designed",
      "\"role\": \"giver\"",
      "\"role\": \"giver\", \"new_spawn\": 1",
    ),
  ]
  |> list.each(fn(case_) {
    let #(name, from, to) = case_
    let text = changed_text(name, from, to)
    let read = case name {
      "sightings" -> zone_file.captured(file: name, text:, world_id: 1421)
      _ -> zone_file.designed(file: name, text:, world_id: 1421)
    }
    let assert Error(refusal) = read as to
    let assert Ok(#(_, key)) = string.split_once(to, "\"new_")
    let assert Ok(#(key, _)) = string.split_once(key, "\"")
    assert refusal.file == name as to
    assert string.contains(refusal.why, "new_" <> key) as refusal.why
  })
}

// ---------------------------------------------------------------------------
// The scene the rule tests share

/// A Creature2 row of `CreationTypeEnum` 0: its name, faction, level range and
/// `prerequisiteIdVisibility`.
fn known(
  id: Int,
  name: String,
  faction: Int,
  min: Int,
  max: Int,
  hidden_by: Int,
) -> #(Int, Known) {
  #(
    id,
    Known(
      creature: Creature(
        id:,
        name:,
        display_info_id: 1,
        outfit_info_id: 0,
        faction_id: faction,
        entity_type: 0,
        activates: False,
      ),
      min_level: min,
      max_level: max,
      hidden_by:,
      non_player: True,
    ),
  )
}

/// A row of another creation type: an object (10 for each one here).
fn object(entry: #(Int, Known)) -> #(Int, Known) {
  #(entry.0, Known(..entry.1, non_player: False))
}

/// Client rows of the creatures the rows below stand.
fn creatures() -> List(#(Int, Known)) {
  [
    known(33_916, "Tether Anchor", 988, 1, 99, 0),
    known(50_803, "Kezrek Warbringer", 978, 34, 34, 0),
    known(27_957, "Kezrek Warbringer", 170, 50, 50, 10_528),
    known(38_249, "Jungle Drifter", 316, 29, 32, 0),
    object(known(29_487, "Repellent Emitter", 219, 1, 1, 0)),
    object(known(26_293, "Broken Banner", 170, 1, 1, 0)),
    object(known(26_306, "Broken Banner", 171, 1, 1, 0)),
    object(known(26_311, "Broken Banner", 170, 1, 1, 0)),
    object(known(67_615, "Broken Banner", 219, 1, 1, 0)),
    known(16_790, "Dust Devil", 168, 1, 1, 0),
    known(32_859, "Dust Devil", 219, 45, 50, 0),
    known(35_343, "Dust Devil", 219, 1, 1, 0),
    known(27_368, "Specialist Smallgrove", 171, 33, 33, 0),
    known(37_916, "The Caretaker", 171, 30, 30, 0),
    known(37_917, "The Caretaker", 170, 30, 30, 0),
    object(known(39_465, "FIRSTSTRIKE: Desert Egg Crackin'", 171, 1, 1, 19)),
    object(known(39_466, "FIRSTSTRIKE: Desert Egg Crackin'", 170, 1, 1, 18)),
    object(known(27_979, "SHIPMENT: 018J", 219, 1, 1, 0)),
    known(28_943, "one of TargetGroup 3340", 219, 30, 32, 0),
    known(27_569, "one of TargetGroup 3097", 219, 30, 32, 0),
    object(known(44_567, "Power Drill", 219, 45, 45, 0)),
    object(known(38_508, "Tanglevine Cage Door", 219, 1, 1, 0)),
    object(known(38_221, "Destroyed Scanbot", 170, 1, 1, 0)),
    object(known(43_925, "Destroyed Scanbot", 219, 1, 1, 0)),
    object(known(16_341, "Beneficial Invis Unit for fields", 219, 1, 1, 0)),
    object(known(27_935, "Expedition Supplies", 219, 33, 33, 0)),
    object(known(28_905, "ASSASSINATION: Silo Exterminator", 219, 1, 1, 19)),
    object(known(28_906, "ASSASSINATION: Silo Exterminator", 170, 1, 1, 18)),
    known(14_515, "Rusty", 171, 12, 12, 0),
    known(38_532, "Rusty", 171, 50, 50, 0),
    known(27_369, "Corporal Harlock", 171, 33, 33, 0),
    known(26_081, "Kevo", 170, 6, 6, 0),
    known(38_215, "Kevo", 170, 50, 50, 0),
    object(known(37_589, "Busted Protostar Securalock 3000", 219, 1, 1, 0)),
    object(known(63_555, "Webbed Singer", 219, 50, 50, 32_901)),
    object(known(69_694, "Webbed Singer", 219, 50, 50, 32_901)),
    known(52_044, "Victor Lazarin", 171, 50, 50, 0),
    known(53_201, "Victor Lazarin", 171, 50, 50, 0),
    known(28_453, "Vigilant Scribe Pomponius", 170, 35, 35, 0),
    known(68_209, "Drusera", 219, 50, 50, 0),
    object(known(42_552, "Defiled Console", 219, 1, 1, 23_620)),
    known(47_888, "Scuttling Horror", 549, 45, 45, 0),
    object(known(39_370, "Broken Cryopod", 219, 1, 1, 0)),
    object(known(43_123, "Dead Infectious Trooper", 219, 46, 46, 28_084)),
  ]
}

/// A zone of World 1421 with a floor at height 0 everywhere, no page and no quest.
/// Who can attack whom is the client's Faction2Relationship (`faction_level`).
fn zone() -> Zone {
  let levels = faction_level.build(tables: fixture_tables.shared())
  let by_name =
    list.fold(creatures(), dict.new(), fn(found, entry) {
      let #(id, known) = entry
      dict.upsert(found, grade.key(known.creature.name), fn(before) {
        list.append(option.unwrap(before, []), [id])
      })
    })
  Zone(
    facts: Facts(
      creatures: dict.new(),
      locations: dict.new(),
      world_id: 1421,
      objectives: [],
      finder_maps: dict.new(),
      floors: fn(_, _) { [0.0] },
      prop_at: fn(_, _) { None },
      stands_at: fn(_) { [] },
      sightings: fn(_) { [] },
      cannot_attack: fn(_) { [] },
      spell_refusals: fn(_) { [] },
    ),
    creatures: dict.from_list(creatures()),
    namesakes: by_name,
    marks: fn(_) { [] },
    levels: fn(_) { None },
    attackable: fn(player, unit) {
      faction_level.attackable_by(levels:, player:, unit:)
    },
    steps: [],
    people: dict.new(),
    path_named: set.new(),
    unstood: dict.new(),
    stored: [],
    in_zone: fn(_) { True },
    used: set.new(),
  )
}

/// A stand the database holds in the scene's world.
fn stored(creature: Int, x: Float, z: Float) -> Stored {
  Stored(
    creature_id: creature,
    world_id: 1421,
    area_id: 1430,
    at: Point(x, 0.0, z),
  )
}

fn with_facts(zone: Zone, edit: fn(Facts) -> Facts) -> Zone {
  Zone(..zone, facts: edit(zone.facts))
}

fn row(origin: zone_file.Origin, id: String, creature: Int, at: Point) -> Row {
  Row(
    origin:,
    area_id: None,
    stand: Stand(
      id:,
      creature_id: Some(creature),
      name: "",
      at:,
      yaw: 0.0,
      mark: place_file.Derived,
      phase: 0,
      keep_height: False,
      prop: 0,
      open: False,
      faction_ids: [],
    ),
  )
}

fn seen_row(id: String, creature: Int, x: Float, z: Float) -> Row {
  row(Captured, id, creature, Point(x, 0.0, z))
}

/// The WorldLocation2 rows of the areas the scene's stands lie in.
fn areas(rows: List(#(Int, Point, Int))) -> fn(Facts) -> Facts {
  fn(facts) {
    Facts(
      ..facts,
      locations: list.map(rows, fn(row) {
          let #(id, at, area) = row
          #(id, Location(id:, world_id: 1421, at:, radius: 1.0, area_id: area))
        })
        |> dict.from_list,
    )
  }
}

/// What became of a stand.
type Outcome {
  Stands(creature: Int, y: Float)
  Out(reason: Reason)
}

fn outcomes(ruled: Ruled) -> List(#(String, Outcome)) {
  list.append(
    list.map(ruled.placed, fn(placed) {
      #(placed.stand.id, Stands(placed.creature.id, placed.at.y))
    }),
    list.map(ruled.left_out, fn(left) { #(left.row.stand.id, Out(left.reason)) }),
  )
  |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
}

type Case {
  Case(
    why: String,
    zone: Zone,
    rows: List(Row),
    stands: List(#(String, Outcome)),
    changed: List(Changed),
  )
}

fn check(cases: List(Case)) -> Nil {
  list.each(cases, fn(case_) {
    let ruled = stand_rule.rule(rows: case_.rows, zone: case_.zone)
    assert outcomes(ruled)
      == list.sort(case_.stands, fn(a, b) { string.compare(a.0, b.0) })
      as case_.why
    assert ruled.changed == case_.changed as case_.why
  })
}

pub fn a_stand_takes_the_first_line_of_the_rule_that_fits_test() -> Nil {
  use <- owned_test.run(60_000)
  let base = zone()
  // Reaction of a page, friendly (disposition 2) to the Exile (167) and the Dominion (166).
  let friendly_to_both = [Mark(167, True), Mark(166, True)]
  let marked = fn(name) {
    Zone(..base, marks: fn(key) {
      case key == grade.key(name) {
        True -> friendly_to_both
        False -> []
      }
    })
  }
  let floored = fn(floors) {
    with_facts(base, fn(facts) { Facts(..facts, floors:) })
  }
  let at = fn(id, creature, x, y, z) {
    row(Captured, id, creature, Point(x, y, z))
  }
  let beacons = [
    seen_row("a", 28_905, 4476.0, -7217.0),
    seen_row("b", 28_906, 4476.0, -7217.0),
  ]
  let smallgrove_circle = Point(4004.06, -659.08, -6405.37)
  let smallgrove =
    Zone(
      ..with_facts(base, fn(facts) {
        areas([
          #(1, smallgrove_circle, 1430),
          #(2, Point(1000.0, 0.0, 0.0), 1431),
        ])(facts)
      }),
      people: dict.from_list([#(27_368, [smallgrove_circle])]),
    )
  let kezrek = fn(named) {
    Zone(..base, people: named)
    |> with_facts(areas([#(1, Point(3568.0, 0.0, -5403.0), 1430)]))
  }
  let caretaker =
    Zone(..base, people: dict.from_list([#(37_916, []), #(37_917, [])]))
    |> with_facts(
      areas([
        #(1, Point(4690.0, 0.0, -1942.0), 1430),
        #(2, Point(1484.0, 0.0, -1522.0), 1431),
      ]),
    )
  check([
    Case(
      why: "a creature the client has no row of is left out and named",
      zone: base,
      rows: [seen_row("a", 999_999, 0.0, 0.0)],
      stands: [#("a", Out(NoCreatureRow))],
      changed: [],
    ),
    Case(
      why: "Creature2 33916 has levels 1 to 99",
      zone: base,
      rows: [seen_row("a", 33_916, 0.0, 0.0)],
      stands: [#("a", Out(AnyLevel))],
      changed: [],
    ),
    Case(
      why: "within 2 of a floor the stand goes on it",
      zone: floored(fn(_, _) { [-737.96] }),
      rows: [at("a", 50_803, 3568.0, -737.5, -5403.0)],
      stands: [#("a", Stands(50_803, -737.96))],
      changed: [],
    ),
    Case(
      why: "a Jungle Drifter 12 over the floor keeps its height",
      zone: floored(fn(_, _) { [-917.18] }),
      rows: [at("a", 38_249, 1520.0, -904.5, -1262.0)],
      stands: [#("a", Stands(38_249, -904.5))],
      changed: [],
    ),
    Case(
      why: "a Repellent Emitter under every floor, or with none, is left out",
      zone: floored(fn(x, _) {
        case x {
          3326.0 -> [-699.78]
          _ -> []
        }
      }),
      rows: [
        at("a", 29_487, 3326.0, -702.5, -5626.0),
        at("b", 29_487, 1.0, -702.5, -5626.0),
      ],
      stands: [
        #("a", Out(UnderFloors(Some(-699.78)))),
        #("b", Out(UnderFloors(None))),
      ],
      changed: [],
    ),
    Case(
      why: "the namesake that agrees with the page's friend-or-foe mark stands",
      zone: marked("Broken Banner"),
      rows: [seen_row("a", 26_293, 0.0, 0.0)],
      stands: [#("a", Stands(67_615, 0.0))],
      changed: [Swapped("a", 26_293, 67_615)],
    ),
    Case(
      why: "two namesakes agree, so the pick stays and is reported",
      zone: marked("Dust Devil"),
      rows: [seen_row("a", 16_790, 0.0, 0.0)],
      stands: [#("a", Stands(16_790, 0.0))],
      changed: [SeveralFit(16_790, [32_859, 35_343])],
    ),
    Case(
      why: "a quest person seen in many places of an area stands once, nearest their circle",
      zone: smallgrove,
      rows: [
        seen_row("far", 27_368, 3990.0, -6400.0),
        seen_row("near", 27_368, 4003.0, -6405.0),
        seen_row("farther", 27_368, 3900.0, -6400.0),
        seen_row("another area", 27_368, 1000.0, 1.0),
      ],
      stands: [
        #("another area", Stands(27_368, 0.0)),
        #("far", Out(PersonStandsElsewhere)),
        #("farther", Out(PersonStandsElsewhere)),
        #("near", Stands(27_368, 0.0)),
      ],
      changed: [],
    ),
    // 38221 gives Quest2 8001: the namesake would not offer it.
    Case(
      why: "a creature a quest names keeps its row though a namesake agrees",
      zone: Zone(
        ..base,
        marks: fn(key) {
          case key == grade.key("Destroyed Scanbot") {
            True -> [Mark(167, True), Mark(166, True)]
            False -> []
          }
        },
        people: dict.from_list([#(38_221, [])]),
      ),
      rows: [seen_row("a", 38_221, 0.0, 0.0)],
      stands: [#("a", Stands(38_221, 0.0))],
      changed: [QuestNames(38_221)],
    ),
    // The cage door 38508 gives Quest2 7732: it is an object.
    Case(
      why: "an object that gives a quest keeps every stand",
      zone: Zone(..base, people: dict.from_list([#(38_508, [])])),
      rows: [
        seen_row("a", 38_508, 0.0, 0.0),
        seen_row("b", 38_508, 10.0, 0.0),
      ],
      stands: [#("a", Stands(38_508, 0.0)), #("b", Stands(38_508, 0.0))],
      changed: [],
    ),
    Case(
      why: "two rows of a name at one place, both seen: the one a quest names",
      zone: kezrek(dict.from_list([#(27_957, [])])),
      rows: [
        seen_row("a", 50_803, 3568.0, -5403.0),
        row(Designed, "b", 27_957, Point(3568.64, 0.0, -5403.85)),
      ],
      stands: [
        #("a", Out(SameName(27_957))),
        #("b", Stands(27_957, 0.0)),
      ],
      changed: [],
    ),
    Case(
      why: "a quest names both: the one of the second file, worked out for that place",
      zone: caretaker,
      rows: [
        seen_row("a", 37_916, 4690.0, -1942.0),
        seen_row("b", 37_916, 1484.0, -1522.0),
        row(Designed, "c", 37_917, Point(4690.586, 0.0, -1943.35)),
      ],
      stands: [
        #("a", Out(SameName(37_917))),
        #("b", Stands(37_916, 0.0)),
        #("c", Stands(37_917, 0.0)),
      ],
      changed: [],
    ),
    Case(
      why: "a quest names both and the first stands nowhere else: both stand and are reported",
      zone: caretaker,
      rows: [
        seen_row("a", 37_916, 4690.0, -1942.0),
        row(Designed, "c", 37_917, Point(4690.586, 0.0, -1943.35)),
      ],
      stands: [#("a", Stands(37_916, 0.0)), #("c", Stands(37_917, 0.0))],
      changed: [BothStand(37_916, 37_917)],
    ),
    Case(
      why: "two rows each hidden from the other's side both stand",
      zone: base,
      rows: [
        seen_row("a", 39_465, 3971.0, -1628.0),
        row(Designed, "b", 39_466, Point(3971.0, 0.0, -1628.0)),
      ],
      stands: [#("a", Stands(39_465, 0.0)), #("b", Stands(39_466, 0.0))],
      changed: [],
    ),
    // 28905 and 28906 are the two beacons of PathMission 1573, on one spot.
    Case(
      why: "a creature a path mission names keeps its row though a namesake agrees",
      zone: Zone(
        ..marked("ASSASSINATION: Silo Exterminator"),
        path_named: set.from_list([28_905, 28_906]),
      ),
      rows: beacons,
      stands: [#("a", Stands(28_905, 0.0)), #("b", Stands(28_906, 0.0))],
      changed: [MissionNames(28_906)],
    ),
    Case(
      why: "a row a visibility prerequisite hides is not swapped for one hidden from others",
      zone: marked("ASSASSINATION: Silo Exterminator"),
      rows: beacons,
      stands: [#("a", Stands(28_905, 0.0)), #("b", Stands(28_906, 0.0))],
      changed: [NoneFits(28_906)],
    ),
    Case(
      why: "two creatures of a name 3.2 apart are one, two objects 3.2 apart are two",
      zone: base,
      rows: [
        seen_row("a", 14_515, 1791.0, -1216.0),
        seen_row("b", 14_515, 1900.0, -1216.0),
        row(Designed, "c", 38_532, Point(1794.153, 0.0, -1216.709)),
        seen_row("d", 26_293, 0.0, 0.0),
        row(Designed, "e", 26_306, Point(3.2, 0.0, 0.0)),
      ],
      stands: [
        #("a", Out(SameName(38_532))),
        #("b", Stands(14_515, 0.0)),
        #("c", Stands(38_532, 0.0)),
        #("d", Stands(26_293, 0.0)),
        #("e", Stands(26_306, 0.0)),
      ],
      changed: [],
    ),
    // Corporal Harlock's three places in one camp on an area border, and one far off.
    Case(
      why: "a person's stand within 150 of a kept one is left out, in another area too",
      zone: Zone(
        ..with_facts(
          base,
          areas([
            #(1, Point(4009.0, 0.0, -6404.0), 1430),
            #(2, Point(4072.0, 0.0, -6408.0), 1431),
            #(3, Point(4085.0, 0.0, -6368.0), 1432),
            #(4, Point(4400.0, 0.0, -6404.0), 1433),
          ]),
        ),
        people: dict.from_list([#(27_369, [])]),
      ),
      rows: [
        seen_row("a", 27_369, 4009.0, -6404.0),
        seen_row("b", 27_369, 4072.0, -6408.0),
        seen_row("c", 27_369, 4085.0, -6368.0),
        seen_row("d", 27_369, 4400.0, -6404.0),
      ],
      stands: [
        #("a", Stands(27_369, 0.0)),
        #("b", Out(PersonStandsElsewhere)),
        #("c", Out(PersonStandsElsewhere)),
        #("d", Stands(27_369, 0.0)),
      ],
      changed: [],
    ),
    // Expedition Supplies 27935 is of CreationTypeEnum 10 and gives Quest2 6155.
    Case(
      why: "an object that gives a quest does not walk: each of its places stands",
      zone: Zone(..base, people: dict.from_list([#(27_935, [])])),
      rows: [
        seen_row("a", 27_935, 4609.0, -6708.0),
        seen_row("b", 27_935, 4620.0, -6708.0),
        seen_row("c", 27_935, 5200.0, -6708.0),
      ],
      stands: [
        #("a", Stands(27_935, 0.0)),
        #("b", Stands(27_935, 0.0)),
        #("c", Stands(27_935, 0.0)),
      ],
      changed: [],
    ),
    // 26081 gives Quest2 5864, of Levian Bay; 38215 gives Quest2 7994 of this world.
    Case(
      why: "a giver of another world's quest gives way to one of this world's",
      zone: Zone(
        ..base,
        people: dict.from_list([
          #(26_081, []),
          #(38_215, [Point(1757.0, 0.0, -1849.0)]),
        ]),
      ),
      rows: [
        seen_row("a", 26_081, 1754.0, -1849.0),
        row(Designed, "b", 38_215, Point(1757.182, 0.0, -1849.379)),
      ],
      stands: [#("a", Out(SameName(38_215))), #("b", Stands(38_215, 0.0))],
      changed: [],
    ),
    Case(
      why: "a unit an ability or a drop makes is left out",
      zone: Zone(..base, unstood: import_zone.unstood()),
      rows: [seen_row("a", 16_341, 3877.0, -6445.0)],
      stands: [#("a", Out(MadeUnit))],
      changed: [],
    ),
    // QuestDirection 489 places all six Defiled Consoles at WorldLocation2 34637 to
    // 34642, in World 1982.
    Case(
      why: "a unit that its direction places in another world is left out",
      zone: Zone(..base, unstood: import_zone.unstood()),
      rows: [seen_row("a", 42_552, 168.3, -4811.9)],
      stands: [#("a", Out(PlacedInAnotherWorld))],
      changed: [],
    ),
    Case(
      why: "a stored stand of its name within 3 that the same player sees: left out",
      zone: Zone(..base, stored: [stored(37_589, 1681.7, 2895.8)]),
      rows: [seen_row("a", 37_589, 1684.5, 2895.7)],
      stands: [#("a", Out(StandsAlready(37_589)))],
      changed: [],
    ),
    // The beacon pair of PathMission 1573: prerequisiteIdVisibility 19 and 18.
    Case(
      why: "a stored stand hidden from the other's side: both stand",
      zone: Zone(..base, stored: [stored(39_466, 3971.0, -1628.0)]),
      rows: [seen_row("a", 39_465, 3971.0, -1628.0)],
      stands: [#("a", Stands(39_465, 0.0))],
      changed: [],
    ),
    // QuestObjective 18469 (Quest2 9618) names 63555, 18506 (9621) names 69694.
    Case(
      why: "a step names the row and not the stored one: both stand, printed",
      zone: Zone(..base, stored: [stored(69_694, 4331.5, -4267.6)], steps: [
        Step(
          18_469,
          [63_555],
          [Circle(Point(4331.5, 0.0, -4267.6), 5.0)],
          count: None,
        ),
        Step(
          18_506,
          [69_694],
          [Circle(Point(4331.5, 0.0, -4267.6), 5.0)],
          count: None,
        ),
      ]),
      rows: [seen_row("a", 63_555, 4331.5, -4267.6)],
      stands: [#("a", Stands(63_555, 0.0))],
      changed: [BothStand(63_555, 69_694)],
    ),
    Case(
      why: "a person whose creature stands in the zone, beside a unit of its name: left out",
      zone: persons(base, []),
      rows: [
        seen_row("a", 52_044, 1873.9, -4876.5),
        seen_row("b", 53_201, 1869.8, -4876.8),
        seen_row("c", 28_453, 1221.8, -2121.4),
        seen_row("d", 68_209, 4127.8, -4407.3),
      ],
      stands: [
        #("a", Out(PersonBeside(53_201))),
        #("b", Stands(53_201, 0.0)),
        #("c", Out(PersonBeside(28_453))),
        #("d", Out(PersonBeside(68_209))),
      ],
      changed: [],
    ),
    // A kill's TargetGroup member is hunted, so each of its places is one more of it.
    Case(
      why: "the same for a creature that a step kills: it stands",
      zone: persons(base, [
        Asked(
          quest_id: 1,
          objective_id: 1,
          ask: Kill,
          creatures: [28_453],
          markers: [],
        ),
      ]),
      rows: [seen_row("c", 28_453, 1221.8, -2121.4)],
      stands: [#("c", Stands(28_453, 0.0))],
      changed: [],
    ),
  ])
  // A row's area was settled before the rule, so the stand is written with it and not
  // with the nearest location's.
  let row = Row(..seen_row("a", 47_888, 1630.9, 164.8), area_id: Some(2696))
  let ruled =
    stand_rule.rule(
      rows: [row],
      zone: with_facts(base, areas([#(1, Point(1630.9, 0.0, 164.8), 4192)])),
    )
  assert list.map(ruled.placed, fn(placed) { placed.area_id }) == [2696]
}

/// The stored stands of 52044 (379 from its new row), 28453 and 68209 (7.2 and 134),
/// their creatures people of a quest, with what else the quests ask.
fn persons(base: Zone, asked: List(zone_quests.Asked)) -> Zone {
  let people = [52_044, 53_201, 28_453, 68_209]
  Zone(
    ..base,
    stored: [
      stored(52_044, 1495.6, -4891.7),
      stored(28_453, 1215.9, -2117.3),
      stored(68_209, 3997.2, -4376.4),
    ],
    people: dict.from_list(list.map(people, fn(creature) { #(creature, []) })),
    used: stand_rule.used(asked:, people:),
  )
}

pub fn a_step_keeps_its_circle_units_when_the_stands_cannot_do_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let base = zone()
  let circle = fn(x, z, radius) { Circle(Point(x, 0.0, z), radius) }
  // QuestObjective 9907's circle (WorldLocation2 21568) and SHIPMENT: 018J.
  let shipment =
    Step(9907, [27_979], [circle(3465.35, -5792.74, 7.71)], count: None)
  // Objective 9561's kill group (TargetGroup 3341) at its circle of radius 490.
  let group =
    Step(
      9561,
      [28_943, 27_569],
      [circle(3787.06, -5833.95, 490.0)],
      count: None,
    )
  // Objective 9890's checklist of 6 Power Drills (WorldLocation2 22253, radius 120).
  let drills =
    Step(9890, [44_567], [circle(2994.52, -6063.89, 120.0)], count: Some(6))
  let five =
    list.map([1, 2, 3, 4, 5], fn(n) {
      seen_row(
        "d" <> int.to_string(n),
        44_567,
        2994.0 +. int.to_float(n * 5),
        -6064.0,
      )
    })
  let left = fn(rows: List(Row), objective) {
    list.map(rows, fn(row: Row) { #(row.stand.id, Out(CircleKeeps(objective))) })
  }
  let stood = fn(rows: List(Row)) {
    list.map(rows, fn(row: Row) {
      let assert Some(id) = row.stand.creature_id
      #(row.stand.id, Stands(id, 0.0))
    })
  }
  let outside = [seen_row("a", 27_979, 3465.35 +. 155.7, -5792.74)]
  let near_and_far = [
    seen_row("near", 28_943, 3787.0, -5833.0),
    seen_row("far", 27_569, 3787.0 +. 700.0, -5833.0),
  ]
  let six = list.append(five, [seen_row("d6", 44_567, 2990.0, -6064.0)])
  check([
    Case(
      why: "every stand 148 outside the circle: the circle's units stay",
      zone: Zone(..base, steps: [shipment]),
      rows: outside,
      stands: left(outside, 9907),
      changed: [StepKeepsCircles(9907, [27_979])],
    ),
    Case(
      why: "one creature of the group near and another far: all stand",
      zone: Zone(..base, steps: [group]),
      rows: near_and_far,
      stands: stood(near_and_far),
      changed: [],
    ),
    Case(
      why: "a checklist one stand short: the circle's units stay",
      zone: Zone(..base, steps: [drills]),
      rows: five,
      stands: left(five, 9890),
      changed: [StepKeepsCircles(9890, [44_567])],
    ),
    Case(
      why: "a checklist with as many stands as its count: all stand",
      zone: Zone(..base, steps: [drills]),
      rows: six,
      stands: stood(six),
      changed: [],
    ),
    Case(
      why: "a creature another step counts on keeps its stands",
      zone: Zone(..base, steps: [
        shipment,
        Step(
          1,
          [27_979],
          [circle(3465.35 +. 155.7, -5792.74, 5.0)],
          count: None,
        ),
      ]),
      rows: outside,
      stands: stood(outside),
      changed: [StepKeepsCircles(9907, [])],
    ),
  ])
}

pub fn a_goal_done_by_a_tool_names_no_creature_of_its_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let asked = zone_quests.asked(tables:, kills: set.new(), clicks: set.new())
  assert list.filter(asked, fn(ask) {
      ask.objective_id == 13_544 || ask.objective_id == 14_488
    })
    == []
    as "no creature links 13544 or 14488: those of its pane are enemies, and no quest's people"
  assert list.any(asked, fn(ask) { ask.objective_id == 13_987 })
    as "the checklist 13987 names the creatures of its group"
}

pub fn a_step_with_stored_units_is_filled_up_to_its_count_test() -> Nil {
  use <- owned_test.run(60_000)
  let base = zone()
  let new_rows = fn(creature, count) {
    int.range(from: 0, to: count, with: [], run: fn(rows, n) {
      let id = "n" <> int.to_string(n)
      [seen_row(id, creature, 100.0 +. int.to_float(n * 10), 0.0), ..rows]
    })
  }
  let there = fn(creature, count) {
    int.range(from: 0, to: count, with: [], run: fn(stands, n) {
      [stored(creature, 1000.0 +. int.to_float(n * 10), 0.0), ..stands]
    })
  }
  let stood = fn(rows: List(Row), creature) {
    list.map(rows, fn(row: Row) { #(row.stand.id, Stands(creature, 0.0)) })
  }
  check([
    // QuestObjective 14435 (Quest2 7671) counts 5 Broken Cryopods.
    Case(
      why: "4 of 5 stored: the fifth stands",
      zone: Zone(..base, stored: there(39_370, 4), steps: [
        Step(14_435, [39_370], [], count: Some(5)),
      ]),
      rows: new_rows(39_370, 1),
      stands: stood(new_rows(39_370, 1), 39_370),
      changed: [],
    ),
    // QuestObjective 15356 (Quest2 8132) counts 12 troopers, TargetGroup 5712.
    Case(
      why: "9 of 12 stored: the three stand",
      zone: Zone(..base, stored: there(43_123, 9), steps: [
        Step(
          15_356,
          [43_123],
          [Circle(Point(100.0, 0.0, 0.0), 5.0)],
          count: Some(12),
        ),
      ]),
      rows: new_rows(43_123, 3),
      stands: stood(new_rows(43_123, 3), 43_123),
      changed: [],
    ),
  ])
}

// ---------------------------------------------------------------------------
// The zone of a row and of a run

/// The client's rows the area of a row is worked out from, in one world.
fn world_locations(world_id: Int) {
  import_zone.locations(fixture_tables.shared(), world_id)
}

pub fn a_rows_area_is_its_own_or_the_nearest_locations_test() -> Nil {
  use <- owned_test.run(60_000)
  let area =
    import_zone.zone_areas(
      tables: fixture_tables.shared(),
      locations: world_locations(1061),
    )
  [
    // The nearest location is WorldLocation2 27333, of area 1869.
    #("its own area", Some(414), Point(2936.63, -898.67, 4174.05), 414),
    // WorldLocation2 31566.
    #("no area", None, Point(2257.5, -925.0, 646.5), 2118),
    // WorldZone 4192 lies under 4189 "Hazardous Area", which covers parts of the
    // zone: WorldLocation2 38606 is the nearest not under it.
    #("an area under 4189", Some(4192), Point(1630.9, -1010.1, 164.8), 2696),
  ]
  |> list.each(fn(case_) {
    let #(why, own, at, expected) = case_
    assert area(own, at) == expected as why
  })
}

pub fn a_world_of_several_zones_needs_the_zone_named_test() -> Nil {
  use <- owned_test.run(60_000)
  let taken = fn(world_id, named) {
    import_zone.zone_taken(
      tables: fixture_tables.shared(),
      locations: world_locations(world_id),
      named:,
    )
  }
  // World 1061 holds Grimvault (WorldZone 2033) and Malgrave (377).
  let assert Error(tops) = taken(1061, None) as "World 1061 needs --zone"
  assert list.contains(tops, 2033) && list.contains(tops, 377)
  assert taken(1061, Some(2033)) == Ok(Some(2033))
  assert taken(1421, None) == Ok(None)
}

// ---------------------------------------------------------------------------
// The stored stands a run compares with

/// A stored stand of World 1061, as the import of the world database (`source`
/// "world_database"), a place file (`place`) or a run of the retail stands import
/// (`run`) leaves it.
fn insert_stand(
  database: String,
  creature: Int,
  area: Int,
  source: String,
  place: String,
  run: Bool,
) -> Nil {
  let #(source_row, run_id, page) = case source, run {
    "world_database", _ -> #(int.to_string(creature), "null", "null, null")
    _, True -> #(
      "null",
      "(select max(id) from content.retail_giver_import)",
      "'http://www.jabbithole.com:80/npcs/drusera', '20181115201716'",
    )
    _, False -> #("null", "null", "null, null")
  }
  content_support.change(
    database:,
    sql: "insert into content.spawn (source, source_row, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, import_id, page_url, captured, place) values ('"
      <> source
      <> "', "
      <> source_row
      <> ", 0, "
      <> int.to_string(creature)
      <> ", 1061, "
      <> int.to_string(area)
      <> ", 1.0, 2.0, 3.0, 0.0, 0.0, 0.0, 1, 0, 219, 219, 0, 0, "
      <> run_id
      <> ", "
      <> page
      <> ", '"
      <> place
      <> "')",
  )
}

/// The creatures among these of the stands read.
fn read_of(stands: List(Stored), creatures: List(Int)) -> List(Int) {
  list.map(stands, fn(stand) { stand.creature_id })
  |> list.filter(list.contains(creatures, _))
}

pub fn a_zone_is_compared_with_the_world_databases_stands_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "insert into content.retail_giver_import (input_sha256, rows_added, rows_retired, rows_kept) values (repeat('0', 64), 1, 0, 0)",
  )
  insert_stand(database, 39_370, 2118, "world_database", "", False)
  // Drusera 41756, the giver a retail import stands.
  insert_stand(database, 41_756, 2118, "retail_record", "", True)
  insert_stand(database, 39_361, 2118, "retail_record", "grimvault", False)
  insert_stand(database, 37_589, 427, "bezgelor", "malgrave", False)
  let db = content_support.connect(database:)
  let compared = fn(area) {
    import_zone.compared(db:, place: "grimvault", holds: fn(stand) {
      stand.area_id == area
    })
  }
  let assert Ok(stands) = compared(2118)
    as "the zone holds a world database stand"
  assert read_of(stands, [39_370, 41_756, 39_361, 37_589]) == [39_370, 37_589]
  // Area 427 holds a place's stand alone.
  assert compared(427) == Error(import_zone.NoWorldDatabaseStand)
}

pub fn the_tool_does_not_compare_a_zone_with_its_own_place_test() -> Nil {
  use <- owned_test.run(60_000)
  // The place file goes in by the migration script.
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  insert_stand(database, 39_370, 2118, "world_database", "", False)
  let db = content_support.connect(database:)
  let read = fn() {
    import_zone.compared(db:, place: "malgrave", holds: fn(_) { True })
  }
  let before = read()
  let assert Ok(_) =
    database_support.migrate(with: shared.settings, database:, arguments: [
      "--place", "malgrave",
    ])
    as "Malgrave's place file applies"
  assert content_support.ids(
      database:,
      sql: "select count(*) from content.spawn where place = 'malgrave'",
    )
    != [0]
    as "the file holds stands"
  assert read() == before
  let assert Ok([_, ..]) = before as "the world database's stand is read"
  Nil
}

pub fn a_stands_source_is_the_best_that_names_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let sighting =
    Sighting(
      x: 100.0,
      z: 0.0,
      page_url: "http://www.jabbithole.com:80/npcs/jungle-drifter-28",
      captured: "20181115201716",
    )
  let zone =
    with_facts(zone(), fn(facts) {
      areas([#(21_016, Point(200.0, 0.0, 0.0), 1430)])(
        Facts(..facts, sightings: fn(key) {
          case key == "jungle drifter" {
            True -> [sighting]
            False -> []
          }
        }),
      )
    })
  let guess = fn(id, x) {
    let row = seen_row(id, 38_249, x, 0.0)
    Row(..row, stand: Stand(..row.stand, mark: place_file.Guess))
  }
  let ruled =
    stand_rule.rule(
      rows: [
        seen_row("record", 38_249, 101.5, 0.0),
        seen_row("record 3 off", 38_249, 103.0, 0.0),
        seen_row("client", 38_249, 200.0, 0.0),
        guess("guess", 300.0),
        guess("guess seen", 99.0),
      ],
      zone:,
    )
  let sources =
    list.map(ruled.placed, fn(placed) {
      #(placed.stand.id, placed.source, placed.facing_guess)
    })
  assert sources
    == [
      #("record", grade.RetailRecord(sighting), True),
      #("record 3 off", grade.Bezgelor, False),
      #("client", grade.Client, False),
      #("guess", grade.BezgelorGuess, False),
      #("guess seen", grade.RetailRecord(sighting), True),
    ]
}

pub fn a_level_is_the_middle_of_the_pages_range_inside_the_creatures_own_test() -> Nil {
  use <- owned_test.run(60_000)
  // Jungle Drifter's Creature2 levels are 29 to 32.
  let leveled = fn(range) {
    let zone = Zone(..zone(), levels: fn(_) { range })
    stand_rule.rule(rows: [seen_row("a", 38_249, 0.0, 0.0)], zone:).levels
  }
  [
    #("the middle, rounded up at a half", Some(#(29, 32)), [#(38_249, 31)]),
    #("a middle that is whole", Some(#(30, 30)), [#(38_249, 30)]),
    #("under the creature's range", Some(#(20, 22)), [#(38_249, 29)]),
    #("over the creature's range", Some(#(34, 40)), [#(38_249, 32)]),
    #("no page gives a level", None, []),
  ]
  |> list.each(fn(case_) {
    let #(why, range, levels) = case_
    assert leveled(range) == levels as why
  })
}

pub fn the_report_accounts_for_every_row_of_the_files_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(captured) =
    zone_file.captured(
      file: "sightings",
      text: fixture("sightings"),
      world_id: 1421,
    )
  let assert Ok(designed) =
    zone_file.designed(
      file: "designed",
      text: fixture("designed"),
      world_id: 1421,
    )
  let rows = list.append(captured, designed)
  let ruled =
    stand_rule.rule(
      rows:,
      zone: with_facts(zone(), fn(facts) {
        Facts(..facts, floors: fn(_, _) { [-917.18] })
      }),
    )
  assert list.length(ruled.placed) + list.length(ruled.left_out)
    == list.length(rows)
  let lines = stand_rule.report(ruled:)
  let assert [first, ..rest] = lines as "the report has lines"
  assert first
    == "rows "
    <> int.to_string(list.length(rows))
    <> ": taken "
    <> int.to_string(list.length(ruled.placed))
    <> ", left out "
    <> int.to_string(list.length(ruled.left_out))
  // The lines by source add up to the taken, the lines by reason to the left out.
  let counted = fn(start: String) {
    list.filter_map(rest, fn(line) {
      use #(_, count) <- result.try(case string.starts_with(line, start) {
        True -> string.split_once(line, ": ")
        False -> Error(Nil)
      })
      int.parse(count)
    })
    |> int.sum
  }
  assert counted("source ") == list.length(ruled.placed)
  assert counted("left out ") == list.length(ruled.left_out)
  assert ruled.left_out != []
  // Every row has a line of its own, taken or left out.
  let ids =
    list.append(
      list.map(ruled.placed, fn(placed) { placed.stand.id }),
      list.map(ruled.left_out, fn(left) { left.row.stand.id }),
    )
  assert list.filter(ids, fn(id) {
      !list.any(rest, string.starts_with(_, "row " <> id <> ": "))
    })
    == []
}
