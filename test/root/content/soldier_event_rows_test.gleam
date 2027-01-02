//// The stored Soldier holdouts (`priv/places/*_events.sql`), loaded over the client's rows.
//// Expected values come from these places.
//// - `Quest2` and `QuestObjective` type 25: each event's quest, the quest's level and side.
//// - PathSoldierEvent and the PathSoldierEventWave indexes of each event.
//// - Each starter's Creature2 id; the stands of three of them are the quests' goals' markers
////   (WorldLocation2 16876, 23356 and 25102).
//// - The world database's spawns: where the other starters stand.
//// - A decision of 2026-12-30: one player of the quest's level can win a guessed wave alone.
//// - Events 92, 97, 98, 148, 156, 224, 234, 285, 289, 334, 348, 365, 366 and 451 come from
////   recordings of retail or its beta, so players won them; the waves of the others are
////   guesses.
//// - `Creature2.uiFlags` 0x4000: the client refuses a player's target at such a creature.
//// - Creature2 40945, the Locked Cryo Pod: CreationTypeEnum 20, so it stands as unit type
////   32, and its activate spell is Spell4 1817. Quest 8127's goals are the use of it (12) and
////   then event 451 (25). Quests 8945 and 8954 each hold one goal, events 556 and 557, whose
////   starters are the soldiers 50305 and 50591.
//// - Events 293 (PathSoldierEvent type 1) and 316 are Defend events, of quests 6648 and
////   7000. No recording shows one lost.
//// - Events 226, 254, 336 to 338, 412, 436, 485, 487 to 489 and 561 to 564 are the other
////   Defend events of levels 12 to 48, of quests 5029, 6421, 6995, 7744, 7745, 8574 and 8984.
////   Events 293 and 489 come from recordings, and the other Defend events are held to them.
//// - The starters 28632 and 38707 stand at their goals' markers (WorldLocation2 22094 and
////   30783).
//// - Quest 5826's goals: 8913, a use of Creature2 26268, then 8755, PathSoldierEvent 185
////   (type 25), then 8838. Event 185's waves are PathSoldierEventWave 671 to 673. Its
////   attackers' descriptions in the client name 5826's holdout: Creature2 25995 "x6 Waves",
////   40827 "x2" and 26005 "Boss".
//// - The Augmentation Core Terminal, 26268, stands at (2183.1, -999.3, 417.0). The floor the
////   client's files give its platform is at -999.3 to -999.6 up to 12 m from it.
//// - `test/fixture/siphon_floors.tsv`: the floors the client's files give at the place of each
////   unit of events 336 to 338, lowest first, made with
////   `scripts/data/dungeon_scan.py floors 51 x,z ...`. The lowest is the cave's.
//// - Quests 7746 and 7747 ask 16 kills of TargetGroup 10306, which holds 4803, which holds
////   Creature2 38712 (QuestObjective 14225 and 14226).
//// - Event 589 is quest 7763's holdout (QuestObjective 14337), of both sides, level 40, at
////   the Hybridization Console (Creature2 39072). Creature2 58986, the Luminai Prototype, has
////   difficulty 4; its two kinds of failed prototype, 58984 and 58985, difficulty 2. The
////   room's floor is at -995.5 to -995.6 in the client's files.
//// - The goals 9933 and 9972 (events 507 and 508) name Corporal Harlock (Creature2 27395)
////   and Private Paxton (29321). TargetGroup 6779 holds the creatures of Wilderrun's event
////   419, and TargetGroup 8926 the boss of Malgrave's event 348 (Creature2 34802).
//// - Creature2 38659 and 40061 are both named Flamewalker Console: 38659's description says
////   it starts quest 7940's holdout, and 40061 is the object of goals 15688 and 15689.
////   WorldLocation2 30753 marks goal 14246, quest 7940's holdout.
//// - The Mysterious Stone Heads 27364 and 40734 have no activate spell and give quests 6441
////   and 8029, whose goals are events 449 and 448.
//// - Quest 7145's goals: 13188, a use of the Thumper (Creature2 34831), then 13187, event
////   348.
//// - The Leaking Soulrot Canister (58904) and two units beside it stand at -572.07 to
////   -572.23 in the world database.

import character/world_entry_support
import genesis_prime
import genesis_prime/character/quest/quest_log
import genesis_prime/data/content/refusal
import genesis_prime/data/message/soldier_event_result.{FailTimeOut, Success}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, Creature2Id, PathSoldierEventId, TargetGroupId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_soldier_event_wave
import genesis_prime/data/table/target_group
import genesis_prime/data/world/combatant
import genesis_prime/data/world/soldier_event.{type Event}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/map/map
import genesis_prime/map/message.{SoldierEnded} as map_message
import genesis_prime/map/soldier_event as rule
import genesis_prime/platform/address/map_id
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/step/step.{
  type QuietServiceStep, OwnEvent, Started,
}
import genesis_prime/root/content/content
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/creature_spawn.{Spawn}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object.{StaticObject}
import genesis_prime/shared/quest/quest_view
import genesis_prime/unit/creature/creature
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/unit_settings.{UnitSettings}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import map/map_support
import shared/creature/spawn_support
import simplifile
import support/character_tables
import support/collect_placement_support as collect
import support/connection_rule_support as rule_support
import support/content_support
import support/creature_news_support
import support/database_support
import support/dungeon_scene_support as scene
import support/floor_list
import support/map_player_support
import support/map_spawn_support as spawns
import support/owned_key
import support/place_support
import support/public_event_support
import support/quest_support
import support/soldier_event_support as support
import support/world_content_support
import tools/owned_test
import unitest

/// The player factions of an event's quests.
type Side {
  Exile
  Dominion
  Both
}

