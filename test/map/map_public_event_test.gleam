//// How a map runs its public events: which of what happens in it reaches the events, what
//// its players are told of them and the one timer they have. The map is World 3460 on the
//// fixture's rows, with PublicEvent 401 moved to that world and its anchor (WorldLocation2
//// 18766, radius 375) to the world's origin; a stored Squirg of faction 874 far from every
//// player lets the event start. What the events themselves do with each input is
//// `map/public_event_test`.

import genesis_prime/data/message/public_event_objective_status.{
  Active, Succeeded,
}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/public_event.{Area, Circle, Stored, UnitRecord}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{
  type QuietServiceStep, OwnEvent, ServiceTimerFired, Started, TimerId, Told,
}
import genesis_prime/shared/combat/kill_credit.{type Credit}
import genesis_prime/shared/combat/kill_share.{type Hit, Hit}
import genesis_prime/shared/creature/creature_spawn.{Spawn}
import genesis_prime/shared/public_event/news.{
  type News, Ended, ObjectiveChanged,
}
import gleam/int
import gleam/list
import map/map_support
import shared/creature/spawn_support
import support/event_record_support as records
import support/fixture_tables
import support/map_spawn_support as spawns
import support/planted_table
import support/public_event_support as news_of
import tools/owned_test

/// Runs the body on a started map with the event, whose kill objective needs `needed`
/// kills, and a Squirg of faction 874 as spawn 1 at `x`.
fn on_the_woods(
  needed needed: Int,
  x x: Float,
  body body: fn(State) -> a,
) -> a {
  on_the_woods_of(needed:, x:, edits: [], body:)
}

