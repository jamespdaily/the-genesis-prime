//// A Soldier holdout in the real map rule with the creatures it brings. Expected values
//// come from these places.
//// - A participant is in the ring of an attacker of its event within 55 m of the
////   attacker's place, the server's leash (`leash_range`), and everyone else within the
////   aggro range of 10 m.
//// - A new creature takes the players of its start's ring and attacks them; a creature
////   that walks home attacks the players it still counts as near (`genesis_prime/unit/
////   creature/creature_fight`), and only a `Withdrew` takes one out.
//// - Creature2 17974 is an attacker of 4023, of Faction2 811, hostile to the Exiles (167).
//// - Event 293 is a Defend event whose first wave comes after 6000 ms: Creature2 35862 is a
////   unit it defends, whose faction is Hostile to the Exiles, and 31690 attacks it.
////   Creature2 33385, a defended unit of event 316, is Friendly to both player factions.
//// - A blow between a creature and a creature goes through the map, and only from an
////   attacker to a defended unit of one run of an event: the server's rule.
//// - The starter stands as spawn 1 at x 0.
//// - Creature2 20078, Commander Raxen, the starter of event 226, has no activate spell, and
////   35857 has one (Spell4 1817). That a talk starts an event is this server's guess.

import data/world/terrain_support
import genesis_prime/data/message/soldier_event_mode.{InitialDelay}
import genesis_prime/data/message/soldier_event_result.{ScriptCancel, Success}
import genesis_prime/data/table/id.{Creature2Id, PathSoldierEventId, Spell4Id}
import genesis_prime/data/world/soldier_event.{
  type Event, Defended, EachDefended, Event,
}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message.{SoldierEnded, SoldierStatus} as map_message
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{
  type QuietServiceStep, Effects, OwnEvent, ServiceTimerFired, Started,
}
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/root/server
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/creature_spawn.{type Spawn, Spawn}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import shared/creature/spawn_support
import support/fixture_tables
import support/map_player_support
import support/map_spawn_support as spawns
import support/owned_key
import support/place_support
import support/public_event_support
import support/soldier_event_support as support
import support/strike_record_support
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
  standing_with([event])
}

/// The map of the starter's spawn, with the events `events` stored.
fn standing_with(events: List(Event)) -> State {
  standing_at(spawn_support.battle_beast(number: 1, x: 0.0), events)
}

