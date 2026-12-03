//// A creature that walks its spawn's route (`genesis_prime/shared/creature/creature_route`) as the creature's
//// rule runs it: where it starts, what its viewers are first sent and the one deadline of a one-way route.
//// Expected values come from these places.
//// - The client's kind 5 (`movement_command.kind_5.timing`, `.fields`, `.late_start`): a unit walks
////   `(now - command time + time offset) x 0.001 x rate` along the route, and a one-way mode holds the end, so the
////   server's `place_at` and each frame agree by the client model `client_x` below, written for the test from that
////   formula over the route's own sampler.
//// - The Design's section 3 (the effective phase, the wire offset, the one-way restart): the route's clock at the
////   map clock's origin is the spawn's node's arrival; a one-way pass is at least 1 second; the offset of a loop is
////   the elapsed time reduced by the period.

import character/world_entry_support
import genesis_prime/data/message/movement_kind_5.{type MovementKind5}
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/unit_movement
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/platform/address/generation
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{
  type QuietServiceStep, CreatureStart, OwnEffect, OwnEvent, ServiceTimerFired,
  Started,
}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/creature/creature.{type State, Settings}
import genesis_prime/unit/creature/creature_fight
import genesis_prime/unit/sight/frames
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/creature_news_support
import support/map_spawn_support
import support/route_walk_support as route_support
import tools/owned_test

const ship = MapId(world_id: 3460, instance: 0)

/// A connection whose clock starts at 0: its kind 0 is the monotonic time itself.
fn entered() {
  world_entry_support.entered_after(clock_origin_ms: 0)
}

/// A creature of the route planted for spawn 1 in `book`, standing at x = `x`, with the map clock starting at
/// `origin` and one viewer; not started.
fn routed(book book: store.Key, x x: Float, origin origin: Int) -> State {
  creature.new(Settings(
    creature: CreatureStart(
      map: ship,
      incarnation: 1,
      unit_id: 7,
      life: 3,
      spawn: spawn_source.Stored(id: SpawnId(1)),
      clock_origin_ms: origin,
      viewers: [#(map_support.address(number: 1), generation.first())],
      ring: [],
    ),
    spawn: spawn_support.battle_beast(number: 1, x:),
    kind: map_spawn_support.default_kinds().default,
    numbers: spawn_support.numbers,
    route: Some(route_support.key_of(content: book, spawn: 1)),
  ))
}

/// The creature started at `at_ms`.
fn started(
  state state: State,
  at_ms at_ms: Int,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  creature.step(state, support.input_at_ms(ms: at_ms, event: OwnEvent(Started)))
}

/// The route's timer fires at `at_ms`.
fn fired(
  state state: State,
  at_ms at_ms: Int,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  creature.step(
    state,
    support.input_at_ms(
      ms: at_ms,
      event: OwnEvent(ServiceTimerFired(timer: creature.route_timer)),
    ),
  )
}

/// The timers a step starts and cancels, one line each.
fn timers(taken taken: QuietServiceStep(creature.Outgoing)) -> List(String) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.StartServiceTimer(timer: step.TimerId(id), after_ms:)) ->
        Ok(
          "start " <> int.to_string(id) <> " after " <> int.to_string(after_ms),
        )
      OwnEffect(step.CancelServiceTimer(timer: step.TimerId(id))) ->
        Ok("cancel " <> int.to_string(id))
      _ -> Error(Nil)
    }
  })
}

/// Where the creature's own rule puts it at `now_ms`.
fn server_x(state state: State, now_ms now_ms: Int) -> Float {
  creature_path.place_at(
    path: creature_fight.path_of(state: creature.fight(state)),
    now_ms:,
  )
  |> start_x
}

fn start_x(place place) -> Float {
  start_place.x(place)
}

/// The kind 5 and the kind 0 of the frame a viewer's connection writes for `path` at its own time `now_ms`.
fn kind_5_at(
  path path: creature_path.Path,
  now_ms now_ms: Int,
) -> #(Int, MovementKind5) {
  let assert Some(Frame(body:, ..)) =
    frames.path_frame(
      entered: entered(),
      unit_id: 7,
      path:,
      face: None,
      now_ms:,
      replaces_route: False,
    )
    as "a route is written as one 0x638"
  let assert Ok(unit_movement.UnitMovement(commands:, ..)) =
    unit_movement.decode(body)
    as "the frame is a 0x638 the client's reader takes"
  let assert [relayed_movement.Time(time), ..more] = commands
    as "the frame starts with kind 0"
  let assert Ok(walk) =
    list.find_map(more, fn(command) {
      case command {
        relayed_movement.SplineWalk(walk) -> Ok(walk)
        _ -> Error(Nil)
      }
    })
    as "the frame holds the kind 5"
  #(time.time, walk)
}

