//// A Soldier holdout as a pure rule (genesis_prime/map/soldier_event). Expected values come
//// from these places.
//// - The times are the client's PathSoldierEvent rows: event 92 waits 3000 ms, follows a wave
////   after 40000 ms at the latest and ends after 180000 ms; event 99 waits 5000 ms, 45000 ms
////   and 300000 ms. Their waves are the `waveIndex` values of PathSoldierEventWave.
//// - Event 293 is the client's Defend event: its first wave after 6000 ms, a wave after
////   30000 ms at the latest and its end after 270000 ms. Its 3000 ms pause is the server's
////   content row.
//// - The modes and results of the news are the client's (`opcode.0x67b.fields`,
////   `opcode.0x67c`).
//// - The server's choices: 5 s after a dead wave, the area of 80 m round the starter, and a
////   dead participant keeping its part.

import genesis_prime/data/message/soldier_event_mode.{Active, InitialDelay}
import genesis_prime/data/message/soldier_event_result.{
  FailDeath, FailDefenceDeath, FailLeaveArea, FailTimeOut, ScriptCancel, Success,
}
import genesis_prime/data/table/id.{Creature2Id, PathSoldierEventId}
import genesis_prime/data/world/soldier_event.{
  type Attacks, type Event, AttackerRow, Defended, EachDefended, Event, EventRow,
  OneDefended, Players,
}
import genesis_prime/map/message.{
  type SoldierNews, SoldierDeath, SoldierEnded, SoldierNextWave, SoldierStatus,
}
import genesis_prime/map/soldier_event.{
  type Effect, type Input, type Key, type Runs, Attacking, Bring, Defending,
  Died, Due, FoeDied, Hitter, Killed, Left, Log, Lost, Moved, NotStarted,
  Pressed, Rering, Retire, Revived, Tell,
} as rule
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import support/fixture_tables
import support/map_spawn_support as spawns
import support/soldier_event_support as support
import tools/owned_test

const starter_unit = 900

fn player(number: Int) -> UnitAddress {
  map_support.address(number:)
}

/// Event 92 with one wave at each of its client indexes, of two, one and one attackers.
fn holdout_92() -> Event {
  let foe = fn(creature_id) { support.attacker(creature_id:, x: 10.0) }
  support.event(
    tables: fixture_tables.shared(),
    id: 92,
    starter: 17_748,
    waves: [
      support.wave(1, [foe(17_974), foe(17_975)]),
      support.wave(2, [foe(17_977)]),
      support.wave(3, [foe(17_976)]),
    ],
  )
}

/// Event 99 with its three waves, the last one the boss.
fn holdout_99() -> Event {
  let foe = fn(creature_id) { support.attacker(creature_id:, x: 3.0) }
  let boss = soldier_event.Attacker(..foe(30_137), boss: True)
  support.event(
    tables: fixture_tables.shared(),
    id: 99,
    starter: 20_727,
    waves: [
      support.wave(0, [foe(20_971), foe(20_971), foe(20_971)]),
      support.wave(1, [foe(20_973), foe(20_971), foe(20_971)]),
      support.wave(2, [boss]),
    ],
  )
}

/// Event 92 with one wave of this many attackers.
fn one_wave(attackers: Int) -> Event {
  Event(..holdout_92(), waves: [
    support.wave(1, list.repeat(support.attacker(17_974, 10.0), attackers)),
  ])
}

fn press(number: Int, event: Event) -> Input {
  Pressed(
    player: player(number),
    event:,
    starter_unit_id: starter_unit,
    centre: spawns.at(0.0),
  )
}

/// The runs after the inputs, each at the time beside it, and what the last one carried out.
fn after(runs: Runs, inputs: List(#(Int, Input))) -> #(Runs, List(Effect)) {
  list.fold(inputs, #(runs, []), fn(so_far, input) {
    rule.step(runs: so_far.0, input: input.1, now_ms: input.0)
  })
}