/// Each event with its quest's level, its starter and its quest's side.
const events = [
  #(92, 9, 17_748, Exile),
  #(97, 13, 18_341, Exile),
  #(98, 13, 18_342, Exile),
  #(99, 12, 20_727, Exile),
  #(148, 8, 23_785, Dominion),
  #(153, 10, 23_991, Dominion),
  #(184, 13, 26_280, Dominion),
  #(285, 7, 30_248, Dominion),
  #(289, 6, 30_662, Dominion),
  #(313, 9, 32_551, Dominion),
  #(312, 10, 32_913, Dominion),
  #(156, 14, 24_398, Dominion),
  #(300, 21, 30_968, Dominion),
  #(304, 21, 32_206, Dominion),
  #(334, 13, 32_826, Exile),
  #(314, 11, 32_875, Exile),
  #(100, 23, 20_025, Exile),
  #(391, 23, 37_379, Dominion),
  #(136, 23, 23_394, Dominion),
  #(155, 25, 24_615, Exile),
  #(163, 25, 34_196, Exile),
  #(164, 25, 34_197, Exile),
  #(162, 25, 25_039, Dominion),
  #(165, 25, 34_206, Dominion),
  #(173, 25, 34_207, Dominion),
  #(185, 28, 26_268, Both),
  #(367, 44, 35_880, Both),
  #(365, 45, 36_126, Both),
  #(366, 45, 36_163, Both),
  #(445, 48, 40_389, Exile),
  #(397, 48, 38_200, Dominion),
  #(451, 46, 40_945, Exile),
  #(422, 46, 39_350, Dominion),
  #(450, 47, 40_911, Both),
  #(556, 47, 50_305, Exile),
  #(557, 47, 50_591, Dominion),
  #(293, 12, 35_857, Dominion),
  #(316, 9, 33_075, Exile),
  #(226, 23, 20_078, Exile),
  #(254, 19, 28_632, Dominion),
  #(336, 12, 36_175, Exile),
  #(337, 12, 36_181, Exile),
  #(338, 12, 36_182, Exile),
  #(412, 30, 38_707, Exile),
  #(436, 30, 38_710, Dominion),
  #(485, 48, 42_933, Dominion),
  #(487, 48, 42_937, Dominion),
  #(488, 48, 42_938, Dominion),
  #(489, 48, 42_939, Dominion),
  #(561, 48, 59_236, Exile),
  #(562, 48, 59_237, Exile),
  #(563, 48, 59_238, Exile),
  #(564, 48, 59_240, Exile),
  #(589, 40, 39_072, Both),
  #(411, 31, 38_659, Exile),
  #(438, 31, 40_031, Dominion),
  #(507, 33, 43_720, Exile),
  #(508, 33, 43_729, Dominion),
  #(224, 35, 47_594, Exile),
  #(234, 36, 47_595, Dominion),
  #(449, 35, 27_364, Exile),
  #(448, 35, 40_734, Dominion),
  #(419, 39, 39_208, Both),
  #(588, 38, 58_904, Both),
  #(348, 42, 34_831, Both),
]

/// The Defend events: they are won by keeping a unit alive, not only by killing.
const defences = [
  293, 316, 226, 254, 336, 337, 338, 412, 436, 485, 487, 488, 489, 561, 562, 563,
  564,
]

/// The Defend events whose waves come from recordings, with an attacker that goes for the
/// defended units.
const recorded_defences = [293, 489]

/// The place files of the events, without `.sql`.
const places = [
  "algoroc_events", "deradune_events", "ellevar_events", "auroria_events",
  "celestion_events", "whitevale_events", "malgrave_events", "grimvault_events",
  "farside_events", "wilderrun_events",
]

/// A database with the repository's migrations and those places, put in by the script:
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
      places: Some(
        list.map(places, fn(place) {
          #(
            place <> ".sql",
            read(database_support.places_folder <> "/" <> place <> ".sql"),
          )
        }),
      ),
      arguments: [],
    )
    as "the script puts the places in"
  database
}

