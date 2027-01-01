//// A Defend event run over the map's rule and the rules of the creatures it brings, an
//// attacker and a defended unit, with every message between them carried as the processes
//// carry it (`creature.told_by_map`, `creature.told_to_map`) and the creatures' timers fired
//// in the order of their times. Expected values come from these places.
//// - Event 293 is the client's Defend event, whose first wave comes after 6000 ms
////   (`PathSoldierEvent`).
//// - Creature2 35862 is a unit it defends and 31690 attacks it (the server's content).
//// - The results are the client's: 9 for a win and 2 for a defence that died
////   (`PathMission.SoldierEvent.enums`).

import genesis_prime/data/message/soldier_event_result.{
  type SoldierEventResult, FailDefenceDeath, Success,
}
import genesis_prime/data/table/id.{Creature2Id, PathSoldierEventId}
import genesis_prime/data/world/soldier_event.{Defended, EachDefended, Event}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/map
import genesis_prime/map/message.{SoldierEnded} as map_message
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/step/step.{
  type QuietServiceStep, CancelServiceTimer, OwnEffect, OwnEvent,
  ServiceTimerFired, StartServiceTimer, Started, Told,
}
import genesis_prime/shared/combat/hit.{Blow, Offence, Worked}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/creature_kind.{Kind}
import genesis_prime/shared/creature/spawn
import genesis_prime/unit/creature/creature
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None}
import map/map_support
import shared/creature/spawn_support
import support/connection_rule_support as rule_support
import support/creature_news_support
import support/fixture_tables
import support/map_player_support
import support/map_spawn_support as spawns
import support/place_support
import support/soldier_event_support as support
import support/strike_record_support
import tools/owned_test

const event_id = 293

const exile = 167

/// A creature timer not yet fired.
type Timer {
  Timer(unit_id: Int, timer: step.TimerId, due_ms: Int)
}

type Joined {
  Joined(
    map: map.State,
    creatures: Dict(Int, creature.State),
    timers: List(Timer),
    /// What the map told player 1, in order.
    notices: List(map_message.Notice),
    /// What the creatures told the map, in order.
    told: List(creature.Outgoing),
    at_ms: Int,
  )
}

/// The map's step carried out: each creature it starts, then each message it sends one.
fn carried(
  joined: Joined,
  taken: QuietServiceStep(map_message.Outgoing),
) -> Joined {
  let joined =
    Joined(
      ..joined,
      notices: list.append(
        joined.notices,
        map_player_support.notices_to(taken:, connection: 1),
      ),
    )
  let joined =
    list.fold(spawns.starts(taken), joined, fn(joined, start) {
      started(joined, start.1)
    })
  list.fold(spawns.sends(taken), joined, fn(joined, sent) {
    case sent.0 {
      step.Creature(unit_id:, ..) ->
        case dict.get(joined.creatures, unit_id), creature.told_by_map(sent.1) {
          Ok(state), Ok(message) ->
            creature_step(joined, unit_id, state, OwnEvent(Told(message)))
          _, _ -> joined
        }
      _ -> joined
    }
  })
}

/// The creature of the start, made as the server makes an event's creature.
fn started(joined: Joined, start: step.CreatureStart) -> Joined {
  let assert spawn_source.OfEvent(summoned:, duty:) = start.spawn
    as "an event's map starts only its event's creatures here"
  let assert Ok(built) =
    spawn.brought(
      checks: spawn_support.summon_checks_with_the_skeledroids_hostile(),
      summoned:,
      duty:,
    )
    as "the checks take the creature"
  let state =
    creature.new(creature.Settings(
      creature: start,
      spawn: built,
      kind: Kind(
        respawn_ms: 60_000,
        attack_spell4_id: built.combat.attack.spell4_id,
        alternate_spell4_ids: [],
        attack_interval_ms: 1500,
        guard: None,
        specials: [],
      ),
      numbers: spawn_support.numbers,
      route: None,
      ground: None,
    ))
  creature_step(joined, start.unit_id, state, OwnEvent(Started))
}

