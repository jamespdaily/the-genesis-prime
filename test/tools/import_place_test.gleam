//// `tools/import_place`: one bezgelor place file read, graded by the client, and
//// written as a migration with a report. The fixture in `test/fixture/import_place`
//// is a few rows of the files of Stormtalon's Lair (World 382, PublicEvent 145) and
//// Outpost M-13 (World 1319, PublicEvent 108) with their prose removed. Creature2,
//// WorldLocation2, PublicEventObjective and TargetGroup values are the client's
//// rows; a sighting's position is made up to show the rule.

import genesis_prime/data/world/dungeon_rows.{DoorGoalRow, DoorRow, WindowRow}
import genesis_prime/shared/creature/boss_ability
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import gleam/string
import qcheck
import simplifile
import tools/import_place/facts.{
  type Facts, Creature, Facts, Location, Objective, Sighting,
}
import tools/import_place/goals
import tools/import_place/grade
import tools/import_place/kit
import tools/import_place/migration_text
import tools/import_place/place_file.{
  type Encounter, type Event, type Place, type Stand, Ability, Active, Door,
  Encounter, Entrance, Event, Guess, Place, Point, Stand, Succeeded,
}
import tools/import_place/plan.{type Plan}
import tools/import_place/report
import tools/import_place/scan
import tools/jabbithole_location
import tools/owned_test

// ---------------------------------------------------------------------------
// Test 1

fn fixture(name: String) -> String {
  let assert Ok(text) =
    simplifile.read("test/fixture/import_place/" <> name <> ".json")
  text
}

fn read_place(name: String) -> Place {
  let assert Ok(place) = place_file.place(file: name, text: fixture(name))
  place
}

fn read_event(id: Int) -> Event {
  let assert Ok(Some(event)) =
    place_file.event(file: "events", text: fixture("events"), event_ids: [id])
  event
}

fn stand_of(place: Place, id: String) -> Stand {
  let assert Ok(stand) = list.find(place.stands, fn(stand) { stand.id == id })
  stand
}

fn missing_keys(missing: List(place_file.Missing)) -> List(String) {
  list.map(missing, fn(one) { one.key })
}

fn changed(name: String, from: String, to: String) -> String {
  let text = fixture(name)
  let assert Ok(#(before, after)) = string.split_once(text, from)
  before <> to <> after
}

pub fn a_place_file_is_read_whole_or_refused_by_name_test() -> Nil {
  use <- owned_test.run(5000)
  let storm = read_place("stormtalons-lair")
  assert storm.world_id == 382
  assert storm.event_ids == [145]
  assert storm.finder_map_ids == [10, 15, 123]
  assert storm.timer_bonus_minutes == Some(40)
  // A creature given for Normal and Veteran gives the Normal one.
  assert stand_of(storm, "stl-invoker").creature_id == Some(17_160)
  assert stand_of(storm, "stl-invoker").yaw == 202.8
  assert stand_of(storm, "stl-invoker").mark == Guess
  assert stand_of(storm, "stl-stormtalon").phase == 1
  assert list.map(storm.doors, fn(door) {
      #(door.creature_id, door.opens_on, door.prop)
    })
    == [
      #(35_180, Some(312), 23_557_895_667_907),
      #(40_735, None, 23_678_154_752_195),
    ]
  let assert [blade_wind, stormtalon] = storm.encounters
  assert blade_wind.autos == [38_818]
  assert stormtalon.objective_id == Some(314)
  assert list.contains(missing_keys(storm.missing), "level")

  let outpost = read_place("outpost-m-13")
  assert stand_of(outpost, "p0-5").prop == 1_057_013
  assert stand_of(outpost, "p0-5").open
  // `auto_attack` may be true, which names no spell, as the Hive Queen's is.
  let assert [rorgh, queen] = outpost.encounters
  assert rorgh.autos == [32_867, 32_868]
  assert queen.autos == []
  // Spells given for Normal and Veteran give the Normal ones (Iruki of
  // Protogames Academy).
  let assert Ok(both) =
    place_file.place(
      file: "outpost-m-13",
      text: changed(
        "outpost-m-13",
        "\"auto_attack\": true,",
        "\"auto_attack\": {\"normal\": [76263], \"veteran\": [82273]},",
      ),
    )
  let assert [_, hive_queen] = both.encounters
  assert hive_queen.autos == [76_263]
  // `false` names a creature that never swings, which no row can say.
  let assert Ok(still) =
    place_file.place(
      file: "outpost-m-13",
      text: changed(
        "outpost-m-13",
        "\"auto_attack\": true,",
        "\"auto_attack\": false,",
      ),
    )
  let swing = "encounters.script.encounter.auto_attack false"
  assert list.contains(still.missing, place_file.Missing(swing, "hive_queen"))
  assert !list.contains(missing_keys(outpost.missing), swing)

  let storm_event = read_event(145)
  assert storm_event.sequence == [[539], [312], [313], [540], [314]]
  assert dict.get(storm_event.credit, 464) == Ok(place_file.Use([17_191]))
  assert storm_event.thresholds == Some(place_file.Thresholds(1500, 6000, 7600))
  let outpost_event = read_event(108)
  assert list.key_find(outpost_event.phases, 1) == Ok(Active(253))
  assert list.key_find(outpost_event.phases, 2) == Ok(Succeeded(262))
  assert dict.get(outpost_event.counts, 4697) == Ok(8)
  assert outpost_event.early_kills == [256]
  assert dict.get(outpost_event.centers, 5134)
    == Ok(Point(-382.42, -500.52, 136.91))

  // A creature given for Veteran alone is no creature of this import.
  let assert Ok(veteran) =
    place_file.place(
      file: "stormtalons-lair",
      text: changed("stormtalons-lair", "\"normal\": 17160,", ""),
    )
  assert stand_of(veteran, "stl-invoker").creature_id == None
  // A key no one knows is listed, at the top and in a spawn.
  let assert Ok(surprised) =
    place_file.place(
      file: "stormtalons-lair",
      text: changed(
        "stormtalons-lair",
        "\"world_id\": 382,",
        "\"world_id\": 382, \"surprise\": 1,",
      ),
    )
  assert list.contains(missing_keys(surprised.missing), "surprise")
  let assert Ok(packed) =
    place_file.place(
      file: "stormtalons-lair",
      text: changed(
        "stormtalons-lair",
        "\"id\": \"stl-invoker\",",
        "\"id\": \"stl-invoker\", \"pack\": \"a\",",
      ),
    )
  assert list.contains(missing_keys(packed.missing), "spawns.pack")
  // A value of the wrong type is refused with its field.
  let refused = fn(from, to) {
    let assert Error(refusal) =
      place_file.place(
        file: "stormtalons-lair",
        text: changed("stormtalons-lair", from, to),
      )
    #(refusal.file, refusal.field)
  }
  assert refused("\"world_id\": 382,", "\"world_id\": \"382\",")
    == #("stormtalons-lair", "world_id")
  assert refused("\"yaw\": 202.8,", "\"yaw\": \"north\",")
    == #("stormtalons-lair", "spawns.0.yaw")
  // So is a key no one knows where the reader has no line to give it.
  assert refused("\"radius\": 2.5,", "\"radius\": 2.5, \"height\": 3,")
    == #("stormtalons-lair", "entrances.1.triggers.0")
}

// ---------------------------------------------------------------------------
// The facts the other tests start from

fn creature(id: Int, name: String) -> #(Int, facts.Creature) {
  #(
    id,
    Creature(
      id:,
      name:,
      display_info_id: 100 + id % 100,
      outfit_info_id: 0,
      faction_id: 219,
      entity_type: 0,
      activates: False,
    ),
  )
}

