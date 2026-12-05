//// A creature that walks its spawn's route (`genesis_prime/shared/creature/creature_route`) as the creature's
//// rule runs it: where it starts, what its viewers are first sent and the one deadline of a one-way route.
//// Expected values come from these places.
//// - The client's kind 5 (`movement_command.kind_5.timing`, `.fields`, `.late_start`): a unit walks
////   `(now - command time + time offset) x 0.001 x rate` along the route, and a one-way mode holds the end, so the
////   server's `place_at` and each frame agree by the client model `route_support.client_x`, written for the test from that
////   formula over the route's own sampler.
//// - The Design's section 3 (the effective phase, the wire offset, the one-way restart): the route's clock at the
////   map clock's origin is the spawn's node's arrival; a one-way pass is at least 1 second; the offset of a loop is
////   the elapsed time reduced by the period.

import genesis_prime/data/message/half_float
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/platform/address/generation
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/socket/frame
import genesis_prime/platform/step/step.{
  type QuietServiceStep, CreatureStart, OwnEvent, ServiceTimerFired, Started,
}
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_turn
import genesis_prime/shared/unit/unit_news.{type PeerNews, PeerNews}
import genesis_prime/unit/creature/creature.{type State, Settings}
import genesis_prime/unit/creature/creature_fight
import genesis_prime/unit/sight/frames
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import map/map_support
import root/unit_take_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/creature_news_support
import support/game_connection_support
import support/map_spawn_support
import support/route_walk_support as route_support
import support/simple_unit_support
import tools/owned_test

const ship = MapId(world_id: 3460, instance: 0)

