//// Creatures running under the creature supervisor, started by their map when a
//// player first sees their spawn and stopped when no player has for the idle stop
//// (`genesis_prime/unit/creature/creature`, `creature_supervisor`,
//// `creature_registry`). Expected values come from these places.
//// - The design of the world spawns (its sections 3
////   and 6): a creature runs only while a player sees its spawn and up to the idle
////   stop after; it is found by `Creature(map, incarnation, unit_id, life)` from the
////   moment it is started, and not any more once it ended; a spawn stopped and seen
////   again keeps its unit id and shows once; a creature that crashes while seen is
////   `Gone` to the players and its spawn returns as a new unit after the respawn
////   time; a map run that ends ends its creatures.
//// - A creature's life is the number of the watch its map opened on it, from 1 in
////   a run; the first player's connection takes watch 1 (`genesis_prime/map/map`
////   `joined_new`), so the first creature a player sees has life 2.
//// - Message 0x262 of a creature (`opcode.0x262.creature`): Creature2 id, stats
////   0 and 10, both factions, the display; the values are the Virtual Battle
////   Beast's of the creature trace (Base Health 52.6205 truncated to 52, level 1,
////   faction 1441, display 26565), as the spawn table's row carries them
////   (`spawn_support`).
//// The idle stop and the sweep are shortened for these tests, so no test waits
//// 60 s. Every wait is for an event, with a deadline a passing test never reaches.

import character/world_entry_support
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/spell_go
import genesis_prime/data/message/spell_started
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/unit_position_command
import genesis_prime/data/table/id.{Creature2Id, Spell4EffectsId}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/message as map_message
import genesis_prime/map/registry.{type MapProcess}
import genesis_prime/platform/service/service
import genesis_prime/platform/step/step
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/strike_tell.{Answered, Landed}
import genesis_prime/shared/creature/creature_combat.{Attackable, Hostile}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_news.{PeerNews}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/creature/creature
import genesis_prime/unit/creature/creature_registry
import genesis_prime/unit/exchange.{SentByMap, SentByPeer}
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import gleam/dict
import gleam/erlang/process.{type Pid, type Subject}
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/string
import root/ask_support
import root/unit_take_support
import shared/creature/spawn_support
import support/already_there
import support/creature_news_support
import support/driven_time
import support/event_wait
import support/mailbox_support
import support/place_support
import support/planted_table.{Integer}
import support/spell_tables
import support/world_support.{type Message, type World, ForUnit, Marker}
import support/world_watch_support
import tools/open_wait
import tools/owned_test
import unit/cast/cast_support

/// A world of one Battle Beast at x 0 whose creatures stop on the short times.
fn one_beast(time time: driven_time.Time, respawn_ms respawn_ms: Int) -> World {
  one_creature(
    time:,
    spawn: spawn_support.battle_beast(number: 1, x: 0.0),
    respawn_ms:,
  )
}

/// A world with the one spawn `spawn`.
fn one_creature(
  time time: driven_time.Time,
  spawn spawn: creature_spawn.Spawn,
  respawn_ms respawn_ms: Int,
) -> World {
  world_support.start(
    time:,
    spawns: [spawn],
    respawn_ms:,
    idle_stop_ms: world_watch_support.idle_stop_ms,
    sweep_ms: world_watch_support.sweep_ms,
  )
}

/// A world with no stored spawn, whose creatures stop on the short times and
/// whose spawns come back after 100 ms.
fn no_spawns(time time: driven_time.Time) -> World {
  world_support.start(
    time:,
    spawns: [],
    respawn_ms: 100,
    idle_stop_ms: world_watch_support.idle_stop_ms,
    sweep_ms: world_watch_support.sweep_ms,
  )
}

pub fn a_creature_is_started_when_a_player_sees_its_spawn_found_by_its_address_and_sends_its_0x262_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = one_beast(time:, respawn_ms: 60_000)
  let run = world_watch_support.started(world)
  let received = world_support.connection(world:, id: 1)
  assert creature_registry.find(
      world.creatures,
      map: world_watch_support.ship,
      incarnation: run.incarnation,
      unit_id: 2,
      life: 2,
    )
    == Error(Nil)
    as "no player sees the spawn yet, so no creature runs"
  let _player = world_watch_support.join(run:, connection: 1)
  let creature =
    world_watch_support.next(
      received:,
      what: "a creature's 0x262",
      wanted: world_watch_support.appearance,
    )
  assert creature.unit_id == 2
    as "the creature stands under the unit id after the player's, which is 1"
  assert creature.creature_id == 73_464
    as "it is the spawn's Creature2 row, which the client refuses unless it loaded it"
  assert list.contains(
      creature.tail.stats,
      unit_fields.integer_stat(stat_id: 0, value: 52),
    )
    && list.contains(
      creature.tail.stats,
      unit_fields.integer_stat(stat_id: 10, value: 1),
    )
    as "stat 0 is Base Health 52.6205 truncated, and stat 10 the level"
  assert creature.tail.faction_id == 1441
    && creature.tail.base_faction_id == 1441
    as "the spawn's faction and base faction"
  assert creature.tail.display_info_id == 26_565
  let _unused =
    world_watch_support.creature_pid(time:, world:, run:, unit_id: 2, life: 2)
  world_support.stop(world:)
}