/// Where the client puts the unit at its own time `client_ms` after it took `path`'s frame built at `built_ms`: the
/// formula of the client's sampler over the route's own sampler (`movement_command.kind_5.timing`): the
/// elapsed time is the frame's time offset plus the time since the frame's kind 0.
fn client_x(
  book book: store.Key,
  path path: creature_path.Path,
  built_ms built_ms: Int,
  client_ms client_ms: Int,
) -> Float {
  let #(kind_0, walk) = kind_5_at(path:, now_ms: built_ms)
  let elapsed = walk.time_offset + client_ms - kind_0
  creature_route.drawn_at(
    route: route_support.route_of(content: book, spawn: 1),
    elapsed_ms: elapsed,
  ).0
}

/// A loop of 10 s whose spawn is the interior node 40 units along a leg of 100 (the walk is at an even
/// 10 units a second, so the node is reached 4 s into the pass).
fn loop_book() -> store.Key {
  route_support.installed([
    route_support.Planted(
      ..route_support.plain(spawn: 1, mode: 2, speed: 10.0),
      interior: [40.0],
    ),
  ])
}

fn near(first: Float, second: Float, within: Float) -> Bool {
  float.absolute_value(first -. second) <=. within
}

pub fn a_creature_is_created_at_the_effective_phase_through_retirement_respawn_and_a_boundary_test() -> Nil {
  use <- owned_test.run(30_000)
  let book = loop_book()
  // A spawn at an interior node: the route's own time at the map clock's origin is that node's arrival, 4 s, so
  // a creature created at the origin stands at the node.
  let #(state, _) =
    started(state: routed(book:, x: 40.0, origin: 5000), at_ms: 5000)
  assert near(server_x(state:, now_ms: 5000), 40.0, 0.001)
    as "created at the clock's origin it stands on its spawn's node"
  // Created 43 s later (after an idle retirement, a kill and a next life, or a crash: each starts a new
  // process with the same settings), the place a continuous run would show: 47 s of the route, 7 s into a pass.
  list.each(
    [
      #("after an idle retirement", 48_000, 70.0),
      #("after a kill and a next life", 65_000, 40.0),
    ],
    fn(row) {
      let #(name, now_ms, expected) = row
      let #(state, _) =
        started(state: routed(book:, x: 40.0, origin: 5000), at_ms: now_ms)
      assert near(server_x(state:, now_ms:), expected, 0.001)
        as { name <> ": the place of a continuous run" }
    },
  )
  // A new map run resets the clock: the origin is the new run's start, and the creature stands on its node again.
  let #(state, _) =
    started(state: routed(book:, x: 40.0, origin: 70_000), at_ms: 70_000)
  assert near(server_x(state:, now_ms: 70_000), 40.0, 0.001)
    as "a new map run starts the creature on its node"
  // A start before the origin counts the route's time from 0.
  let #(state, _) =
    started(state: routed(book:, x: 40.0, origin: 5000), at_ms: 500)
  assert near(server_x(state:, now_ms: 500), 0.0, 0.001)
    as "now before the route's own start clamps to the route's start"
  // Two viewers 10 s apart: each frame's offset puts the client where the server is at that moment.
  let #(state, _) =
    started(state: routed(book:, x: 40.0, origin: 5000), at_ms: 5000)
  let path = creature_fight.path_of(state: creature.fight(state))
  list.each([5000, 15_000, 16_234, 27_777], fn(built_ms) {
    list.each([0, 130, 1500], fn(later) {
      let at = built_ms + later
      assert near(
        client_x(book:, path:, built_ms:, client_ms: at),
        server_x(state:, now_ms: at),
        0.02,
      )
        as {
          "a viewer built at "
          <> int.to_string(built_ms)
          <> " is where the server puts the creature at "
          <> int.to_string(at)
        }
    })
  })
  // A one-way route created 3 s before its pass ends arms its timer for exactly the 3 s left, and the restart
  // after it for a whole pass.
  let one_way =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 0, speed: 10.0),
    ])
  let #(state, first) =
    started(state: routed(book: one_way, x: 0.0, origin: 5000), at_ms: 22_000)
  assert timers(first) == ["cancel 0", "start 0 after 3000"]
    as "the route's timer is armed for the 3 s that are left of the pass"
  let #(state, restarted) = fired(state:, at_ms: 25_000)
  assert timers(restarted) == ["cancel 0", "start 0 after 10000"]
    as "the restart arms the next pass in full"
  assert creature_news_support.said_to_the_map(restarted) == ["0x638 to all"]
    as "the restart tells the viewers the route again"
  assert near(server_x(state:, now_ms: 25_000), 0.0, 0.001)
    as "the restarted creature stands at the route's start"
}

