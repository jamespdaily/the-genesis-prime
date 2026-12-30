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
//// - Creature2 47128 is the Exile's duel flag and 47130 the Dominion's; which one stands by
////   the challenger's faction is bezgelor's choice. It stands from the accept to the end.

import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{type QuietServiceStep, OwnEvent, Told}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/static_object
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
import unit/life/player_life_support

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
  let #(state, one, two, watch) = four_entered()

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
      #(1, spawns.duel_pair("challenge", one, two)),
      #(2, spawns.duel_pair("challenge", one, two)),
      #(3, spawns.duel_pair("challenge", one, two)),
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
    == [
      #(1, spawns.duel_pair("challenge", one, two)),
      #(2, spawns.duel_pair("challenge", one, two)),
    ]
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

pub fn the_countdown_and_the_start_reach_only_the_two_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, one, two, _) = four_entered()
  let #(state, _) = asks(state, 7000, 1, Some(two))
  let #(state, counted) = yes(state, 8000, one)
  assert duel_sends(counted)
    == [
      #(1, spawns.duel_pair("countdown", one, two)),
      #(2, spawns.duel_pair("countdown", one, two)),
    ]
  let assert [#(timer, 5000)] = spawns.timers(counted)
    as "GameFormula 896's 5000 ms"
  let #(_, begun) = spawns.start_settled(state:, at_ms: 13_000, spawn: timer)
  assert duel_sends(begun)
    == [
      #(1, spawns.duel_pair("start", one, two)),
      #(2, spawns.duel_pair("start", one, two)),
    ]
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

/// What the step shows and takes away of static objects, by connection: a flag that stands as
/// its Creature2 and unit id, and each unit taken away. The map of these tests holds no other
/// static object.
fn flag_sends(taken: Taken) -> List(#(Int, String)) {
  list.flat_map(support.sends(taken), fn(sent) {
    case sent.1 {
      map_message.Noticed(notice: map_message.ObjectsSeen(units:)) ->
        list.map(units, fn(unit) {
          let Creature2Id(creature) = static_object.creature_id(created: unit.1)
          #(sent.0, stands(creature, static_object.unit_id(created: unit.1)))
        })
      map_message.Noticed(notice: map_message.ObjectsUnseen(unit_ids:)) ->
        list.map(unit_ids, fn(unit_id) { #(sent.0, gone(unit_id)) })
      _ -> []
    }
  })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

fn stands(creature: Int, unit_id: Int) -> String {
  "Creature2 " <> int.to_string(creature) <> " as " <> int.to_string(unit_id)
}

fn gone(unit_id: Int) -> String {
  "gone " <> int.to_string(unit_id)
}

/// A scene of players 1 and 2 of the faction `faction_id` ten units apart, whose clients are
/// ready, after 1 asked 2 and 2 said yes: the state, the watch of player 2's unit, the step of
/// the yes and the countdown's timer.
fn accepted(faction_id: Int) -> #(State, step.WatchId, Taken, Int) {
  let state = map_support.empty(incarnation: 1)
  let #(state, _) =
    spawns.feed(state:, at_ms: 5000, event: OwnEvent(step.Started))
  let #(state, one, _) =
    entered_of(state:, at_ms: 6000, connection: 1, x: 0.0, faction_id:)
  let #(state, two, joined) =
    entered_of(state:, at_ms: 6100, connection: 2, x: 10.0, faction_id:)
  let assert Ok(watch) = spawns.watch_of(joined) as "the map watches the unit"
  let #(state, asked) = asks(state, 7000, 1, Some(two))
  assert flag_sends(asked) == [] as "a challenge that waits has no flag"
  let #(state, counted) = yes(state, 8000, one)
  let assert [#(timer, 5000)] = spawns.timers(counted) as "the countdown"
  #(state, watch, counted, timer)
}

/// As `entered`, a player of the faction `faction_id`: it joins where such a join puts it, a
/// Sanctuary, and walks out to open ground.
fn entered_of(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
  x x: Float,
  faction_id faction_id: Int,
) -> #(State, Int, Taken) {
  let #(state, joined) =
    spawns.join_of_faction(state:, at_ms:, connection:, x:, faction_id:)
  let unit_id = spawns.joined_unit_id(joined)
  let #(state, _) = spawns.ready(state:, at_ms:, connection:)
  let #(state, walked) =
    spawns.move_to(state:, at_ms:, connection:, place: open_ground(x))
  #(
    state,
    unit_id,
    step.Effects(list.append(
      support.effects_of(joined),
      support.effects_of(walked),
    )),
  )
}

/// The unit id of the flag the step shows player 1.
fn flag_id(taken: Taken, creature: Int) -> Int {
  let assert [unit_id] =
    list.flat_map(support.sends(taken), fn(sent) {
      case sent {
        #(1, map_message.Noticed(notice: map_message.ObjectsSeen(units:))) ->
          list.map(units, fn(unit) { static_object.unit_id(created: unit.1) })
        _ -> []
      }
    })
    as "player 1 is shown one object"
  assert list.contains(flag_sends(taken), #(1, stands(creature, unit_id)))
  unit_id
}

pub fn the_flag_stands_from_the_accept_to_the_end_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([#(167, 47_128), #(166, 47_130)], fn(row) {
    let #(faction_id, creature) = row
    let #(state, watch, counted, timer) = accepted(faction_id)
    let flag = flag_id(counted, creature)
    assert flag_sends(counted)
      == [#(1, stands(creature, flag)), #(2, stands(creature, flag))]
      as "both are shown the flag at the accept"

    // Who arrives later sees it, and is told it goes.
    let #(state, _, joined) =
      entered_of(state:, at_ms: 9000, connection: 3, x: 20.0, faction_id:)
    assert flag_sends(joined) == [#(3, stands(creature, flag))]
      as "a later arrival is shown it"

    let taken_from = fn(connections: List(Int)) {
      list.map(connections, fn(connection) { #(connection, gone(flag)) })
    }
    // What leaves no flag: a new join is shown nothing.
    let no_flag_left = fn(state, why: String) {
      let #(_, _, joined) =
        entered_of(state:, at_ms: 90_000, connection: 4, x: 30.0, faction_id:)
      assert flag_sends(joined) == [] as why
    }
    let #(running, _) =
      spawns.start_settled(state:, at_ms: 13_000, spawn: timer)
    let forfeit = fn(state, at_ms) {
      tell(
        state,
        at_ms,
        map_message.DuelForfeited(from: map_support.unit(state:, connection: 1)),
      )
    }

    // Every end in the countdown.
    let #(next, ended) =
      spawns.life(state:, at_ms: 10_000, connection: 2, alive: False)
    assert flag_sends(ended) == taken_from([1, 2, 3]) as "a death"
    no_flag_left(next, "a death")
    let #(next, ended) = spawns.leave(state:, at_ms: 10_000, connection: 2)
    assert flag_sends(ended) == taken_from([1, 3])
      as "a leave: the one who left is sent nothing"
    no_flag_left(next, "a leave")
    let #(next, ended) =
      spawns.feed(
        state:,
        at_ms: 10_000,
        event: step.WatchEnded(watch:, end: step.Crashed),
      )
    assert flag_sends(ended) == taken_from([1, 3]) as "a crash"
    no_flag_left(next, "a crash")
    let #(next, ended) =
      spawns.move_to(
        state:,
        at_ms: 10_000,
        connection: 2,
        place: start_place.in_zone(open_ground(10.0), 799),
      )
    assert flag_sends(ended) == taken_from([1, 2, 3]) as "a Sanctuary"
    no_flag_left(next, "a Sanctuary")

    // Every end after the start.
    let #(next, ended) = forfeit(running, 14_000)
    assert flag_sends(ended) == taken_from([1, 2, 3]) as "a give-up"
    no_flag_left(next, "a give-up")
    let #(out, warned) =
      spawns.move_to(state: running, at_ms: 14_000, connection: 2, place: {
        open_ground(70.0)
      })
    assert duel_sends(warned) == [#(2, "Duel left the area")]
      as "65 m from the middle"
    assert flag_sends(warned) == [] as "the flag stays"
    let assert [#(area_timer, 10_000)] = spawns.timers(warned)
      as "GameFormula 953's 10000 ms"
    let #(next, ended) =
      spawns.start_settled(state: out, at_ms: 24_000, spawn: area_timer)
    assert flag_sends(ended) == taken_from([1, 2, 3]) as "too long outside"
    no_flag_left(next, "too long outside")

    // Both leave at once, with and without an onlooker.
    let #(next, first) =
      spawns.leave(state: running, at_ms: 14_000, connection: 1)
    assert flag_sends(first) == taken_from([2, 3]) as "the first leave"
    let #(next, second) =
      spawns.leave(state: next, at_ms: 14_000, connection: 2)
    assert flag_sends(second) == [] as "it is gone already"
    no_flag_left(next, "both left")
    let #(next, _) = spawns.leave(state: next, at_ms: 14_100, connection: 3)
    no_flag_left(next, "nobody left in the map")
    let #(alone, _) = spawns.leave(state: running, at_ms: 14_000, connection: 3)
    let #(alone, _) = spawns.leave(state: alone, at_ms: 14_000, connection: 1)
    let #(alone, _) = spawns.leave(state: alone, at_ms: 14_000, connection: 2)
    no_flag_left(alone, "both left and nobody else saw it")
  })
}

/// The connections whose units the step relays a blow or an answer of the duel to.
fn relayed_to(taken: Taken) -> List(Int) {
  list.filter_map(support.sends(taken), fn(sent) {
    case sent.1 {
      map_message.Relayed(delivered: map_message.Landed(
        landing: map_message.FoeStrike(..),
      ))
      | map_message.Relayed(delivered: map_message.Landed(
          landing: map_message.FoeAnswer(..),
        )) -> Ok(sent.0)
      _ -> Error(Nil)
    }
  })
}

/// Who is told that its blow was refused, when that is all the step relays.
fn refused_to(taken: Taken) -> List(Int) {
  let refused =
    list.filter_map(support.sends(taken), fn(sent) {
      case sent.1 {
        map_message.Relayed(delivered: map_message.Landed(landing: map_message.FoeAnswer(answered: strike_tell.Answered(
          outcome: strike_tell.Refused(why: strike_tell.NotDueling),
          ..,
        )))) -> Ok(sent.0)
        _ -> Error(Nil)
      }
    })
  assert relayed_to(taken) == refused as "nothing else is relayed"
  refused
}

/// Only an active duel of the two admits a blow, a server rule; an answer changes no health
/// and passes as a heal's does, since a duel may end while it is under way.
pub fn a_blow_passes_only_between_two_duellists_and_an_answer_always_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(countdown, _, _, timer) = accepted(167)
  let #(countdown, _, _) =
    entered_of(
      state: countdown,
      at_ms: 9000,
      connection: 3,
      x: 20.0,
      faction_id: 167,
    )
  let unit = fn(state, connection) { map_support.unit(state:, connection:) }
  let strike = fn(state, from, to) {
    let tell =
      player_life_support.foe_strike(
        from: unit(state, from),
        striker: from,
        rolls: player_life_support.rolls,
        offence: player_life_support.offence_of(
          damage: 10,
          damage_type: 3,
          crit_chance: 0.0,
        ),
        cast_id: 1,
      )
    tell_at(
      state,
      map_message.TellLanding(
        from: unit(state, from),
        to: unit(state, to),
        landing: map_message.FoeStrike(tell:),
      ),
    )
  }
  let answer = fn(state, from, to) {
    tell_at(
      state,
      map_message.TellLanding(
        from: unit(state, from),
        to: unit(state, to),
        landing: map_message.FoeAnswer(answered: strike_tell.Answered(
          key: strike_tell.Key(
            cast_id: 1,
            occasion: strike_tell.AtGo(phase: 0),
            unit_id: 1,
          ),
          outcome: strike_tell.Deflected(gates_passed: []),
        )),
      ),
    )
  }
  // A blow that does not pass is refused to its striker, so its go does not wait.
  assert refused_to(strike(countdown, 1, 2)) == [1] as "in the countdown"
  assert relayed_to(answer(countdown, 2, 1)) == [1] as "an answer passes"

  let #(running, _) =
    spawns.start_settled(state: countdown, at_ms: 13_000, spawn: timer)
  assert relayed_to(strike(running, 1, 2)) == [2] as "1 strikes 2"
  assert relayed_to(strike(running, 2, 1)) == [1] as "2 strikes 1"
  assert refused_to(strike(running, 3, 2)) == [3] as "a third player strikes"
  assert refused_to(strike(running, 1, 3)) == [1] as "a third player is struck"

  let #(over, _) =
    tell(running, 14_000, map_message.DuelForfeited(from: unit(running, 1)))
  assert refused_to(strike(over, 1, 2)) == [1] as "after the duel"
  assert relayed_to(answer(over, 2, 1)) == [1] as "a late answer passes"
}

/// What the step of `told` makes of the state at 13 500 ms.
fn tell_at(state: State, told: map_message.Told) -> Taken {
  tell(state, 13_500, told).1
}