/// Proves the harness can fail: no player sees the spawn, so the map starts no
/// creature, and the wait for it ends at once instead of polling for ever.
pub fn a_creature_the_map_never_starts_fails_the_wait_for_it_at_once_naming_its_address_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = one_beast(time:, respawn_ms: 60_000)
  let run = world_watch_support.started(world)
  let ended =
    ask_support.ended_running(fn() {
      let _pid =
        world_watch_support.creature_pid(
          time:,
          world:,
          run:,
          unit_id: 2,
          life: 2,
        )
      Nil
    })
  let message = ask_support.panic_message(ask_support.raised(ended))
  assert string.contains(message, "the creature of unit 2 and life 2")
    && string.contains(message, "of the map 3460/0")
    as "the panic names the creature's address"
  assert string.contains(message, "quiet")
    as "and says the wait ended because the clock's participants are quiet"
  world_support.stop(world:)
}

/// A world of two Battle Beasts, at x 0 and x 100, whose maps and creatures take
/// their time from `time`.
fn two_beasts_timed(time time: driven_time.Time) -> World {
  world_support.start(
    time:,
    spawns: [
      spawn_support.battle_beast(number: 1, x: 0.0),
      spawn_support.battle_beast(number: 2, x: 100.0),
    ],
    respawn_ms: 60_000,
    idle_stop_ms: world_watch_support.idle_stop_ms,
    sweep_ms: world_watch_support.sweep_ms,
  )
}

pub fn a_map_run_that_ends_ends_its_creatures_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = two_beasts_timed(time:)
  let run = world_watch_support.started(world)
  let _received = world_support.connection(world:, id: 1)
  let _player = world_watch_support.join(run:, connection: 1)
  let first =
    world_watch_support.creature_pid(time:, world:, run:, unit_id: 2, life: 2)
  let second =
    world_watch_support.creature_pid(time:, world:, run:, unit_id: 3, life: 3)
  let ended = process.monitor(run.pid)
  process.kill(run.pid)
  let _reason =
    ask_support.ended(watched: ended, what: "the run to end when killed")
  let _first_ended =
    ask_support.ended(
      watched: process.monitor(first),
      what: "the first creature ended with its run",
    )
  let _second_ended =
    ask_support.ended(
      watched: process.monitor(second),
      what: "the second creature ended with its run",
    )
  world_support.stop(world:)
}

/// How many spawns stand in sight of the joining player: the densest point of the
/// world database holds 2,386 within sight (design 375, section 3). How long a Join
/// with this many takes is measured in the load run (`load/load_walk`),
/// not asserted here, where the suite's parallel tests share the machine.
const spawns_in_sight = 2400

/// A world whose one map has `spawns_in_sight` spawns around x 0 in sight of a
/// player standing at x 100, on the driven clock `time`.
fn crowded_world(time time: driven_time.Time) -> World {
  let spawns =
    list.repeat(Nil, spawns_in_sight)
    |> list.index_map(fn(_, index) {
      spawn_support.battle_beast(
        number: index + 1,
        x: int.to_float(index + 1) *. 0.4,
      )
    })
  world_support.start(
    time:,
    spawns:,
    respawn_ms: 60_000,
    idle_stop_ms: world_watch_support.idle_stop_ms,
    sweep_ms: world_watch_support.sweep_ms,
  )
}

pub fn a_join_with_2400_spawns_in_sight_is_answered_and_every_creature_started_and_found_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = crowded_world(time:)
  let run = world_watch_support.started(world)
  world_support.connection_that_keeps_nothing(world:, id: 1)
  let _player = world_watch_support.join(run:, connection: 1)
  let _last =
    world_watch_support.creature_pid(
      time:,
      world:,
      run:,
      unit_id: spawns_in_sight + 1,
      life: spawns_in_sight + 1,
    )
  assert list.length(world_support.creature_pids(world)) == spawns_in_sight
    as "a creature runs for each spawn in sight, each found at its address"
  world_support.stop(world:)
}

