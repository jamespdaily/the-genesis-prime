//// The duels on the map (genesis_prime/map/map with genesis_prime/map/duel): who hears each
//// message, and the one timer beside the spawns' timers. Expected values come from these
//// places.
//// - `0x1403de240`: message 0x894 with reason 5 clears the duel of any client that gets it,
////   so a result goes to the two only; 4 is declined (`opcode.0x894`).
//// - `0x1403ddec0`: 0x896 names both by unit id, and any client but the two prints a line
////   with their names, so it goes to each player who sees both (a server choice: the client
////   finds the names by unit id).
//// - WorldZone 137 has no PvP rule and 799 is a Sanctuary.
//// - `0x1403ed371`: every client that gets 0x893 shows the countdown, whoever it names, so
////   only the two are sent it, and the start with it.
//// - `0x1403de240` finds the names of a result by unit id, so an onlooker is told before it
////   loses the unit of the one who left.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{type QuietServiceStep, OwnEvent, Told}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import gleam/string
import map/map_support
import support/connection_rule_support as support
import support/map_spawn_support as spawns
import support/place_support
import tools/owned_test

/// The Virtual Defense Dagun.
const dagun = 73_465

/// What a step of the map does.
type Taken =
  QuietServiceStep(map_message.Outgoing)

/// A place `x` units along in a zone with no PvP rule.
fn open_ground(x: Float) -> Place {
  place_support.at(world_id: 3460, world_zone_id: 137, x:, y: 0.0, z: 0.0)
}

/// A join on open ground at `x` whose client is ready: the state and the unit id.
fn entered(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  x x: Float,
) -> #(State, Int, Taken) {
  let #(state, joined) =
    spawns.join_hiding_at(
      state:,
      at_ms:,
      connection:,
      place: open_ground(x),
      alive: True,
      hidden: set.new(),
    )
  let unit_id = spawns.joined_unit_id(joined)
  let #(state, _) = spawns.ready(state:, at_ms:, connection:)
  #(state, unit_id, joined)
}

fn tell(state: State, at_ms: Int, told: map_message.Told) -> #(State, Taken) {
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(Told(message: map_message.Tells(told))),
  )
}

fn asks(
  state: State,
  at_ms: Int,
  connection: Int,
  target: Option(Int),
) -> #(State, Taken) {
  tell(
    state,
    at_ms,
    map_message.DuelAsked(
      from: map_support.unit(state:, connection:),
      target:,
      in_combat: False,
      target_in_combat: False,
    ),
  )
}

/// What the step tells players of duels, by the connection, in the order sent.
fn duel_sends(taken: Taken) -> List(#(Int, String)) {
  list.filter(spawns.player_sends(taken), fn(sent) {
    string.starts_with(sent.1, "Duel ")
  })
}

fn challenge_line(first: Int, second: Int) -> String {
  "Duel challenge " <> int.to_string(first) <> " of " <> int.to_string(second)
}

fn ended(winner: Int, loser: Int, reason: Int) -> String {
  "Duel ended "
  <> int.to_string(winner)
  <> " over "
  <> int.to_string(loser)
  <> " reason "
  <> int.to_string(reason)
}

