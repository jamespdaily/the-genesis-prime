//// The public events of a map, run as the pure rule they are: inputs and a time in, the
//// state and what each player is told out. The event under test is the client's
//// PublicEvent 401 ("Zombie Invasion", World 51) as its rows give it: objective 1665 (a
//// type 0 kill of TargetGroup 6490, 25 of them, flags 0x4010), objective 1666 (a type 13
//// timed win of 30,000 ms, flags 0x05), both at WorldLocation2 18766 (radius 375, x 3733.8,
//// z 225.8). The rows are read from the fixture's, so the rule runs without the client's
//// tables; `data/world/public_event_test` checks what they hold.
////
//// Three numbers are the server's guesses, and the tests fix them: a participant leaves
//// beyond a quarter past the radius, a run with no participant is dropped after 180,000 ms,
//// and an event that succeeded rests for 300,000 ms.

import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Active, Succeeded,
}
import genesis_prime/data/table/id.{
  Creature2Id, Faction2Id, PublicEventId, PublicEventObjectiveId, UnitRaceId,
}
import genesis_prime/data/world/public_event.{
  type Event, type Objective, Anchor, Event, Objective, OtherEventType,
  OtherObjective, SubEvent,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event.{
  type Input, type State, Camped, Due, Ended, Killed, Loaded, Moved, Removed,
} as events
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/public_event/news.{
  type News, type ObjectiveNews, End, Ended as EventEnded, ObjectiveChanged,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/fixture_tables
import support/place_support
import support/public_event_support as news_of
import tools/owned_test

const centre_x = 3733.80859375

const centre_y = -1039.5

const centre_z = 225.76815795898438

fn address(number: Int) -> UnitAddress {
  unit_address.issue(
    map: MapId(world_id: 51, instance: 0),
    incarnation: 1,
    number:,
    rank: number,
  )
}

/// The place `east` of the anchor's centre.
fn at(east: Float) -> Place {
  place_support.at(
    world_id: 51,
    world_zone_id: 1242,
    x: centre_x +. east,
    y: centre_y,
    z: centre_z,
  )
}

/// A zombie of faction 874.
fn zombie() -> target_group.Unit {
  target_group.Unit(
    creature_id: Creature2Id(24_039),
    faction_id: Faction2Id(874),
    unit_race_id: UnitRaceId(0),
    set_id: 0,
  )
}

/// A creature the group does not hold.
fn bystander() -> target_group.Unit {
  target_group.Unit(
    creature_id: Creature2Id(1),
    faction_id: Faction2Id(1),
    unit_race_id: UnitRaceId(0),
    set_id: 0,
  )
}

/// Event 401 as the fixture's rows give it.
fn zombie_invasion() -> Event {
  let assert Ok(event) =
    public_event.of_world(tables: fixture_tables.shared(), world_id: 51)
    |> list.find(fn(event) { event.id == PublicEventId(401) })
    as "World 51 holds event 401"
  event
}

fn kill_objective() -> Objective {
  let assert [kill, _] = zombie_invasion().objectives
    as "the kill is event 401's first objective"
  kill
}

fn timed_objective() -> Objective {
  let assert [_, timed] = zombie_invasion().objectives
    as "the timed win is event 401's second objective"
  timed
}

/// A map of World 51 that runs event 401 and stores its zombies.
fn whitevale() -> State {
  events.new(
    events: [zombie_invasion()],
    stored: news_of.stored([zombie(), bystander()]),
  )
}

/// What one player is told of a step's news, in order.
fn told(news: List(#(UnitAddress, News)), number: Int) -> List(News) {
  list.key_filter(news, address(number))
}

fn loaded(number: Int, east: Float) -> Input {
  Loaded(player: address(number), place: at(east))
}

fn moved(number: Int, east: Float) -> Input {
  Moved(player: address(number), place: at(east))
}

fn kill(number: Int) -> Input {
  Killed(by: address(number), unit: zombie())
}

/// `count` kills by the player, all at `at_ms`.
fn kills(number: Int, count: Int, at_ms: Int) -> List(#(Int, Input)) {
  list.repeat(#(at_ms, kill(number)), count)
}

fn kill_news(
  status: PublicEventObjectiveStatus,
  count: Int,
  elapsed_ms: Int,
) -> ObjectiveNews {
  news_of.kill_news(status:, count:, needed: 25, elapsed_ms:)
}

fn fresh_join(elapsed_ms: Int) -> List(News) {
  news_of.fresh_join(needed: 25, elapsed_ms:)
}

/// Whether the event starts in a map that stores these creatures: whether a player who is
/// ready at its anchor is told anything.
fn starts(event: Event, stored: List(target_group.Unit)) -> Bool {
  let state = events.new(events: [event], stored: news_of.stored(stored))
  let #(_, news) = news_of.run(state, [#(0, loaded(1, 0.0))])
  news != []
}

fn with_kill(change: fn(Objective) -> Objective) -> Event {
  Event(..zombie_invasion(), objectives: [
    change(kill_objective()),
    timed_objective(),
  ])
}

fn with_timed(change: fn(Objective) -> Objective) -> Event {
  Event(..zombie_invasion(), objectives: [
    kill_objective(),
    change(timed_objective()),
  ])
}

fn with_radius(radius: Float) -> Event {
  let event = zombie_invasion()
  Event(
    ..event,
    anchor: option.map(event.anchor, fn(anchor) { Anchor(..anchor, radius:) }),
  )
}

pub fn only_an_event_the_server_can_finish_starts_test() -> Nil {
  use <- owned_test.run(5000)
  let event = zombie_invasion()
  let here = [zombie()]
  // A dungeon's event (PublicEvent 161) starts only with as many creatures stored for each
  // step as the step needs: the Blood Pit's (445) needs 3.
  let dungeon = news_of.kel_voreth()
  let boss = news_of.kel_voreth_unit
  let pit = boss(51_068, 184)
  let grond_and_drokk = [boss(32_534, 278), boss(32_536, 184)]
  let without_trogun = [pit, pit, pit, ..grond_and_drokk]
  list.each(
    [
      #("event 161", dungeon, [boss(32_531, 184), ..without_trogun], True),
      #("event 161 with no Trogun stored", dungeon, without_trogun, False),
      #(
        "event 161 with only two pit creatures stored",
        dungeon,
        [boss(32_531, 184), pit, pit, ..grond_and_drokk],
        False,
      ),
      #("event 401", event, here, True),
      #("type 11", Event(..event, event_type: SubEvent), here, True),
      #(
        "a kill with flag 0x01 beside a timed win with it",
        with_kill(fn(kill) { Objective(..kill, flags: 0x4011) }),
        here,
        True,
      ),
      #(
        "type 1, a dungeon",
        Event(..event, event_type: OtherEventType(1)),
        here,
        False,
      ),
      #("a parent event", Event(..event, parent: 400), here, False),
      #("a live event", Event(..event, live_event: 1), here, False),
      #("a minimum level", Event(..event, min_level: 10), here, False),
      #("no objective", Event(..event, objectives: []), here, False),
      #(
        "an objective of type 5",
        with_timed(fn(timed) {
          Objective(..timed, objective_type: OtherObjective(5))
        }),
        here,
        False,
      ),
      #(
        "another team",
        with_kill(fn(kill) { Objective(..kill, team: 2) }),
        here,
        False,
      ),
      #(
        "an objective with a parent",
        with_kill(fn(kill) { Objective(..kill, parent: 1666) }),
        here,
        False,
      ),
      #(
        "a live event's counter",
        with_kill(fn(kill) { Objective(..kill, live_event: 1) }),
        here,
        False,
      ),
      #(
        "no kill objective",
        Event(..event, objectives: [timed_objective()]),
        here,
        False,
      ),
      #(
        "a kill that needs none",
        with_kill(fn(kill) { Objective(..kill, needed: 0) }),
        here,
        False,
      ),
      #("no stored target", event, [bystander()], False),
      #(
        "a failure timer on the event",
        Event(..event, failure_time_ms: 600_000),
        here,
        False,
      ),
      #(
        "a failure timer on the kill",
        with_kill(fn(kill) { Objective(..kill, failure_time_ms: 60_000) }),
        here,
        False,
      ),
      #("no anchor", Event(..event, anchor: None), here, False),
      #("a radius of 0", with_radius(0.0), here, False),
      #(
        "a kill that opens after a timed win the event needs",
        with_timed(fn(timed) { Objective(..timed, flags: 0x01) }),
        here,
        False,
      ),
      #(
        "no objective that decides the end",
        with_kill(fn(kill) { Objective(..kill, flags: 0x04) }),
        here,
        False,
      ),
    ],
    fn(row) {
      let #(name, event, stored, expected) = row
      assert starts(event, stored) == expected as name
    },
  )
}