/// Player 1's run of the event, started at 1000 and at its first wave: the runs, what the
/// press carried out and what the wave did.
fn waved(event: Event) -> #(Runs, List(Effect), List(Effect)) {
  let #(runs, pressed) = after(rule.new(), [#(1000, press(1, event))])
  let #(runs, due) = after(runs, [#(1000 + event.first_ms, Due)])
  #(runs, pressed, due)
}

/// Player 1's run of the event at its first wave, with that wave's keys.
fn first_wave(event: Event) -> #(Runs, List(Key)) {
  let #(runs, _, due) = waved(event)
  #(runs, brought(due))
}

fn told(effects: List(Effect)) -> List(#(UnitAddress, SoldierNews)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Tell(to:, news:) -> Ok(#(to, news))
      Bring(..) | FoeDied(..) | Retire(..) | Rering(..) | Log(..) -> Error(Nil)
    }
  })
}

fn brought(effects: List(Effect)) -> List(Key) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Bring(key:, ..) -> Ok(key)
      Tell(..) | FoeDied(..) | Retire(..) | Rering(..) | Log(..) -> Error(Nil)
    }
  })
}

fn retired(effects: List(Effect)) -> List(Key) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Retire(key:) -> Ok(key)
      Tell(..) | Bring(..) | FoeDied(..) | Rering(..) | Log(..) -> Error(Nil)
    }
  })
}

fn rerung(effects: List(Effect)) -> List(UnitAddress) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Rering(player:) -> Ok(player)
      Tell(..) | Bring(..) | FoeDied(..) | Retire(..) | Log(..) -> Error(Nil)
    }
  })
}

/// Each key killed at its time, with no hitter.
fn kills(keys: List(Key), from at: Int) -> List(#(Int, Input)) {
  list.index_map(keys, fn(key, index) {
    #(at + index * 1000, Killed(key:, hitters: []))
  })
}

fn status(
  event event: Int,
  mode mode: soldier_event_mode.SoldierEventMode,
  wave wave: Int,
  stage_ms stage_ms: Int,
  since since_start_ms: Int,
) -> SoldierNews {
  SoldierStatus(
    event_id: PathSoldierEventId(event),
    event_unit_id: starter_unit,
    mode:,
    wave_index: wave,
    boss: False,
    stage_ms:,
    since_start_ms:,
    units: [],
  )
}

fn ended(
  event: Int,
  result: soldier_event_result.SoldierEventResult,
) -> SoldierNews {
  SoldierEnded(event_id: PathSoldierEventId(event), result:)
}

pub fn the_first_wave_comes_after_the_initial_time_test() -> Nil {
  use <- owned_test.run(10_000)
  let event = holdout_99()
  let #(runs, pressed) = after(rule.new(), [#(1000, press(1, event))])
  assert told(pressed) == [#(player(1), status(99, InitialDelay, 0, 0, 0))]
  assert brought(pressed) == []
  assert rule.next_deadline(runs:) == Some(6000)
  let #(runs, early) = after(runs, [#(5999, Due)])
  assert early == []
  let #(_, due) = after(runs, [#(6000, Due)])
  assert told(due) == [#(player(1), status(99, Active, 0, 0, 5000))]
  assert list.length(brought(due)) == 3
}

pub fn an_event_with_no_first_delay_starts_its_first_wave_at_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let event = Event(..holdout_99(), first_ms: 0)
  let #(_, pressed) = after(rule.new(), [#(1000, press(1, event))])
  assert told(pressed) == [#(player(1), status(99, Active, 0, 0, 0))]
  assert list.length(brought(pressed)) == 3
}

pub fn a_cleared_wave_brings_the_next_after_the_pause_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, keys) = first_wave(holdout_99())
  let #(runs, _) = after(runs, kills(keys, from: 7000))
  assert rule.next_deadline(runs:) == Some(14_000)
  let #(runs, early) = after(runs, [#(13_999, Due)])
  assert early == []
  let #(_, next) = after(runs, [#(14_000, Due)])
  assert told(next)
    == [#(player(1), SoldierNextWave(PathSoldierEventId(99), 1, False))]
  assert list.length(brought(next)) == 3
}

pub fn an_uncleared_wave_is_followed_at_the_longest_gap_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, _) = first_wave(holdout_99())
  assert rule.next_deadline(runs:) == Some(51_000)
  let #(_, next) = after(runs, [#(51_000, Due)])
  assert told(next)
    == [#(player(1), SoldierNextWave(PathSoldierEventId(99), 1, False))]
}