pub fn a_map_that_ends_while_its_burst_of_starts_runs_ends_every_creature_it_started_test() -> Nil {
  use <- owned_test.run(30_000)
  // Test 16: the Join is answered before its creatures start, so the map is killed
  // as soon as the first creature runs, with the burst of 2,400 starts under way;
  // every creature it did start watches the run and ends with it.
  let time = driven_time.new()
  let world = crowded_world(time:)
  let run = world_watch_support.started(world)
  world_support.connection_that_keeps_nothing(world:, id: 1)
  let _player = world_watch_support.join(run:, connection: 1)
  // This wait stays a poll, an exception to the driven waits: the test kills the map
  // while its burst is under way, an interleaving that `driven_time.wait_for` would
  // wait out (its barrier settles the map only after its whole Join step, so the kill
  // would land after all 2,400 starts). Step 2's code rule lists this test. The poll
  // ends when a creature runs, or when the map has taken its Join step, which runs
  // the burst, and still lists none: then no creature will start and the test fails.
  let verdicts = process.new_subject()
  let _settler =
    process.spawn(fn() {
      let _map = mailbox_support.settled(run.pid)
      process.send(verdicts, Nil)
    })
  event_wait.until("the first creature of the burst runs", fn() {
    world_support.creature_pids(world) != []
    || already_there.look(
      verdicts,
      because: "each poll of this until looks again, and the settler sends once the map has taken its Join step",
    )
    == Ok(Nil)
  })
  assert world_support.creature_pids(world) != []
    as "the map took its Join step and no creature of the burst started"
  let ended = process.monitor(run.pid)
  process.kill(run.pid)
  let _reason = ask_support.ended(watched: ended, what: "the killed run to end")
  // The map's requests to the creature supervisor were in that local process's queue
  // before the map ended (a local send to a process on the same node is queued when
  // the send returns), and the map's end reaches this test after its last send, so
  // the supervisor lists them before it answers this one.
  list.each(world_support.creature_pids(world), fn(pid) {
    let _reason =
      ask_support.ended(
        watched: process.monitor(pid),
        what: "a creature the map started ended with its run",
      )
    Nil
  })
  world_support.stop(world:)
}

/// The summon of Creature2 `creature_id` by the connection's player, answered
/// with the unit id the creature starts under once the clock passes the summon's
/// timer.
fn summon(
  time time: driven_time.Time,
  run run: MapProcess,
  connection connection: Int,
  creature_id creature_id: Int,
) -> Int {
  let replies = process.new_subject()
  let assert Ok(_sent) =
    service.call_subject(
      run.subject,
      map_message.Summon(
        unit: world_watch_support.address_of(run:, connection:),
        creature_id: Creature2Id(creature_id),
        level: None,
      ),
      fn(answer) { process.send(replies, answer) },
    )
    as "the summon reached the map"
  // The map answers when the summon's timer of 0 ms fires.
  driven_time.advance(time:, ms: 0)
  let answer =
    open_wait.received(from: replies, what: "the map's answer to the summon")
  let assert map_message.Summoned(unit_id:) = answer
    as "the map answered the summon: the creature started"
  unit_id
}

pub fn a_summoned_creature_runs_under_the_creature_supervisor_and_sends_its_0x262_at_the_players_place_test() -> Nil {
  use <- owned_test.run(30_000)
  // A summon is rebuilt in the creature's start from the summon the map checked
  // (`server` `spawn_of_start`), so the creature's 0x262 is the Creature2 row's,
  // at the player's place (the join's: x 100, y 0, z 0, whose float32 bits are
  // 1120403456, 0 and 0). The Dagun is Creature2 73465: faction 1442, display
  // 26578 (`spawn_support`, held to the client's rows by `character_tables_test`).
  let time = driven_time.new()
  let world = no_spawns(time:)
  let run = world_watch_support.started(world)
  let received = world_support.connection(world:, id: 1)
  let player = world_watch_support.join(run:, connection: 1)
  let unit_id = summon(time:, run:, connection: 1, creature_id: 73_465)
  assert unit_id != player as "the creature has a unit id of its own"
  let creature =
    world_watch_support.next(
      received:,
      what: "the summoned creature's 0x262",
      wanted: world_watch_support.appearance,
    )
  assert creature.unit_id == unit_id && creature.creature_id == 73_465
    as "the 0x262 is of the creature the answer names"
  assert creature.tail.faction_id == 1442
    && creature.tail.base_faction_id == 1442
    && creature.tail.display_info_id == 26_578
    as "the Creature2 row's faction and the first entry of its display group"
  assert list.contains(
    creature.tail.movement_commands,
    start_movement.Position(unit_position_command.UnitPositionCommand(
      x: 1_120_403_456,
      y: 0,
      z: 0,
      blends: 0,
    )),
  )
    as "it stands where the player does"
  let _pid =
    world_watch_support.creature_pid(time:, world:, run:, unit_id:, life: 2)
  world_support.stop(world:)
}