pub fn the_duel_timer_is_not_taken_for_a_spawns_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = spawns.started(at: [100.0])
  let #(state, one, joined) =
    entered(state:, at_ms: 6000, connection: 1, x: 0.0)
  let #(state, two, _) = entered(state:, at_ms: 6100, connection: 2, x: 10.0)
  let assert [#(watch, _)] = spawns.starts(joined) as "the creature starts"
  let #(state, crashed) = spawns.creature_ended(state:, at_ms: 6200, watch:)
  let assert [#(restart, _)] = spawns.timers(crashed) as "a restart waits"
  let #(state, summoned) =
    spawns.summon(
      state:,
      at_ms: 6300,
      caller: 50,
      connection: 1,
      creature_id: dagun,
    )
  let assert [#(settle, 0)] = spawns.timers(summoned) as "a summon waits"
  let #(state, asked) = asks(state, 7000, 1, Some(two))
  let assert [#(duel_timer, 30_000)] = spawns.timers(asked)
    as "a timer for the challenge's end"
  assert duel_timer != restart && duel_timer != settle

  let #(state, over) =
    spawns.start_settled(state:, at_ms: 37_000, spawn: duel_timer)
  assert duel_sends(over)
    == [#(1, ended(one, two, 5)), #(2, ended(one, two, 5))]
  assert spawns.starts(over) == [] as "no creature starts for it"
  assert support.replies(over) == [] as "the summon still waits"

  let #(state, settled) =
    spawns.start_settled(state:, at_ms: 37_100, spawn: settle)
  assert list.length(support.replies(settled)) == 1
    as "the summon is answered by its own timer"
  let #(_, restarted) =
    spawns.start_settled(state:, at_ms: 66_200, spawn: restart)
  assert list.length(spawns.starts(restarted)) == 1
    as "the spawn restarts by its own timer"
}

pub fn a_cancel_reaches_only_the_two_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = map_support.empty(incarnation: 1)
  let #(state, _) =
    spawns.feed(state:, at_ms: 5000, event: OwnEvent(step.Started))
  let #(state, one, _) = entered(state:, at_ms: 6000, connection: 1, x: 0.0)
  let #(state, two, joined) =
    entered(state:, at_ms: 6100, connection: 2, x: 10.0)
  let assert Ok(watch) = spawns.watch_of(joined) as "the map watches the unit"
  let #(state, _, _) = entered(state:, at_ms: 6200, connection: 3, x: 20.0)
  let #(state, _, _) =
    entered(state:, at_ms: 6300, connection: 4, x: spawns.far)

  // A refusal is the asker's alone.
  let #(state, refused) = asks(state, 7000, 1, Some(999))
  assert duel_sends(refused) == [#(1, "Duel failed 12")]
    as "a unit that is no player of the map"
  let #(state, none) = asks(state, 7100, 1, None)
  assert duel_sends(none) == [#(1, "Duel failed 12")] as "no target"

  // A challenge reaches the two and whoever sees both.
  let #(state, asked) = asks(state, 8000, 1, Some(two))
  assert duel_sends(asked)
    == [
      #(1, challenge_line(one, two)),
      #(2, challenge_line(one, two)),
      #(3, challenge_line(one, two)),
    ]

  // Its end reaches the two only: declined, then cancelled by each other cause.
  let #(state, declined) =
    tell(
      state,
      9000,
      map_message.DuelDeclined(
        from: map_support.unit(state:, connection: 2),
        challenger_unit_id: one,
      ),
    )
  assert duel_sends(declined)
    == [#(1, ended(one, two, 4)), #(2, ended(one, two, 4))]

  // The same challenge ended by each of the other causes.
  let #(challenged, _) = asks(state, 10_000, 1, Some(two))
  let #(_, died) =
    spawns.life(state: challenged, at_ms: 10_100, connection: 2, alive: False)
  assert duel_sends(died)
    == [#(1, ended(one, two, 5)), #(2, ended(one, two, 5))]
    as "the player asked dies"
  let #(gone, left) =
    spawns.leave(state: challenged, at_ms: 10_200, connection: 2)
  assert duel_sends(left) == [#(1, ended(one, two, 5))]
    as "the one who left is sent nothing"
  let #(_, late) = asks(gone, 10_250, 1, Some(two))
  assert duel_sends(late) == [#(1, "Duel failed 12")]
    as "an ask of the one who left, still named by the asker"
  let #(_, crashed) =
    spawns.feed(
      state: challenged,
      at_ms: 10_200,
      event: step.WatchEnded(watch:, end: step.Crashed),
    )
  assert duel_sends(crashed) == [#(1, ended(one, two, 5))]
    as "the unit of the player asked crashes"
  let #(_, walked) =
    spawns.move_to(
      state: challenged,
      at_ms: 10_300,
      connection: 2,
      place: start_place.in_zone(open_ground(10.0), 799),
    )
  assert duel_sends(walked)
    == [#(1, ended(one, two, 4)), #(2, ended(one, two, 4))]
    as "the player asked walks into a Sanctuary and declines"
}

pub fn a_player_whose_client_loads_cannot_be_asked_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = map_support.empty(incarnation: 1)
  let #(state, _) =
    spawns.feed(state:, at_ms: 5000, event: OwnEvent(step.Started))
  let #(state, one, _) = entered(state:, at_ms: 6000, connection: 1, x: 0.0)
  let #(state, joined) =
    spawns.join_hiding_at(
      state:,
      at_ms: 6100,
      connection: 2,
      place: open_ground(10.0),
      alive: True,
      hidden: set.new(),
    )
  let two = spawns.joined_unit_id(joined)
  let #(state, early) = asks(state, 7000, 1, Some(two))
  assert duel_sends(early) == [#(1, "Duel failed 12")]
    as "a client that loads has no unit of its own (opcode.0x896)"
  let #(state, _) = spawns.ready(state:, at_ms: 7100, connection: 2)
  let #(_, asked) = asks(state, 7200, 1, Some(two))
  assert duel_sends(asked)
    == [#(1, challenge_line(one, two)), #(2, challenge_line(one, two))]
}

/// Players 1 and 2 near each other with 3, who sees both, and 4 far off: the state, the two
/// unit ids and the watch of player 2.
fn four_entered() -> #(State, Int, Int, step.WatchId) {
  let state = map_support.empty(incarnation: 1)
  let #(state, _) =
    spawns.feed(state:, at_ms: 5000, event: OwnEvent(step.Started))
  let #(state, one, _) = entered(state:, at_ms: 6000, connection: 1, x: 0.0)
  let #(state, two, joined) =
    entered(state:, at_ms: 6100, connection: 2, x: 10.0)
  let assert Ok(watch) = spawns.watch_of(joined) as "the map watches the unit"
  let #(state, _, _) = entered(state:, at_ms: 6200, connection: 3, x: 20.0)
  let #(state, _, _) =
    entered(state:, at_ms: 6300, connection: 4, x: spawns.far)
  #(state, one, two, watch)
}

/// Player 2 says yes to the challenge of the unit `one`.
fn yes(state: State, at_ms: Int, one: Int) -> #(State, Taken) {
  tell(
    state,
    at_ms,
    map_message.DuelAccepted(
      from: map_support.unit(state:, connection: 2),
      challenger_unit_id: one,
    ),
  )
}

fn countdown_line(first: Int, second: Int) -> String {
  "Duel countdown " <> int.to_string(first) <> " of " <> int.to_string(second)
}

fn start_line(first: Int, second: Int) -> String {
  "Duel start " <> int.to_string(first) <> " of " <> int.to_string(second)
}

pub fn the_countdown_and_the_start_reach_only_the_two_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, one, two, _) = four_entered()
  let #(state, _) = asks(state, 7000, 1, Some(two))
  let #(state, counted) = yes(state, 8000, one)
  assert duel_sends(counted)
    == [#(1, countdown_line(one, two)), #(2, countdown_line(one, two))]
  let assert [#(timer, 5000)] = spawns.timers(counted)
    as "GameFormula 896's 5000 ms"
  let #(_, begun) = spawns.start_settled(state:, at_ms: 13_000, spawn: timer)
  assert duel_sends(begun)
    == [#(1, start_line(one, two)), #(2, start_line(one, two))]
}

pub fn the_result_reaches_the_one_who_stays_before_the_leaver_is_removed_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, one, two, watch) = four_entered()
  let #(state, _) = asks(state, 7000, 1, Some(two))
  let #(state, counted) = yes(state, 8000, one)
  let assert [#(timer, _)] = spawns.timers(counted) as "the countdown"
  let #(state, _) = spawns.start_settled(state:, at_ms: 13_000, spawn: timer)
  let #(_, left) = spawns.leave(state:, at_ms: 14_000, connection: 2)
  let #(_, crashed) =
    spawns.feed(
      state:,
      at_ms: 14_000,
      event: step.WatchEnded(watch:, end: step.Crashed),
    )
  list.each([left, crashed], fn(taken) {
    assert duel_sends(taken)
      == [#(1, ended(one, two, 3)), #(3, ended(one, two, 3))]
      as "the one who stays and the onlooker, never the one who left"
    list.each([1, 3], fn(connection) {
      let told =
        list.filter_map(spawns.player_sends(taken), fn(sent) {
          case sent.0 == connection {
            True -> Ok(sent.1)
            False -> Error(Nil)
          }
        })
      assert list.first(told) == Ok(ended(one, two, 3))
        as "before the unit of the one who left is removed"
      assert list.length(told) > 1 as "and the unit is removed"
    })
  })
}