pub fn an_event_of_one_wave_waits_for_no_next_one_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, _) = first_wave(one_wave(2))
  assert rule.next_deadline(runs:) == Some(181_000)
}

pub fn repeated_wave_indexes_are_one_wave_test() -> Nil {
  use <- owned_test.run(10_000)
  // PathSoldierEventWave has three rows of each index 1, 2 and 3 for event 92.
  let row = fn(wave_index, creature_id) {
    AttackerRow(
      event_id: 92,
      wave_index:,
      creature_id:,
      level: 9,
      world_id: 3460,
      world_zone_id: 5967,
      x: 0.0,
      y: 0.0,
      z: 0.0,
      boss: False,
    )
  }
  let assert Ok([event]) =
    soldier_event.select(
      events: [EventRow(92, 17_748, 5000, "players")],
      attackers: [
        row(1, 17_974),
        row(1, 17_975),
        row(2, 17_977),
        row(3, 17_976),
      ],
      defended: [],
      tables: fixture_tables.shared(),
    )
  let #(runs, first) = first_wave(event)
  let #(runs, second) = after(runs, [#(44_000, Due)])
  let #(runs, third) = after(runs, [#(84_000, Due)])
  assert #(list.length(first), told(second), told(third))
    == #(2, [#(player(1), SoldierNextWave(PathSoldierEventId(92), 2, False))], [
      #(player(1), SoldierNextWave(PathSoldierEventId(92), 3, False)),
    ])
  assert rule.next_deadline(runs:) == Some(181_000) as "there is no fourth wave"
  let keys = list.flatten([first, brought(second), brought(third)])
  let #(_, last) = after(runs, kills(keys, from: 90_000))
  assert told(last) == [#(player(1), ended(92, Success))]
}

pub fn the_last_kill_wins_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, keys) = first_wave(one_wave(2))
  let assert [first, second] = keys
  let #(runs, one) = after(runs, [#(5000, Killed(first, []))])
  assert told(one) == []
  let #(runs, two) = after(runs, [#(6000, Killed(second, []))])
  assert told(two) == [#(player(1), ended(92, Success))]
  assert rule.next_deadline(runs:) == None
  assert !rule.holds(runs:, player: player(1))
}

pub fn the_time_limit_fails_the_event_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, first) = first_wave(holdout_92())
  let #(runs, second) = after(runs, [#(44_000, Due)])
  let #(runs, third) = after(runs, [#(84_000, Due)])
  let #(runs, early) = after(runs, [#(180_999, Due)])
  assert early == []
  let #(runs, out) = after(runs, [#(181_000, Due)])
  assert told(out) == [#(player(1), ended(92, FailTimeOut))]
  assert retired(out) == list.flatten([first, brought(second), brought(third)])
  assert rule.next_deadline(runs:) == None
}

pub fn a_late_timer_ends_the_event_before_it_brings_a_wave_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, _) = first_wave(holdout_92())
  let #(_, late) = after(runs, [#(200_000, Due)])
  assert told(late) == [#(player(1), ended(92, FailTimeOut))]
  assert brought(late) == []
}