/// The key of the load of a database with the events, loaded once for the run, and the
/// content tables naming it.
fn loaded() -> #(table_store.Key, table_store.Tables) {
  database_support.once("soldier_event_content", fn() {
    let recorded =
      list.filter(genesis_prime.load_places(), fn(file) {
        list.any(places, fn(place) { file.name == "place/" <> place })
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
    let #(event_id, _, starter, _) = one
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
  let built =
    list.flat_map(events, fn(one) {
      let #(event_id, _, _, side) = one
      list.flat_map(held(tables, event_id).waves, fn(wave) { wave.attackers })
      |> list.map(fn(attacker) {
        let assert Ok(built) =
          spawn.brought(
            checks: content_spawn.summon_checks(key),
            summoned: spawn_source.Summoned(
              id: SpawnId(-1),
              creature_id: attacker.creature_id,
              level: Some(attacker.level),
              place: attacker.place,
            ),
            duty: spawn_source.Attacker,
          )
          as "the load's checks take the attacker"
        let attackable = case side {
          Exile -> built.combat.attackable.exile
          Dominion -> built.combat.attackable.dominion
          Both ->
            built.combat.attackable.exile && built.combat.attackable.dominion
        }
        let assert Ok(creature) = creature2.get(tables, attacker.creature_id)
          as "the fixture holds the attacker"
        #(
          attacker.creature_id.value,
          // A player's area picks it too, which is all that reaches a creature the client
          // refuses as a target.
          attackable && built.combat.area_pickable,
          combatant.refused_as_target(creature:),
        )
      })
    })
  assert list.filter(built, fn(one) { !one.1 }) == []
    as "an area of the goal's side can strike every attacker"
  // Quest 5905's three alone have Creature2 uiFlags bit 0x4000.
  assert list.filter(built, fn(one) { one.2 })
    |> list.map(fn(one) { one.0 })
    |> list.unique
    |> list.sort(int.compare)
    == [26_326, 26_327, 26_630]
    as "a player can target every other attacker"
}

/// The attackers of each wave of the event, wave by wave.
fn attackers_by_wave(event: Event) -> List(List(soldier_event.Attacker)) {
  list.map(event.waves, fn(wave) { wave.attackers })
}

pub fn the_hybrid_holdout_brings_the_prototype_last_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(_, tables) = loaded()
  let assert [first, second, last] = attackers_by_wave(held(tables, 589))
    as "three waves"
  let kinds = fn(attackers: List(soldier_event.Attacker)) {
    list.map(attackers, fn(one) { #(one.creature_id.value, one.boss) })
  }
  assert kinds(last) == [#(58_986, True)]
  let assert Ok(prototype) = creature2.get(tables, Creature2Id(58_986))
    as "the fixture holds the prototype"
  assert prototype.creature2_difficulty_id == 4
  assert list.all(kinds(list.append(first, second)), fn(one) {
    list.contains([#(58_984, False), #(58_985, False)], one)
  })
    as "only failed prototypes come before it"
}

pub fn the_hybrid_holdouts_attackers_stand_on_the_rooms_floor_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(_, tables) = loaded()
  let attackers = list.flatten(attackers_by_wave(held(tables, 589)))
  assert attackers != []
  assert list.filter(attackers, fn(one) {
      !float.loosely_equals(start_place.y(one.place), -995.6, tolerating: 0.5)
    })
    == []
}

/// A map with the starter's creature as spawn 1 and an Exile by it.
fn starter_map(
  key key: table_store.Key,
  tables tables: table_store.Tables,
  starter starter: Int,
) -> map.State {
  let state =
    map_support.on_tables_with_summons(
      tables:,
      spawns: [
        Spawn(
          ..spawn_support.battle_beast(number: 1, x: 0.0),
          creature_id: Creature2Id(starter),
        ),
      ],
      kinds: spawns.default_kinds(),
      summons: content_spawn.summon_checks(key),
    )
  let state =
    spawns.feed(state:, at_ms: spawns.started_at_ms, event: OwnEvent(Started)).0
  support.entered(state:, connection: 1, x: 0.0, faction_id: 167)
}

/// The map after the step, the step, and the time it was taken at.
type Stepped {
  Stepped(
    map: map.State,
    taken: QuietServiceStep(map_message.Outgoing),
    at_ms: Int,
  )
}

/// The map's one timer the step started, fired when it is due.
fn due(stepped: Stepped) -> Stepped {
  let assert [#(_, after_ms)] = spawns.timers(stepped.taken)
    as "the step started the event's timer"
  let at_ms = stepped.at_ms + after_ms
  let #(map, taken) = support.fired(stepped.map, stepped.taken, after_ms, at_ms)
  Stepped(map:, taken:, at_ms:)
}

/// The news of the event's end that the step told the player.
fn ends(stepped: Stepped) -> List(map_message.Notice) {
  map_player_support.notices_to(taken: stepped.taken, connection: 1)
  |> list.filter(fn(notice) {
    case notice {
      map_message.SoldierEvent(SoldierEnded(..)) -> True
      _ -> False
    }
  })
}

/// Each wave as it comes, every creature of it killed at once, until the event ends.
fn killed_to_the_end(stepped: Stepped) -> Stepped {
  let starts = spawns.starts(stepped.taken)
  assert starts != [] as "a wave comes"
  let last =
    list.fold(starts, stepped, fn(stepped, start) {
      let step.CreatureStart(unit_id:, life:, ..) = start.1
      let #(map, taken) =
        spawns.slain(state: stepped.map, at_ms: stepped.at_ms, unit_id:, life:)
      Stepped(..stepped, map:, taken:)
    })
  case ends(last) {
    [] -> killed_to_the_end(due(last))
    [_, ..] -> last
  }
}

/// Each timer of the event fired, no one striking, until the event ends.
fn left_to_the_end(stepped: Stepped) -> Stepped {
  case ends(stepped) {
    [] -> left_to_the_end(due(stepped))
    [_, ..] -> stepped
  }
}

pub fn the_win_of_the_hybrid_holdout_counts_its_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(key, tables) = loaded()
  let settings =
    UnitSettings(..world_entry_support.unit_settings(), tables: tables)
  let open = quest_support.logged(tables:, quest_id: 7763, done: [])
  // A use of the console, with its goal open, tells the map.
  let used = fn(log) {
    let quests = quest_log.view(log:)
    let #(_, outs) =
      scene.used_object_over(
        unit: support.holding(quests),
        unit_settings: settings,
        creature_id: 39_072,
      )
    list.contains(outs, support.pressed(589, quests))
  }
  let pressed = fn(map, at_ms) {
    let #(map, taken) =
      support.press_starter(state: map, at_ms:, connection: 1, event_id: 589)
    Stepped(map:, taken:, at_ms:)
  }
  let done = fn(log) {
    quest_view.objective_done(
      view: quest_log.view(log:),
      quest: quest_view.quest_of(tables:, quest_id: 7763),
      index: 0,
    )
  }
  // #(whether the attackers are killed, the result, whether the goal is done)
  use #(killed, result, counted) <- list.each([
    #(True, Success, True),
    #(False, FailTimeOut, False),
  ])
  assert used(open)
  let first = due(pressed(starter_map(key:, tables:, starter: 39_072), 10_000))
  let last = case killed {
    True -> killed_to_the_end(first)
    False -> left_to_the_end(first)
  }
  let assert [notice] = ends(last) as "the event ends once"
  assert notice
    == map_message.SoldierEvent(SoldierEnded(
      event_id: PathSoldierEventId(589),
      result:,
    ))
  let after = support.told_to_the_log(tables:, level: 40, log: open, notice:)
  assert done(after) == counted
  case counted {
    True -> Nil
    False -> {
      assert used(after)
      let again = pressed(last.map, last.at_ms + 1000)
      assert list.map(spawns.timers(again.taken), fn(timer) { timer.1 })
        == [5000]
        as "the console starts the event again"
    }
  }
}

/// Creature2 68811, the Xenobite Egg Small: a prop (unit race 37, archetype 29) that the
/// load holds as one that never strikes.
const egg = 68_811

pub fn an_attacker_that_never_strikes_fails_the_load_and_is_named_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let attacker = fn(wave) {
    "(92, "
    <> int.to_string(wave)
    <> ", "
    <> int.to_string(egg)
    <> ", 9, 22, 1, 0, 0, 0, false, 'server_choice')"
  }
  content_support.change(
    database:,
    sql: "insert into soldier_event (event_id, starter_creature_id, pause_ms, source) values (92, 17748, 5000, 'server_choice'); insert into soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source) values "
      <> string.join(list.map([1, 2, 3], attacker), ", ")
      <> ";",
  )
  let #(result, _) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = result
    as "the load refuses the event"
  assert list.map(refusals, fn(refused) { #(refused.table, refused.row) })
    |> list.unique
    == [#("soldier_event_attacker", refusal.RowId(92))]
  assert list.all(refusals, fn(refused) {
    string.contains(refused.rule, "Creature2 " <> int.to_string(egg))
  })
    as "each refusal names the creature"
}

pub fn a_bad_event_row_fails_the_load_and_is_named_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  // PathSoldierEvent 11 is timed (pathSoldierEventType 2): neither a holdout nor a defence.
  content_support.change(
    database:,
    sql: "insert into soldier_event (event_id, starter_creature_id, pause_ms, source) values (11, 17748, 5000, 'server_choice');",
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
      #("soldier_event", refusal.RowId(11)),
      #("soldier_event", refusal.RowId(92)),
    ]
}

/// An attacker of each of these waves of the event, at `x` in World `world`.
fn attackers_of(event_id: Int, waves: List(Int), world: Int, x: Int) -> String {
  "insert into soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source) values "
  <> string.join(
    list.map(waves, fn(wave) {
      "("
      <> string.join(
        list.map([event_id, wave, 17_974, 9, world, 21, x], int.to_string),
        ", ",
      )
      <> ", 0, 0, false, 'server_choice')"
    }),
    ", ",
  )
  <> ";"
}

/// A defended unit of the event at this level in World `world`.
fn defended_of(event_id: Int, level: Int, world: Int) -> String {
  "insert into soldier_event_defended (event_id, position, creature_id, level, world_id, world_zone_id, x, y, z, source) values ("
  <> string.join(
    list.map([event_id, 1, 33_385, level, world, 21], int.to_string),
    ", ",
  )
  <> ", 0, 0, 0, 'server_choice');"
}

fn event_row(event_id: Int, starter: Int, attacks: String) -> String {
  "insert into soldier_event (event_id, starter_creature_id, pause_ms, attacks, source) values ("
  <> int.to_string(event_id)
  <> ", "
  <> int.to_string(starter)
  <> ", 5000, '"
  <> attacks
  <> "', 'server_choice');"
}

/// The events the load refuses of a database with these statements.
fn refused_events(statements: List(String)) -> List(Int) {
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(database:, sql: string.join(statements, " "))
  let #(result, _) = content_support.load(database:)
  let assert Error(content.Refused(refusals:)) = result
    as "the load refuses the rows"
  list.map(refusals, fn(refused) {
    let assert refusal.RowId(event_id) = refused.row as refused.rule
    event_id
  })
  |> list.unique
  |> list.sort(int.compare)
}

pub fn an_event_row_that_does_not_fit_its_kind_fails_the_load_and_is_named_test() -> Nil {
  use <- owned_test.run(60_000)
  // 11 is timed. 316 is a Defend event with no unit to defend. 92 and 97 are holdouts: one
  // has a unit to defend, one attackers that go for defended units. 293 defends a unit in
  // another world than its attackers'.
  assert refused_events([
      event_row(11, 17_748, "players"),
      attackers_of(11, [0], 51, 0),
      event_row(316, 18_341, "players"),
      attackers_of(316, [0, 1], 51, 0),
      event_row(92, 18_342, "players"),
      attackers_of(92, [1, 2, 3], 51, 0),
      defended_of(92, 9, 51),
      event_row(97, 20_727, "each_defended"),
      attackers_of(97, [0, 1], 51, 0),
      event_row(293, 35_857, "each_defended"),
      attackers_of(293, [0, 1, 2, 3, 4], 51, 0),
      defended_of(293, 9, 22),
    ])
    == [11, 92, 97, 293, 316]
  // 316 defends a unit the load cannot make: no CreatureLevel row is 999. The attackers of
  // 4 stand 100 m from the unit they go for, past the leash of 55 m.
  assert refused_events([
      event_row(316, 33_075, "players"),
      attackers_of(316, [0, 1], 51, 0),
      defended_of(316, 999, 51),
      event_row(4, 18_341, "each_defended"),
      attackers_of(4, [0, 1], 51, 100),
      defended_of(4, 9, 51),
    ])
    == [4, 316]
}

/// A creature of the Defend event, started by its creature's rule as the map starts it.
fn brought_creature(
  content content: table_store.Key,
  creature_id creature_id: Creature2Id,
  level level: Int,
  place place: start_place.Place,
  duty duty: spawn_source.Duty,
  unit_id unit_id: Int,
) -> #(creature_spawn.Spawn, creature.State) {
  let summoned =
    spawn_source.Summoned(
      id: spawn_source.first_run_only_id,
      creature_id:,
      level: Some(level),
      place:,
    )
  let assert Ok(built) =
    spawn.brought(
      checks: content_spawn.summon_checks(content),
      summoned:,
      duty:,
    )
    as "the load's checks take the creature"
  let state =
    creature.new(creature.Settings(
      creature: step.CreatureStart(
        map: map_id.MapId(world_id: 22, instance: 0),
        incarnation: 1,
        unit_id:,
        life: 1,
        spawn: spawn_source.OfEvent(summoned:, duty:),
        clock_origin_ms: 0,
        viewers: [],
        ring: [],
      ),
      spawn: built,
      kind: creature_kind.kind_of(
        kinds: content_creature_kind.kinds(content),
        creature2_id: creature_id.value,
      ),
      numbers: spawn_support.numbers,
      route: None,
      ground: None,
    ))
  let #(state, _) =
    creature.step(
      state,
      rule_support.input_at_ms(ms: 0, event: step.OwnEvent(step.Started)),
    )
  #(built, state)
}

/// A walk of at most 40 m, from an attacker's place to the unit it goes for.
const walk_ms = 10_000

/// One blow of the attacker of `row`, at `at_ms`.
type Blow {
  Blow(at_ms: Int, row: Int, attacker: creature_spawn.Spawn)
}

pub fn the_defended_units_die_when_no_one_helps_them_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(content, tables) = loaded()
  // The attackers of 316 go for the players, so its units are never struck.
  let left =
    list.filter(defences, fn(id) { id != 316 })
    |> list.filter_map(fn(id) {
      case left_standing(content:, event: held(tables, id)) {
        0 -> Error(Nil)
        count -> Ok(#(id, count))
      }
    })
  assert left == [] as "every defended unit dies inside the event's time"
}

/// How many defended units of the event still live at its limit, when no one strikes an
/// attacker.
fn left_standing(content content: table_store.Key, event event: Event) -> Int {
  // Each unit by its row, as long as it lives.
  let units =
    list.index_map(event.defended, fn(unit, row) {
      let #(_, state) =
        brought_creature(
          content:,
          creature_id: unit.creature_id,
          level: unit.level,
          place: unit.place,
          duty: spawn_source.Defended(unit.health_share),
          unit_id: 100 + row,
        )
      #(row, state)
    })
    |> dict.from_list
  let count = dict.size(units)
  assert count > 0 as "a Defend event has units to lose"
  // No attacker dies, so each wave comes at the longest gap after the last. Each attacker
  // walks to its unit and strikes it at its attack's pace until the event ends.
  let blows =
    list.index_map(event.waves, fn(wave, index) {
      let released = event.first_ms + index * event.longest_gap_ms
      list.index_map(wave.attackers, fn(attacker, number) {
        let #(built, _) =
          brought_creature(
            content:,
            creature_id: attacker.creature_id,
            level: attacker.level,
            place: attacker.place,
            duty: spawn_source.Attacker,
            unit_id: 200,
          )
        let interval =
          creature_kind.kind_of(
            kinds: content_creature_kind.kinds(content),
            creature2_id: attacker.creature_id.value,
          ).attack_interval_ms
        let first = released + walk_ms
        list.repeat(Nil, { event.limit_ms - first } / interval)
        |> list.index_map(fn(_, strike) {
          Blow(
            at_ms: first + { strike + 1 } * interval,
            row: case event.attacks {
              soldier_event.OneDefended -> 0
              soldier_event.EachDefended | soldier_event.Players ->
                number % count
            },
            attacker: built,
          )
        })
      })
      |> list.flatten
    })
    |> list.flatten
    |> list.sort(fn(first, second) { int.compare(first.at_ms, second.at_ms) })
  let #(left, _) =
    list.fold(blows, #(units, 1), fn(so_far, blow) {
      let #(units, cast_id) = so_far
      // Its own unit while that lives, then the first that does.
      let rows = [blow.row, ..list.sort(dict.keys(units), int.compare)]
      case list.find(rows, dict.has_key(units, _)) {
        Error(Nil) -> so_far
        Ok(row) -> {
          let assert Ok(unit) = dict.get(units, row)
          let #(unit, taken) =
            creature.step(
              unit,
              rule_support.input_at_ms(
                ms: blow.at_ms,
                event: step.OwnEvent(
                  step.Told(
                    creature.Strike(tell: blow_of(
                      blow.attacker,
                      cast_id:,
                      unit_id: 100 + row,
                    )),
                  ),
                ),
              ),
            )
          let slain =
            list.any(creature_news_support.to_the_map(taken), fn(sent) {
              case sent {
                creature.Slain(..) -> True
                _ -> False
              }
            })
          case slain {
            True -> #(dict.delete(units, row), cast_id + 1)
            False -> #(dict.insert(units, row, unit), cast_id + 1)
          }
        }
      }
    })
  dict.size(left)
}

/// A blow of the attacker's own attack on the unit, without the rows that ask something of a
/// struck player.
fn blow_of(
  attacker: creature_spawn.Spawn,
  cast_id cast_id: Int,
  unit_id unit_id: Int,
) -> strike_tell.Tell {
  let attack = attacker.combat.attack
  strike_tell.Strike(
    key: strike_tell.Key(
      cast_id:,
      occasion: strike_tell.AtGo(phase: 0),
      unit_id:,
    ),
    from: step.Creature(
      map: map_id.MapId(world_id: 22, instance: 0),
      incarnation: 1,
      unit_id: 200,
      life: 1,
    ),
    striker: strike_tell.CreatureStriker(
      unit_id: 200,
      spell4_id: attack.spell4_id,
    ),
    offence: hit.Offence(
      ..attack.offence,
      blows: list.filter(attack.offence.blows, fn(blow) {
        !dict.has_key(attack.gates, blow.spell4_effects_id)
      }),
    ),
    controls: [],
    gates: [],
    stack: None,
  )
}

/// The holdouts whose waves come from recordings.
const recorded_holdouts = [
  92, 97, 98, 148, 156, 224, 234, 285, 289, 334, 348, 365, 366, 451,
]

/// The fights of one player of each event's quest level, through each of these events.
fn fights_of(
  key key: table_store.Key,
  tables tables: table_store.Tables,
  ids ids: List(Int),
) -> List(#(Int, support.Fight)) {
  list.filter(events, fn(one) { list.contains(ids, one.0) })
  |> list.flat_map(fn(one) {
    let #(event_id, level, _, _) = one
    support.won_alone(
      tables:,
      content: key,
      event: held(tables, event_id),
      level:,
    )
    |> list.map(fn(fight) { #(event_id, fight) })
  })
}

/// The Defend events whose waves are guesses.
fn guessed_defences() -> List(Int) {
  list.filter(defences, fn(id) {
    id != 316 && !list.contains(recorded_defences, id)
  })
}

/// The guessed fights that take a larger share than every recorded fight with the same
/// ability does, by one of these shares.
fn harder_than(
  recorded recorded: List(#(Int, support.Fight)),
  guessed guessed: List(#(Int, support.Fight)),
  shares shares: List(fn(#(Int, support.Fight)) -> Float),
) -> List(#(Int, support.Fight)) {
  list.filter(guessed, fn(guess) {
    !list.all(shares, fn(share) {
      list.any(recorded, fn(fight) {
        { fight.1 }.ability == { guess.1 }.ability
        && share(guess) <=. share(fight)
      })
    })
  })
}

pub fn the_guessed_event_is_no_harder_than_the_recorded_ones_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(key, tables) = loaded()
  let fights = fn(ids) { fights_of(key:, tables:, ids:) }
  // The measure's player, with no gear and one strike a press, loses the recorded events
  // too, which players won. So it shows no win: a guessed event is held to the recorded
  // ones of its kind, and for each class it takes no larger a share of the player's time
  // and health than the hardest recorded one does.
  let time = fn(one: #(Int, support.Fight)) {
    int.to_float({ one.1 }.took_ms) /. int.to_float({ one.1 }.limit_ms)
  }
  let health = fn(one: #(Int, support.Fight)) {
    int.to_float({ one.1 }.damage_taken) /. int.to_float({ one.1 }.health)
  }
  let holdouts =
    list.map(events, fn(one) { one.0 })
    |> list.filter(fn(id) {
      !list.contains(recorded_holdouts, id) && !list.contains(defences, id)
    })
  let guessed = fights(list.append(holdouts, guessed_defences()))
  assert list.length(guessed)
    == 6 * list.length(list.append(holdouts, guessed_defences()))
    as "a fight for each class"
  assert list.append(
      harder_than(
        recorded: fights(recorded_holdouts),
        guessed: fights(holdouts),
        shares: [time, health],
      ),
      harder_than(
        recorded: fights(recorded_defences),
        guessed: fights(guessed_defences()),
        shares: [time, health],
      ),
    )
    == []
}

pub fn the_defended_units_of_a_guessed_event_lose_no_more_than_the_recorded_ones_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(key, tables) = loaded()
  // Every attacker that still lives strikes while the player kills them in turn, as in
  // the measure of the player's own health, and here the blows fall on the defended units.
  // It compares, and does not prove a win.
  let lost = fn(one: #(Int, support.Fight)) {
    int.to_float({ one.1 }.damage_taken)
    /. support.defended_health(content: key, event: held(tables, one.0))
  }
  assert harder_than(
      recorded: fights_of(key:, tables:, ids: recorded_defences),
      guessed: fights_of(key:, tables:, ids: guessed_defences()),
      shares: [lost],
    )
    == []
}

pub fn a_press_of_the_locked_cryo_pod_starts_its_event_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(_, tables) = loaded()
  let settings =
    UnitSettings(..world_entry_support.unit_settings(), tables: tables)
  // The pod and the soldiers: a use of each, with its goal open, tells the map.
  // #(the quest, the starter, the event)
  list.each(
    [
      #(8127, 40_945, 451),
      #(8945, 50_305, 556),
      #(8954, 50_591, 557),
    ],
    fn(one) {
      let #(quest_id, starter, event_id) = one
      let open = support.logged(tables:, quest_id:, done: [])
      let #(_, outs) =
        scene.used_object_over(
          unit: support.holding(open),
          unit_settings: settings,
          creature_id: starter,
        )
      assert list.contains(outs, support.pressed(event_id, open))
        as { "a use of Creature2 " <> int.to_string(starter) }
    },
  )
  // The pod as the world database holds it: a unit of type 32, which the server sends alive.
  let row =
    spawn.Row(
      ..collect.stored(tables:, id: 1, creature_id: 40_945, world_id: 1061),
      entity_type: 32,
    )
  let selection =
    spawn_support.selection_of(
      tables:,
      rows: [row],
      kinds: spawn_support.kinds(),
      sets: creature_set.none(),
    )
  let assert Ok(world) = dict.get(selection.worlds, 1061) as "the pod stands"
  let assert [pod] = dict.values(world.objects) as "as a static object"
  assert pod.unit_type == static_object.SimpleCollidable
  // In the map the press starts the event: its first wave is timed.
  let state =
    map_support.on_tables_with_objects(
      tables:,
      spawns: [],
      objects: [
        StaticObject(
          ..pod,
          place: place_support.at(
            world_id: 3460,
            world_zone_id: spawn_support.warfare_woods,
            x: 0.0,
            y: 0.0,
            z: 0.0,
          ),
        ),
      ],
      kinds: spawns.default_kinds(),
      events: [],
    )
  let state =
    spawns.feed(state:, at_ms: spawns.started_at_ms, event: OwnEvent(Started)).0
  let state = support.entered(state:, connection: 1, x: 0.0, faction_id: 167)
  let #(_, pressed) =
    support.press_starter(state:, at_ms: 10_000, connection: 1, event_id: 451)
  assert list.any(spawns.timers(pressed), fn(timer) {
    timer.1 == held(tables, 451).first_ms
  })
}

/// The x and z of the Augmentation Core Terminal, where the world database stands it.
const core_terminal = #(2183.146, 416.993)

pub fn the_core_terminals_attackers_stand_on_its_platform_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(_, tables) = loaded()
  let attackers =
    list.flat_map(held(tables, 185).waves, fn(wave) { wave.attackers })
  // "x6" probes, "x2" cohorts and the boss.
  assert list.map(attackers, fn(one) { one.creature_id.value })
    == list.flatten([
      list.repeat(25_995, 6),
      list.repeat(40_827, 2),
      [26_005],
    ])
  list.each(attackers, fn(attacker) {
    let name = "Creature2 " <> int.to_string(attacker.creature_id.value)
    let y = start_place.y(attacker.place)
    assert y >=. -999.65 && y <=. -999.25 as { name <> " on the floor" }
    let dx = start_place.x(attacker.place) -. core_terminal.0
    let dz = start_place.z(attacker.place) -. core_terminal.1
    assert dx *. dx +. dz *. dz <=. 12.0 *. 12.0
      as { name <> " within 12 m of the terminal" }
  })
}

/// The map of event 185's press with an Exile in it: the starter's spawn is spawn 1.
fn at_the_terminal(
  key key: table_store.Key,
  tables tables: table_store.Tables,
) -> map.State {
  let state =
    map_support.on_tables_with_summons(
      tables:,
      spawns: [spawn_support.battle_beast(number: 1, x: 0.0)],
      kinds: spawns.default_kinds(),
      summons: content_spawn.summon_checks(key),
    )
  let state =
    spawns.feed(state:, at_ms: spawns.started_at_ms, event: OwnEvent(Started)).0
  support.entered(state:, connection: 1, x: 0.0, faction_id: 167)
}

/// The news of the event's end among what the step told connection 1.
fn end_told(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(map_message.Notice) {
  list.filter(map_player_support.notices_to(taken:, connection: 1), fn(notice) {
    case notice {
      map_message.SoldierEvent(map_message.SoldierEnded(..)) -> True
      _ -> False
    }
  })
}

/// Every attacker the step brought killed by connection 1, and the step of the last kill.
fn killed(
  state: map.State,
  wave: QuietServiceStep(map_message.Outgoing),
  at_ms: Int,
) -> #(map.State, QuietServiceStep(map_message.Outgoing)) {
  let starts = spawns.starts(wave)
  assert starts != [] as "the wave brings its attackers"
  list.fold(starts, #(state, wave), fn(so_far, start) {
    let assert spawn_source.OfEvent(summoned:, ..) = { start.1 }.spawn
      as "an event's creature"
    let SpawnId(number) = summoned.id
    public_event_support.relay_kill(
      state: so_far.0,
      at_ms:,
      spawn: number,
      connection: 1,
      creature_id: summoned.creature_id.value,
      faction_id: 821,
    )
  })
}

pub fn the_press_counts_first_and_the_win_second_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(key, tables) = loaded()
  let quest = quest_view.quest_of(tables:, quest_id: 5826)
  // Goals 8913 (the press) and 8755 (the event).
  let goals = fn(log) {
    let done = fn(index) {
      quest_view.objective_done(view: quest_log.view(log:), quest:, index:)
    }
    #(done(0), done(1))
  }
  let log = quest_support.logged(tables:, quest_id: 5826, done: [])
  let #(_, outs) =
    scene.used_object_over(
      unit: support.holding(quest_log.view(log:)),
      unit_settings: UnitSettings(
        ..world_entry_support.unit_settings(),
        tables:,
      ),
      creature_id: 26_268,
    )
  assert list.contains(outs, support.pressed(185, quest_log.view(log:)))
    as "the press starts the event"
  let pressed = support.counted(tables:, level: 12, log:, outs:)
  assert goals(pressed) == #(True, False) as "the press counts"

  // The map takes the press at 10 s, and the first wave comes 3 s later.
  let #(state, started) =
    support.press_starter(
      state: at_the_terminal(key:, tables:),
      at_ms: 10_000,
      connection: 1,
      event_id: 185,
    )
  let #(state, first) = support.fired(state, started, 3000, 13_000)
  // Each row: how the event ends, the news of it and whether 8755 counts.
  let won = {
    let #(state, cleared) = killed(state, first, 14_000)
    let #(state, second) = support.fired(state, cleared, 5000, 19_000)
    let #(state, cleared) = killed(state, second, 20_000)
    let #(state, third) = support.fired(state, cleared, 5000, 25_000)
    killed(state, third, 26_000).1
  }
  // The timer of the next wave, 90 s after the first, fires 210 s after the press.
  let timed_out = support.fired(state, first, 90_000, 220_000).1
  list.each(
    [
      #("won", won, Success, #(True, True)),
      #("out of time", timed_out, FailTimeOut, #(True, False)),
    ],
    fn(row) {
      let #(name, ending, result, counted) = row
      let news =
        map_message.SoldierEvent(map_message.SoldierEnded(
          event_id: PathSoldierEventId(185),
          result:,
        ))
      assert end_told(ending) == [news] as name
      let #(_, outs) =
        viewers.map_sent(
          entered: support.holding(quest_log.view(log: pressed)),
          unit_settings: UnitSettings(
            ..world_entry_support.unit_settings(),
            tables:,
          ),
          now: world_entry_support.now(),
          notice: news,
        )
      assert goals(support.counted(tables:, level: 12, log: pressed, outs:))
        == counted
        as name
    },
  )
}

/// An attacker of a stored event: its event, the event's starter, and its world and place.
type Brought {
  Brought(event: Int, starter: Int, world: Int, x: Float, y: Float, z: Float)
}

/// Every attacker of every event file, and the stored stands: the world database's spawns and
/// the migrations'.
fn attackers_and_stands() -> #(List(Brought), List(spawn.Row)) {
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let attackers =
    content_support.psql(
      database:,
      sql: "select e.event_id, e.starter_creature_id, a.world_id, a.x, a.y, a.z from content.soldier_event e join content.soldier_event_attacker a using (event_id) order by e.event_id, a.wave_index, a.x",
    )
    |> string.split("\n")
    |> list.filter_map(fn(line) {
      case string.split(line, "|") {
        [event, starter, world, x, y, z] -> {
          let assert Ok(event) = int.parse(event)
          let assert Ok(starter) = int.parse(starter)
          let assert Ok(world) = int.parse(world)
          Ok(Brought(
            event:,
            starter:,
            world:,
            x: metres(x),
            y: metres(y),
            z: metres(z),
          ))
        }
        _ -> Error(Nil)
      }
    })
  assert list.map(attackers, fn(one) { one.event }) |> list.unique
    == list.map(events, fn(one) { one.0 }) |> list.sort(int.compare)
    as "every event file's events, each with attackers"
  // The places' spawns too: the Luring Flares are a place's.
  #(
    attackers,
    list.append(
      world_content_support.stored_rows(),
      content_support.stored_spawns(database:),
    ),
  )
}