pub fn a_summoned_creature_that_crashes_under_its_supervisor_is_gone_to_the_players_test() -> Nil {
  use <- owned_test.run(30_000)
  // That no creature stands there again is the map rule's (`map_summon_test`):
  // a negative cannot be waited for.
  let time = driven_time.new()
  let world = no_spawns(time:)
  let run = world_watch_support.started(world)
  let received = world_support.connection(world:, id: 1)
  let _player = world_watch_support.join(run:, connection: 1)
  let unit_id = summon(time:, run:, connection: 1, creature_id: 73_465)
  let _first =
    world_watch_support.next(
      received:,
      what: "the creature's 0x262",
      wanted: world_watch_support.appearance,
    )
  process.kill(world_watch_support.creature_pid(
    time:,
    world:,
    run:,
    unit_id:,
    life: 2,
  ))
  let gone =
    world_watch_support.next(
      received:,
      what: "Gone for the summoned creature",
      wanted: fn(message) {
        case message {
          ForUnit(sent: SentByMap(map_message.Gone(unit_id:)), ..) ->
            Ok(unit_id)
          ForUnit(..) | Marker -> Error(Nil)
        }
      },
    )
  assert gone == unit_id
    as "the map speaks of the unit once its owner has ended, as for a stored spawn's"
  world_support.stop(world:)
}

// ---- a property modifier a player's cast puts on a creature ----

// ---- a thrown creature, seen by a watching client ----

// ---- a despawn a player's cast puts on a creature ----

