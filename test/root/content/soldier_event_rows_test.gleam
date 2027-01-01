//// The stored Soldier holdouts of Algoroc (`priv/places/algoroc_events.sql`), loaded over the
//// client's rows. Expected values come from these places.
//// - PathSoldierEvent 92 (quest 4023, level 9), 97 and 98 (quest 4853, level 13) and 99
////   (quest 4978, level 12), and their PathSoldierEventWave indexes: 1 to 3 for 92, 0 and 1
////   for 97 and 98, 0 to 2 for 99.
//// - Their starters are Creature2 17748, 18341, 18342 and 20727, in World 51.
//// - The quests are the Exiles'.
//// - A decision of 2026-12-30: one player of the quest's level can win a guessed wave alone.
//// - Events 92, 97 and 98 come from recordings of retail, so players won them; event 99's
////   waves are a guess.

import genesis_prime
import genesis_prime/data/content/refusal
import genesis_prime/data/table/id.{PathSoldierEventId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_soldier_event_wave
import genesis_prime/data/world/soldier_event.{type Event}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/root/content/content
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/creature/spawn
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/string
import simplifile
import support/character_tables
import support/content_support
import support/database_support
import support/owned_key
import support/soldier_event_support as support
import support/world_content_support
import tools/owned_test
import unitest

/// Each event with its quest's level and its starter.
const events = [
  #(92, 9, 17_748),
  #(97, 13, 18_341),
  #(98, 13, 18_342),
  #(99, 12, 20_727),
]

/// The place file of Algoroc's events, without `.sql`.
const place = "algoroc_events"

/// A database with the repository's migrations and that one place, put in by the script:
/// the other places' rows need client rows the fixtures leave out.
fn database_with_the_events() -> String {
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let read = fn(path) {
    let assert Ok(text) = simplifile.read(path) as path
    text
  }
  let assert Ok(names) = simplifile.read_directory("priv/migrations")
    as "the migrations"
  let assert Ok(_) =
    database_support.apply_in_copy(
      shared:,
      database:,
      migrations: list.map(
        list.filter(names, string.ends_with(_, ".sql")),
        fn(name) { #(name, read("priv/migrations/" <> name)) },
      ),
      places: Some([
        #(
          place <> ".sql",
          read(database_support.places_folder <> "/" <> place <> ".sql"),
        ),
      ]),
      arguments: [],
    )
    as "the script puts the place in"
  database
}

/// The key of the load of a database with the events, loaded once for the run, and the
/// content tables naming it.
fn loaded() -> #(table_store.Key, table_store.Tables) {
  database_support.once("soldier_event_content", fn() {
    let recorded =
      list.filter(genesis_prime.load_places(), fn(file) {
        file.name == "place/" <> place
      })
    let #(result, key) =
      content_support.load_recorded(
        database: database_with_the_events(),
        migrations: list.append(genesis_prime.load_migrations(), recorded),
        key: owned_key.new_shared_key(),
      )
    assert result == Ok(Nil) as "the places load"
    #(
      key,
      table_store.with_content(tables: character_tables.content_tables(), key:),
    )
  })
}

fn held(tables: table_store.Tables, event_id: Int) -> Event {
  let assert Ok(event) =
    soldier_event.of_event(tables:, event_id: PathSoldierEventId(event_id))
    as { "the load holds event " <> int.to_string(event_id) }
  event
}

pub fn every_event_names_a_client_event_and_its_waves_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(_, tables) = loaded()
  list.each(events, fn(one) {
    let #(event_id, _, starter) = one
    let event = held(tables, event_id)
    assert event.starter.value == starter
    let client =
      path_soldier_event_wave.all(tables)
      |> list.filter(fn(row) { row.path_soldier_event_id == event_id })
      |> list.map(fn(row) { row.wave_index })
      |> list.unique
      |> list.sort(int.compare)
    assert list.map(event.waves, fn(wave) { wave.index }) == client
    assert list.all(event.waves, fn(wave) { wave.attackers != [] })
  })
}

pub fn every_attacker_can_fight_the_goals_side_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(key, tables) = loaded()
  let attackers =
    list.flat_map(events, fn(one) {
      list.flat_map(held(tables, one.0).waves, fn(wave) { wave.attackers })
    })
  assert list.filter(attackers, fn(attacker) {
      let assert Ok(built) =
        spawn.summoned(
          checks: content_spawn.summon_checks(key),
          summoned: spawn_source.Summoned(
            id: SpawnId(-1),
            creature_id: attacker.creature_id,
            level: Some(attacker.level),
            place: attacker.place,
          ),
        )
        as "the load's checks take the attacker"
      !{ built.combat.fights && built.combat.hostile_to.exile }
    })
    == []
}