/// Whether a spawn of the attacker's event starter stands within `range` metres of it.
fn starter_near(
  rows: List(spawn.Row),
  attacker: Brought,
  range: Float,
) -> Bool {
  list.any(rows, fn(row) {
    let dx = row.x -. attacker.x
    let dy = row.y -. attacker.y
    let dz = row.z -. attacker.z
    row.creature_id == attacker.starter
    && row.world_id == attacker.world
    && dx *. dx +. dy *. dy +. dz *. dz <=. range *. range
  })
}

pub fn every_starter_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(world_content_support.present())
  let #(attackers, rows) = attackers_and_stands()
  // Within the 80 m of the event's area of where an attacker comes.
  assert list.filter(attackers, fn(one) { !starter_near(rows, one, 80.0) })
    == []
}

pub fn a_player_at_the_starter_is_inside_every_attackers_ring_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(world_content_support.present())
  let #(attackers, rows) = attackers_and_stands()
  // A participant is in an attacker's ring within 55 m of it, the server's leash
  // (game_number `leash_range`).
  assert list.filter(attackers, fn(one) { !starter_near(rows, one, 55.0) })
    == []
}

pub fn the_stored_starters_stand_at_their_goals_markers_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows =
    content_support.stored_spawns(
      database: database_support.new_database_with_places(
        on: database_support.shared(),
      ),
    )
  let tables = character_tables.content_tables()
  use #(creature, location) <- list.each([
    #(23_394, 16_876),
    #(30_248, 23_356),
    #(32_551, 25_102),
    #(28_632, 22_094),
    #(38_707, 30_783),
    #(43_720, 22_646),
    #(43_729, 35_768),
  ])
  let stands = list.filter(rows, fn(row) { row.creature_id == creature })
  let assert [stand] = stands
    as { "Creature2 " <> int.to_string(creature) <> " stands once" }
  let marker = collect.circle_of(tables:, circle_id: location)
  assert stand.world_id == marker.world_id
  assert stand.area_id == marker.world_zone_id
  assert float.loosely_equals(stand.x, marker.position0, tolerating: 0.001)
  assert float.loosely_equals(stand.y, marker.position1, tolerating: 0.001)
  assert float.loosely_equals(stand.z, marker.position2, tolerating: 0.001)
  let selection =
    spawn_support.selection_of(
      tables:,
      rows: stands,
      kinds: spawn_support.kinds(),
      sets: creature_set.none(),
    )
  assert list.any(dict.values(selection.worlds), fn(world) {
    !{ dict.is_empty(world.by_id) && dict.is_empty(world.objects) }
  })
    as { "the server starts Creature2 " <> int.to_string(creature) }
}

