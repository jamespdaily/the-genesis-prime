//// How a map runs its public events: which of what happens in it reaches the events, what
//// its players are told of them and the one timer they have. The map is World 3460 on the
//// fixture's rows, with PublicEvent 401 moved to that world and its anchor (WorldLocation2
//// 18766, radius 375) to the world's origin; a stored Squirg of faction 874 far from every
//// player lets the event start. What the events themselves do with each input is
//// `map/public_event_test`.

import genesis_prime/data/message/public_event_leave_reason.{LeftArea}
import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Active, Succeeded,
}
import genesis_prime/data/table/id.{
  Creature2Id, Faction2Id, PublicEventId, PublicEventObjectiveId,
  WorldLocation2Id,
}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{
  type QuietServiceStep, OwnEvent, ServiceTimerFired, Started, TimerId, Told,
}
import genesis_prime/shared/combat/kill_credit.{type Credit, Credit}
import genesis_prime/shared/creature/creature_spawn.{Spawn}
import genesis_prime/shared/public_event/news.{
  type News, type ObjectiveNews, Joined, Left, ObjectiveChanged, ObjectiveNews,
  Snapshot,
}
import gleam/int
import gleam/list
import map/map_support
import shared/creature/spawn_support
import support/fixture_tables
import support/map_spawn_support as spawns
import support/place_support
import support/planted_table
import tools/owned_test

/// Runs the body on a started map with the event, whose kill objective needs `needed`
/// kills, and a Squirg of faction 874 as spawn 1 at `x`.
fn on_the_woods(
  needed needed: Int,
  x x: Float,
  body body: fn(State) -> a,
) -> a {
  use tables <- fixture_tables.changes(edits: [
    #("PublicEvent", 401, [#("worldId", planted_table.Integer(3460))]),
    #("PublicEventObjective", 1665, [#("count", planted_table.Integer(needed))]),
    #("WorldLocation2", 18_766, [
      #("position0", planted_table.Float(0.0)),
      #("position2", planted_table.Float(0.0)),
    ]),
  ])
  let squirg =
    Spawn(
      ..spawn_support.battle_beast(number: 1, x:),
      creature_id: Creature2Id(24_039),
      faction_id: 874,
    )
  let state =
    map_support.on_tables(
      tables:,
      spawns: [squirg],
      kinds: spawns.default_kinds(),
    )
  let #(state, _) =
    spawns.feed(state:, at_ms: spawns.started_at_ms, event: OwnEvent(Started))
  body(state)
}

/// The state after connection `connection` joins at the anchor, at `at_ms`.
fn joined(state: State, at_ms: Int, connection: Int) -> State {
  spawns.join(state:, at_ms:, connection:, x: 0.0).0
}

/// The state after that join and the client's being ready, at `at_ms`.
fn ready(state: State, at_ms: Int, connection: Int) -> State {
  spawns.ready(state: joined(state, at_ms, connection), at_ms:, connection:).0
}