/// Players 1 and 2 in one run of event 92, at its first wave.
fn two_players() -> #(Runs, List(Key)) {
  let event = holdout_92()
  let #(runs, effects) =
    after(rule.new(), [
      #(1000, press(1, event)),
      #(2000, press(2, event)),
      #(4000, Due),
    ])
  #(runs, brought(effects))
}

pub fn the_last_living_participants_death_fails_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, keys) = two_players()
  let death = SoldierDeath(PathSoldierEventId(92))
  let #(runs, one) = after(runs, [#(5000, Died(player(1)))])
  assert told(one) == [#(player(1), death)]
  let #(runs, two) = after(runs, [#(6000, Died(player(2)))])
  assert told(two)
    == [
      #(player(2), death),
      #(player(1), ended(92, FailDeath)),
      #(player(2), ended(92, FailDeath)),
    ]
  assert retired(two) == keys
  assert rule.next_deadline(runs:) == None
}

pub fn a_second_death_message_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, _) = two_players()
  let #(runs, first) = after(runs, [#(5000, Died(player(1)))])
  assert told(first) != []
  let #(_, second) = after(runs, [#(6000, Died(player(1)))])
  assert second == []
}

pub fn a_revived_participant_is_sent_the_status_again_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, _) = two_players()
  let #(runs, _) = after(runs, [#(5000, Died(player(1)))])
  let #(runs, revived) = after(runs, [#(6000, Revived(player(1)))])
  assert told(revived) == [#(player(1), status(92, Active, 1, 2000, 5000))]
  let #(_, living) = after(runs, [#(7000, Revived(player(2)))])
  assert living == []
}

pub fn leaving_the_area_drops_one_player_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, keys) = two_players()
  let #(runs, edge) = after(runs, [#(5000, Moved(player(1), spawns.at(80.0)))])
  assert edge == []
  let #(runs, out) = after(runs, [#(6000, Moved(player(1), spawns.at(80.5)))])
  assert told(out) == [#(player(1), ended(92, FailLeaveArea))]
  assert rerung(out) == [player(1)]
  assert #(
      rule.holds(runs:, player: player(1)),
      rule.holds(runs:, player: player(2)),
    )
    == #(False, True)
  let assert Ok(key) = list.first(keys)
  assert !rule.participates(runs:, key:, player: player(1))
  assert rule.participates(runs:, key:, player: player(2))
}

pub fn a_second_press_joins_test() -> Nil {
  use <- owned_test.run(10_000)
  let event = holdout_92()
  let #(runs, _) = after(rule.new(), [#(1000, press(1, event))])
  let #(runs, joined) = after(runs, [#(2000, press(2, event))])
  assert told(joined) == [#(player(2), status(92, InitialDelay, 1, 1000, 1000))]
  assert rerung(joined) == [player(2)]
  let #(_, due) = after(runs, [#(4000, Due)])
  assert list.map(told(due), fn(one) { one.0 }) == [player(1), player(2)]
  assert list.length(brought(due)) == 2 as "one wave for both"
}

pub fn a_participants_second_press_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let event = holdout_92()
  let #(runs, first) = after(rule.new(), [#(1000, press(1, event))])
  assert told(first) != []
  let #(_, second) = after(runs, [#(2000, press(1, event))])
  assert second == []
}

pub fn a_player_in_one_event_starts_no_other_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, _) = after(rule.new(), [#(1000, press(1, holdout_92()))])
  let #(runs, other) = after(runs, [#(2000, press(1, holdout_99()))])
  assert told(other) == []
  assert brought(other) == []
  assert rule.next_deadline(runs:) == Some(4000)
  assert rule.holds(runs:, player: player(1))
}

pub fn a_late_joiner_is_told_the_stage_and_the_times_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, _) = first_wave(holdout_92())
  let #(runs, _) = after(runs, [#(44_000, Due)])
  let #(_, joined) = after(runs, [#(50_000, press(2, holdout_92()))])
  assert told(joined) == [#(player(2), status(92, Active, 2, 6000, 49_000))]
}