pub fn two_flares_of_one_quest_run_one_event_for_a_player_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(_, tables) = loaded()
  // The world database's spawns of quest 5655's first two flares, Creature2 24615 and 34196,
  // 58 m apart: each inside the other event's area of 80 m.
  let flare = fn(x, y, z) {
    place_support.at(world_id: 51, world_zone_id: 1251, x:, y:, z:)
  }
  let press = fn(event_id, unit, centre) {
    rule.Pressed(
      player: map_support.address(number: 1),
      event: held(tables, event_id),
      starter_unit_id: unit,
      centre:,
    )
  }
  let #(runs, first) =
    rule.step(
      runs: rule.new(),
      input: press(155, 900, flare(3972.243, -966.1631, 232.2589)),
      now_ms: 1000,
    )
  assert list.any(first, brings) as "the first flare's wave comes"
  let #(runs, second) =
    rule.step(
      runs:,
      input: press(163, 901, flare(3984.753, -968.8716, 175.4213)),
      now_ms: 2000,
    )
  assert list.filter(second, fn(effect) {
      case effect {
        rule.Log(..) -> False
        rule.Tell(..)
        | rule.Bring(..)
        | rule.FoeDied(..)
        | rule.Retire(..)
        | rule.Rering(..) -> True
      }
    })
    == []
    as "the second flare starts nothing"
  assert rule.holds(runs:, player: map_support.address(number: 1))
}