/// One event to the creature of the unit: its timers are kept, and what it tells its map is
/// carried to the map.
fn creature_step(
  joined: Joined,
  unit_id: Int,
  state: creature.State,
  event,
) -> Joined {
  let #(state, taken) =
    creature.step(state, rule_support.input_at_ms(ms: joined.at_ms, event:))
  let timers =
    list.fold(rule_support.effects_of(taken), joined.timers, fn(timers, effect) {
      let kept = fn(timer) {
        list.filter(timers, fn(one: Timer) {
          one.unit_id != unit_id || one.timer != timer
        })
      }
      case effect {
        OwnEffect(StartServiceTimer(timer:, after_ms:)) ->
          list.append(kept(timer), [
            Timer(unit_id:, timer:, due_ms: joined.at_ms + after_ms),
          ])
        OwnEffect(CancelServiceTimer(timer:)) -> kept(timer)
        _ -> timers
      }
    })
  let told = creature_news_support.to_the_map(taken)
  let joined =
    Joined(
      ..joined,
      creatures: dict.insert(joined.creatures, unit_id, state),
      timers:,
      told: list.append(joined.told, told),
    )
  list.fold(told, joined, fn(joined, outgoing) {
    fed(joined, OwnEvent(Told(creature.told_to_map(outgoing))))
  })
}

fn fed(joined: Joined, event) -> Joined {
  let event = case event {
    OwnEvent(Told(told)) -> OwnEvent(Told(map_message.Tells(told)))
    _ -> panic as "only a tell is fed"
  }
  let #(state, taken) =
    spawns.feed(state: joined.map, at_ms: joined.at_ms, event:)
  carried(Joined(..joined, map: state), taken)
}

/// Every creature timer due by `until_ms`, fired in the order of their times.
fn run(joined: Joined, until_ms: Int) -> Joined {
  let due =
    list.filter(joined.timers, fn(timer) { timer.due_ms <= until_ms })
    |> list.sort(fn(first, second) { int.compare(first.due_ms, second.due_ms) })
  case due {
    [] -> Joined(..joined, at_ms: until_ms)
    [next, ..] -> {
      let joined =
        Joined(
          ..joined,
          at_ms: next.due_ms,
          timers: list.filter(joined.timers, fn(timer) { timer != next }),
        )
      let assert Ok(state) = dict.get(joined.creatures, next.unit_id)
      creature_step(
        joined,
        next.unit_id,
        state,
        OwnEvent(ServiceTimerFired(timer: next.timer)),
      )
      |> run(until_ms)
    }
  }
}