/// The same, on tables with these edits as well.
fn on_the_woods_of(
  needed needed: Int,
  x x: Float,
  edits edits: List(#(String, Int, List(#(String, planted_table.Cell)))),
  body body: fn(State) -> a,
) -> a {
  use tables <- fixture_tables.changes(edits: [
    #("PublicEvent", 401, [#("worldId", planted_table.Integer(3460))]),
    #("PublicEventObjective", 1665, [#("count", planted_table.Integer(needed))]),
    #("WorldLocation2", 18_766, [
      #("position0", planted_table.Float(0.0)),
      #("position2", planted_table.Float(0.0)),
    ]),
    ..edits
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
      events: [records.zombie_invasion_at_origin()],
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

fn fresh_join(needed: Int) -> List(News) {
  news_of.fresh_join(needed:, elapsed_ms: 0)
}

/// The credit the Squirg's creature tells its killer.
fn credit(unit_id: Int) -> Credit {
  news_of.credit(unit_id:, creature_id: 24_039, faction_id: 874)
}

/// The Squirg tells the unit of connection `connection` that it made the kill, at `at_ms`.
fn kill(
  state: State,
  at_ms: Int,
  connection: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  news_of.relay_kill(
    state:,
    at_ms:,
    spawn: 1,
    connection:,
    creature_id: 24_039,
    faction_id: 874,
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
  assert news_of.noticed(taken) == [] as "a client that loads is told no event"
  let #(state, taken) = spawns.ready(state:, at_ms: 6100, connection: 1)
  let to = step.Unit(map_support.unit(state:, connection: 1))
  assert news_of.noticed(taken)
    == list.map(fresh_join(25), fn(news) { #(to, news) })
  assert event_timer(taken).1 == 30_000 as "the timed win's end"
  // The client's later 0xF2s are not another arrival.
  let #(_, taken) = spawns.ready(state:, at_ms: 6200, connection: 1)
  assert news_of.noticed(taken) == []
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
            news: ObjectiveChanged(news_of.kill_news(Active, 1, 25, 1000)),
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
      #(
        to,
        map_message.Noticed(
          notice: map_message.PublicEvent(news: news_of.leave()),
        ),
      ),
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
            news: ObjectiveChanged(news_of.timed_news(Succeeded, 1, 30_000)),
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
  assert news_of.noticed_to(taken, after, 1) == fresh_join(1)
  assert news_of.noticed_to(taken, after, 2) == []
  let #(after, taken) =
    spawns.ready(state: after, at_ms: 308_000, connection: 2)
  assert news_of.noticed_to(taken, after, 2)
    == news_of.leave_then_join(elapsed_ms: 1000, objectives: [
      news_of.kill_news(Active, 0, 1, 1000),
      news_of.timed_news(Active, 0, 1000),
    ])
  // Ready before the timer fires, player 2 starts the run itself and the timer joins
  // player 1.
  let #(state, taken) = spawns.ready(state:, at_ms: 307_000, connection: 2)
  assert news_of.noticed_to(taken, state, 2) == fresh_join(1)
  assert news_of.noticed_to(taken, state, 1) == []
  let #(state, taken) = fire(state, 307_000, timer)
  assert news_of.noticed_to(taken, state, 1) == fresh_join(1)
  assert news_of.noticed_to(taken, state, 2) == []
}

pub fn a_dead_participant_stays_and_is_told_the_progress_test() -> Nil {
  use <- owned_test.run(60_000)
  use state <- on_the_woods(needed: 25, x: 0.0)
  let state = ready(ready(state, 6000, 1), 6000, 2)
  let #(state, taken) =
    spawns.life(state:, at_ms: 7000, connection: 1, alive: False)
  assert news_of.noticed(taken) == [] as "a death leaves no event"
  let #(_, taken) = kill(state, 8000, 2)
  let changed = [ObjectiveChanged(news_of.kill_news(Active, 1, 25, 2000))]
  list.each([1, 2], fn(connection) {
    assert news_of.noticed_to(taken, state, connection) == changed
      as int.to_string(connection)
  })
}

/// The player of each connection that hit the creature, in this order, in no group.
fn hits_of(state: State, connections: List(Int)) -> List(Hit) {
  list.map(connections, fn(connection) {
    Hit(
      address: map_support.unit(state:, connection:),
      unit_id: connection,
      group_id: 0,
      away: False,
    )
  })
}

/// The creature of spawn 1, a creature of this kind and faction, shares its kill with the map
/// at `at_ms`.
fn shared_kill(
  state state: State,
  at_ms at_ms: Int,
  creature_id creature_id: Int,
  faction_id faction_id: Int,
  hits hits: List(Int),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(unit_id, life) = spawns.creature_of(state:, spawn: 1)
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(
      Told(
        message: map_message.Tells(map_message.KillShared(
          life:,
          credit: news_of.credit(unit_id:, creature_id:, faction_id:),
          hits: hits_of(state, hits),
          fights: True,
        )),
      ),
    ),
  )
}

/// The connections' units the step sends a credit, in order.
fn credited(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(step.Address) {
  list.filter_map(spawns.sends(taken), fn(sent) {
    case sent {
      #(
        to,
        map_message.Relayed(delivered: map_message.Tell(
          payload: map_message.KillCredit(..),
        )),
      ) -> Ok(to)
      _ -> Error(Nil)
    }
  })
}

/// Event 238, which uses the stored beast 5 metres east, in an area no walk of the test leaves.
fn on_the_stored_beast(body body: fn(State) -> a) -> a {
  use tables <- fixture_tables.changes(edits: [
    #("PublicEvent", 238, [#("worldId", planted_table.Integer(3460))]),
  ])
  let record =
    records.record(
      event_id: 238,
      start: Area(Circle(x: 0.0, z: 0.0, radius: 100_000.0)),
      goals: [records.goal(946, step: 1)],
      units: records.brought(946, creature: 73_464, from: 1, count: 1)
        |> list.map(fn(unit) { UnitRecord(..unit, origin: Stored, x: 5.0) }),
    )
  let state =
    map_support.on_tables(
      tables:,
      spawns: [spawn_support.battle_beast(number: 1, x: 5.0)],
      kinds: spawns.default_kinds(),
      events: [record],
    )
  let #(state, _) =
    spawns.feed(state:, at_ms: spawns.started_at_ms, event: OwnEvent(Started))
  body(state)
}

pub fn a_shared_kill_counts_once_for_an_open_world_event_test() -> Nil {
  use <- owned_test.run(60_000)
  let counted = fn(taken, state, connections) {
    let news = ObjectiveChanged(news_of.kill_news(Active, 1, 25, 1000))
    list.map(connections, fn(connection) {
      #(step.Unit(map_support.unit(state:, connection:)), news)
    })
    == news_of.noticed(taken)
  }
  let units = fn(state, connections) {
    list.map(connections, fn(connection) {
      step.Unit(map_support.unit(state:, connection:))
    })
  }
  // Two take part, and both hit: each is sent its credit and the kill counts once.
  {
    use state <- on_the_woods(needed: 25, x: 0.0)
    let state = ready(ready(state, 6000, 1), 6000, 2)
    let #(_, taken) =
      shared_kill(
        state:,
        at_ms: 7000,
        creature_id: 24_039,
        faction_id: 874,
        hits: [1, 2],
      )
    assert credited(taken) == units(state, [1, 2])
    assert counted(taken, state, [1, 2]) as "two participants, one count"
  }
  // One of two takes part (the other's client still loads).
  {
    use state <- on_the_woods(needed: 25, x: 0.0)
    let state = joined(ready(state, 6000, 1), 6000, 2)
    let #(_, taken) =
      shared_kill(
        state:,
        at_ms: 7000,
        creature_id: 24_039,
        faction_id: 874,
        hits: [2, 1],
      )
    assert credited(taken) == units(state, [1, 2])
    assert counted(taken, state, [1])
      as "the participant among them takes the run"
  }
  // None takes part.
  {
    use state <- on_the_woods(needed: 25, x: 0.0)
    let state = ready(state, 6000, 1)
    let state = joined(state, 6000, 2)
    let #(_, taken) =
      shared_kill(
        state:,
        at_ms: 7000,
        creature_id: 24_039,
        faction_id: 874,
        hits: [2],
      )
    assert credited(taken) == units(state, [2])
    assert news_of.noticed(taken) == [] as "no participant shares in the kill"
  }
  // A first-hit creature that a stranger struck first: the participant is owed nothing, and
  // its kill still counts.
  {
    use state <- on_the_woods_of(needed: 25, x: 0.0, edits: [
      #("Creature2", 24_039, [#("flags", planted_table.Integer(0x400))]),
    ])
    let state = joined(ready(state, 6000, 1), 6000, 2)
    let #(_, taken) =
      shared_kill(
        state:,
        at_ms: 7000,
        creature_id: 24_039,
        faction_id: 874,
        hits: [2, 1],
      )
    assert credited(taken) == units(state, [2])
      as "the first hitter alone is owed the kill"
    assert counted(taken, state, [1])
      as "a striker still in the map counts for its event"
  }
  // A stored unit of the run, by its key.
  {
    use state <- on_the_stored_beast
    let #(state, _) = spawns.arrive(state:, at_ms: 6000, connection: 1, x: 0.0)
    let #(_, won) =
      shared_kill(
        state:,
        at_ms: 7000,
        creature_id: 73_464,
        faction_id: 219,
        hits: [1],
      )
    assert list.any(news_of.noticed_to(won, state, 1), fn(news) {
      case news {
        Ended(end:) -> end.won
        _ -> False
      }
    })
      as "the kill of the event's own unit ends the event"
  }
}