/// The public event news a step sends, each with the address it is sent to, in order.
fn told(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(step.Address, News)) {
  list.filter_map(spawns.sends(taken), fn(sent) {
    case sent {
      #(to, map_message.Noticed(notice: map_message.PublicEvent(news:))) ->
        Ok(#(to, news))
      _ -> Error(Nil)
    }
  })
}

/// What one connection's unit is sent of the events in a step.
fn told_to(
  taken: QuietServiceStep(map_message.Outgoing),
  state: State,
  connection: Int,
) -> List(News) {
  let to = step.Unit(map_support.unit(state:, connection:))
  list.filter_map(told(taken), fn(sent) {
    case sent.0 == to {
      True -> Ok(sent.1)
      False -> Error(Nil)
    }
  })
}

fn kill_news(
  status: PublicEventObjectiveStatus,
  count: Int,
  needed: Int,
  elapsed_ms: Int,
) -> ObjectiveNews {
  ObjectiveNews(
    id: PublicEventObjectiveId(1665),
    status:,
    count:,
    needed:,
    elapsed_ms:,
    place: WorldLocation2Id(18_766),
  )
}

fn timed_news(
  status: PublicEventObjectiveStatus,
  count: Int,
  elapsed_ms: Int,
) -> ObjectiveNews {
  ObjectiveNews(
    id: PublicEventObjectiveId(1666),
    status:,
    count:,
    needed: 1,
    elapsed_ms:,
    place: WorldLocation2Id(18_766),
  )
}

fn leave() -> News {
  Left(event_id: PublicEventId(401), reason: LeftArea)
}

/// The leave and the join a player is sent, with the run's progress.
fn leave_then_join(
  elapsed_ms: Int,
  objectives: List(ObjectiveNews),
) -> List(News) {
  [
    leave(),
    Joined(
      Snapshot(event_id: PublicEventId(401), elapsed_ms:, objectives:, places: [
        WorldLocation2Id(18_766),
      ]),
    ),
  ]
}

fn fresh_join(needed: Int) -> List(News) {
  leave_then_join(0, [
    kill_news(Active, 0, needed, 0),
    timed_news(Active, 0, 0),
  ])
}

/// The credit the Squirg's creature tells its killer.
fn credit(unit_id: Int) -> Credit {
  Credit(
    unit_id:,
    creature_id: Creature2Id(24_039),
    faction_id: Faction2Id(874),
    level: 1,
    place: place_support.live_character_place(),
    corpse_for_ms: 60_000,
  )
}

/// The Squirg tells the unit of connection `connection` that it made the kill, at `at_ms`.
fn kill(
  state: State,
  at_ms: Int,
  connection: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(unit_id, life) = spawns.creature_of(state:, spawn: 1)
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(map_message.Relay(
          unit_id:,
          life:,
          to: map_support.unit(state:, connection:),
          payload: map_message.KillCredit(credit: credit(unit_id)),
        )),
      ),
    ),
  )
}

/// The one timer of the step that is not the sweep's, with its delay.
fn event_timer(taken: QuietServiceStep(map_message.Outgoing)) -> #(Int, Int) {
  let assert [timer] =
    list.filter(spawns.timers(taken), fn(timer) {
      TimerId(timer.0) != map.sweep_timer
    })
    as "the step starts one timer beside the sweep's"
  timer
}

fn fire(
  state: State,
  at_ms: Int,
  timer: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(ServiceTimerFired(timer: TimerId(timer))),
  )
}

pub fn a_ready_player_at_the_anchor_is_noticed_the_event_test() -> Nil {
  use <- owned_test.run(60_000)
  use state <- on_the_woods(needed: 25, x: 5000.0)
  let #(state, taken) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  assert told(taken) == [] as "a client that loads is told no event"
  let #(state, taken) = spawns.ready(state:, at_ms: 6100, connection: 1)
  let to = step.Unit(map_support.unit(state:, connection: 1))
  assert told(taken) == list.map(fresh_join(25), fn(news) { #(to, news) })
  assert event_timer(taken).1 == 30_000 as "the timed win's end"
  // The client's later 0xF2s are not another arrival.
  let #(_, taken) = spawns.ready(state:, at_ms: 6200, connection: 1)
  assert told(taken) == []
}

pub fn a_kill_credit_reaches_the_killer_and_the_event_test() -> Nil {
  use <- owned_test.run(60_000)
  use state <- on_the_woods(needed: 25, x: 0.0)
  let state = ready(state, 6000, 1)
  let #(unit_id, _) = spawns.creature_of(state:, spawn: 1)
  let #(_, taken) = kill(state, 7000, 1)
  let to = step.Unit(map_support.unit(state:, connection: 1))
  assert spawns.sends(taken)
    == [
      #(
        to,
        map_message.Relayed(
          delivered: map_message.Tell(
            payload: map_message.KillCredit(credit: credit(unit_id)),
          ),
        ),
      ),
      #(
        to,
        map_message.Noticed(
          notice: map_message.PublicEvent(
            news: ObjectiveChanged(kill_news(Active, 1, 25, 1000)),
          ),
        ),
      ),
    ]
}