/// The started map whose one spawn is `starter`, with the events `events` stored.
fn standing_at(starter: Spawn, events: List(Event)) -> State {
  let state =
    map_support.on_tables_with_summons(
      tables: support.tables(base: fixture_tables.shared(), events:),
      spawns: [starter],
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
  support.entered(state:, connection:, x:, faction_id: exile)
}

fn press(
  state: State,
  at_ms: Int,
  connection: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  press_of(state, at_ms, connection, event_id)
}

fn press_of(
  state: State,
  at_ms: Int,
  connection: Int,
  event: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  support.press_starter(state:, at_ms:, connection:, event_id: event)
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

const defence_id = 293

/// A defended unit of event 293 and an attacker of it.
const defended_creature = 35_862

const raider = 31_690

/// The time the first wave of a Defend event pressed at `pressed_ms` comes.
const raid_ms = 16_000

/// Event 293 with one wave of an attacker at x 10 for each of `attackers`, which defends a
/// unit of each of these creatures, one at each metre from x 5.
fn defence(attackers attackers: Int, defended defended: List(Int)) -> Event {
  Event(
    ..support.event(
      tables: fixture_tables.shared(),
      id: defence_id,
      starter: 35_857,
      waves: [
        support.wave(
          0,
          list.repeat(support.attacker(creature_id: raider, x: 10.0), attackers),
        ),
      ],
    ),
    attacks: EachDefended,
    defended: list.index_map(defended, fn(creature_id, index) {
      Defended(
        creature_id: Creature2Id(creature_id),
        level: 12,
        place: spawns.at(5.0 +. int.to_float(index)),
        health_share: 0.71,
      )
    }),
  )
}

/// A Defend event pressed by connection 1 and at its first wave: the map, the step of the
/// press, and the creatures the press and the wave brought.
type Raid {
  Raid(
    state: State,
    pressed: QuietServiceStep(map_message.Outgoing),
    defended: List(step.CreatureStart),
    attackers: List(step.CreatureStart),
  )
}

fn started_by(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(step.CreatureStart) {
  list.map(spawns.starts(taken), fn(start) { start.1 })
}

fn raid(events events: List(Event)) -> Raid {
  let state = standing_with(events)
  let state = entered(entered(state, 1, 0.0), 2, 1.0)
  let #(state, pressed) = press_of(state, pressed_ms, 1, defence_id)
  let #(state, wave) = fired(state, pressed, raid_ms - pressed_ms, raid_ms)
  Raid(
    state:,
    pressed:,
    defended: started_by(pressed),
    attackers: started_by(wave),
  )
}

fn brought_address(start: step.CreatureStart) -> UnitAddress {
  unit_address.of_brought(
    map: spawns.ship,
    incarnation: 1,
    unit_id: start.unit_id,
  )
}

fn fed(
  state: State,
  message: map_message.Told,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  spawns.feed(
    state:,
    at_ms: 20_000,
    event: OwnEvent(step.Told(message: map_message.Tells(message))),
  )
}

/// A blow of the striker, as its attack tells it.
fn blow_of(striker: step.CreatureStart) -> strike_tell.Tell {
  strike_tell.Strike(
    key: strike_tell.Key(
      cast_id: 1,
      occasion: strike_tell.AtGo(phase: 0),
      unit_id: striker.unit_id,
    ),
    from: step.Creature(
      map: spawns.ship,
      incarnation: 1,
      unit_id: striker.unit_id,
      life: striker.life,
    ),
    striker: strike_tell.CreatureStriker(
      unit_id: striker.unit_id,
      spell4_id: Spell4Id(5649),
    ),
    offence: strike_record_support.offence,
    controls: [],
    gates: [],
    stack: None,
  )
}

/// The striker's blow on the unit of `target`, told to the map.
fn struck_by(
  state: State,
  striker: step.CreatureStart,
  target: step.CreatureStart,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  fed(
    state,
    map_message.Relay(
      unit_id: striker.unit_id,
      life: striker.life,
      to: brought_address(target),
      payload: map_message.Fight(told: strike_tell.Attacks(blow_of(striker))),
    ),
  )
}

const landed_nothing =
  strike_tell.Landed(
    descriptions: [],
    controls: [],
    armor_removed: 0,
    gates_passed: [],
    stack: None,
  )

/// The defended unit's answer to the attacker's blow, told to the map.
fn answered_by(
  state: State,
  unit: step.CreatureStart,
  attacker: step.CreatureStart,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  fed(
    state,
    map_message.AnswerCreature(
      unit_id: unit.unit_id,
      life: unit.life,
      to_unit_id: attacker.unit_id,
      to_life: attacker.life,
      spell4_id: Spell4Id(5649),
      answered: strike_tell.Answered(
        key: blow_of(attacker).key,
        outcome: landed_nothing,
      ),
    ),
  )
}

/// What the step tells the creature of the unit of a fight: who tells it and what.
fn told_of(
  taken: QuietServiceStep(map_message.Outgoing),
  start: step.CreatureStart,
) -> List(#(UnitAddress, map_message.Inbound)) {
  list.filter_map(spawns.sends(taken), fn(sent) {
    case sent {
      #(
        step.Creature(unit_id:, ..),
        map_message.ToldCreature(
          by:,
          payload: map_message.Strike(..) as payload,
        ),
      )
        | #(
          step.Creature(unit_id:, ..),
          map_message.ToldCreature(
            by:,
            payload: map_message.StrikeAnswered(..) as payload,
          ),
        )
        if unit_id == start.unit_id
      -> Ok(#(by, payload))
      _ -> Error(Nil)
    }
  })
}

/// The units each status sent to the connection names.
fn units_named(
  taken: QuietServiceStep(map_message.Outgoing),
  connection: Int,
) -> List(List(Int)) {
  list.filter_map(
    map_player_support.notices_to(taken:, connection:),
    fn(notice) {
      case notice {
        map_message.SoldierEvent(SoldierStatus(units:, ..)) -> Ok(units)
        _ -> Error(Nil)
      }
    },
  )
}

pub fn a_blow_on_a_defended_unit_goes_there_and_its_answer_comes_back_test() -> Nil {
  use <- owned_test.run(10_000)
  let raid = raid(events: [defence(1, [defended_creature])])
  let assert [unit] = raid.defended
  let assert [attacker] = raid.attackers
  let #(state, struck) = struck_by(raid.state, attacker, unit)
  assert told_of(struck, unit)
    == [#(brought_address(unit), map_message.Strike(blow_of(attacker)))]
  let #(_, answered) = answered_by(state, unit, attacker)
  assert told_of(answered, attacker)
    == [
      #(
        brought_address(unit),
        map_message.StrikeAnswered(
          answered: strike_tell.Answered(
            key: blow_of(attacker).key,
            outcome: landed_nothing,
          ),
          spell4_id: Spell4Id(5649),
        ),
      ),
    ]
}

pub fn a_blow_between_creatures_of_no_common_run_is_dropped_test() -> Nil {
  use <- owned_test.run(10_000)
  let other = holdout(at: [20.0])
  let raid = raid(events: [defence(1, [defended_creature, 35_859]), other])
  let assert [unit, second_unit] = raid.defended
  let assert [attacker] = raid.attackers
  // Player 2 runs the holdout: its attacker is of another event.
  let #(state, pressed) = press_of(raid.state, 17_000, 2, event_id)
  let #(state, wave) = fired(state, pressed, wave_ms - pressed_ms, 20_000)
  let assert [outsider] = started_by(wave)
  let #(beast_unit_id, beast_life) = spawns.creature_of(state:, spawn: 1)
  let stored =
    step.CreatureStart(..attacker, unit_id: beast_unit_id, life: beast_life)
  list.each(
    [
      #("an attacker of another event", outsider),
      #("a stored creature", stored),
      #("a defended unit", second_unit),
    ],
    fn(row) {
      let #(_, struck) = struck_by(state, row.1, unit)
      assert told_of(struck, unit) == [] as row.0
      let #(_, answered) = answered_by(state, unit, row.1)
      assert told_of(answered, row.1) == [] as row.0
    },
  )
  let #(_, struck) = struck_by(state, attacker, unit)
  assert told_of(struck, unit) != []
}

pub fn a_blow_or_an_answer_after_the_end_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let raid = raid(events: [defence(1, [defended_creature])])
  let assert [unit] = raid.defended
  let assert [attacker] = raid.attackers
  let #(state, over) =
    spawns.leave(state: raid.state, at_ms: 19_000, connection: 1)
  assert list.contains(spawns.creature_sends(over), #(unit.unit_id, "Retire"))
  let #(state, struck) = struck_by(state, attacker, unit)
  assert told_of(struck, unit) == []
  let #(_, answered) = answered_by(state, unit, attacker)
  assert told_of(answered, attacker) == []
}

pub fn a_refused_defended_unit_opens_no_window_test() -> Nil {
  use <- owned_test.run(10_000)
  // No Creature2 row has this id, so the map can make no unit of it.
  let raid = raid(events: [defence(1, [999_999])])
  assert map_player_support.notices_to(taken: raid.pressed, connection: 1)
    |> list.filter(fn(notice) {
      case notice {
        map_message.SoldierEvent(..) -> True
        _ -> False
      }
    })
    == [
      map_message.SoldierEvent(SoldierEnded(
        event_id: PathSoldierEventId(defence_id),
        result: ScriptCancel,
      )),
    ]
    as "the result, and no status after it"
}

pub fn the_status_names_the_defended_units_that_live_test() -> Nil {
  use <- owned_test.run(10_000)
  let raid = raid(events: [defence(1, [defended_creature, 35_859])])
  let assert [first_unit, second_unit] = raid.defended
  assert units_named(raid.pressed, 1)
    == [[first_unit.unit_id, second_unit.unit_id]]
  let #(state, _) =
    fed(
      raid.state,
      map_message.Slain(
        unit_id: first_unit.unit_id,
        life: first_unit.life,
        shared: False,
      ),
    )
  let #(_, joined) = press_of(state, 21_000, 2, defence_id)
  assert units_named(joined, 2) == [[second_unit.unit_id]]
}

pub fn no_player_can_hurt_a_defended_unit_test() -> Nil {
  use <- owned_test.run(10_000)
  let raid = raid(events: [defence(1, [defended_creature])])
  let assert [unit] = raid.defended
  let from = map_support.unit(state: raid.state, connection: 1)
  let strike =
    strike_tell.Strike(
      ..blow_of(unit),
      from: step.Unit(from),
      striker: strike_tell.PlayerStriker(
        unit_id: 1,
        group_id: 0,
        place: spawns.at(0.0),
        seq: 1,
        hit_radius: place_support.player_hit_radius,
        dead: False,
        rolls: strike_record_support.rolls,
      ),
    )
  let refused =
    map_message.Relayed(
      delivered: map_message.Tell(
        payload: map_message.Struck(answered: strike_tell.Answered(
          key: strike.key,
          outcome: strike_tell.Refused(why: strike_tell.Defended),
        )),
      ),
    )
  list.each(
    [
      #("a strike", map_message.Strike(strike), [#(step.Unit(from), refused)]),
      #(
        "an end by an effect",
        map_message.Despawn(
          delay_ms: 0,
          went_at_ms: 20_000,
          end: map_message.Leaves,
        ),
        [],
      ),
    ],
    fn(row) {
      let #(_, taken) =
        fed(
          raid.state,
          map_message.TellCreature(
            from:,
            unit_id: unit.unit_id,
            life: unit.life,
            payload: row.1,
          ),
        )
      assert list.filter(spawns.creature_sends(taken), fn(sent) {
          sent.0 == unit.unit_id
        })
        == []
        as row.0
      assert spawns.sends(taken) == row.2 as { row.0 <> ", answered at once" }
    },
  )
}

pub fn a_unit_friendly_to_both_sides_stands_as_a_defended_unit_test() -> Nil {
  use <- owned_test.run(10_000)
  let raid = raid(events: [defence(1, [33_385])])
  let assert [unit] = raid.defended
  let assert spawn_source.OfEvent(summoned:, duty: spawn_source.Defended(..)) =
    unit.spawn
  assert summoned.creature_id == Creature2Id(33_385)
  assert units_named(raid.pressed, 1) == [[unit.unit_id]]
}

/// The map whose spawn 1 is this creature, which starts the event 226, with a player by it.
fn with_talker(starter: Int) -> State {
  let event =
    support.event(tables: fixture_tables.shared(), id: 226, starter:, waves: [
      support.wave(0, [support.attacker(creature_id: 20_156, x: 5.0)]),
    ])
  let spawn =
    Spawn(
      ..spawn_support.battle_beast(number: 1, x: 0.0),
      creature_id: Creature2Id(starter),
    )
  entered(standing_at(spawn, [event]), 1, 0.0)
}

/// The talk the player of connection 1 had with spawn 1.
fn talked(
  state: State,
  at_ms: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(unit_id, _) = spawns.creature_of(state:, spawn: 1)
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(
      step.Told(
        message: map_message.Tells(
          map_message.FromCharacter(map_message.TalkedInCopy(
            unit: map_support.unit(state:, connection: 1),
            unit_id:,
          )),
        ),
      ),
    ),
  )
}

pub fn a_talk_with_a_starter_that_has_no_activate_spell_starts_its_event_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, first) = talked(with_talker(20_078), pressed_ms)
  // A second talk while the event runs changes nothing.
  let #(state, second) = talked(state, pressed_ms + 1000)
  assert second == Effects([])
  // The client's initialSpawnTime of event 226 is 5000.
  let #(_, wave) = fired(state, first, 5000, pressed_ms + 5000)
  assert list.length(spawns.starts(wave)) == 1
    as "the talk starts the event, whose first wave brings its creature"
  // A dead player's talk starts nothing.
  let #(state, _) =
    spawns.life(
      state: with_talker(20_078),
      at_ms: pressed_ms,
      connection: 1,
      alive: False,
    )
  let #(_, answered) = talked(state, pressed_ms)
  assert spawns.timers(answered) == []
  // A use starts a starter with an activate spell, and a talk with it does not.
  let #(_, answered) = talked(with_talker(35_857), pressed_ms)
  assert spawns.timers(answered) == []
}