/// The despawn row the plan reads from planted columns of one of the client's rows
/// (`table_rows -- Spell4Effects 56028 99864 119478`), each aimed at the target
/// (targetFlags 2) and planted under the client's id on the spell tree the plan tests
/// build on, which holds none of them. No Proxy or Proc row of the client's tables starts
/// 30600, so it is a quest spell's row planted for the test, not a route a player has
/// (the aimed shortcut press is the route, `cast_shortcut_test.an_aimed_shortcut_press_despawns_its_target_creature_after_the_go_test`): 56028 (Spell4 30600, "Q5511 Falkrin Whirlwind
/// (Quest Flavor)": delayTime 4000, phaseFlags 1, dataBits04 and dataBits05 1, orderIndex
/// 1), 99864 (Spell4 43559, delayTime 0, every phase) and 119478 (Spell4 50224, delayTime
/// 3000, every phase). 56024, the throw beside 56028, is left out: it is another effect
/// of the spell, whose throw `a_knockback_spell_on_a_creature_shows_its_flight_to_a_watching_client_test`
/// carries through the same processes.
fn despawn_row(
  id id: Int,
  delay_ms delay_ms: Int,
  phase_flags phase_flags: Int,
  columns columns: List(#(String, planted_table.Cell)),
) -> spell_plan.Despawn {
  let assert Ok(planned) =
    spell_tables.planned_strike(
      rows: spell_tables.rows_with_effect(
        effect: spell_tables.effect_row_with(
          id:,
          effect_type: 97,
          target_flags: 2,
          columns: [
            #("delayTime", Integer(delay_ms)),
            #("phaseFlags", Integer(phase_flags)),
            ..columns
          ],
        ),
      ),
    )
  let assert [row] =
    spell_plan.payloads(spell: planned, as_kind: spell_plan.as_despawn)
    as "the plan reads the planted row as one despawn"
  assert row.delay_ms == delay_ms && row.effect_id == Spell4EffectsId(id)
    as "with the row's own delay"
  row
}

/// The effects of the go of a spell with this despawn row, pressed at `struck_at_ms` and
/// answered at `went_at_ms` with the creature `unit_id` the round hit in `life`. The row
/// aimed at the target (targetFlags 2) runs in a child that a Proxy planted by the test
/// starts on each unit the go struck, so its primary target is that unit, as the throw's
/// row does in `a_knockback_spell_on_a_creature_shows_its_flight_to_a_watching_client_test`;
/// no client row starts 30600 so, and an aimed shortcut press gives its pressed unit as
/// the primary target itself (`cast.aimed_in_range`).
fn quest_go(
  row row: spell_plan.Despawn,
  unit_id unit_id: Int,
  life life: Int,
  struck_at_ms struck_at_ms: Int,
  went_at_ms went_at_ms: Int,
) -> List(cast_state.Effect) {
  world_watch_support.effects_of_a_go_on_creatures(
    kind: spell_plan.DespawnEffect(row),
    units: [#(unit_id, life)],
    struck_at_ms:,
    went_at_ms:,
  )
}

/// What the caster's connection did with one effect of a go.
type Done {
  Wrote(message_id: Int)
  Told(unit_id: Int)
}

/// What the caster's connection does with the go's effects, in their order, as
/// `genesis_prime/unit/spell/casting` and the server carry them out: each frame
/// is written, and each removal is told to the creature by its address as a
/// `Despawn`, to the map. Returns what it did, in order.
fn carried_out(
  run run: MapProcess,
  effects effects: List(cast_state.Effect),
) -> List(Done) {
  list.flat_map(effects, fn(effect) {
    case effect {
      cast_state.Send(frame:) -> [Wrote(message_id: frame.message_id)]
      cast_state.CreatureDespawns(unit_id:, life:, went_at_ms:, delay_ms:) -> {
        world_watch_support.told_creature(
          run:,
          unit_id:,
          life:,
          payload: map_message.Despawn(delay_ms:, went_at_ms:),
        )
        [Told(unit_id:)]
      }
      _ -> []
    }
  })
}

/// The quest spell's go on the watched beast, whose round opened at the clock's time and
/// whose go comes 250 ms later, so a delay that ran from the round's opening would
/// remove the beast early. Returns what the connection did.
fn quest_go_on(
  watched watched: world_watch_support.Watched,
  row row: spell_plan.Despawn,
) -> List(Done) {
  let #(struck_at_ms, went_at_ms) =
    world_watch_support.times_of_a_go_after_250_ms(watched:)
  let done =
    carried_out(
      run: watched.run,
      effects: quest_go(
        row:,
        unit_id: watched.beast.unit_id,
        life: 2,
        struck_at_ms:,
        went_at_ms:,
      ),
    )
  // The tell is taken before the clock moves, so the timer it starts is due at the go's
  // time plus the delay.
  driven_time.settled(watched.pid)
  done
}

/// What the player's connection tells the map at the go of an activation that used the
/// creature `unit_id` of `life`, which its picture holds, when the spell's despawn row waits
/// `delay_ms`: the connection's own handling of the effect (`casting.cast_effects`), its tells
/// to the map sent as connection 1 sends them. Returns how many tells the map took.
fn used_unit_removal_told(
  watched watched: world_watch_support.Watched,
  unit_id unit_id: Int,
  life life: Int,
  delay_ms delay_ms: Int,
) -> Int {
  let went_at_ms = world_watch_support.clock_ms(time: watched.time)
  let picture =
    dict.from_list([
      #(
        unit_id,
        shown.ShownCreature(
          spawn_id: SpawnId(1),
          creature_id: Creature2Id(watched.beast.creature_id),
          faction_id: 0,
          checklist_index: 0,
          path: creature_path.Standing(at: place_support.at(
            world_id: 3460,
            world_zone_id: 6009,
            x: 5.0,
            y: 0.0,
            z: 0.0,
          )),
          life:,
          alive: True,
          hit_radius: 3.0,
          attackable: Attackable(exile: True, dominion: True),
          hostile_to: Hostile(exile: False, dominion: False),
          in_combat: False,
          held: [],
          unit_states: [],
          face: None,
          faced_yaw: None,
          area_pickable: True,
        ),
      ),
    ])
  let #(_, outs) =
    casting.cast_effects(
      entered: unit_state.State(
        ..unit_take_support.entered(),
        address: world_watch_support.address_of(run: watched.run, connection: 1),
        shown: picture,
      ),
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      effects: [cast_state.UsedUnitDespawns(unit_id:, went_at_ms:, delay_ms:)],
    )
  let told =
    list.filter_map(outs, fn(out) {
      case out {
        unit_out.TellMap(request:) -> unit_tell.told_to_the_map(request:)
        _ -> Error(Nil)
      }
    })
  list.each(told, fn(told) {
    let _sent =
      service.tell_subject(watched.run.subject, map_message.Tells(told))
    Nil
  })
  list.length(told)
}

pub fn a_despawn_told_for_a_live_creature_reaches_its_process_as_despawn_test() -> Nil {
  use <- owned_test.run(60_000)
  // The removal of a unit a player's activation used is told as the removal a strike's go
  // tells: the map passes `Despawn` with the delay (900 ms, the despawn row of Spell4 49908)
  // and the go's time to the creature, which leaves its viewers once the delay has passed.
  let watched = world_watch_support.watched_by_two(respawn_ms: 60_000)
  assert used_unit_removal_told(
      watched:,
      unit_id: watched.beast.unit_id,
      life: 2,
      delay_ms: 900,
    )
    == 1
    as "the connection tells the map the removal of a creature its picture holds, once"
  driven_time.settled(watched.pid)
  assert world_watch_support.removals_waiting(received: watched.viewer) == 0
    as "nothing leaves before the delay has passed"
  driven_time.advance(time: watched.time, ms: 900)
  world_watch_support.left_sight(
    received: watched.viewer,
    what: "the removal of the used creature",
  )
  world_watch_support.left_sight(
    received: watched.caster,
    what: "the removal of the used creature",
  )
  world_support.stop(world: watched.world)
}

pub fn a_despawn_told_for_a_unit_the_map_no_longer_holds_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // A unit the map holds no creature for (a unit id it never issued, and the life of a
  // creature that has ended) is told a removal: the map drops the tell, and the creature it
  // does hold is not removed by it.
  let watched = world_watch_support.watched_by_two(respawn_ms: 60_000)
  assert used_unit_removal_told(
      watched:,
      unit_id: watched.beast.unit_id + 1000,
      life: 2,
      delay_ms: 0,
    )
    == 1
    as "the connection tells the removal of a creature its picture still holds"
  assert used_unit_removal_told(
      watched:,
      unit_id: watched.beast.unit_id,
      life: 99,
      delay_ms: 0,
    )
    == 1
    as "and the removal of a life the map's creature is not"
  driven_time.settled(watched.pid)
  driven_time.advance(time: watched.time, ms: 900)
  assert world_watch_support.removals_waiting(received: watched.viewer) == 0
    as "no viewer saw a removal: the tells named a unit and a life the map does not hold"
  world_support.stop(world: watched.world)
}