/// The route of this mode at this speed over a leg of `length`, the creature of spawn 1 standing at `x` and
/// started at `at_ms` on a clock that began at 0.
fn started_on(
  book book: store.Key,
  x x: Float,
  at_ms at_ms: Int,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  started(state: routed(book:, x:, origin: 0), at_ms:)
}

fn path_of(state state: State) -> creature_path.Path {
  creature_fight.path_of(state: creature.fight(state))
}

pub fn one_way_pictures_encode_the_end_hold_until_the_restart_test() -> Nil {
  use <- owned_test.run(60_000)
  // A pass of 300 ms (a leg of 3 at 10 units a second); the restart floor makes the pass 1,000 ms.
  let book =
    route_support.installed([
      route_support.Planted(
        ..route_support.plain(spawn: 1, mode: 0, speed: 10.0),
        length: 3.0,
      ),
    ])
  let #(state, first) = started_on(book:, x: 0.0, at_ms: 0)
  assert timers(first) == ["cancel 0", "start 0 after 1000"]
    as "the one deadline is the end of the floored pass"
  let before = path_of(state:)
  // A picture built at 1,020, after the walk ended and before the restart is handled: 1,000 is past the 300 ms
  // pass, so the client holds the end node (not a start 20 ms into a new pass).
  assert kind_5_at(path: before, now_ms: 1020).1.time_offset == 1000
    as "the offset is the pass, at most, not the 20 ms since the pass's end"
  assert near(
    client_x(book:, path: before, built_ms: 1020, client_ms: 1020),
    3.0,
    0.001,
  )
    as "the client holds the end node"
  assert near(server_x(state:, now_ms: 1020), 3.0, 0.001)
    as "and so does the server"
  // An existing viewer 10 ms later, on its own clock, and the server agree.
  assert near(
      client_x(book:, path: before, built_ms: 1020, client_ms: 1030),
      3.0,
      0.001,
    )
    && near(server_x(state:, now_ms: 1030), 3.0, 0.001)
    as "an existing viewer is at the end node on both sides"
  // The restart handled at 1,040: 40 ms into the new pass for every viewer.
  let #(state, restarted) = fired(state:, at_ms: 1040)
  assert timers(restarted) == ["cancel 0", "start 0 after 960"]
    as "the next end is 2,000"
  let after = path_of(state:)
  assert kind_5_at(path: after, now_ms: 1040).1.time_offset == 40
    as "after the restart the frame encodes 40"
  assert near(
      client_x(book:, path: after, built_ms: 1040, client_ms: 1040),
      0.4,
      0.001,
    )
    && near(server_x(state:, now_ms: 1040), 0.4, 0.001)
    as "client and server agree at 1,040"
  assert near(
      client_x(book:, path: after, built_ms: 1040, client_ms: 1100),
      1.0,
      0.001,
    )
    && near(server_x(state:, now_ms: 1100), 1.0, 0.001)
    as "and at 1,100"
  // A restart handled several passes late: 3,450 with the first pass started at 0.
  let #(late, _) = started_on(book:, x: 0.0, at_ms: 0)
  let #(late, late_step) = fired(state: late, at_ms: 3450)
  assert timers(late_step) == ["cancel 0", "start 0 after 550"]
    as "the timer is armed for the 550 ms to 4,000, not a deadline in the past"
  let assert creature_path.Routed(cycles: 3, ..) as late_path =
    path_of(state: late)
    as "three whole passes are counted"
  assert kind_5_at(path: late_path, now_ms: 3450).1.time_offset == 450
    as "started at 3,000, the frame encodes 450"
  // A mode 0 and a mode 3 route at 0, mid-pass and past the end.
  let backward =
    route_support.installed([
      route_support.Planted(
        ..route_support.plain(spawn: 1, mode: 3, speed: 10.0),
        length: 3.0,
      ),
    ])
  list.each(
    [
      #("mode 0", book, 0.0, [#(0, 0, 0.0), #(150, 150, 1.5), #(600, 600, 3.0)]),
      #("mode 3", backward, 3.0, [
        #(0, 0, 3.0),
        #(150, 150, 1.5),
        #(600, 600, 0.0),
      ]),
    ],
    fn(row) {
      let #(name, row_book, x, times) = row
      let #(state, _) = started_on(book: row_book, x:, at_ms: 0)
      list.each(times, fn(time) {
        let #(now_ms, offset, expected) = time
        let label = name <> " at " <> int.to_string(now_ms)
        assert kind_5_at(path: path_of(state:), now_ms:).1.time_offset == offset
          as { label <> ": the offset" }
        assert near(
            client_x(
              book: row_book,
              path: path_of(state:),
              built_ms: now_ms,
              client_ms: now_ms,
            ),
            expected,
            0.001,
          )
          && near(server_x(state:, now_ms:), expected, 0.001)
          as {
            label
            <> ": the client and the server put it at "
            <> float.to_string(expected)
          }
      })
    },
  )
  // A spawn on the terminal node of a one-way route starts at the route's start, and its restart is due after the
  // whole pass.
  let #(state, terminal) = started_on(book:, x: 3.0, at_ms: 0)
  assert near(server_x(state:, now_ms: 0), 0.0, 0.001)
    as "a spawn on the terminal node starts at the start of its route (a listed gap)"
  assert timers(terminal) == ["cancel 0", "start 0 after 1000"]
    as "and its restart is due after a whole pass"
}