fn activating(entry: #(Int, facts.Creature)) -> #(Int, facts.Creature) {
  #(entry.0, Creature(..entry.1, activates: True))
}

fn location(
  id: Int,
  world_id: Int,
  x: Float,
  z: Float,
) -> #(Int, facts.Location) {
  #(
    id,
    Location(id:, world_id:, at: Point(x, 0.0, z), radius: 0.0, area_id: id + 1),
  )
}

fn objective(
  id: Int,
  type_number: Int,
  count: Int,
  group: List(Int),
) -> facts.Objective {
  Objective(
    id:,
    type_number:,
    count:,
    failure_time_ms: 0,
    medal_points: 0,
    group:,
    location_id: 0,
  )
}

/// PublicEvent 108's rows: id, type, count and the creatures of the TargetGroup
/// its objectId names. 4702 is its type 25 row, 1200000 ms.
fn outpost_objectives() -> List(facts.Objective) {
  [
    objective(252, 12, 1, []),
    objective(253, 8, 12, []),
    objective(254, 8, 1, []),
    objective(256, 5, 30, []),
    objective(257, 5, 1, [23_455, 23_513, 69_078]),
    objective(262, 3, 1, [23_470]),
    objective(656, 22, 10, []),
    objective(1439, 5, 1, []),
    objective(1440, 17, 1, [29_468]),
    objective(1441, 17, 0, [41_201]),
    objective(1442, 6, 0, []),
    objective(4696, 5, 10, []),
    objective(4697, 5, 1, []),
    objective(4700, 8, 1, []),
    objective(4701, 6, 0, []),
    facts.Objective(..objective(4702, 25, 0, []), failure_time_ms: 1_200_000),
    objective(4733, 16, 1, []),
    objective(4734, 16, 1, []),
    objective(5134, 6, 1, []),
  ]
}

fn no_facts() -> Facts {
  Facts(
    creatures: dict.new(),
    locations: dict.new(),
    world_id: 1319,
    objectives: [],
    finder_maps: dict.new(),
    floors: fn(_, _) { [0.0] },
    prop_at: fn(_, _) { Some("art/prop/door.m3") },
    stands_at: fn(_) { [] },
    sightings: fn(_) { [] },
    cannot_attack: fn(_) { [] },
    spell_refusals: fn(_) { [] },
  )
}