fn brings(effect: rule.Effect) -> Bool {
  case effect {
    rule.Bring(..) -> True
    rule.Tell(..)
    | rule.FoeDied(..)
    | rule.Retire(..)
    | rule.Rering(..)
    | rule.Log(..) -> False
  }
}

/// A coordinate as psql prints it, with or without a decimal point.
fn metres(text: String) -> Float {
  case float.parse(text), int.parse(text) {
    Ok(value), _ -> value
    _, Ok(whole) -> int.to_float(whole)
    Error(Nil), Error(Nil) -> panic as { "a coordinate: " <> text }
  }
}

pub fn no_event_attacker_stands_in_farside_outside_its_event_test() -> Nil {
  use <- owned_test.run(60_000)
  let stands =
    content_support.stored_spawns(
      database: database_support.new_database_with_places(
        on: database_support.shared(),
      ),
    )
    |> list.filter(fn(row) { row.world_id == 1421 })
  let count = fn(creature_id) {
    list.count(stands, fn(row) { row.creature_id == creature_id })
  }
  assert list.map([38_713, 38_714, 38_658, 44_516, 38_675], count)
    == [0, 0, 0, 0, 0]
  // 38712 counts for the kill goals of quests 7746 and 7747, so its two stands stay.
  assert count(38_712) == 2
  // Who may fight the player who walks up to a starter: every other creature within the
  // range a creature attacks from is of faction 219, Friendly to both sides. By a Pioneer
  // and a Settler it is the Snapperling, and by the Summoning Pit (40031) the Flamewalker
  // Ritualist (53886).
  use #(starter, fighters) <- list.each([
    #(38_707, [38_712]),
    #(38_710, [38_712]),
    #(38_659, []),
    #(40_031, [53_886]),
    #(43_720, []),
    #(43_729, []),
  ])
  let assert [at] = list.filter(stands, fn(row) { row.creature_id == starter })
    as "one stand of the starter"
  let near =
    list.filter(stands, fn(row) {
      row.faction_id != 219
      && float.absolute_value(row.x -. at.x) <=. 10.0
      && float.absolute_value(row.z -. at.z) <=. 10.0
    })
  assert #(starter, list.map(near, fn(row) { row.creature_id }))
    == #(starter, fighters)
}