pub fn a_leave_of_the_map_is_noticed_before_left_test() -> Nil {
  use <- owned_test.run(60_000)
  use state <- on_the_woods(needed: 25, x: 5000.0)
  let state = ready(state, 6000, 1)
  let to = step.Unit(map_support.unit(state:, connection: 1))
  let #(_, taken) = spawns.leave(state:, at_ms: 7000, connection: 1)
  let sent =
    list.filter(spawns.sends(taken), fn(sent) {
      case sent.1 {
        map_message.Left
        | map_message.Noticed(notice: map_message.PublicEvent(..)) -> True
        _ -> False
      }
    })
  assert sent
    == [
      #(to, map_message.Noticed(notice: map_message.PublicEvent(news: leave()))),
      #(to, map_message.Left),
    ]
}

pub fn the_events_timer_is_not_read_as_a_summon_or_a_respawn_test() -> Nil {
  use <- owned_test.run(60_000)
  use state <- on_the_woods(needed: 25, x: 5000.0)
  let state = joined(state, 6000, 1)
  let #(state, taken) = spawns.ready(state:, at_ms: 6100, connection: 1)
  let #(timer, after_ms) = event_timer(taken)
  assert after_ms == 30_000
  // Fired 1 ms early, it tells nothing and starts again for the rest of the time.
  let #(state, taken) = fire(state, 36_099, timer)
  assert spawns.sends(taken) == []
  assert spawns.timers(taken) == [#(timer, 1)]
  let #(_, taken) = fire(state, 36_100, timer)
  let to = step.Unit(map_support.unit(state:, connection: 1))
  assert spawns.sends(taken)
    == [
      #(
        to,
        map_message.Noticed(
          notice: map_message.PublicEvent(
            news: ObjectiveChanged(timed_news(Succeeded, 1, 30_000)),
          ),
        ),
      ),
    ]
  assert spawns.starts(taken) == []
  assert spawns.timers(taken) == [] as "no deadline is left"
}

pub fn a_rest_that_ends_while_a_player_loads_joins_them_at_their_ready_test() -> Nil {
  use <- owned_test.run(60_000)
  use state <- on_the_woods(needed: 1, x: 0.0)
  let state = joined(state, 6000, 1)
  let #(state, taken) = spawns.ready(state:, at_ms: 6000, connection: 1)
  let #(timer, _) = event_timer(taken)
  // The one kill ends the event, which rests until 307,000.
  let #(state, taken) = kill(state, 7000, 1)
  assert event_timer(taken) == #(timer, 300_000)
  let state = joined(state, 10_000, 2)
  // The rest ends before player 2 is ready: the timer joins player 1 alone, and player 2
  // joins as it is ready, late.
  let #(after, taken) = fire(state, 307_000, timer)
  assert told_to(taken, after, 1) == fresh_join(1)
  assert told_to(taken, after, 2) == []
  let #(after, taken) =
    spawns.ready(state: after, at_ms: 308_000, connection: 2)
  assert told_to(taken, after, 2)
    == leave_then_join(1000, [
      kill_news(Active, 0, 1, 1000),
      timed_news(Active, 0, 1000),
    ])
  // Ready before the timer fires, player 2 starts the run itself and the timer joins
  // player 1.
  let #(state, taken) = spawns.ready(state:, at_ms: 307_000, connection: 2)
  assert told_to(taken, state, 2) == fresh_join(1)
  assert told_to(taken, state, 1) == []
  let #(state, taken) = fire(state, 307_000, timer)
  assert told_to(taken, state, 1) == fresh_join(1)
  assert told_to(taken, state, 2) == []
}

pub fn a_dead_participant_stays_and_is_told_the_progress_test() -> Nil {
  use <- owned_test.run(60_000)
  use state <- on_the_woods(needed: 25, x: 0.0)
  let state = ready(ready(state, 6000, 1), 6000, 2)
  let #(state, taken) =
    spawns.life(state:, at_ms: 7000, connection: 1, alive: False)
  assert told(taken) == [] as "a death leaves no event"
  let #(_, taken) = kill(state, 8000, 2)
  let changed = [ObjectiveChanged(kill_news(Active, 1, 25, 2000))]
  list.each([1, 2], fn(connection) {
    assert told_to(taken, state, connection) == changed
      as int.to_string(connection)
  })
}
