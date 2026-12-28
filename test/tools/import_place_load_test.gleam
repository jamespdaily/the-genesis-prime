//// A migration `tools/import_place` writes applies to the server's database, and
//// the content load takes what it wrote. The place is the fixture of Stormtalon's
//// Lair (World 382), whose stored rows are removed first, cut to the first boss's
//// goal (312), its door, its kit and the exit, which waits for the goal.

import genesis_prime/data/table/id.{PublicEventId}
import genesis_prime/root/content/creature_kind as content_creature_kind
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import simplifile
import support/character_tables
import support/content_support
import support/database_support
import tools/import_place/client
import tools/import_place/migration_text
import tools/import_place/place_file.{Active, Event, Place, Stand}
import tools/import_place/plan
import tools/owned_test

fn fixture(name: String) -> String {
  let assert Ok(text) =
    simplifile.read("test/fixture/import_place/" <> name <> ".json")
  text
}

/// The stored rows of World 382 and PublicEvent 145, which the import writes anew.
const unbuilt =
  "
delete from content.dungeon_window where event_id = 145;
delete from content.dungeon_walk_ambush where event_id = 145;
delete from content.dungeon_walk_part where event_id = 145;
delete from content.dungeon_walk where event_id = 145;
delete from content.dungeon_door_goal where event_id = 145;
delete from content.dungeon_door where event_id = 145;
delete from content.dungeon_pad where world_id = 382;
delete from content.dungeon_goal where event_id = 145;
delete from content.dungeon_event where event_id = 145;
delete from content.dungeon_entrance where world_id = 382;
delete from content.dungeon where world_id = 382;
delete from content.boss_ability where creature_id in (17160, 17163);
"

pub fn a_written_place_loads_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(database:, sql: unbuilt)
  let tables = character_tables.content_tables()
  let assert Ok(place) =
    place_file.place(
      file: "stormtalons-lair",
      text: fixture("stormtalons-lair"),
    )
  let assert Ok(event) =
    place_file.event(file: "events", text: fixture("events"), event_ids: [145])
  let stands =
    list.filter_map(place.stands, fn(stand) {
      case stand.id {
        "stl-invoker" -> Ok(stand)
        "stl-exit-portal" -> Ok(Stand(..stand, phase: 2))
        _ -> Error(Nil)
      }
    })
  let place =
    Place(
      ..place,
      stands:,
      // The walk-in exit's Creature2 row is not among the committed client rows.
      entrances: list.filter(place.entrances, fn(one) {
        one.creature_id != Some(23_701)
      }),
      doors: list.filter(place.doors, fn(door) { door.creature_id == 35_180 }),
      encounters: list.filter(place.encounters, fn(one) {
        one.id == "blade_wind"
      }),
    )
  let event =
    Event(..event, sequence: [[312]], bonus: [], phases: [#(2, Active(312))])
  let assert Ok(kinds) =
    content_creature_kind.rows(db: content_support.connect(database:))
  let facts =
    client.facts(
      tables:,
      place:,
      event:,
      reads: client.Reads(
        text: int.to_string,
        floors: fn(x, z) {
          list.filter_map(place.stands, fn(stand) {
            case stand.at.x == x && stand.at.z == z {
              True -> Ok(stand.at.y)
              False -> Error(Nil)
            }
          })
        },
        prop_at: fn(_, _) { Some("art/prop/door.m3") },
        stands_at: fn(_) { [] },
        sightings: fn(_) { [] },
        kind_creature_ids: set.from_list(
          list.map(kinds, fn(row) { row.creature_id }),
        ),
        named: [],
      ),
    )
  let assert Ok(planned) =
    plan.plan(
      place:,
      event:,
      facts:,
      options: plan.Options(leave_out: [], exit: None, entrance: None),
    )
  assert planned.stops == []
  let assert Some(migration) =
    migration_text.text(
      plan: planned,
      header: ["-- test"],
      target: migration_text.ToFile("written.sql"),
    )
  content_support.change(database:, sql: migration)

  let #(loaded, _key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  let count = fn(sql) { content_support.count(database:, sql:) }
  assert count("select count(*) from content.dungeon where world_id = 382") == 1
  assert count(
      "select count(*) from content.dungeon_window where event_id = 145 and creature_id = 40770 and from_goal_id = 312",
    )
    == 1
  assert count(
      "select count(*) from content.dungeon_door d join content.dungeon_door_goal g using (event_id, creature_id, prop) where d.event_id = 145 and d.creature_id = 35180 and g.objective_id = 312",
    )
    == 1
  assert count(
      "select count(*) from content.boss_ability where creature_id = 17160 and slot = 'auto' and spell4_id = 38818 and source = 'bezgelor_guess'",
    )
    == 1
  assert count(
      "select count(*) from content.spawn where source like 'bezgelor%' and world_id = 382 and creature_id in (17160, 40770)",
    )
    == 2
  let records = content_support.dungeon_records(database:, tables:)
  assert list.any(records.events, fn(record) {
    record.event_id == PublicEventId(145)
  })
  Nil
}