pub fn the_siphons_and_their_attackers_stand_on_the_caves_floor_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(_, tables) = loaded()
  let floors = floor_list.read(path: "test/fixture/siphon_floors.tsv")
  use event_id <- list.each([336, 337, 338])
  let event = held(tables, event_id)
  let places =
    list.append(
      list.map(event.defended, fn(unit) { unit.place }),
      list.flat_map(event.waves, fn(wave) {
        list.map(wave.attackers, fn(attacker) { attacker.place })
      }),
    )
  assert list.length(event.defended) == 1 as "one siphon"
  use place <- list.each(places)
  let assert Ok(#(_, _, [cave, ..above])) =
    list.find(floors, fn(one) {
      float.loosely_equals(one.0, start_place.x(place), tolerating: 0.01)
      && float.loosely_equals(one.1, start_place.z(place), tolerating: 0.01)
    })
    as "the list holds the floors at each unit's place"
  let y = start_place.y(place)
  assert float.loosely_equals(y, cave, tolerating: 1.0)
  assert list.all(above, fn(floor) { floor -. y >. 1.0 })
    as "under the ground over the cave"
}

/// The creatures of every wave of the event, each once, in the order of their ids.
fn brought_kinds(tables: table_store.Tables, event_id: Int) -> List(Int) {
  list.flatten(attackers_by_wave(held(tables, event_id)))
  |> list.map(fn(one) { one.creature_id.value })
  |> list.unique
  |> list.sort(int.compare)
}