pub fn loops_and_back_and_forth_encode_the_rounded_phase_and_arm_no_timer_test() -> Nil {
  use <- owned_test.run(60_000)
  // A loop and a back-and-forth route arm no timer, and encode the phase.
  list.each([2, 1, 4, 5], fn(mode) {
    let book =
      route_support.installed([
        route_support.plain(spawn: 1, mode:, speed: 10.0),
      ])
    let #(state, first) = started_on(book:, x: 0.0, at_ms: 0)
    assert timers(first) == []
      as { "mode " <> int.to_string(mode) <> " arms no timer" }
    let route = route_support.route_of(content: book, spawn: 1)
    let period = case creature_route.period_ms(route:) {
      Some(period) -> period
      None -> panic as "a loop and a back-and-forth route have a period"
    }
    assert period
      == case mode {
        2 | 5 -> 10_000.0
        _ -> 20_000.0
      }
      as "a loop's period is a pass, a back-and-forth route's two"
    assert kind_5_at(path: path_of(state:), now_ms: 25_340).1.time_offset
      == case mode {
        // Mode 4 starts a pass in, its spawn's node being the far end.
        4 -> 15_340
        _ -> 5340
      }
      as "the offset is the elapsed time reduced by the period"
  })
  // A period that is not a whole millisecond: a leg of 100 at speed 7 is 14,285.714 ms, so 20,000 ms is 5,714.29
  // into the pass, and the wire carries 5,714.
  let sevens =
    route_support.installed([route_support.plain(spawn: 1, mode: 2, speed: 7.0)])
  let #(state, _) = started_on(book: sevens, x: 0.0, at_ms: 0)
  assert kind_5_at(path: path_of(state:), now_ms: 20_000).1.time_offset == 5714
    as "the phase is rounded once"
}