pub fn a_kill_joins_a_helper_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, keys) = first_wave(holdout_92())
  let assert [first, second] = keys
  let hitters = [
    Hitter(player: player(2), place: spawns.at(5.0), alive: True),
    Hitter(player: player(3), place: spawns.at(5.0), alive: False),
    Hitter(player: player(4), place: spawns.at(81.0), alive: True),
  ]
  let #(runs, killed) = after(runs, [#(5000, Killed(first, hitters))])
  assert told(killed) == [#(player(2), status(92, Active, 1, 1000, 4000))]
  assert rerung(killed) == [player(2)]
  // Player 5 did not hit it.
  assert list.map([2, 3, 4, 5], fn(number) {
      rule.holds(runs:, player: player(number))
    })
    == [True, False, False, False]
  assert rule.participates(runs:, key: second, player: player(2))
}

pub fn a_helper_of_the_last_kill_wins_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, keys) = first_wave(one_wave(1))
  let assert [key] = keys
  let helper = Hitter(player: player(2), place: spawns.at(5.0), alive: True)
  let #(_, killed) = after(runs, [#(5000, Killed(key, [helper]))])
  assert list.filter(told(killed), fn(one) { one.1 == ended(92, Success) })
    == [#(player(1), ended(92, Success)), #(player(2), ended(92, Success))]
}

pub fn a_killed_attackers_corpse_that_goes_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(runs, keys) = first_wave(one_wave(2))
  let assert [first, second] = keys
  let #(runs, _) = after(runs, [#(5000, Killed(first, []))])
  let #(runs, gone) = after(runs, [#(6000, Lost(first))])
  assert gone == []
  assert rule.holds(runs:, player: player(1))
  let #(_, won) = after(runs, [#(7000, Killed(second, []))])
  assert told(won) == [#(player(1), ended(92, Success))]
  let #(_, left) = after(runs, [#(7000, Left(player(1)))])
  assert told(left) == []
}

/// Event 293 with this many defended units and a wave of each of these many attackers.
fn defence(
  attacks attacks: Attacks,
  units units: Int,
  waves waves: List(Int),
) -> Event {
  let unit =
    Defended(
      creature_id: Creature2Id(35_862),
      level: 12,
      place: spawns.at(5.0),
      health_share: 0.71,
    )
  Event(
    ..support.event(
      tables: fixture_tables.shared(),
      id: 293,
      starter: 35_857,
      waves: list.index_map(waves, fn(attackers, index) {
        support.wave(
          index,
          list.repeat(support.attacker(31_690, 10.0), attackers),
        )
      }),
    ),
    pause_ms: 3000,
    attacks:,
    defended: list.repeat(unit, units),
  )
}

/// The keys of the defended units the map is to make.
fn defenders(effects: List(Effect)) -> List(Key) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Bring(key:, brought: Defending(..)) -> Ok(key)
      Bring(brought: Attacking(..), ..)
      | Tell(..)
      | FoeDied(..)
      | Retire(..)
      | Rering(..)
      | Log(..) -> Error(Nil)
    }
  })
}

/// Each attacker the map is to make, with the defended units of its ring.
fn rings(effects: List(Effect)) -> List(#(Key, List(Key))) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Bring(key:, brought: Attacking(foes:, ..)) -> Ok(#(key, foes))
      Bring(brought: Defending(..), ..)
      | Tell(..)
      | FoeDied(..)
      | Retire(..)
      | Rering(..)
      | Log(..) -> Error(Nil)
    }
  })
}

fn attackers(effects: List(Effect)) -> List(Key) {
  list.map(rings(effects), fn(one) { one.0 })
}