pub fn a_loaded_player_at_the_anchor_starts_the_run_and_is_told_leave_then_join_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, news) = news_of.run(whitevale(), [#(1000, loaded(1, 0.0))])
  assert told(news, 1) == fresh_join(0)
  assert list.length(news) == 2
  // The run's first deadline is the timed win's.
  assert events.next_deadline(state) == Some(31_000)
}

pub fn a_player_outside_the_radius_joins_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  // In the ring between the radius and a quarter past it, only the leave of a tracker
  // entry the client may still hold; beyond it, nothing.
  list.each(
    [#(376.0, [news_of.leave()]), #(468.0, [news_of.leave()]), #(487.5, [])],
    fn(row) {
      let #(east, expected) = row
      let #(state, news) = news_of.run(whitevale(), [#(1000, loaded(1, east))])
      assert told(news, 1) == expected as int.to_string(list.length(expected))
      assert events.next_deadline(state) == None as "no run started"
      let #(_, news) = news_of.run(state, [#(2000, moved(1, east))])
      assert news == []
    },
  )
  // The distance is on the ground: height does not count.
  let above =
    Loaded(
      player: address(1),
      place: place_support.at(
        world_id: 51,
        world_zone_id: 1242,
        x: centre_x +. 374.0,
        y: centre_y +. 900.0,
        z: centre_z,
      ),
    )
  let #(_, news) = news_of.run(whitevale(), [#(1000, above)])
  assert told(news, 1) == fresh_join(0)
}

pub fn a_participant_leaves_only_beyond_a_quarter_past_the_radius_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = news_of.run(whitevale(), [#(0, loaded(1, 0.0))])
  let #(state, news) = news_of.run(state, [#(100, moved(1, 412.5))])
  assert news == []
  let #(state, news) = news_of.run(state, [#(200, moved(1, 468.0))])
  assert news == []
  let #(state, news) = news_of.run(state, [#(300, moved(1, 469.0))])
  assert told(news, 1) == [news_of.leave()]
  // Back in the ring is still outside the radius.
  let #(state, news) = news_of.run(state, [#(400, moved(1, 412.5))])
  assert news == []
  let #(_, news) = news_of.run(state, [#(500, moved(1, 374.0))])
  assert told(news, 1) == fresh_join(500)
}

pub fn a_late_joiner_is_told_the_progress_so_far_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, news) =
    news_of.run(whitevale(), [
      #(1000, loaded(1, 0.0)),
      #(2000, kill(1)),
      #(6000, loaded(2, 100.0)),
    ])
  assert told(news, 2)
    == news_of.leave_then_join(elapsed_ms: 5000, objectives: [
      kill_news(Active, 1, 5000),
      news_of.timed_news(Active, 0, 5000),
    ])
  assert told(news, 1) == []
}

