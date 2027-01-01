//// A Soldier holdout in the real map rule with the creatures it brings. Expected values
//// come from these places.
//// - A participant is in the ring of an attacker of its event within 55 m of the
////   attacker's place, the server's leash (`leash_range`), and everyone else within the
////   aggro range of 10 m.
//// - A new creature takes the players of its start's ring and attacks them; a creature
////   that walks home attacks the players it still counts as near (`genesis_prime/unit/
////   creature/creature_fight`), and only a `Withdrew` takes one out.
//// - Creature2 17974 is an attacker of 4023, of Faction2 811, hostile to the Exiles (167).
//// - The starter stands as spawn 1 at x 0.

import data/world/terrain_support
import genesis_prime/data/message/soldier_event_mode.{InitialDelay}
import genesis_prime/data/message/soldier_event_result.{ScriptCancel, Success}
import genesis_prime/data/table/id.{Creature2Id, PathSoldierEventId}
import genesis_prime/data/world/soldier_event.{type Event}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message.{SoldierEnded, SoldierStatus} as map_message
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/step/step.{
  type QuietServiceStep, OwnEvent, ServiceTimerFired, Started, Told,
}
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/root/server
import gleam/dict
import gleam/list
import gleam/option.{Some}
import map/map_support
import shared/creature/spawn_support
import support/fixture_tables
import support/map_player_support
import support/map_spawn_support as spawns
import support/owned_key
import support/place_support
import support/public_event_support
import support/soldier_event_support as support
import tools/owned_test

const event_id = 92

const exile = 167

/// The press of the starter, the time of the first wave and the event's limit.
const pressed_ms = 10_000

const wave_ms = 13_000

const limit_ms = 190_000

