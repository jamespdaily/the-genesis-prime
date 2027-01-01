//// A Soldier holdout as a pure rule (genesis_prime/map/soldier_event). Expected values come
//// from these places.
//// - The times are the client's PathSoldierEvent rows: event 92 waits 3000 ms, follows a wave
////   after 40000 ms at the latest and ends after 180000 ms; event 99 waits 5000 ms, 45000 ms
////   and 300000 ms. Their waves are the `waveIndex` values of PathSoldierEventWave.
//// - The modes and results of the news are the client's (`opcode.0x67b.fields`,
////   `opcode.0x67c`).
//// - The server's choices: 5 s after a dead wave, the area of 80 m round the starter, and a
////   dead participant keeping its part.

import genesis_prime/data/message/soldier_event_mode.{Active, InitialDelay}
import genesis_prime/data/message/soldier_event_result.{
  FailDeath, FailLeaveArea, FailTimeOut, Success,
}
import genesis_prime/data/table/id.{PathSoldierEventId}
import genesis_prime/data/world/soldier_event.{
  type Event, AttackerRow, Event, EventRow,
}
import genesis_prime/map/message.{
  type SoldierNews, SoldierDeath, SoldierEnded, SoldierNextWave, SoldierStatus,
}
import genesis_prime/map/soldier_event.{
  type Effect, type Input, type Key, type Runs, Bring, Died, Due, FoeDied,
  Hitter, Killed, Left, Log, Lost, Moved, Pressed, Rering, Retire, Revived, Tell,
} as rule
import genesis_prime/platform/address/unit_address.{type UnitAddress}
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

/// Player 1's run of the event, started at 1000 and at its first wave, with that wave's keys.
fn first_wave(event: Event) -> #(Runs, List(Key)) {
  let #(runs, effects) =
    after(rule.new(), [
      #(1000, press(1, event)),
      #(1000 + event.first_ms, Due),
    ])
  #(runs, brought(effects))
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