pub fn a_bad_event_row_fails_the_load_and_is_named_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  // PathSoldierEvent 4 is a defence (pathSoldierEventType 1), not a holdout.
  content_support.change(
    database:,
    sql: "insert into soldier_event (event_id, starter_creature_id, pause_ms, source) values (4, 17748, 5000, 'server_choice');",
  )
  // Event 92 has the waves 1, 2 and 3: here the last one comes in another world.
  content_support.change(
    database:,
    sql: "insert into soldier_event (event_id, starter_creature_id, pause_ms, source) values (92, 18341, 5000, 'server_choice'); insert into soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source) values (92, 1, 17974, 9, 51, 21, 0, 0, 0, false, 'server_choice'), (92, 2, 17974, 9, 51, 21, 0, 0, 0, false, 'server_choice'), (92, 3, 17974, 9, 22, 1, 0, 0, 0, false, 'server_choice');",
  )
  let #(result, _) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = result
    as "the load refuses the row"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.row) })
    |> list.unique
    == [
      #("soldier_event", refusal.RowId(4)),
      #("soldier_event", refusal.RowId(92)),
    ]
}

pub fn the_guessed_event_is_no_harder_than_the_recorded_ones_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(key, tables) = loaded()
  let fights = fn(ids) {
    list.filter(events, fn(one) { list.contains(ids, one.0) })
    |> list.flat_map(fn(one) {
      let #(event_id, level, _) = one
      support.won_alone(
        tables:,
        content: key,
        event: held(tables, event_id),
        level:,
      )
    })
  }
  // The measure's player, with no gear and one strike a press, loses the recorded events
  // too, which players won. So it shows no win: the guessed event is held to the recorded
  // ones, and for each class it takes no larger a share of the player's time and health than
  // the hardest recorded one does.
  let recorded = fights([92, 97, 98])
  let within = fn(guess: support.Fight, share: fn(support.Fight) -> Float) {
    list.any(recorded, fn(fight) {
      fight.ability == guess.ability && share(guess) <=. share(fight)
    })
  }
  let time = fn(fight: support.Fight) {
    int.to_float(fight.took_ms) /. int.to_float(fight.limit_ms)
  }
  let health = fn(fight: support.Fight) {
    int.to_float(fight.damage_taken) /. int.to_float(fight.health)
  }
  let guessed = fights([99])
  assert list.length(guessed) == 6
  assert list.filter(guessed, fn(guess) {
      !{ within(guess, time) && within(guess, health) }
    })
    == []
}

pub fn every_starter_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(world_content_support.present())
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  // Each event's starter and where its first attacker comes.
  let brought =
    content_support.psql(
      database:,
      sql: "select distinct on (e.event_id) e.starter_creature_id, a.x, a.z from content.soldier_event e join content.soldier_event_attacker a using (event_id) order by e.event_id, a.wave_index, a.x",
    )
    |> string.split("\n")
    |> list.filter_map(fn(line) {
      case string.split(line, "|") {
        [starter, x, z] -> {
          let assert Ok(starter) = int.parse(starter)
          Ok(#(starter, metres(x), metres(z)))
        }
        _ -> Error(Nil)
      }
    })
  assert list.length(brought) == list.length(events)
  let rows = world_content_support.stored_rows()
  list.each(brought, fn(one) {
    let #(starter, x, z) = one
    // Within the 80 m of the event's area of where its first attacker comes.
    assert list.any(rows, fn(row) {
      let dx = row.x -. x
      let dz = row.z -. z
      row.creature_id == starter
      && row.world_id == 51
      && dx *. dx +. dz *. dz <=. 80.0 *. 80.0
    })
      as {
        "a spawn of Creature2 " <> int.to_string(starter) <> " stands there"
      }
  })
}

/// A coordinate as psql prints it, with or without a decimal point.
fn metres(text: String) -> Float {
  case float.parse(text), int.parse(text) {
    Ok(value), _ -> value
    _, Ok(whole) -> int.to_float(whole)
    Error(Nil), Error(Nil) -> panic as { "a coordinate: " <> text }
  }
}