/// Event 92 with one wave of an attacker at each of these places.
fn holdout(at xs: List(Float)) -> Event {
  holdout_of(list.map(xs, fn(x) { #(17_974, x) }))
}

/// Event 92 with one wave of these attackers, each a creature at its place.
fn holdout_of(attackers: List(#(Int, Float))) -> Event {
  support.event(
    tables: fixture_tables.shared(),
    id: event_id,
    starter: 17_748,
    waves: [
      support.wave(
        1,
        list.map(attackers, fn(one) {
          support.attacker(creature_id: one.0, x: one.1)
        }),
      ),
    ],
  )
}

fn standing(event: Event) -> State {
  let state =
    map_support.on_tables_with_summons(
      tables: support.tables(base: fixture_tables.shared(), events: [event]),
      spawns: [spawn_support.battle_beast(number: 1, x: 0.0)],
      kinds: spawns.default_kinds(),
      summons: spawn_support.summon_checks_with_the_skeledroids_hostile(),
    )
  spawns.feed(state:, at_ms: spawns.started_at_ms, event: OwnEvent(Started)).0
}

/// The same map with the starter, spawn 1, as a static object, as Creature2 20727 stands.
fn standing_object(event: Event) -> State {
  let state =
    map_support.on_tables_with_objects(
      tables: support.tables(base: fixture_tables.shared(), events: [event]),
      spawns: [],
      objects: [
        spawn_support.holoring(
          number: 1,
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
  spawns.feed(state:, at_ms: spawns.started_at_ms, event: OwnEvent(Started)).0
}

pub fn a_press_of_a_starter_that_is_a_static_object_starts_its_event_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = entered(standing_object(holdout(at: [5.0])), 1, 0.0)
  let #(_, wave) = first_wave(state)
  assert list.length(spawns.starts(wave)) == 1
    as "the press starts the event, whose wave brings its creature"
}

/// An Exile in the map at `x`, its client ready.
fn entered(state: State, connection: Int, x: Float) -> State {
  let #(state, _) =
    spawns.join_of_faction(
      state:,
      at_ms: 6000,
      connection:,
      x:,
      faction_id: exile,
    )
  spawns.ready(state:, at_ms: 6000, connection:).0
}

fn press(
  state: State,
  at_ms: Int,
  connection: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(map_message.SoldierPressed(
          from: map_support.unit(state:, connection:),
          event_id: PathSoldierEventId(event_id),
          starter: SpawnId(1),
        )),
      ),
    ),
  )
}

/// The firing, at `at_ms`, of the timer the step started to run for `after_ms`.
fn fired(
  state: State,
  taken: QuietServiceStep(map_message.Outgoing),
  after_ms: Int,
  at_ms: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let assert Ok(#(number, _)) =
    list.find(spawns.timers(taken), fn(timer) { timer.1 == after_ms })
    as "the step started the event's timer"
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(ServiceTimerFired(timer: step.TimerId(number))),
  )
}

/// Connection 1's press, and the step of the first wave.
fn first_wave(
  state: State,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(state, pressed) = press(state, pressed_ms, 1)
  fired(state, pressed, wave_ms - pressed_ms, wave_ms)
}

/// The map with the Exile of connection 1 at x 0 at the first wave of an event of one
/// attacker at `x`, with the start of that attacker's creature.
fn with_one(x: Float) -> #(State, step.CreatureStart) {
  with_one_of(17_974, x)
}

/// `with_one` with an attacker of this creature.
fn with_one_of(creature_id: Int, x: Float) -> #(State, step.CreatureStart) {
  let state = entered(standing(holdout_of([#(creature_id, x)])), 1, 0.0)
  let #(state, wave) = first_wave(state)
  let assert [#(_, start)] = spawns.starts(wave)
    as "the wave brings its creature"
  #(state, start)
}

/// What the step tells the creature of this unit of the rings.
fn told_the_attacker(
  taken: QuietServiceStep(map_message.Outgoing),
  unit_id: Int,
) -> List(String) {
  list.filter_map(spawns.ring_sends(taken), fn(sent) {
    case sent.0 == unit_id {
      True -> Ok(sent.1)
      False -> Error(Nil)
    }
  })
}

fn ended(
  result: soldier_event_result.SoldierEventResult,
) -> map_message.Notice {
  map_message.SoldierEvent(SoldierEnded(
    event_id: PathSoldierEventId(event_id),
    result:,
  ))
}

pub fn an_attacker_brought_far_out_attacks_the_participants_test() -> Nil {
  use <- owned_test.run(10_000)
  let state = entered(entered(standing(holdout(at: [47.0])), 1, 0.0), 2, 1.0)
  let #(_, wave) = first_wave(state)
  let assert [#(_, start)] = spawns.starts(wave)
    as "the wave brings its creature"
  assert spawns.ring_of(start:) == [1]
    as "47 m away for the participant; 46 m is out of reach of the other"
}

pub fn an_attacker_that_went_home_attacks_a_participant_again_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, step.CreatureStart(unit_id:, ..)) = with_one(47.0)
  let #(state, there) =
    spawns.move_to(state:, at_ms: 20_000, connection: 1, place: spawns.at(47.0))
  let #(_, past) =
    spawns.move_to(state:, at_ms: 21_000, connection: 1, place: spawns.at(70.0))
  assert list.append(
      told_the_attacker(there, unit_id),
      told_the_attacker(past, unit_id),
    )
    == []
    as "23 m past its place the participant still counts as near"
}

pub fn a_dropped_player_is_not_attacked_again_from_home_test() -> Nil {
  use <- owned_test.run(10_000)
  // An attacker of a Hostile faction and one of a Neutral faction (Creature2 31023,
  // Faction2 538).
  use creature_id <- list.each([17_974, tunnelweb])
  let #(state, step.CreatureStart(unit_id:, ..)) =
    with_one_of(creature_id, 47.0)
  // 81 m from the starter, 34 m from the attacker's place.
  let #(_, out) =
    spawns.move_to(state:, at_ms: 20_000, connection: 1, place: spawns.at(81.0))
  assert told_the_attacker(out, unit_id) == ["Withdrew by 1"]
}

/// The Tunnelweb Creepling, Creature2 31023: its Faction2 538 is Neutral to both player
/// factions.
const tunnelweb = 31_023

/// The Skeledroid Scrapper, Creature2 26326: its uiFlags 0x4020 make the client refuse a
/// player's target at it.
const scrapper = 26_326

pub fn an_events_attacker_takes_a_participant_its_faction_is_neutral_to_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, start) = with_one_of(tunnelweb, 47.0)
  assert spawns.ring_of(start:) == [1]
}

pub fn an_events_attacker_the_client_cannot_target_takes_a_participant_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, start) = with_one_of(scrapper, 47.0)
  assert spawns.ring_of(start:) == [1]
  let assert spawn_source.OfEvent(summoned:, duty: spawn_source.Attacker) =
    start.spawn
    as "the creature is started as an event's attacker"
  assert summoned.creature_id == Creature2Id(scrapper)
}

pub fn a_neutral_attacker_leaves_a_player_outside_the_event_alone_test() -> Nil {
  use <- owned_test.run(10_000)
  // Player 2 stands on the attacker's place and has pressed nothing.
  let state =
    entered(entered(standing(holdout_of([#(tunnelweb, 5.0)])), 1, 0.0), 2, 5.0)
  let #(state, wave) = first_wave(state)
  let assert [#(_, start)] = spawns.starts(wave)
    as "the wave brings its creature"
  assert spawns.ring_of(start:) == [1] as "the participant alone"
  let #(_, nearer) =
    spawns.move_to(state:, at_ms: 20_000, connection: 2, place: spawns.at(6.0))
  assert told_the_attacker(nearer, start.unit_id) == []
}

pub fn the_same_kind_outside_an_event_takes_no_one_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    entered(standing(holdout_of([#(tunnelweb, 5.0), #(scrapper, 6.0)])), 1, 0.0)
  let #(state, wave) = first_wave(state)
  assert list.map(spawns.starts(wave), fn(start) { spawns.ring_of(start.1) })
    == [[1], [1]]
    as "the event's two attackers take the participant"
  // The participant makes one of each kind by a command.
  use creature_id <- list.each([tunnelweb, scrapper])
  let #(_, made) =
    spawns.summon(state:, at_ms: 20_000, caller: 1, connection: 1, creature_id:)
  let assert [#(_, start)] = spawns.starts(made)
    as "the command makes its creature"
  assert spawns.ring_of(start:) == []
}

pub fn a_kill_in_a_map_with_no_public_event_counts_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, start) = with_one(5.0)
  // The attacker's run-only spawn: the event's timer took an id before it.
  let assert spawn_source.OfEvent(summoned:, ..) = start.spawn
  let SpawnId(number) = summoned.id
  let #(_, killed) =
    public_event_support.relay_kill(
      state:,
      at_ms: 20_000,
      spawn: number,
      connection: 1,
      creature_id: 17_974,
      faction_id: 811,
    )
  assert list.contains(
    map_player_support.notices_to(taken: killed, connection: 1),
    ended(Success),
  )
}

pub fn the_attackers_leave_at_the_end_test() -> Nil {
  use <- owned_test.run(10_000)
  let state = entered(standing(holdout(at: [5.0, 6.0])), 1, 0.0)
  let #(state, wave) = first_wave(state)
  let units = list.map(spawns.starts(wave), fn(start) { { start.1 }.unit_id })
  let #(_, over) = fired(state, wave, limit_ms - wave_ms, limit_ms)
  assert list.filter(spawns.creature_sends(over), fn(sent) {
      sent.1 == "Retire"
    })
    == list.map(units, fn(unit) { #(unit, "Retire") })
  assert list.length(units) == 2
}

pub fn a_logout_of_the_last_player_clears_the_event_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, step.CreatureStart(unit_id:, ..)) = with_one(5.0)
  let #(state, gone) = spawns.leave(state:, at_ms: 20_000, connection: 1)
  assert list.contains(spawns.creature_sends(gone), #(unit_id, "Retire"))
  let state = entered(state, 2, 0.0)
  let #(starter_unit_id, _) = spawns.creature_of(state:, spawn: 1)
  let #(_, again) = press(state, 30_000, 2)
  assert list.contains(
    map_player_support.notices_to(taken: again, connection: 2),
    map_message.SoldierEvent(
      SoldierStatus(
        event_id: PathSoldierEventId(event_id),
        event_unit_id: starter_unit_id,
        mode: InitialDelay,
        wave_index: 1,
        boss: False,
        stage_ms: 0,
        since_start_ms: 0,
        units: [],
      ),
    ),
  )
    as "the next press starts the event anew"
}

pub fn an_attacker_that_does_not_start_cancels_the_event_test() -> Nil {
  use <- owned_test.run(10_000)
  let state = entered(standing(holdout(at: [5.0, 6.0])), 1, 0.0)
  let #(state, wave) = first_wave(state)
  let assert [#(watch, _), #(_, other)] = spawns.starts(wave)
  let #(_, failed) =
    spawns.creature_not_started(
      state:,
      at_ms: 14_000,
      watch:,
      reason: "no process",
    )
  assert list.contains(
    map_player_support.notices_to(taken: failed, connection: 1),
    ended(ScriptCancel),
  )
  assert list.contains(spawns.creature_sends(failed), #(other.unit_id, "Retire"))
}

pub fn a_brought_creature_stands_on_its_worlds_ground_test() -> Nil {
  use <- owned_test.run(10_000)
  let ground = terrain_support.ground_at_origin(terrain_support.flat_file())
  let key = owned_key.new_fixture_key()
  content_terrain.put(key:, grounds: dict.from_list([#(3460, ground)]))
  let start =
    step.CreatureStart(
      map: spawns.ship,
      incarnation: 1,
      unit_id: 5,
      life: 1,
      spawn: spawn_source.RunOnly(spawn_source.Summoned(
        id: SpawnId(-1),
        creature_id: Creature2Id(17_974),
        level: Some(9),
        place: spawns.at(5.0),
      )),
      clock_origin_ms: 0,
      viewers: [],
      ring: [],
    )
  assert server.ground_of_start(spawns: key, wanted: start) == Some(ground)
}