pub fn a_creature_that_crashes_with_a_despawn_pending_is_gone_and_returns_new_test() -> Nil {
  use <- owned_test.run(60_000)
  // The map's crash row for a creature (`map.creature_ended`): the players are sent `Gone`
  // and the spawn returns as a new unit after the respawn time, whatever the creature's
  // life was doing. Here the despawn is pending when it crashes, and then the returned
  // creature crashes after it left the field.
  let respawn_ms = 1000
  let watched = world_watch_support.watched_by_two(respawn_ms:)
  let pending =
    despawn_row(id: 56_028, delay_ms: 4000, phase_flags: 1, columns: [
      #("orderIndex", Integer(1)),
    ])
  let _written = quest_go_on(watched:, row: pending)
  process.kill(watched.pid)
  let gone =
    world_watch_support.next(
      received: watched.caster,
      what: "Gone for the creature with a despawn pending",
      wanted: world_watch_support.gone_unit,
    )
  assert gone == watched.beast.unit_id
    as "the map speaks of the unit once its owner has ended"
  // `Gone` is sent before the restart timer starts (`map.waiting_for_restart`): the
  // advance's barrier waits for the map to finish that step.
  driven_time.advance(time: watched.time, ms: respawn_ms)
  let returned =
    world_watch_support.next(
      received: watched.caster,
      what: "the returned creature's 0x262",
      wanted: world_watch_support.appearance,
    )
  assert returned.unit_id != watched.beast.unit_id
    && returned.creature_id == watched.beast.creature_id
    as "the spawn returns as a new unit, which is the spawn's creature"
  // The despawn that was pending is lost with the creature it was told to: the new unit
  // stands past the old due time.
  driven_time.advance(time: watched.time, ms: 4000)
  assert world_watch_support.removals_waiting(received: watched.caster) == 0
    as "the caster is never sent a removal for the returned creature"
  // The returned creature leaves the field by a despawn of delay 0 and then crashes. Its
  // life is the map's next watch, 4: watch 1 is the first player's, 2 the first beast's
  // and 3 the second player's (the module doc, on the map's watches).
  let second =
    world_watch_support.creature_pid(
      time: watched.time,
      world: watched.world,
      run: watched.run,
      unit_id: returned.unit_id,
      life: 4,
    )
  let now_ms = world_watch_support.clock_ms(time: watched.time)
  let _written =
    carried_out(
      run: watched.run,
      effects: quest_go(
        row: despawn_row(id: 99_864, delay_ms: 0, phase_flags: -1, columns: []),
        unit_id: returned.unit_id,
        life: 4,
        struck_at_ms: now_ms,
        went_at_ms: now_ms,
      ),
    )
  world_watch_support.left_sight(
    received: watched.caster,
    what: "the removal of the returned creature",
  )
  driven_time.settled(second)
  process.kill(second)
  let gone =
    world_watch_support.next(
      received: watched.caster,
      what: "Gone for the creature that was despawned",
      wanted: world_watch_support.gone_unit,
    )
  assert gone == returned.unit_id
    as "a despawned creature that crashes is gone to the players as one that stands is"
  driven_time.advance(time: watched.time, ms: respawn_ms)
  let again =
    world_watch_support.next(
      received: watched.caster,
      what: "the 0x262 of the spawn's third creature",
      wanted: world_watch_support.appearance,
    )
  assert again.unit_id != returned.unit_id
    && again.creature_id == watched.beast.creature_id
    as "the spawn returns once more as a new unit"
  world_support.stop(world: watched.world)
}

// A creature's special through its process: a Rootbrute Grimspore's Earthen Roar (Spell4 55317)
// on the client's own rows for Creature2 12212, 13118 and 13549, built as the load builds a
// creature (`spawn_support.special_creature`). The player's connection is the world's subject for
// it, so a message the connection would write is the message it is sent, and every wait is for
// the driven clock.

/// The Rootbrute Grimspore `creature_id` that casts Earthen Roar.
fn roaring_rootbrute(creature_id creature_id: Int) -> creature_spawn.Spawn {
  spawn_support.special_creature(number: 1, creature_id:, spell4_id: 55_317)
}

/// A world of the one creature `creature`, on `time`.
fn roaring_world(
  time time: driven_time.Time,
  creature creature: creature_spawn.Spawn,
) -> World {
  world_support.start(
    time:,
    spawns: [creature],
    respawn_ms: 60_000,
    idle_stop_ms: 60_000,
    sweep_ms: 60_000,
  )
}