fn base_facts() -> Facts {
  Facts(
    ..no_facts(),
    creatures: dict.from_list([
      creature(41_201, "Captain Milo"),
      activating(creature(36_660, "Return to Nexus")),
      activating(creature(36_642, "Transport to Steady Traveler")),
      creature(23_470, "Exit Panel"),
      creature(22_494, "Shiphand Door"),
      creature(29_468, "Foreman Krause"),
      creature(23_453, "Novaburn Corsair"),
      creature(23_454, "Novaburn Plunderer"),
      creature(23_455, "\"Ransacker\" Rorgh"),
    ]),
    locations: dict.from_list([
      location(16_970, 1319, 9782.0, 5269.0),
      location(17_000, 51, 4367.0, -3978.0),
    ]),
    objectives: outpost_objectives(),
    stands_at: fn(id) {
      case id {
        36_642 -> [#(51, Point(4367.0, 0.0, -3978.0))]
        _ -> []
      }
    },
  )
}

fn stand(id: String, creature_id: Int, x: Float, z: Float) -> Stand {
  Stand(
    id:,
    creature_id: Some(creature_id),
    name: id,
    at: Point(x, 0.0, z),
    yaw: 90.0,
    mark: Guess,
    phase: 0,
    keep_height: False,
    prop: 0,
    open: False,
    faction_ids: [],
  )
}

fn entrance(
  kind: place_file.EntranceKind,
  world_id: Int,
  creature_id: Option(Int),
  location_id: Option(Int),
) -> place_file.Entrance {
  Entrance(
    kind:,
    world_id:,
    creature_id:,
    location_id:,
    at: Point(4367.0, 0.0, -3978.0),
    faction_id: None,
    triggers: [],
    mark: place_file.Derived,
  )
}

fn base_place() -> Place {
  Place(
    slug: "outpost-m-13",
    world_id: 1319,
    event_ids: [108],
    finder_map_ids: [],
    timer_bonus_minutes: None,
    entrances: [
      entrance(place_file.Start, 1319, None, Some(16_970)),
      entrance(place_file.OpenWorldPortal, 51, Some(36_642), None),
      entrance(place_file.ExitPortal, 1319, Some(36_660), None),
    ],
    doors: [],
    stands: [stand("milo", 41_201, 9791.0, 5264.0)],
    encounters: [],
    teleports: [],
    missing: [],
  )
}

fn base_event() -> Event {
  Event(
    id: 108,
    mark: place_file.Derived,
    sequence: [[1441], [1442]],
    bonus: [],
    credit: dict.from_list([#(1441, place_file.Use([41_201]))]),
    counts: dict.new(),
    enter: [],
    enter_zones: dict.new(),
    locations: dict.from_list([#(1442, 16_970)]),
    centers: dict.new(),
    radii: dict.new(),
    phases: [],
    early_kills: [],
    thresholds: None,
    missing: [],
  )
}

fn no_options() -> plan.Options {
  plan.Options(leave_out: [], exit: None, entrance: None)
}

fn planned(place: Place, event: Event, facts: Facts) -> Plan {
  let assert Ok(plan) = plan.plan(place:, event:, facts:, options: no_options())
  plan
}

// ---------------------------------------------------------------------------
// Test 2

pub fn a_place_that_cannot_be_written_whole_stops_the_run_test() -> Nil {
  use <- owned_test.run(5000)
  let facts = base_facts()
  let good = planned(base_place(), base_event(), facts)
  assert good.stops == []
  assert migration_text.text(
      plan: good,
      header: ["x"],
      target: migration_text.ToFile("m.sql"),
    )
    != None
  let run = fn(place: Place, event: Event, facts: Facts) {
    plan.plan(place:, event:, facts:, options: no_options())
  }
  let without = fn(kind: place_file.EntranceKind) {
    let place = base_place()
    Place(
      ..place,
      entrances: list.filter(place.entrances, fn(one) { one.kind != kind }),
    )
  }
  // A dry run names a missing exit, entrance or main goal and goes on; a written
  // run writes nothing.
  [
    #("no exit", without(place_file.ExitPortal), base_event(), [plan.NoExit]),
    #("no entrance", without(place_file.OpenWorldPortal), base_event(), [
      plan.NoEntrance,
    ]),
    #(
      "a main goal with no home",
      base_place(),
      Event(..base_event(), sequence: [[1441], [252]]),
      [plan.NoHome(252)],
    ),
  ]
  |> list.each(fn(row) {
    let #(reason, place, event, stops) = row
    let assert Ok(stopped) = run(place, event, facts) as reason
    assert stopped.stops == stops as reason
    assert migration_text.text(
        plan: stopped,
        header: [],
        target: migration_text.ToFile("m.sql"),
      )
      == None
      as reason
  })
  // A person settles each on the command line.
  let settle = fn(place, event, options) {
    let assert Ok(settled) = plan.plan(place:, event:, facts:, options:)
    settled.stops
  }
  assert settle(
      without(place_file.ExitPortal),
      base_event(),
      plan.Options(..no_options(), exit: Some(36_660)),
    )
    == []
  assert settle(
      without(place_file.OpenWorldPortal),
      base_event(),
      plan.Options(..no_options(), entrance: Some(36_642)),
    )
    == []
  assert settle(
      base_place(),
      Event(..base_event(), sequence: [[1441], [252]]),
      plan.Options(..no_options(), leave_out: [252]),
    )
    == []
  // Everything else ends the run.
  let prop_stand = Stand(..stand("panel", 23_470, 0.0, 0.0), prop: 77)
  [
    #(
      "a goal named twice",
      base_place(),
      Event(..base_event(), sequence: [[1441], [1441]]),
      facts,
      plan.Event(goals.GoalTwice(1441)),
    ),
    #(
      "two type 25 rows",
      base_place(),
      base_event(),
      Facts(..facts, objectives: [
        objective(4799, 25, 0, []),
        ..facts.objectives
      ]),
      plan.Event(goals.TimerRows([4702, 4799])),
    ),
    #(
      "a goal of another event",
      base_place(),
      Event(..base_event(), sequence: [[1441], [999]]),
      facts,
      plan.Event(goals.NotOfEvent(999)),
    ),
    #(
      "a claimed prop that is not there",
      Place(..base_place(), stands: [prop_stand]),
      base_event(),
      Facts(..facts, prop_at: fn(_, _) { None }),
      plan.NoProp(77, "panel"),
    ),
    #(
      "no start",
      without(place_file.Start),
      base_event(),
      facts,
      plan.NoRow("a start entrance with its WorldLocation2 row"),
    ),
    #(
      "a creature the client lacks",
      Place(..base_place(), stands: [stand("ghost", 1, 0.0, 0.0)]),
      base_event(),
      facts,
      plan.NoRow("Creature2 1"),
    ),
  ]
  |> list.each(fn(row) {
    let #(reason, place, event, facts, failure) = row
    assert run(place, event, facts) == Error(failure) as reason
  })
}

// ---------------------------------------------------------------------------
// Test 3

/// The facts of the grading table: a floor at 0 everywhere but where named.
fn graded_facts() -> Facts {
  Facts(
    ..no_facts(),
    creatures: dict.from_list([
      creature(23_532, "Captain Milo"),
      creature(23_539, "Space Frizlet"),
      creature(23_540, "Space Frizlet"),
      creature(23_455, "\"Ransacker\" Rorgh"),
      creature(23_453, "Novaburn Corsair"),
      creature(17_191, "Thundercall Cage"),
      creature(17_163, "Stormtalon"),
      creature(36_758, "Thundercall Sentinel"),
    ]),
    locations: dict.from_list([location(1, 1319, -402.0, 117.0)]),
    floors: fn(x, _) {
      case x {
        54.0 -> [-11.58]
        -905.0 -> [-30.0]
        _ -> [0.0]
      }
    },
    sightings: fn(name) {
      case name {
        "\"ransacker\" rorgh" -> [seen(500.0, 0.0), seen(503.0, 0.0)]
        "space frizlet" -> [seen(-136.0, -76.0)]
        // Seen only elsewhere, and the row is no guess.
        "captain milo" -> [seen(900.0, 900.0)]
        // The cages' two places: two ids of one name must not share one.
        "thundercall cage" -> [seen(-700.0, 0.0), seen(-800.0, 0.0)]
        "thundercall sentinel" -> [seen(-900.0, 0.0)]
        _ -> []
      }
    },
  )
}