fn foes_died(effects: List(Effect)) -> List(#(Key, List(Key))) {
  list.filter_map(effects, fn(effect) {
    case effect {
      FoeDied(foe:, attackers:) -> Ok(#(foe, attackers))
      Tell(..) | Bring(..) | Retire(..) | Rering(..) | Log(..) -> Error(Nil)
    }
  })
}

/// The keys in the order of their numbers, for effects whose order says nothing.
fn by_number(keys: List(Key)) -> List(Key) {
  list.sort(keys, fn(first, second) { int.compare(first.number, second.number) })
}

/// Player 1's run of the event at its first wave: the runs, the defended units and the
/// attackers.
fn defended_wave(event: Event) -> #(Runs, List(Key), List(Key)) {
  let #(runs, pressed, due) = waved(event)
  #(runs, defenders(pressed), attackers(due))
}

pub fn a_defend_event_is_won_while_one_defended_unit_lives_test() -> Nil {
  use <- owned_test.run(10_000)
  let event = defence(attacks: EachDefended, units: 2, waves: [1, 1])
  let #(runs, pressed) = after(rule.new(), [#(1000, press(1, event))])
  let assert [
    Bring(brought: Defending(..), ..),
    Bring(brought: Defending(..), ..),
    Tell(..),
    ..
  ] = pressed
    as "the defended units are made before the first status"
  let assert [first_unit, second_unit] = defenders(pressed)
  let #(runs, first) = after(runs, [#(7000, Due)])
  let assert [first_attacker] = attackers(first)
  let #(runs, _) = after(runs, [#(8000, Killed(first_unit, []))])
  let #(runs, _) = after(runs, [#(9000, Killed(first_attacker, []))])
  let #(runs, second) = after(runs, [#(12_000, Due)])
  let assert [second_attacker] = attackers(second)
  let #(runs, won) = after(runs, [#(13_000, Killed(second_attacker, []))])
  assert told(won) == [#(player(1), ended(293, Success))]
  assert retired(won) == [second_unit] as "the dead one is not retired"
  assert !rule.holds(runs:, player: player(1))
}

pub fn the_last_defended_units_death_ends_the_event_with_the_defence_result_test() -> Nil {
  use <- owned_test.run(10_000)
  let event = defence(attacks: EachDefended, units: 2, waves: [2, 1])
  let #(runs, units, foes) = defended_wave(event)
  let assert [first_unit, second_unit] = units
  let #(runs, _) = after(runs, [#(8000, Killed(first_unit, []))])
  let #(runs, lost) = after(runs, [#(9000, Killed(second_unit, []))])
  assert told(lost) == [#(player(1), ended(293, FailDefenceDeath))]
  assert by_number(retired(lost)) == foes as "the attackers leave"
  assert !rule.holds(runs:, player: player(1))
  assert rule.next_deadline(runs:) == None
}

pub fn one_of_several_defended_units_dies_and_the_event_goes_on_test() -> Nil {
  use <- owned_test.run(10_000)
  let event = defence(attacks: EachDefended, units: 3, waves: [2])
  let #(runs, units, foes) = defended_wave(event)
  let assert [first_unit, second_unit, third_unit] = units
  let assert [first_attacker, second_attacker] = foes
  let #(runs, _) = after(runs, [#(8000, Killed(first_attacker, []))])
  let #(runs, died) = after(runs, [#(9000, Killed(second_unit, []))])
  assert told(died) == []
  assert retired(died) == []
  assert foes_died(died) == [#(second_unit, [second_attacker])]
  assert rule.holds(runs:, player: player(1))
  assert rule.standing(runs:, event_id: event.id)
    == Ok([first_unit, third_unit])
}

pub fn a_defended_unit_that_does_not_start_or_is_lost_cancels_the_event_test() -> Nil {
  use <- owned_test.run(10_000)
  let event = defence(attacks: EachDefended, units: 2, waves: [1])
  let #(runs, units, foes) = defended_wave(event)
  let assert [first_unit, second_unit] = units
  list.each(
    [#("does not start", NotStarted(first_unit)), #("ends", Lost(first_unit))],
    fn(row) {
      let #(_, cancelled) = after(runs, [#(8000, row.1)])
      assert told(cancelled) == [#(player(1), ended(293, ScriptCancel))]
        as row.0
      assert by_number(retired(cancelled)) == by_number([second_unit, ..foes])
        as row.0
    },
  )
  let #(runs, _) = after(runs, [#(8000, Killed(first_unit, []))])
  let #(runs, gone) = after(runs, [#(9000, Lost(first_unit))])
  assert gone == [] as "a dead unit's body that goes changes nothing"
  assert rule.holds(runs:, player: player(1))
}

pub fn each_way_to_attack_gives_its_ring_test() -> Nil {
  use <- owned_test.run(10_000)
  // The rows of the defended units in each attacker's ring: the first wave's, and a later
  // wave's once the unit of row 2 is dead.
  list.each(
    [
      #(Players, [[], [], [], []], [[], [], []]),
      #(EachDefended, [[1, 2, 3], [2, 3, 1], [3, 1, 2], [1, 2, 3]], [
        [1, 3],
        [3, 1],
        [3, 1],
      ]),
      #(OneDefended, [[1, 2, 3], [1, 2, 3], [1, 2, 3], [1, 2, 3]], [
        [1, 3],
        [1, 3],
        [1, 3],
      ]),
    ],
    fn(row) {
      let #(attacks, first_rings, later_rings) = row
      let event = defence(attacks:, units: 3, waves: [4, 3])
      let #(runs, pressed) = after(rule.new(), [#(1000, press(1, event))])
      let units = defenders(pressed)
      let numbered = list.index_map(units, fn(key, index) { #(key, index + 1) })
      let rows = fn(effects) {
        list.map(rings(effects), fn(ring) {
          list.filter_map(ring.1, list.key_find(numbered, _))
        })
      }
      let #(runs, first) = after(runs, [#(7000, Due)])
      assert rows(first) == first_rings
      let assert [_, second_unit, _] = units
      let #(runs, _) = after(runs, [#(8000, Killed(second_unit, []))])
      let #(_, later) = after(runs, [#(37_000, Due)])
      assert rows(later) == later_rings
    },
  )
}

pub fn every_end_retires_the_defended_units_test() -> Nil {
  use <- owned_test.run(10_000)
  let event = defence(attacks: EachDefended, units: 2, waves: [1])
  let #(runs, units, foes) = defended_wave(event)
  let assert [first_unit, second_unit] = units
  let assert [attacker] = foes
  let all = [first_unit, second_unit, attacker]
  list.each(
    [
      #("won", [#(8000, Killed(attacker, []))], units),
      #(
        "lost",
        [#(8000, Killed(first_unit, [])), #(9000, Killed(second_unit, []))],
        foes,
      ),
      #("time", [#(271_000, Due)], all),
      #("left", [#(8000, Left(player(1)))], all),
      #("dead", [#(8000, Died(player(1)))], all),
      #("cancelled", [#(8000, Lost(attacker))], units),
    ],
    fn(row) {
      let #(name, inputs, leaving) = row
      let #(runs, effects) = after(runs, inputs)
      assert by_number(retired(effects)) == by_number(leaving) as name
      assert !rule.holds(runs:, player: player(1)) as name
    },
  )
}

pub fn a_lost_defend_event_can_be_started_again_test() -> Nil {
  use <- owned_test.run(10_000)
  let event = defence(attacks: EachDefended, units: 1, waves: [1])
  let #(runs, units, _) = defended_wave(event)
  let assert [unit] = units
  let #(runs, _) = after(runs, [#(8000, Killed(unit, []))])
  let #(runs, again) = after(runs, [#(9000, press(1, event))])
  let assert [new_unit] = defenders(again)
  assert new_unit != unit
  assert told(again) == [#(player(1), status(293, InitialDelay, 0, 0, 0))]
  assert rule.standing(runs:, event_id: event.id) == Ok([new_unit])
}