/// A creature of the route planted for spawn 1 in `book`, standing at x = `x`, with the map clock starting at
/// `origin` and one viewer; not started.
fn routed(book book: store.Key, x x: Float, origin origin: Int) -> State {
  route_support.creature(
    book: Some(book),
    x:,
    unit_id: 7,
    origin_ms: origin,
    viewers: [1],
  )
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

/// Where the creature's own rule puts it at `now_ms`.
fn server_x(state state: State, now_ms now_ms: Int) -> Float {
  creature_path.place_at(
    path: creature_fight.path_of(state: creature.fight(state)),
    now_ms:,
  )
  |> start_x
}

fn start_x(place place: start_place.Place) -> Float {
  start_place.x(place)
}

/// A loop of 10 s whose spawn is the interior node 40 units along a leg of 100 (the walk is at an even
/// 10 units a second, so the node is reached 4 s into the pass).
fn loop_book() -> store.Key {
  route_support.installed([
    route_support.Planted(
      ..route_support.plain(spawn: 1, mode: 2, speed: 10.0),
      interior: [40.0],
      stands: 40.0,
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
        route_support.client_x(book:, path:, built_ms:, client_ms: at),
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
  assert route_support.timer_lines(taken: first)
    == ["cancel 0", "start 0 after 3000"]
    as "the route's timer is armed for the 3 s that are left of the pass"
  let #(state, restarted) = fired(state:, at_ms: 25_000)
  assert route_support.timer_lines(taken: restarted)
    == ["cancel 0", "start 0 after 10000"]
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
  assert route_support.timer_lines(taken: first)
    == ["cancel 0", "start 0 after 1000"]
    as "the one deadline is the end of the floored pass"
  let before = route_support.path_of(state:)
  // A picture built at 1,020, after the walk ended and before the restart is handled: 1,000 is past the 300 ms
  // pass, so the client holds the end node (not a start 20 ms into a new pass).
  assert route_support.kind_5_at(path: before, now_ms: 1020).1.time_offset
    == 1000
    as "the offset is the pass, at most, not the 20 ms since the pass's end"
  assert near(
    route_support.client_x(book:, path: before, built_ms: 1020, client_ms: 1020),
    3.0,
    0.001,
  )
    as "the client holds the end node"
  assert near(server_x(state:, now_ms: 1020), 3.0, 0.001)
    as "and so does the server"
  // An existing viewer 10 ms later, on its own clock, and the server agree.
  assert near(
      route_support.client_x(
        book:,
        path: before,
        built_ms: 1020,
        client_ms: 1030,
      ),
      3.0,
      0.001,
    )
    && near(server_x(state:, now_ms: 1030), 3.0, 0.001)
    as "an existing viewer is at the end node on both sides"
  // The restart handled at 1,040: 40 ms into the new pass for every viewer.
  let #(state, restarted) = fired(state:, at_ms: 1040)
  assert route_support.timer_lines(taken: restarted)
    == ["cancel 0", "start 0 after 960"]
    as "the next end is 2,000"
  let after = route_support.path_of(state:)
  assert route_support.kind_5_at(path: after, now_ms: 1040).1.time_offset == 40
    as "after the restart the frame encodes 40"
  assert near(
      route_support.client_x(
        book:,
        path: after,
        built_ms: 1040,
        client_ms: 1040,
      ),
      0.4,
      0.001,
    )
    && near(server_x(state:, now_ms: 1040), 0.4, 0.001)
    as "client and server agree at 1,040"
  assert near(
      route_support.client_x(
        book:,
        path: after,
        built_ms: 1040,
        client_ms: 1100,
      ),
      1.0,
      0.001,
    )
    && near(server_x(state:, now_ms: 1100), 1.0, 0.001)
    as "and at 1,100"
  // A restart handled several passes late: 3,450 with the first pass started at 0.
  let #(late, _) = started_on(book:, x: 0.0, at_ms: 0)
  let #(late, late_step) = fired(state: late, at_ms: 3450)
  assert route_support.timer_lines(taken: late_step)
    == ["cancel 0", "start 0 after 550"]
    as "the timer is armed for the 550 ms to 4,000, not a deadline in the past"
  let assert creature_path.Routed(cycles: 3, ..) as late_path =
    route_support.path_of(state: late)
    as "three whole passes are counted"
  assert route_support.kind_5_at(path: late_path, now_ms: 3450).1.time_offset
    == 450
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
        assert route_support.kind_5_at(
            path: route_support.path_of(state:),
            now_ms:,
          ).1.time_offset
          == offset
          as { label <> ": the offset" }
        assert near(
            route_support.client_x(
              book: row_book,
              path: route_support.path_of(state:),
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
  let terminal_book =
    route_support.installed([
      route_support.Planted(
        ..route_support.plain(spawn: 1, mode: 0, speed: 10.0),
        length: 3.0,
        stands: 3.0,
      ),
    ])
  let #(state, terminal) = started_on(book: terminal_book, x: 3.0, at_ms: 0)
  assert near(server_x(state:, now_ms: 0), 0.0, 0.001)
    as "a spawn on the terminal node starts at the start of its route (a listed gap)"
  assert route_support.timer_lines(taken: terminal)
    == ["cancel 0", "start 0 after 1000"]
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
    assert route_support.timer_lines(taken: first) == []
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
    assert route_support.kind_5_at(
        path: route_support.path_of(state:),
        now_ms: 25_340,
      ).1.time_offset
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
  assert route_support.kind_5_at(
      path: route_support.path_of(state:),
      now_ms: 20_000,
    ).1.time_offset
    == 5714
    as "the phase is rounded once"
}

/// A creature on an open route of data mode 0 (data mode 3) over a leg of 100 at speed 10 sends its viewers kind 5 mode 1
/// (mode 4), whose offset is the back-and-forth phase, and starts no route timer: not at its creation, and not for a
/// creation at the end of what was a pass (10 s), where it stands at the turn and walks back.
pub fn an_open_one_way_creature_sends_the_walked_mode_and_arms_no_route_timer_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([#(0, 1, 5340), #(3, 4, 15_340)], fn(row) {
    let #(data_mode, walked_mode, offset) = row
    let label = "data mode " <> int.to_string(data_mode)
    let book =
      route_support.installed([
        route_support.plain(spawn: 1, mode: data_mode, speed: 10.0),
      ])
    let #(state, first) = started_on(book:, x: 0.0, at_ms: 0)
    assert route_support.timer_lines(taken: first) == []
      as { label <> ": its creation starts no route timer" }
    let walk =
      route_support.kind_5_at(
        path: route_support.path_of(state:),
        now_ms: 25_340,
      ).1
    assert walk.mode == walked_mode
      as {
        label
        <> ": the kind 5 carries mode "
        <> int.to_string(walked_mode)
        <> ", it carries "
        <> int.to_string(walk.mode)
      }
    assert walk.time_offset == offset
      as {
        label
        <> ": the offset is the back-and-forth phase, the elapsed time reduced by the period"
      }
    let #(late, at_the_old_end) = started_on(book:, x: 0.0, at_ms: 10_000)
    assert route_support.timer_lines(taken: at_the_old_end) == []
      as { label <> ": a creation at the old pass end starts no route timer" }
    assert near(server_x(state: late, now_ms: 10_000), 100.0, 0.001)
      as { label <> ": at the old pass end it stands at the turn" }
    assert near(server_x(state: late, now_ms: 10_100), 99.0, 0.001)
      as { label <> ": and walks back, not to the start" }
  })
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
  assert route_support.timer_lines(taken: first) == []
    as "a back-and-forth route arms no timer"
  assert route_support.kind_5_at(
      path: route_support.path_of(state:),
      now_ms: 250_000,
    ).1.time_offset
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
    route_support.kind_5_at(path: route_support.path_of(state: early), now_ms:).1.time_offset
  let offset_late =
    route_support.kind_5_at(path: route_support.path_of(state: late), now_ms:).1.time_offset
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
  list.filter_map(creature_news_support.snapshot_burst(taken), fn(peer) {
    case peer.news {
      unit_news.CreatureMoved(path:) -> Ok(path)
      _ -> Error(Nil)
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
      ground: None,
    ))
  let #(_, plain_first) = started(state: plain, at_ms: 2000)
  assert burst_moves(taken: plain_first) == []
    as "a creature that walks no route is sent no path with its picture"
  Nil
}

/// What the client is written again at its first terrain-ready report for one creature that moves.
type Written {
  /// A kind 5: the client model puts the unit where the creature's own rule puts it, now and later.
  Walks(book: store.Key, state: State)
  /// A kind 4 at this kind 0: the points from where the creature is now through those still ahead, the speed, and the
  /// unit the frame keeps the creature facing (a kind 18), none when it turns by its own path (a kind 21).
  Runs(
    time_ms: Int,
    points: List(#(Float, Float, Float)),
    speed: Float,
    faces: Option(Int),
  )
  /// A kind 3: the monotonic time of each point from now on and the points, the first where the creature is now.
  Flies(times: List(Int), points: List(#(Float, Float, Float)))
}

/// A picture to frame: the news that made it and the units set beside them (an object comes by a map notice, not by
/// news), the units it must show (the check of a row that shows nothing it meant to would be empty), the
/// connection's own time at the first 0xF2 and what it is written for each unit that moves, in unit id order.
type Row {
  Row(
    name: String,
    picture: List(PeerNews),
    beside: shown.Picture,
    shown: List(Int),
    ready_ms: Int,
    framed: List(#(Int, Written)),
  )
}

/// The news that show a creature of unit `unit_id` that walks no route: its create alone, as its process sends it.
fn created(unit_id unit_id: Int) -> List(PeerNews) {
  let #(_, taken) =
    started(
      state: route_support.creature(
        book: None,
        x: 0.0,
        unit_id:,
        origin_ms: 0,
        viewers: [1],
      ),
      at_ms: 1000,
    )
  let assert [PeerNews(news: unit_news.CreatureAppeared(..), ..)] as burst =
    creature_news_support.snapshot_burst(taken)
    as "a creature that walks no route is sent its create alone"
  burst
}

/// The news of a creature of unit `unit_id` that moves on `path`: its create, then the path.
fn moves(
  unit_id unit_id: Int,
  path path: creature_path.Path,
) -> List(PeerNews) {
  list.append(created(unit_id:), [
    PeerNews(unit_id:, news: unit_news.CreatureMoved(path:)),
  ])
}

/// A row of a creature of unit 8 that goes by hand-made news, framed at `ready_ms`.
fn row_of(
  name name: String,
  news news: List(PeerNews),
  ready_ms ready_ms: Int,
  framed framed: List(Written),
) -> Row {
  Row(
    name:,
    picture: news,
    beside: dict.new(),
    shown: [8],
    ready_ms:,
    framed: list.map(framed, fn(written) { #(8, written) }),
  )
}

/// A walk of mode `mode` over a leg of `length` (the creature of unit 7 starts at its route's start at 0), its picture
/// and what is framed at `ready_ms`.
fn walk_row(
  name name: String,
  planted planted: route_support.Planted,
  ready_ms ready_ms: Int,
) -> Row {
  let book = route_support.installed([planted])
  let #(state, first) = started_on(book:, x: 0.0, at_ms: 0)
  Row(
    name:,
    picture: creature_news_support.snapshot_burst(first),
    beside: dict.new(),
    shown: [7],
    ready_ms:,
    framed: [#(7, Walks(book:, state:))],
  )
}

/// The creature that walks a route in the picture of each row that must find a frame beside what it leaves out.
fn control() -> #(List(PeerNews), #(Int, Written)) {
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 1, speed: 3.0),
    ])
  let #(state, first) = started_on(book:, x: 0.0, at_ms: 0)
  #(creature_news_support.snapshot_burst(first), #(7, Walks(book:, state:)))
}

/// A row whose picture holds the walking control creature and `news`, and whose one frame is the control's.
fn left_out_row(
  name name: String,
  news news: List(PeerNews),
  shown shown: List(Int),
  ready_ms ready_ms: Int,
) -> Row {
  let #(walking, framed) = control()
  Row(
    name:,
    picture: list.append(walking, news),
    beside: dict.new(),
    shown: [7, ..shown],
    ready_ms:,
    framed: [framed],
  )
}

/// A run of 100 from the origin along x through 30 and 80 to 100, at 10 units a second from `started_ms`.
fn a_run(started_ms started_ms: Int) -> creature_path.Path {
  creature_path.Running(
    from: route_support.at(0.0),
    via: [route_support.at(30.0), route_support.at(80.0)],
    to: route_support.at(100.0),
    started_ms:,
    speed: 10.0,
  )
}

/// A throw through x = 0, 10 and 20 at 1,000, 2,000 and 3,000 ms.
fn the_throw() -> creature_path.Path {
  creature_path.Timed(
    first: #(1000, route_support.at(0.0)),
    rest: [#(2000, route_support.at(10.0)), #(3000, route_support.at(20.0))],
    turned_to: None,
  )
}

fn rows() -> List(Row) {
  let player =
    game_connection_support.another_unit()
    |> fn(unit) { unit_news.Appeared(unit:, generation: generation.first()) }
  [
    walk_row(
      name: "a route of mode 1 (one way, back and forth): the walk as it is at the report",
      planted: route_support.plain(spawn: 1, mode: 1, speed: 3.0),
      ready_ms: 6000,
    ),
    walk_row(
      name: "a loop (mode 2) after more than a period",
      planted: route_support.plain(spawn: 1, mode: 2, speed: 10.0),
      ready_ms: 14_000,
    ),
    walk_row(
      name: "a one-way route (mode 0) at its end node, past the pass and before the restart",
      planted: route_support.Planted(
        ..route_support.plain(spawn: 1, mode: 0, speed: 10.0),
        length: 3.0,
      ),
      ready_ms: 1020,
    ),
    walk_row(
      name: "a mode 8 route in its last pause",
      planted: route_support.Planted(
        ..route_support.plain(spawn: 1, mode: 8, speed: 10.0),
        length: 520.0,
        first_pause: 5.0,
        last_pause: 3.0,
      ),
      ready_ms: 57_800,
    ),
    row_of(
      name: "a run mid-leg: from the place now through the points ahead, at the same speed",
      news: moves(unit_id: 8, path: a_run(started_ms: 1000)),
      ready_ms: 7000,
      framed: [
        Runs(
          time_ms: 7000,
          points: [#(60.0, 0.0, 0.0), #(80.0, 0.0, 0.0), #(100.0, 0.0, 0.0)],
          speed: 10.0,
          faces: None,
        ),
      ],
    ),
    row_of(
      name: "a chaser on a run: the frame keeps it facing the unit it chases (kind 18)",
      news: list.flatten([
        created(unit_id: 8),
        [
          PeerNews(
            unit_id: 8,
            news: unit_news.CreatureFaces(
              face: creature_turn.Unit(unit_id: 1),
              at_ms: 1000,
            ),
          ),
          PeerNews(
            unit_id: 8,
            news: unit_news.CreatureMoved(path: a_run(started_ms: 1000)),
          ),
        ],
      ]),
      ready_ms: 7000,
      framed: [
        Runs(
          time_ms: 7000,
          points: [#(60.0, 0.0, 0.0), #(80.0, 0.0, 0.0), #(100.0, 0.0, 0.0)],
          speed: 10.0,
          faces: Some(1),
        ),
      ],
    ),
    row_of(
      name: "a run not yet started: itself",
      news: moves(unit_id: 8, path: a_run(started_ms: 9000)),
      ready_ms: 7000,
      framed: [
        Runs(
          time_ms: 9000,
          points: [
            #(0.0, 0.0, 0.0),
            #(30.0, 0.0, 0.0),
            #(80.0, 0.0, 0.0),
            #(100.0, 0.0, 0.0),
          ],
          speed: 10.0,
          faces: None,
        ),
      ],
    ),
    left_out_row(
      name: "a run that has arrived: no frame",
      news: moves(unit_id: 8, path: a_run(started_ms: 1000)),
      shown: [8],
      ready_ms: 12_000,
    ),
    row_of(
      name: "a creature in the air: from its place now through the points still ahead",
      news: moves(unit_id: 8, path: the_throw()),
      ready_ms: 1500,
      framed: [
        Flies(times: [1500, 2000, 3000], points: [
          #(5.0, 0.0, 0.0),
          #(10.0, 0.0, 0.0),
          #(20.0, 0.0, 0.0),
        ]),
      ],
    ),
    left_out_row(
      name: "a creature that has landed: no frame",
      news: moves(unit_id: 8, path: the_throw()),
      shown: [8],
      ready_ms: 4000,
    ),
    left_out_row(
      name: "a creature that stands: no frame",
      news: created(unit_id: 8),
      shown: [8],
      ready_ms: 7000,
    ),
    left_out_row(
      name: "another player: no frame",
      news: [PeerNews(unit_id: 9, news: player)],
      shown: [9],
      ready_ms: 7000,
    ),
    Row(
      ..left_out_row(
        name: "a static object: no frame",
        news: [],
        shown: [40],
        ready_ms: 7000,
      ),
      beside: simple_unit_support.picture(
        creature_id: 73_422,
        faction_id: 219,
        checklist_index: 5,
        gap: 1.0,
        hostile_to: Hostile(exile: False, dominion: False),
      ),
    ),
    left_out_row(
      name: "a creature that died and was placed where it fell: no frame",
      news: list.flatten([
        moves(unit_id: 8, path: a_run(started_ms: 1000)),
        [
          PeerNews(unit_id: 8, news: unit_news.Died),
          PeerNews(
            unit_id: 8,
            news: unit_news.CreaturePlaced(
              place: route_support.at(50.0),
              at_ms: 3000,
            ),
          ),
        ],
      ]),
      shown: [8],
      ready_ms: 7000,
    ),
    row_of(
      name: "a thrown creature that died in the air flies on, as its process lets it (stand_still keeps a flight), so it is framed",
      news: list.append(moves(unit_id: 8, path: the_throw()), [
        PeerNews(unit_id: 8, news: unit_news.Died),
      ]),
      ready_ms: 1500,
      framed: [
        Flies(times: [1500, 2000, 3000], points: [
          #(5.0, 0.0, 0.0),
          #(10.0, 0.0, 0.0),
          #(20.0, 0.0, 0.0),
        ]),
      ],
    ),
  ]
}

/// The frame of the unit `unit_id` among `written`, which is exactly one, and its commands.
fn commands_for(
  written written: List(frame.Frame),
  unit_id unit_id: Int,
  name name: String,
) -> #(frame.Frame, List(relayed_movement.RelayedMovement)) {
  let assert [#(frame, commands)] =
    list.filter_map(written, fn(frame) {
      route_support.commands_of(frame:, unit_id:)
      |> result.map(fn(commands) { #(frame, commands) })
    })
    as { name <> ": one 0x638 for unit " <> int.to_string(unit_id) }
  #(frame, commands)
}

fn points_near(
  found found: List(#(Float, Float, Float)),
  expected expected: List(#(Float, Float, Float)),
) -> Bool {
  list.length(found) == list.length(expected)
  && list.all(list.zip(found, expected), fn(pair) {
    near(pair.0.0, pair.1.0, 0.001)
    && near(pair.0.1, pair.1.1, 0.001)
    && near(pair.0.2, pair.1.2, 0.001)
  })
}

/// The one check of a row: the connection takes the picture's news, the first 0xF2's frames are made at `ready_ms`,
/// and each unit that moves has exactly the frame the row says (the client's reading of it: `HandleMessage0638`
/// applies the frame's own time sample before its commands, so a kind 0 at `ready_ms` is the client's own time), and
/// no other unit has one.
fn check(row row: Row) -> Nil {
  let Row(name:, picture:, beside:, shown: expected_shown, ready_ms:, framed:) =
    row
  let unit =
    unit_take_support.with_news(
      state: unit_take_support.entered(),
      news: picture,
      monotonic_ms: 1000,
    )
  let unit = unit_state.State(..unit, shown: dict.merge(unit.shown, beside))
  assert list.sort(dict.keys(unit.shown), int.compare) == expected_shown
    as { name <> ": the picture shows the units the row means" }
  let written = frames.moving_creatures_framed(entered: unit, now_ms: ready_ms)
  assert list.length(written) == list.length(framed)
    as {
      name <> ": a frame for each creature that moves and for no other unit"
    }
  list.each(framed, fn(entry) {
    let #(unit_id, expected) = entry
    let #(frame, commands) = commands_for(written:, unit_id:, name:)
    case expected {
      Walks(book:, state:) -> {
        let assert Ok(#(kind_0, _)) = route_support.kind_5_of(frame:, unit_id:)
          as { name <> ": the frame holds a kind 5" }
        assert kind_0 == ready_ms
          as { name <> ": its kind 0 is the connection's own time" }
        list.each([0, 130, 1500, 4000], fn(later) {
          let at = ready_ms + later
          assert near(
            route_support.client_x_of(
              book:,
              unit_id:,
              written: [#(ready_ms, frame)],
              client_ms: at,
            ),
            server_x(state:, now_ms: at),
            0.02,
          )
            as {
              name
              <> ": the client is where the server holds the creature "
              <> int.to_string(later)
              <> " ms after the report"
            }
        })
      }
      Runs(time_ms:, points:, speed:, faces:) -> {
        let assert [
          relayed_movement.Time(time),
          relayed_movement.Path(path),
          ..
        ] = commands
          as { name <> ": a kind 0 and a kind 4" }
        assert time.time == time_ms
          as { name <> ": the run starts at its time" }
        assert path.path_type == 0 && path.mode == 0
        assert points_near(
          found: list.map(path.points, fn(vector) {
            route_support.point_of(vector:)
          }),
          expected: points,
        )
          as { name <> ": the points" }
        let assert Ok(sent) = half_float.client_value(bits: path.speed)
        assert near(sent, speed, 0.001) as { name <> ": the speed" }
        let faced =
          list.filter_map(commands, fn(command) {
            case command {
              relayed_movement.FaceUnit(face) -> Ok(face.unit_id)
              _ -> Error(Nil)
            }
          })
        assert faced == option.values([faces])
          as { name <> ": the unit the frame keeps it facing" }
      }
      Flies(times:, points:) -> {
        let assert [
          relayed_movement.Time(time),
          relayed_movement.TimedPath(flight),
          ..
        ] = commands
          as { name <> ": a kind 0 and a kind 3" }
        assert flight.times == times as { name <> ": the time of each point" }
        assert time.time == ready_ms as { name <> ": the flight starts now" }
        assert points_near(
          found: list.map(flight.points, fn(vector) {
            route_support.point_of(vector:)
          }),
          expected: points,
        )
          as { name <> ": the points" }
      }
    }
  })
}

/// The client's own reading of the frames the first terrain-ready report writes again, one row for each case: the
/// frame starts the creature's walk where the server holds it at that report, whatever the held frames of the entry
/// started earlier (the client starts a walk when it handles the frame: `movement_command.kind_5.timing`,
/// `movement_command.kind_0`, and `opcode.0x638.replaces_running_movement` for a command that replaces the running one).
pub fn a_creature_that_moves_is_framed_again_at_terrain_ready_from_where_it_is_now_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(rows(), fn(row) { check(row:) })
}