fn seen(x: Float, z: Float) -> facts.Sighting {
  Sighting(x:, z:, page_url: "http://page", captured: "20150101000000")
}

fn page(variant: String) -> String {
  "{\"variant\": "
  <> variant
  <> ", \"name\": \"Novaburn Corsair\", \"url\": \"u\", \"captured\": \"20150101000000\", \"abilities\": [], \"locations\": [{\"map\": \"Outpost M-13\", \"x\": 1, \"z\": 2}]}"
}

fn graded(stands: List(Stand)) -> grade.Graded {
  let assert Ok(graded) =
    grade.stands(stands:, waiting: dict.from_list([#(3, 4697)]), facts: {
      graded_facts()
    })
  graded
}

pub fn a_spawn_is_graded_by_the_client_then_the_sightings_test() -> Nil {
  use <- owned_test.run(5000)
  let guess = fn(id, creature_id, x, z) { stand(id, creature_id, x, z) }
  let derived = fn(id, creature_id, x, z) {
    Stand(..stand(id, creature_id, x, z), mark: place_file.Derived)
  }
  let result =
    graded([
      Stand(..guess("veteran", 1, 0.0, 0.0), creature_id: None),
      Stand(..guess("camp", 23_453, 0.0, 0.0), phase: 3),
      derived("on-anchor", 23_532, -402.2, 117.0),
      derived("milo", 23_532, 0.0, 0.0),
      Stand(..guess("guess-on-anchor", 23_453, -402.0, 117.0), prop: 0),
      // A guess within 20 units of where its name was seen stays, and so does
      // another of its name far from it (Frizlet p2-41 of Outpost M-13).
      guess("frizlet-seen", 23_540, -130.0, -76.0),
      guess("p2-41", 23_539, -200.0, -76.0),
      guess("rorgh", 23_455, 0.0, 0.0),
      guess("corsair", 23_453, 40.0, 0.0),
      // No floor within 2 units of the file's height (Stormtalon, 8.14 off).
      guess("stl-stormtalon", 17_163, 54.0, 0.0),
      guess("cage-1", 17_191, 0.0, 0.0),
      guess("cage-2", 17_191, 1.0, 0.0),
      Stand(..guess("reference", 23_453, 60.0, 0.0), mark: place_file.Reference),
      // A stand near a sighting that is left out does not stand there, so it
      // holds its name for no other (the ramp Sentinel of Stormtalon's Lair).
      guess("sentinel-seen", 36_758, -905.0, 0.0),
      guess("sentinel-ramp", 36_758, 42.0, 0.0),
    ])
  let source_of = fn(id) {
    let assert Ok(placed) =
      list.find(result.placed, fn(placed) { placed.stand.id == id })
    #(placed.source, placed.at.x, placed.facing_guess)
  }
  [
    #("derived on a WorldLocation2 row", "on-anchor", grade.Client, -402.2),
    #("derived seen only elsewhere stays", "milo", grade.Bezgelor, 0.0),
    #(
      "a guess on a WorldLocation2 row stays a guess",
      "guess-on-anchor",
      grade.BezgelorGuess,
      -402.0,
    ),
    #(
      "a guess whose name stands where seen",
      "p2-41",
      grade.BezgelorGuess,
      -200.0,
    ),
    #("no sighting from a Veteran page", "corsair", grade.BezgelorGuess, 40.0),
    #("a reference", "reference", grade.Bezgelor, 60.0),
  ]
  |> list.each(fn(row) {
    let #(reason, id, source, x) = row
    assert source_of(id) == #(source, x, False) as reason
  })
  // A guess with nothing of its name where it was seen moves there.
  let #(moved, x, facing) = source_of("rorgh")
  assert moved == grade.RetailRecord(seen(500.0, 0.0))
  assert x == 500.0
  assert facing
  assert source_of("sentinel-ramp")
    == #(grade.RetailRecord(seen(-900.0, 0.0)), -900.0, True)
  // Two cages of one name take two places.
  assert source_of("cage-1").1 != source_of("cage-2").1
  assert source_of("cage-1").2
  assert source_of("cage-2").2
  // Two rows of one id each keep their own place.
  assert list.map(
      graded([
        guess("one-id", 23_453, 40.0, 0.0),
        guess("one-id", 23_453, 60.0, 0.0),
      ]).placed,
      fn(placed) { placed.at.x },
    )
    == [40.0, 60.0]
  assert list.map(result.left_out, fn(left) { #(left.stand.id, left.reason) })
    == [
      #("veteran", grade.NoNormalCreature),
      #("camp", grade.WaitsFor(4697)),
      #("stl-stormtalon", grade.NoFloor(Some(-11.58))),
      #("sentinel-seen", grade.NoFloor(Some(-30.0))),
    ]
  // A Veteran page repeats a name and gives no sighting.
  let assert Ok(pages) =
    jabbithole_location.read(page("\"veteran\"") <> "\n" <> page("null"))
  let by_name =
    grade.sightings_by_name(pages:, maps: set.from_list(["Outpost M-13"]))
  assert dict.get(by_name, grade.key("Novaburn Corsair"))
    |> result_length
    == 1
}

fn result_length(found: Result(List(a), b)) -> Int {
  result.map(found, list.length) |> result.unwrap(0)
}

// ---------------------------------------------------------------------------
// Test 4

pub fn a_stand_takes_the_clients_floor_test() -> Nil {
  use <- owned_test.run(5000)
  let creatures =
    dict.from_list([
      creature(29_468, "Foreman Krause"),
      creature(23_470, "Exit Panel"),
      creature(1, "The Bosun"),
      creature(2, "Deckhand"),
    ])
  let facts =
    Facts(
      ..no_facts(),
      creatures:,
      // Floors of World 1319 and 382 the client's files give.
      floors: fn(x, _) {
        case x {
          -240.64 -> [-498.69]
          300.0 -> [-932.59, -906.02]
          _ -> []
        }
      },
      sightings: fn(name) {
        case name {
          "the bosun" -> [seen(300.0, 0.0)]
          _ -> []
        }
      },
    )
  let at = fn(stand: Stand, height) {
    Stand(..stand, at: Point(stand.at.x, height, stand.at.z))
  }
  let assert Ok(result) =
    grade.stands(
      stands: [
        at(stand("krause", 29_468, -240.64, 17.35), -497.86),
        Stand(..at(stand("panel", 23_470, 5.0, 5.0), -40.0), keep_height: True),
        Stand(..at(stand("prop", 23_470, 6.0, 6.0), -41.0), prop: 9),
        at(stand("bosun", 1, 1000.0, 1000.0), -905.0),
        // Of the two floors at the Bosun's place, the one near this stand of the
        // file's, within 20 units of it.
        Stand(
          ..at(stand("deckhand", 2, 300.0, 10.0), -906.0),
          keep_height: True,
        ),
      ],
      waiting: dict.new(),
      facts:,
    )
  let of = fn(id) {
    let assert Ok(placed) =
      list.find(result.placed, fn(placed) { placed.stand.id == id })
    placed
  }
  assert of("krause").at.y == -498.69
  assert of("panel").at.y == -40.0
  assert of("prop").at.y == -41.0
  assert of("bosun").at == Point(300.0, -906.02, 0.0)
  // Degrees become radians of the same sign, and only a moved stand has a guessed
  // facing: it faces 0.
  assert float.loosely_equals(of("krause").rotation, 1.5708, 0.001)
  assert !of("krause").facing_guess
  assert of("bosun").rotation == 0.0
  assert of("bosun").facing_guess
  let assert Ok(turned) =
    grade.stands(
      stands: [
        Stand(
          ..at(stand("start", 29_468, -240.64, 0.0), -498.0),
          yaw: 160.9,
          // WorldLocation2 17697, the start of Stormtalon's Lair, faces 160.9.
        ),
      ],
      waiting: dict.new(),
      facts:,
    )
  let assert [start] = turned.placed
  assert float.loosely_equals(start.rotation, 2.8082, 0.001)

  // The scan answers one line to a place; a short answer refuses the run.
  let places = [#(-240.64, 17.35), #(1.0, 2.0)]
  assert list.map(places, scan.argument) == ["-240.64,17.35", "1.0,2.0"]
  assert scan.floors(
      output: "-240.64,17.35 -498.69:ground\n1.0,2.0 \n",
      asked: places,
    )
    == Ok(dict.from_list([#(#(-240.64, 17.35), [-498.69]), #(#(1.0, 2.0), [])]))
  let assert Error(_) =
    scan.floors(output: "-240.64,17.35 -498.69:ground\n", asked: places)
  Nil
}

// ---------------------------------------------------------------------------
// Test 5

fn goal_of(plan: Plan, id: Int) -> dungeon_rows.GoalRow {
  let assert Ok(goal) =
    list.find(plan.goals.goals, fn(goal) { goal.row.objective_id == id })
  goal.row
}

fn missing_of(plan: Plan) -> List(#(String, String)) {
  list.map(plan.missing, fn(one) { #(one.key, one.what) })
}

fn has_missing(plan: Plan, key: String, mentions: String) -> Bool {
  list.any(missing_of(plan), fn(one) {
    one.0 == key && string.contains(one.1, mentions)
  })
}

pub fn an_event_file_becomes_the_goals_windows_and_doors_it_describes_test() -> Nil {
  use <- owned_test.run(5000)
  let facts =
    Facts(..base_facts(), objectives: [
      objective(312, 0, 1, [17_160, 33_405]),
      ..outpost_objectives()
    ])
  let event =
    Event(
      ..base_event(),
      sequence: [
        [1441],
        [312],
        [253],
        [262],
        [1440],
        [656],
        [4697],
        [1439],
        [5134],
        [254],
        [256],
      ],
      enter: [1439],
      credit: dict.from_list([
        #(256, place_file.WeighedKill([#(23_536, 5), #(23_514, 1)])),
        #(312, place_file.Kill([17_160, 33_405])),
        #(253, place_file.Kill([23_453, 23_454])),
        #(262, place_file.Use([23_470])),
        #(656, place_file.Use([29_512])),
        #(1440, place_file.Use([29_468])),
        #(1441, place_file.Use([41_201, 23_532])),
        #(4697, place_file.Kill([23_453])),
      ]),
      counts: dict.from_list([#(4697, 8), #(1440, 1)]),
      centers: dict.from_list([#(5134, Point(-382.42, -500.52, 136.91))]),
      radii: dict.from_list([#(5134, 5.0)]),
      locations: dict.from_list([#(1439, 16_970)]),
      phases: [
        #(2, Succeeded(262)),
        #(3, Active(4697)),
        #(6, Active(5134)),
      ],
    )
  let place =
    Place(..base_place(), stands: [
      Stand(..stand("waits-2", 29_468, 0.0, 0.0), phase: 2),
      Stand(..stand("waits-3", 23_453, 0.0, 0.0), phase: 3),
      Stand(..stand("waits-6", 36_660, 0.0, 0.0), phase: 6),
      // Creature2 48713 of Deep Space Exploration stands in phases 4 and 8.
      Stand(..stand("two-a", 23_470, 0.0, 0.0), phase: 2),
      Stand(..stand("two-b", 23_470, 30.0, 0.0), phase: 6),
      Stand(..stand("door", 22_494, 0.0, 0.0), prop: 5, open: True),
    ])
  let place =
    Place(..place, encounters: [
      Encounter(..encounter("rorgh", 23_455, [], []), objective_id: Some(254)),
    ])
  let plan = planned(place, event, facts)
  let kind = fn(id) { goal_of(plan, id).kind }
  assert kind(312) == dungeon_rows.KillsOfItsGroup
  // `amounts` of goal 256 are each creature's weight, in the order of its `kill`, and a
  // creature it leaves out counts 1.
  assert read_event(108).credit |> dict.get(256)
    == Ok(
      place_file.WeighedKill([
        #(23_536, 5),
        #(23_514, 3),
        #(23_500, 1),
        #(69_080, 5),
        #(69_079, 3),
        #(69_077, 1),
      ]),
    )
  assert goal_of(plan, 256).kind == dungeon_rows.DeathsOfNamed
  assert goal_of(plan, 256).creature_ids == [23_536, 23_514]
  assert goal_of(plan, 256).creature_weights == Some([5, 1])
  assert goal_of(plan, 253).creature_weights == None
  assert kind(253) == dungeon_rows.DeathsOfNamed
  assert goal_of(plan, 253).creature_ids == [23_453, 23_454]
  assert kind(262) == dungeon_rows.UsesOfItsGroup
  assert kind(656) == dungeon_rows.UsesOfNamed
  assert kind(1441) == dungeon_rows.UsesOfNamed
  assert kind(1439) == dungeon_rows.Arrival
  assert goal_of(plan, 1439).location_id == Some(16_970)
  assert kind(5134) == dungeon_rows.Arrival
  assert goal_of(plan, 5134).area_x == Some(-382.42)
  assert goal_of(plan, 5134).area_z == Some(136.91)
  assert goal_of(plan, 5134).area_radius == Some(5.0)
  assert goal_of(plan, 312).step == Some(2)
  // The file says what finishes a goal it credits; that the death of a boss
  // finishes one is this tool's own choice (goal 1662 of Space Madness).
  let source = fn(id) {
    let assert Ok(goal) =
      list.find(plan.goals.goals, fn(goal) { goal.row.objective_id == id })
    goal.source
  }
  assert source(253) == "bezgelor"
  assert source(254) == "server_choice"
  assert goal_of(plan, 254).creature_ids == [23_455]
  // A count the rule works out is nothing; another is missing, with both numbers.
  assert has_missing(plan, "counts", "4697: the file says 8, our rule 1")
  assert !has_missing(plan, "counts", "1440")
  // `succeeded:262` opens with the next goal run; `active:G` with G.
  let windows = plan.goals.windows
  assert list.contains(windows, WindowRow(108, 29_468, Some(1440), None))
  assert list.contains(windows, WindowRow(108, 23_453, Some(4697), None))
  assert list.contains(windows, WindowRow(108, 36_660, Some(5134), None))
  assert !list.any(windows, fn(window) { window.creature_id == 23_470 })
  assert has_missing(plan, "two phases", "23470")
  // A stand with a prop and `open` is a door that stands open from the start.
  assert plan.rows.doors == [DoorRow(108, 22_494, 5, None)]
  assert plan.rows.door_goals == []
  // A `teleports` entry is the landing of the goal that opens its phase. Phase 1 of
  // PublicEvent 446 waits for goal 1818 to succeed, so it is goal 1819's. A phase whose
  // goal is not run, and one the event has no rule for, stay missing.
  let gauntlet =
    planned(
      Place(..base_place(), teleports: [
        place_file.Teleport(1, 38_910, place_file.Guess),
        place_file.Teleport(2, 39_172, place_file.Guess),
        place_file.Teleport(3, 39_178, place_file.Guess),
      ]),
      Event(
        ..base_event(),
        sequence: [[1818], [1819]],
        credit: dict.from_list([
          #(1818, place_file.Use([29_468])),
          #(1819, place_file.Use([23_470])),
        ]),
        locations: dict.new(),
        phases: [#(1, Succeeded(1818)), #(2, Active(9999))],
      ),
      Facts(..base_facts(), objectives: [
        objective(1818, 3, 1, [29_468]),
        objective(1819, 3, 1, [23_470]),
      ]),
    )
  assert goal_of(gauntlet, 1819).landing_location_id == Some(38_910)
  assert goal_of(gauntlet, 1818).landing_location_id == None
  assert !has_missing(gauntlet, "shiphand.teleports", "38910")
  assert report.landings(gauntlet.goals)
    == ["  landing    goal 1819, to WorldLocation2 38910, bezgelor_guess"]
  assert has_missing(gauntlet, "shiphand.teleports", "phase 2")
  assert has_missing(gauntlet, "shiphand.teleports", "phase 3")
  let assert Some(sql) =
    migration_text.text(
      plan: gauntlet,
      header: [],
      target: migration_text.ToFile("m.sql"),
    )
  assert string.contains(sql, "38910, 'bezgelor_guess'")

  // A type 14 goal of count 1 needs its whole squad (PublicEventObjective 1869, TargetGroup
  // 6863), so a count of the squad in the file is not missing.
  let squad =
    planned(
      Place(..base_place(), stands: [
        stand("zoragg", 48_588, 0.0, 0.0),
        stand("fist", 48_589, 0.0, 0.0),
        stand("goonbot", 48_591, 0.0, 0.0),
      ]),
      Event(
        ..base_event(),
        sequence: [[1869]],
        counts: dict.from_list([#(1869, 3)]),
      ),
      Facts(
        ..base_facts(),
        creatures: dict.from_list([
          creature(48_588, "\"Bonebreaker\" Zoragg"),
          creature(48_589, "Fist"),
          creature(48_591, "Goonbot"),
        ]),
        objectives: [objective(1869, 14, 1, [48_588, 48_589, 48_591])],
      ),
    )
  assert !has_missing(squad, "counts", "1869")

  // A goal that is not run gives its landing to the next one that is, and the report says so.
  let assert Ok(shifted) =
    plan.plan(
      place: Place(..place, teleports: [
        place_file.Teleport(2, 39_512, place_file.Guess),
      ]),
      event:,
      facts:,
      options: plan.Options(..no_options(), leave_out: [1440, 4697]),
    )
  assert report.landings(shifted.goals)
    == [
      "  landing    goal 656, to WorldLocation2 39512, bezgelor_guess, in place of goal 1440, which is not run",
    ]

  // With the next step left out, `succeeded` opens with the next goal run.
  let assert Ok(left) =
    plan.plan(
      place:,
      event:,
      facts:,
      options: plan.Options(..no_options(), leave_out: [1440, 4697]),
    )
  assert list.contains(
    left.goals.windows,
    WindowRow(108, 29_468, Some(656), None),
  )
  // A stand waiting for a goal left out is left out.
  assert dict.get(left.goals.waiting, 3) == Ok(4697)
  assert list.any(left.spawns.left_out, fn(out) {
    out.stand.id == "waits-3" && out.reason == grade.WaitsFor(4697)
  })
  assert list.contains(left.goals.not_run, 4697)
  // The steps are numbered without the ones left out.
  assert goal_of(left, 656).step == Some(5)

  // Two goals in one step leave `succeeded` of one without a window.
  let paired =
    planned(
      place,
      Event(..event, sequence: [[262, 1441], [1440]], phases: [
        #(2, Succeeded(262)),
      ]),
      facts,
    )
  assert paired.goals.windows == []
  assert has_missing(paired, "phase_on", "262")

  // Doors of Stormtalon's Lair: 35180 opens on 312, 40735 names no goal.
  let doors =
    Place(..place, stands: [], doors: [
      Door(35_180, "Stone Wall", Some(312), Point(0.0, 0.0, 0.0), 0.0, Guess, 4),
      Door(40_735, "Stone Wall", None, Point(0.0, 0.0, 0.0), 0.0, Guess, 5),
    ])
  let with_doors =
    planned(
      doors,
      event,
      Facts(
        ..facts,
        creatures: facts.creatures
          |> dict.merge(
            dict.from_list([
              creature(35_180, "Stone Wall"),
              creature(40_735, "Stone Wall"),
            ]),
          ),
      ),
    )
  assert with_doors.rows.doors
    == [DoorRow(108, 35_180, 4, None), DoorRow(108, 40_735, 5, None)]
  assert with_doors.rows.door_goals == [DoorGoalRow(108, 35_180, 4, 312)]
  assert has_missing(with_doors, "door with no rule", "40735")
  assert list.length(with_doors.doors.placed) == 2

  // Of two exits the one with an activate spell (40770 of Stormtalon's Lair);
  // the other (23701) is missing.
  let two_exits =
    Place(..base_place(), entrances: [
      entrance(place_file.ExitPortal, 1319, Some(23_701), None),
      ..base_place().entrances
    ])
  let exits =
    planned(
      two_exits,
      base_event(),
      Facts(
        ..base_facts(),
        creatures: base_facts().creatures
          |> dict.merge(dict.from_list([creature(23_701, "Out")])),
      ),
    )
  let assert [dungeon] = exits.rows.dungeons
  assert dungeon.exit_creature_id == 36_660
  assert has_missing(exits, "exit_portal", "23701")
  // What the file gives and no row holds is missing: another event, a landing
  // inside, a portal's second circle, a radius with no centre, and the time of an
  // event with no timer.
  let circle = place_file.Circle(Point(0.0, 0.0, 0.0), 2.5, place_file.Derived)
  let unheld =
    planned(
      Place(
        ..base_place(),
        event_ids: [108, 109],
        timer_bonus_minutes: Some(40),
        entrances: [
          entrance(place_file.Outpost, 1319, None, Some(33_042)),
          Entrance(
            ..entrance(place_file.ExitPortal, 1319, Some(36_660), None),
            triggers: [circle],
          ),
          Entrance(
            ..entrance(place_file.OpenWorldPortal, 51, Some(41_201), None),
            triggers: [circle, circle],
          ),
          entrance(place_file.Start, 1319, None, Some(16_970)),
        ],
      ),
      Event(..base_event(), radii: dict.from_list([#(1442, 9.0)])),
      Facts(
        ..base_facts(),
        objectives: list.filter(outpost_objectives(), fn(one) { one.id != 4702 }),
      ),
    )
  assert has_missing(unheld, "public_event_ids", "109")
  assert has_missing(unheld, "entrances", "33042")
  assert has_missing(unheld, "entrances.triggers", "41201: 1 of 2")
  assert has_missing(unheld, "entrances.triggers", "36660: 1 of 1")
  assert has_missing(unheld, "radii", "1442")
  assert has_missing(unheld, "timer_bonus_minutes", "40")
  // The dungeon row is worth no more than its start, exit and first entrance.
  assert exits.dungeon_source == "bezgelor"
  let guessed =
    Place(
      ..base_place(),
      entrances: list.map(base_place().entrances, fn(one) {
        case one.kind {
          place_file.ExitPortal -> Entrance(..one, mark: Guess)
          _ -> one
        }
      }),
    )
  assert planned(guessed, base_event(), base_facts()).dungeon_source
    == "bezgelor_guess"
  let assert Ok(chosen) =
    plan.plan(
      place: base_place(),
      event: base_event(),
      facts: base_facts(),
      options: plan.Options(..no_options(), exit: Some(36_660)),
    )
  assert chosen.dungeon_source == "server_choice"
  // An exit no written stand is a unit of cannot be used.
  assert has_missing(chosen, "exit_portal", "36660 does not stand")
  // Of the finder's maps only the first of a dungeon's queue is written.
  let queued =
    planned(
      Place(..base_place(), finder_map_ids: [73, 80, 116]),
      base_event(),
      Facts(
        ..base_facts(),
        finder_maps: dict.from_list([
          #(73, facts.FinderMap(73, 1319, 5)),
          #(80, facts.FinderMap(80, 1319, 1)),
          #(116, facts.FinderMap(116, 1319, 1)),
        ]),
      ),
    )
  let assert [queue] = queued.rows.dungeons
  assert queue.finder_map_id == Some(80)
  assert list.filter(missing_of(queued), fn(one) {
      one.0 == "matching_game_map_ids"
    })
    == [#("matching_game_map_ids", "73"), #("matching_game_map_ids", "116")]
  // A faction of the file that is not its Creature2 row's is not written.
  let factions =
    planned(
      Place(..base_place(), stands: [
        Stand(..stand("same", 41_201, 0.0, 0.0), faction_ids: [219]),
        Stand(..stand("other", 41_201, 50.0, 0.0), faction_ids: [219, 586]),
      ]),
      base_event(),
      base_facts(),
    )
  assert list.filter(missing_of(factions), fn(one) { one.0 == "spawns.faction" })
    == [#("spawns.faction", "other: 586 in the file, 219 in Creature2")]
  // The entrance returns to the nearest WorldLocation2 row of its world.
  let assert [entry] = exits.rows.entrances
  assert entry.return_location_id == 17_000
  // The timer is the type 25 row's own failure time.
  let assert [row] = exits.rows.events
  assert row.timer_objective_id == Some(4702)
  assert row.timer_within_ms == Some(1_200_000)
  assert exits.event_source == "client"
  // With no type 25 row the event has no timer.
  let facts = base_facts()
  let untimed =
    planned(
      base_place(),
      base_event(),
      Facts(
        ..facts,
        objectives: list.filter(facts.objectives, fn(one) { one.id != 4702 }),
      ),
    )
  let assert [row] = untimed.rows.events
  assert row.timer_objective_id == None
  assert row.timer_within_ms == None
  assert untimed.event_source == "bezgelor"
  Nil
}

// ---------------------------------------------------------------------------
// Test 6

fn encounter(
  id: String,
  creature_id: Int,
  autos: List(Int),
  specials: List(Int),
) -> Encounter {
  Encounter(
    id:,
    objective_id: None,
    creature_id: Some(creature_id),
    autos:,
    abilities: list.map(specials, fn(spell) {
      Ability(spell4_id: Some(spell), first_ms: 1000, every_ms: 2000)
    }),
  )
}

pub fn a_kit_and_the_medals_hold_only_what_the_server_runs_test() -> Nil {
  use <- owned_test.run(5000)
  let facts =
    Facts(..no_facts(), spell_refusals: fn(rows) {
      list.filter_map(rows, fn(row: boss_ability.Row) {
        case row.spell4_id {
          // Spell4 39580 is refused for its cast time.
          39_580 -> Ok(#(row, "cast time"))
          5 | 6 -> Ok(#(row, "no effect"))
          _ -> Error(Nil)
        }
      })
    })
  let built =
    kit.kit(
      encounters: [
        encounter("stormtalon", 17_163, [39_579, 39_580], [5, 39_596, 39_641]),
        encounter("none-taken", 2, [], [6]),
        Encounter(..encounter("no-spell", 3, [], []), abilities: [
          Ability(spell4_id: None, first_ms: 1, every_ms: 1),
        ]),
      ],
      facts:,
    )
  assert built.rows
    == [
      boss_ability.Row(17_163, 39_579, boss_ability.Auto, 0),
      boss_ability.Row(
        17_163,
        39_596,
        boss_ability.Special(1000, 2000, 0, 100),
        0,
      ),
      boss_ability.Row(
        17_163,
        39_641,
        boss_ability.Special(1000, 2000, 0, 100),
        1,
      ),
    ]
  assert list.map(built.refused, fn(one) {
      #(one.encounter, one.spell4_id, one.reason)
    })
    == [
      #("stormtalon", 39_580, "cast time"),
      #("stormtalon", 5, "no effect"),
      #("none-taken", 6, "no effect"),
      #("no-spell", 0, "the file names no spell"),
    ]
  assert built.autos == kit.Count(taken: 1, read: 2)
  assert built.specials == kit.Count(taken: 2, read: 5)

  // Medals: PublicEvent 145's limits are 1500, 6000 and 7600.
  let event =
    Event(
      ..base_event(),
      thresholds: Some(place_file.Thresholds(1500, 6000, 7600)),
    )
  let points = fn(timer_points, goal_points) {
    list.map(outpost_objectives(), fn(one) {
      case one.id {
        4702 -> facts.Objective(..one, medal_points: timer_points)
        1441 -> facts.Objective(..one, medal_points: goal_points)
        _ -> one
      }
    })
  }
  let medals = fn(timer_points, goal_points) {
    planned(
      base_place(),
      event,
      Facts(..base_facts(), objectives: points(timer_points, goal_points)),
    )
  }
  let enough = medals(2500, 5100)
  assert option.map(enough.goals.medals, fn(medals) {
      #(medals.bronze, medals.silver, medals.gold)
    })
    == Some(#(1500, 6000, 7600))
  let short = medals(2500, 500)
  assert short.goals.medals == None
  assert has_missing(
    short,
    "thresholds",
    "1500, 6000, 7600 but the goals run give 3000 points",
  )
}

// ---------------------------------------------------------------------------
// Test 7

fn random_stand() -> qcheck.Generator(Stand) {
  use id <- qcheck.bind(qcheck.bounded_int(from: 0, to: 1_000_000))
  use kind <- qcheck.map(qcheck.bounded_int(from: 0, to: 3))
  let base = stand("s" <> int.to_string(id), 23_455, 0.0, 0.0)
  case kind {
    0 -> Stand(..base, creature_id: None)
    1 -> Stand(..base, phase: 3)
    2 -> Stand(..base, at: Point(0.0, 900.0, 0.0))
    _ -> base
  }
}

pub fn the_report_accounts_for_every_row_test() -> Nil {
  use <- owned_test.run(30_000)
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(100),
    qcheck.list_from(random_stand()),
    fn(stands) {
      let result = graded(stands)
      let read = list.length(stands)
      let taken = list.length(result.placed)
      let left = list.length(result.left_out)
      assert taken + left == read
      let lines = report.rows(label: "spawns", graded: result)
      let assert [count, ..rest] = lines
      assert string.starts_with(
        count,
        "spawns   " <> int.to_string(read) <> " read:",
      )
      assert string.ends_with(count, "; " <> int.to_string(left) <> " left out")
      assert list.count(rest, fn(line) {
          string.starts_with(line, "  left out")
        })
        == left
      Nil
    },
  )
}

// ---------------------------------------------------------------------------
// Test 8

pub fn a_migration_is_written_the_same_twice_test() -> Nil {
  use <- owned_test.run(5000)
  let facts =
    Facts(..base_facts(), sightings: fn(name) {
      case name {
        "captain milo" -> [
          Sighting(
            x: 1.0,
            z: 2.0,
            page_url: "http://page/o'brien",
            captured: "20150101000000",
          ),
        ]
        _ -> []
      }
    })
  let plan = planned(base_place(), base_event(), facts)
  let write = fn(target) {
    migration_text.text(plan:, header: ["-- command"], target:)
  }
  let first = write(migration_text.ToFile("a.sql"))
  assert first == write(migration_text.ToFile("a.sql"))
  let assert Some(text) = first
  assert string.starts_with(text, "-- command\n")
  assert string.contains(text, "'http://page/o''brien'")
  assert string.contains(text, "insert into content.dungeon_event")
  assert write(migration_text.DryRun) == None
}