pub fn a_participants_kill_in_the_group_counts_for_every_participant_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, news) =
    news_of.run(whitevale(), [
      #(0, loaded(1, 0.0)),
      #(0, loaded(2, 0.0)),
      #(1000, kill(1)),
    ])
  let changed = [ObjectiveChanged(kill_news(Active, 1, 1000))]
  assert told(news, 1) == changed
  assert told(news, 2) == changed
  assert list.length(news) == 2
}

pub fn a_kill_outside_the_group_or_by_an_outsider_counts_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = news_of.run(whitevale(), [#(0, loaded(1, 0.0))])
  let #(state, news) =
    news_of.run(state, [#(1000, Killed(by: address(1), unit: bystander()))])
  assert news == []
  let #(state, news) = news_of.run(state, [#(1000, kill(3))])
  assert news == []
  let #(_, news) = news_of.run(state, [#(2000, kill(1))])
  assert told(news, 1) == [ObjectiveChanged(kill_news(Active, 1, 2000))]
}

pub fn the_last_kill_ends_the_event_once_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    news_of.run(whitevale(), [
      #(0, loaded(1, 0.0)),
      #(0, loaded(2, 0.0)),
      ..kills(1, 24, 1000)
    ])
  let #(state, news) = news_of.run(state, [#(5000, kill(2))])
  let ended = [
    ObjectiveChanged(kill_news(Succeeded, 25, 5000)),
    EventEnded(
      End(event_id: PublicEventId(401), elapsed_ms: 5000, objectives: [
        #(PublicEventObjectiveId(1665), Succeeded),
        #(PublicEventObjectiveId(1666), Active),
      ]),
    ),
  ]
  assert told(news, 1) == ended
  assert told(news, 2) == ended
  // No later input ends it again.
  let #(state, news) = news_of.run(state, [#(5000, kill(1))])
  assert news == []
  let #(state, news) = news_of.run(state, [#(6000, moved(1, 900.0))])
  assert news == []
  let #(state, news) = news_of.run(state, [#(31_000, Due(standing: []))])
  assert news == []
  let #(_, news) = news_of.run(state, [#(32_000, loaded(3, 0.0))])
  assert told(news, 3) == [news_of.leave()]
}

pub fn the_timed_objective_succeeds_at_30_seconds_and_the_event_goes_on_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = news_of.run(whitevale(), [#(1000, loaded(1, 0.0))])
  // 29,999 ms after it opened the timed win is still active: a kill tells of itself alone.
  let #(state, news) = news_of.run(state, [#(30_999, kill(1))])
  assert told(news, 1) == [ObjectiveChanged(kill_news(Active, 1, 29_999))]
  let #(after, news) = news_of.run(state, [#(31_000, Due(standing: []))])
  let timed = ObjectiveChanged(news_of.timed_news(Succeeded, 1, 30_000))
  assert told(news, 1) == [timed]
  assert events.next_deadline(after) == None
  let #(_, news) = news_of.run(after, [#(32_000, kill(1))])
  assert told(news, 1) == [ObjectiveChanged(kill_news(Active, 2, 31_000))]
  // A deadline that has passed is settled before the input that finds it.
  let #(_, news) = news_of.run(state, [#(31_000, kill(1))])
  assert told(news, 1)
    == [timed, ObjectiveChanged(kill_news(Active, 2, 30_000))]
}

pub fn an_empty_run_is_dropped_after_three_minutes_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    news_of.run(whitevale(), [
      #(0, loaded(1, 0.0)),
      #(1000, kill(1)),
      #(2000, Removed(player: address(1), why: Camped)),
    ])
  let #(state, news) = news_of.run(state, [#(30_000, Due(standing: []))])
  assert news == []
  assert events.next_deadline(state) == Some(182_000)
  let #(_, news) = news_of.run(state, [#(181_999, loaded(1, 0.0))])
  assert told(news, 1)
    == news_of.leave_then_join(elapsed_ms: 181_999, objectives: [
      kill_news(Active, 1, 181_999),
      news_of.timed_news(Succeeded, 1, 181_999),
    ])
  let #(_, news) = news_of.run(state, [#(182_000, loaded(1, 0.0))])
  assert told(news, 1) == fresh_join(0)
}

pub fn a_rested_event_starts_again_for_players_standing_there_test() -> Nil {
  use <- owned_test.run(5000)
  // The event succeeds at 1000 and rests until 301,000.
  let #(state, _) =
    news_of.run(whitevale(), [
      #(0, loaded(1, 0.0)),
      #(0, loaded(2, 0.0)),
      ..kills(1, 25, 1000)
    ])
  assert events.next_deadline(state) == Some(301_000)
  assert !events.standing_wanted(state:, now_ms: 300_999)
  assert events.standing_wanted(state:, now_ms: 301_000)
  let #(_, news) = news_of.run(state, [#(300_999, loaded(3, 0.0))])
  assert told(news, 3) == [news_of.leave()]
  let #(_, news) = news_of.run(state, [#(301_000, loaded(3, 0.0))])
  assert told(news, 3) == fresh_join(0)
  // The timer's `Due` joins each standing player inside the radius and tells no other.
  let standing = [#(address(1), at(0.0)), #(address(2), at(376.0))]
  let #(after, news) = news_of.run(state, [#(301_000, Due(standing:))])
  assert told(news, 1) == fresh_join(0)
  assert told(news, 2) == []
  assert !events.standing_wanted(state: after, now_ms: 301_000)
  // A move that ends the rest first leaves the deadline due, and its `Due` joins the
  // others.
  let #(state, news) = news_of.run(state, [#(301_000, moved(1, 0.0))])
  assert told(news, 1) == fresh_join(0)
  assert events.next_deadline(state) == Some(301_000)
  assert events.standing_wanted(state:, now_ms: 301_000)
  let standing = [#(address(1), at(0.0)), #(address(2), at(0.0))]
  let #(_, news) = news_of.run(state, [#(301_000, Due(standing:))])
  assert told(news, 2) == fresh_join(0)
  assert told(news, 1) == []
}

pub fn a_lost_connection_is_told_nothing_and_a_camp_is_told_the_leave_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    news_of.run(whitevale(), [#(0, loaded(1, 0.0)), #(0, loaded(2, 0.0))])
  let #(state, news) =
    news_of.run(state, [#(1000, Removed(player: address(1), why: Camped))])
  assert news == [#(address(1), news_of.leave())]
  let #(state, news) =
    news_of.run(state, [#(1000, Removed(player: address(2), why: Ended))])
  assert news == []
  // A player that never took part is told nothing, and one that left counts nothing.
  let #(state, news) =
    news_of.run(state, [#(1000, Removed(player: address(3), why: Camped))])
  assert news == []
  let #(_, news) = news_of.run(state, [#(2000, kill(1))])
  assert news == []
}