/// The creatures of the TargetGroup, a list of creatures, in the order of their ids.
fn group_creatures(tables: table_store.Tables, group_id: Int) -> List(Int) {
  let assert Ok(row) = target_group.get(tables:, id: TargetGroupId(group_id))
    as "the fixture holds the TargetGroup"
  [
    row.data0,
    row.data1,
    row.data2,
    row.data3,
    row.data4,
    row.data5,
    row.data6,
  ]
  |> list.filter(fn(creature_id) { creature_id != 0 })
  |> list.sort(int.compare)
}

pub fn the_attackers_are_the_creatures_the_goals_name_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(_, tables) = loaded()
  let bosses = fn(event_id) {
    list.flatten(attackers_by_wave(held(tables, event_id)))
    |> list.filter(fn(one) { one.boss })
    |> list.map(fn(one) { one.creature_id.value })
  }
  assert brought_kinds(tables, 507) == [27_395] as "Corporal Harlock"
  assert brought_kinds(tables, 508) == [29_321] as "Private Paxton"
  assert brought_kinds(tables, 419) == group_creatures(tables, 6779)
  assert bosses(348) == group_creatures(tables, 8926)
}

pub fn the_ritual_console_of_quest_7940_is_its_own_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows =
    content_support.stored_spawns(
      database: database_support.new_database_with_places(
        on: database_support.shared(),
      ),
    )
  let marker =
    collect.circle_of(
      tables: character_tables.content_tables(),
      circle_id: 30_753,
    )
  let at_the_marker = fn(row: spawn.Row) {
    let dx = row.x -. marker.position0
    let dy = row.y -. marker.position1
    let dz = row.z -. marker.position2
    row.world_id == marker.world_id
    && dx *. dx +. dy *. dy +. dz *. dz <=. 10.0 *. 10.0
  }
  let stands = fn(creature_id) {
    list.filter(rows, fn(row) { row.creature_id == creature_id })
    |> list.map(at_the_marker)
  }
  assert stands(38_659) == [True] as "the holdout's console"
  assert stands(40_061) == [False] as "the other quests' console"
}

pub fn a_talk_with_each_stone_head_starts_its_own_event_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(_, tables) = loaded()
  let started = fn(creature_id) {
    soldier_event.started_by_talk(
      tables:,
      creature_id: Creature2Id(creature_id),
    )
  }
  assert started(27_364) == [PathSoldierEventId(449)]
  assert started(40_734) == [PathSoldierEventId(448)]
}

pub fn the_thumpers_press_does_its_goal_and_starts_the_event_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(key, tables) = loaded()
  let quest = quest_view.quest_of(tables:, quest_id: 7145)
  // Goals 13188 (the press) and 13187 (the event).
  let goals = fn(log) {
    let done = fn(index) {
      quest_view.objective_done(view: quest_log.view(log:), quest:, index:)
    }
    #(done(0), done(1))
  }
  let open = quest_support.logged(tables:, quest_id: 7145, done: [])
  let #(_, outs) =
    scene.used_object_over(
      unit: support.holding(quest_log.view(log: open)),
      unit_settings: UnitSettings(
        ..world_entry_support.unit_settings(),
        tables:,
      ),
      creature_id: 34_831,
    )
  assert list.contains(outs, support.pressed(348, quest_log.view(log: open)))
    as "the press starts the event"
  let pressed = support.counted(tables:, level: 42, log: open, outs:)
  assert goals(pressed) == #(True, False) as "the press counts"

  let #(map, taken) =
    support.press_starter(
      state: starter_map(key:, tables:, starter: 34_831),
      at_ms: 10_000,
      connection: 1,
      event_id: 348,
    )
  let lost = left_to_the_end(Stepped(map:, taken:, at_ms: 10_000))
  let assert [notice] = ends(lost) as "the event ends once"
  assert notice
    == map_message.SoldierEvent(SoldierEnded(
      event_id: PathSoldierEventId(348),
      result: FailTimeOut,
    ))
  assert goals(support.told_to_the_log(
      tables:,
      level: 42,
      log: pressed,
      notice:,
    ))
    == #(True, False)
    as "out of time, the event's goal stays open"
}

/// The height of the Leaking Soulrot Canister's floor, in the world database.
const canister_height = -572.16

pub fn the_canisters_attackers_stand_at_its_height_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(_, tables) = loaded()
  let attackers = list.flatten(attackers_by_wave(held(tables, 588)))
  assert attackers != []
  assert list.filter(attackers, fn(one) {
      !float.loosely_equals(
        start_place.y(one.place),
        canister_height,
        tolerating: 0.5,
      )
    })
    == []
}