/// Event 293 with one attacker and one defended unit of this share of its health, pressed by
/// an Exile and at its first wave: the attacker and the unit run.
fn raid(health_share health_share: Float) -> Joined {
  let event =
    Event(
      ..support.event(
        tables: fixture_tables.shared(),
        id: event_id,
        starter: 35_857,
        waves: [
          support.wave(0, [
            support.attacker(creature_id: 31_690, x: 8.0),
          ]),
        ],
      ),
      attacks: EachDefended,
      defended: [
        Defended(
          creature_id: Creature2Id(35_862),
          level: 12,
          place: spawns.at(5.0),
          health_share:,
        ),
      ],
    )
  let state =
    map_support.on_tables_with_summons(
      tables: support.tables(base: fixture_tables.shared(), events: [event]),
      spawns: [spawn_support.battle_beast(number: 1, x: 0.0)],
      kinds: spawns.default_kinds(),
      summons: spawn_support.summon_checks_with_the_skeledroids_hostile(),
    )
  let state =
    spawns.feed(state:, at_ms: spawns.started_at_ms, event: OwnEvent(Started)).0
  let state =
    spawns.join_of_faction(
      state:,
      at_ms: 6000,
      connection: 1,
      x: 0.0,
      faction_id: exile,
    ).0
  let state = spawns.ready(state:, at_ms: 6000, connection: 1).0
  let joined =
    Joined(
      map: state,
      creatures: dict.new(),
      timers: [],
      notices: [],
      told: [],
      at_ms: 10_000,
    )
  let #(state, pressed) =
    spawns.feed(
      state:,
      at_ms: joined.at_ms,
      event: OwnEvent(
        Told(
          map_message.Tells(map_message.SoldierPressed(
            from: map_support.unit(state:, connection: 1),
            event_id: PathSoldierEventId(event_id),
            starter: SpawnId(1),
          )),
        ),
      ),
    )
  let joined = carried(Joined(..joined, map: state), pressed)
  let assert Ok(#(number, _)) =
    list.find(spawns.timers(pressed), fn(timer) { timer.1 == 6000 })
    as "the press starts the timer of the first wave"
  let #(state, wave) =
    spawns.feed(
      state: joined.map,
      at_ms: 16_000,
      event: OwnEvent(ServiceTimerFired(timer: step.TimerId(number))),
    )
  carried(Joined(..joined, map: state, at_ms: 16_000), wave)
}

/// The blows of creatures the defended unit answered.
fn blows_answered(joined: Joined) -> Int {
  list.count(joined.told, fn(told) {
    case told {
      creature.AnswerCreature(
        answered: strike_tell.Answered(outcome: strike_tell.Landed(..), ..),
        ..,
      ) -> True
      _ -> False
    }
  })
}

fn result(joined: Joined) -> List(SoldierEventResult) {
  list.filter_map(joined.notices, fn(notice) {
    case notice {
      map_message.SoldierEvent(SoldierEnded(result:, ..)) -> Ok(result)
      _ -> Error(Nil)
    }
  })
}

/// The player's blow that kills whatever it lands on.
fn killed_by_the_player(joined: Joined, start_unit_id: Int) -> Joined {
  let assert Ok(state) = dict.get(joined.creatures, start_unit_id)
  let from = map_support.unit(state: joined.map, connection: 1)
  creature_step(
    joined,
    start_unit_id,
    state,
    OwnEvent(
      Told(
        creature.Strike(tell: strike_tell.Strike(
          key: strike_tell.Key(
            cast_id: 1,
            occasion: strike_tell.AtGo(phase: 0),
            unit_id: start_unit_id,
          ),
          from: step.Unit(from),
          striker: strike_tell.PlayerStriker(
            unit_id: 1,
            group_id: 0,
            place: spawns.at(6.0),
            seq: 1,
            hit_radius: place_support.player_hit_radius,
            dead: False,
            rolls: strike_record_support.rolls,
          ),
          offence: Offence(..strike_record_support.offence, blows: [
            Blow(
              spell4_effects_id: 1,
              damage_type: 3,
              damage: Worked(1_000_000),
              delay_ms: 0,
              threat_multiplier: 1.0,
            ),
          ]),
          controls: [],
          gates: [],
          stack: None,
        )),
      ),
    ),
  )
}

pub fn a_defend_event_is_won_and_lost_between_the_rules_test() -> Nil {
  use <- owned_test.run(60_000)
  // Won: the attacker strikes the unit, which answers, and then the player kills it.
  let joined = raid(health_share: 0.71)
  let assert [unit_id, attacker_unit_id] =
    list.sort(dict.keys(joined.creatures), int.compare)
    as "the press starts the defended unit and the wave its attacker"
  assert unit_id < attacker_unit_id
  let joined = run(joined, 19_000)
  assert blows_answered(joined) >= 1
  assert result(joined) == []
  let joined = killed_by_the_player(joined, attacker_unit_id)
  assert result(joined) == [Success]

  // Lost: a unit of the least health dies of the first blow, and its attacker is told.
  let joined = run(raid(health_share: 0.0001), 19_000)
  assert blows_answered(joined) == 1
  assert result(joined) == [FailDefenceDeath]
  Nil
}