/// A player's strike on the creature from `connection`, standing at `x`, with one blow of
/// `damage`, as a caster's connection tells it.
fn struck_from(
  run run: MapProcess,
  connection connection: Int,
  unit_id unit_id: Int,
  x x: Float,
  damage damage: Int,
  cast_id cast_id: Int,
) -> Nil {
  struck_with_states(
    run:,
    connection:,
    unit_id:,
    x:,
    damage:,
    cast_id:,
    controls: [],
  )
}

/// The same strike carrying these crowd-control states.
fn struck_with_states(
  run run: MapProcess,
  connection connection: Int,
  unit_id unit_id: Int,
  x x: Float,
  damage damage: Int,
  cast_id cast_id: Int,
  controls controls: List(strike_tell.ControlTell),
) -> Nil {
  let assert creature.Strike(tell:) =
    world_watch_support.strike_message(
      from: world_watch_support.address_of(run:, connection:),
      unit_id:,
      damage_type: 3,
      damage:,
      cast_id:,
      occasion: strike_tell.AtGo(phase: 0),
    )
  let payload =
    map_message.Strike(
      tell: strike_tell.Strike(
        ..tell,
        from: step.Unit(world_watch_support.address_of(run:, connection:)),
        striker: strike_tell.PlayerStriker(
          unit_id: connection * 10,
          place: place_support.at(
            world_id: 3460,
            world_zone_id: 5967,
            x:,
            y: 0.0,
            z: 0.0,
          ),
          seq: 1,
          hit_radius: place_support.player_hit_radius,
          dead: False,
          rolls: hit.Rolls(crit: 0.5, deflect: 0.5, glance: 0.5),
        ),
        controls:,
      ),
    )
  world_watch_support.told_creature_by(
    run:,
    connection:,
    unit_id:,
    life: 2,
    payload:,
  )
}

/// The next cast start the connection was sent, the creature's 0x7ff.
fn next_cast_started(
  received received: Subject(Message),
) -> spell_started.SpellStarted {
  world_watch_support.next(
    received:,
    what: "the creature's 0x7ff",
    wanted: fn(message) {
      case message {
        ForUnit(
          sent: SentByPeer(PeerNews(news: unit_news.CastStarted(start:), ..)),
          ..,
        ) -> Ok(start)
        ForUnit(..) | Marker -> Error(Nil)
      }
    },
  )
}

/// The go the message is, the creature's 0x7f4, when it is one.
fn cast_went(message: Message) -> Result(spell_go.SpellGo, Nil) {
  case message {
    ForUnit(sent: SentByPeer(PeerNews(news: unit_news.CastWent(go:), ..)), ..) ->
      Ok(go)
    ForUnit(..) | Marker -> Error(Nil)
  }
}

/// The next go the connection was sent, the creature's 0x7f4.
fn next_cast_went(received received: Subject(Message)) -> spell_go.SpellGo {
  world_watch_support.next(
    received:,
    what: "the creature's 0x7f4",
    wanted: cast_went,
  )
}

/// The strike the creature told the connection's player to take: its key.
fn next_strike_told(received received: Subject(Message)) -> strike_tell.Key {
  world_watch_support.next(
    received:,
    what: "the creature's strike",
    wanted: world_watch_support.strike_told,
  )
}

/// Everything the world sent the connection `id` that a message `wanted` takes, once the
/// marker through the connection has come back (`world_support.sent_before_the_marker`).
fn sent_so_far(
  world world: World,
  id id: Int,
  received received: Subject(Message),
  wanted wanted: fn(Message) -> Result(a, Nil),
) -> List(a) {
  world_support.sent_before_the_marker(world:, id:, received:)
  |> list.filter_map(wanted)
}

/// The cast news of the creature among what the connection has been sent so far.
fn cast_news(message: Message) -> Result(String, Nil) {
  creature_news_support.named_among(names: ["0x7ff", "0x7f4", "0x7fe", "0x7f9"])(
    message,
  )
}

/// The answer of a fighter the strike hit, as its connection's hit rule gives it
/// (genesis_prime/unit/life/player_life): one damage description for the special's damage effect
/// `spell4_effects_id`.
fn hit_answer(
  key key: strike_tell.Key,
  spell4_effects_id spell4_effects_id: Int,
) -> creature.Message {
  creature.StrikeAnswered(answered: Answered(
    key:,
    outcome: Landed(
      descriptions: [
        hit.Description(
          spell4_effects_id:,
          delay_ms: 0,
          damage: cast_support.landed_damage(
            amount: 21,
            killed: 0,
            combat_result: combat_result.Hit,
            damage_type: damage_type.Physical,
          ),
        ),
      ],
      controls: [],
      armor_removed: 0,
      gates_passed: [],
    ),
  ))
}

/// A world with the roaring creature struck by player 1 (unit 10) standing on it, the
/// player's connection, the creature's process and the clock, with the strike taken.
type Roaring {
  Roaring(
    time: driven_time.Time,
    world: World,
    run: MapProcess,
    received: Subject(Message),
    pid: Pid,
    unit_id: Int,
    damage_effects_id: Int,
  )
}