pub fn a_mode_8_route_encodes_the_period_with_each_end_pause_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // The first pause is 5 s, the last 3 s and one pass 52 s of walking: T + D is 60 s, and the period is
  // 2 x 60 - 5 - 3 = 112 s, not 120.
  let book =
    route_support.installed([
      route_support.Planted(
        ..route_support.plain(spawn: 1, mode: 8, speed: 10.0),
        length: 520.0,
        first_pause: 5.0,
        last_pause: 3.0,
      ),
    ])
  let route = route_support.route_of(content: book, spawn: 1)
  assert creature_route.seconds(route:) == 60.0 as "a pass takes T + D = 60 s"
  assert creature_route.period_ms(route:) == Some(112_000.0)
    as "2 x 60 - 5 - 3 s"
  let #(state, first) = started_on(book:, x: 0.0, at_ms: 0)
  assert timers(first) == [] as "a back-and-forth route arms no timer"
  assert kind_5_at(path: path_of(state:), now_ms: 250_000).1.time_offset
    == 26_000
    as "a late viewer at 250 s encodes 26 s (250 - 224), not the 10 s of a 120 s period"
}

pub fn the_phase_of_a_loop_does_not_drift_after_a_hundred_thousand_wraps_test() -> Nil {
  use <- owned_test.run(60_000)
  // A leg of 100 at speed 7 is 100,000 / 7 ms, so 10^5 wraps are about 1.43 x 10^9 ms (16.5 days).
  let book =
    route_support.installed([route_support.plain(spawn: 1, mode: 2, speed: 7.0)])
  let #(early, _) = started_on(book:, x: 0.0, at_ms: 0)
  let #(late, _) = started_on(book:, x: 0.0, at_ms: 1_428_000_000)
  let now_ms = 1_428_571_428 + 5000
  let offset_early =
    kind_5_at(path: path_of(state: early), now_ms:).1.time_offset
  let offset_late = kind_5_at(path: path_of(state: late), now_ms:).1.time_offset
  assert offset_early == offset_late
    as "two creatures built at different times send the same offset"
  // The exact phase: (now x 7 mod 100,000) / 7 ms, a rational reference with no float in it.
  let exact = int.to_float({ now_ms * 7 } % 100_000) /. 7.0
  assert near(int.to_float(offset_early), exact, 1.0)
    as {
      "the offset "
      <> int.to_string(offset_early)
      <> " is within 1 ms of "
      <> float.to_string(exact)
    }
}

/// The unit the creature appears as, to check a snapshot's burst for the unit news of a route.
fn burst_moves(
  taken taken: QuietServiceStep(creature.Outgoing),
) -> List(creature_path.Path) {
  list.flat_map(creature_news_support.to_the_map(taken), fn(sent) {
    case sent {
      creature.Snapshot(burst:, ..) ->
        list.filter_map(burst, fn(peer) {
          case peer.news {
            unit_news.CreatureMoved(path:) -> Ok(path)
            _ -> Error(Nil)
          }
        })
      creature.Broadcast(..) | creature.Relay(..) | creature.Expired(..) -> []
    }
  })
}

pub fn a_routed_creature_started_by_a_first_sight_walks_for_that_viewer_test() -> Nil {
  use <- owned_test.run(30_000)
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 2, speed: 10.0),
    ])
  // The `Started` snapshot (the player whose first sight starts the creature) carries the route, as `Seen` does.
  let #(state, first) = started_on(book:, x: 0.0, at_ms: 2000)
  let assert [creature_path.Routed(..)] = burst_moves(taken: first)
    as "the snapshot of a start carries the kind 5 news"
  let #(_, seen) =
    creature.step(
      state,
      support.input_at_ms(
        ms: 2500,
        event: OwnEvent(
          step.Told(
            message: creature_news_support.seen(by: step.ConnectionId(2)),
          ),
        ),
      ),
    )
  let assert [creature_path.Routed(..)] = burst_moves(taken: seen)
    as "a later viewer's snapshot carries it too"
  // A creature with no route is unchanged: its start carries no path news.
  let plain =
    creature.new(Settings(
      creature: CreatureStart(
        map: ship,
        incarnation: 1,
        unit_id: 7,
        life: 3,
        spawn: spawn_source.Stored(id: SpawnId(1)),
        clock_origin_ms: 0,
        viewers: [#(map_support.address(number: 1), generation.first())],
        ring: [],
      ),
      spawn: spawn_support.battle_beast(number: 1, x: 0.0),
      kind: map_spawn_support.default_kinds().default,
      numbers: spawn_support.numbers,
      route: None,
    ))
  let #(_, plain_first) = started(state: plain, at_ms: 2000)
  assert burst_moves(taken: plain_first) == []
    as "a creature that walks no route is sent no path with its picture"
  Nil
}