/// The fight of Earthen Roar, whose damage effect is Spell4Effects 131967.
fn roaring_fight() -> Roaring {
  rootbrute_fight(creature_id: 12_212)
}

/// The fight of Earthen Roar with the Rootbrute Grimspore `creature_id`.
fn rootbrute_fight(creature_id creature_id: Int) -> Roaring {
  fight_of(
    creature: roaring_rootbrute(creature_id:),
    damage_effects_id: 131_967,
    x: 0.0,
  )
}

/// A fight with `creature`, whose special's damage effect is the row `damage_effects_id`.
fn fight_of(
  creature creature: creature_spawn.Spawn,
  damage_effects_id damage_effects_id: Int,
  x x: Float,
) -> Roaring {
  let time = driven_time.new()
  let world = roaring_world(time:, creature:)
  let run = world_watch_support.started(world)
  let received = world_support.connection(world:, id: 1)
  let _player = world_watch_support.join(run:, connection: 1)
  let first =
    world_watch_support.next(
      received:,
      what: "the creature's 0x262",
      wanted: world_watch_support.appearance,
    )
  let pid =
    world_watch_support.creature_pid(
      time:,
      world:,
      run:,
      unit_id: first.unit_id,
      life: 2,
    )
  struck_from(
    run:,
    connection: 1,
    unit_id: first.unit_id,
    x:,
    damage: 5,
    cast_id: 1,
  )
  driven_time.settled(pid)
  Roaring(
    time:,
    world:,
    run:,
    received:,
    pid:,
    unit_id: first.unit_id,
    damage_effects_id:,
  )
}

/// The player's answer to the creature's strike of `key`, told to the map by the player's
/// connection as it tells it, for the creature of life 2 (`hit_answer`).
fn answer_through_the_map(
  roaring roaring: Roaring,
  key key: strike_tell.Key,
) -> Nil {
  let assert creature.StrikeAnswered(answered:) =
    hit_answer(key:, spell4_effects_id: roaring.damage_effects_id)
    as "the hit answer is a strike's answer"
  world_watch_support.told_creature(
    run: roaring.run,
    unit_id: roaring.unit_id,
    life: 2,
    payload: map_message.StrikeAnswered(answered:),
  )
  driven_time.wait_until_quiet(roaring.time)
}

/// A fight of Earthen Roar taken to the moment the creature tells the player to take its
/// hit: the fight, the cast's start and the key of the strike.
fn at_the_hit() -> #(Roaring, spell_started.SpellStarted, strike_tell.Key) {
  let roaring = roaring_fight()
  driven_time.advance(time: roaring.time, ms: 1500)
  let start = next_cast_started(received: roaring.received)
  driven_time.advance(time: roaring.time, ms: 2500)
  let _first = next_cast_went(received: roaring.received)
  driven_time.advance(time: roaring.time, ms: 500)
  #(roaring, start, next_strike_told(received: roaring.received))
}

/// The phase and the targeted units of each go the connection was sent so far.
fn gos_so_far(roaring roaring: Roaring) -> List(#(Int, List(Int))) {
  sent_so_far(
    world: roaring.world,
    id: 1,
    received: roaring.received,
    wanted: cast_went,
  )
  |> list.map(fn(go) {
    #(go.phase, list.map(go.targets, fn(target) { target.unit_id }))
  })
}

pub fn an_answer_that_reaches_the_creature_after_its_round_closed_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  // The creature's strike round for the player waits `strike_tell.deadline_ms` for the
  // answer. The player's answer reaches the creature only through the map, which reads no
  // clock and keeps no deadline: an answer in time closes the round by the answer, and an
  // answer the test sends after the deadline finds the round closed by it. (An answer the
  // map holds in its queue past the deadline is the same input to the creature; holding it
  // there is the load gate's planted run, since the driven clock's barrier cannot pass a
  // suspended map.)
  let #(in_time, _, key) = at_the_hit()
  answer_through_the_map(roaring: in_time, key:)
  assert gos_so_far(roaring: in_time) == [#(1, [10])]
    as "the answer through the map in time closes the round by the answer: the go lists the player"
  world_support.stop(world: in_time.world)
  let #(late, _, key) = at_the_hit()
  driven_time.advance(time: late.time, ms: strike_tell.deadline_ms)
  assert gos_so_far(roaring: late) == [#(1, [])]
    as "the deadline closes the round of an answer not yet sent: the go leaves the player out"
  answer_through_the_map(roaring: late, key:)
  assert gos_so_far(roaring: late) == []
    as "the late answer, taken by the creature after the round closed, changes nothing: no second go"
  assert sent_so_far(
      world: late.world,
      id: 1,
      received: late.received,
      wanted: cast_news,
    )
    == []
    as "and no other cast news follows it"
  world_support.stop(world: late.world)
}
