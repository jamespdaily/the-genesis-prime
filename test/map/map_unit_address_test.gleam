//// The address a map issues each unit of a player (`genesis_prime/map/map`,
//// `genesis_prime/platform/address/unit_address`), run as the pure rule it is. Expected values come
//// from these places.
//// - Design 6.4: an address names one join of one run of a map, so it is never
////   issued twice on a node: the run's incarnation is unique (`map/registry`) and the
////   map's number only grows.
//// - The review of part 3 (M3): the connection counts its stays and fences by that count, so
////   the map keeps the stay the Join named beside the address and sends every player-bound
////   message for it.
//// - A second Join of a connection that is in the map ends its first unit as a Leave ends
////   it and joins a new unit (the map's doc comment): the connection joins again only after
////   its Leave, so the map's old second-join path is gone.

import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{OwnEvent, Started, Told, WatchEnded}
import genesis_prime/shared/combat/strike_tell
import gleam/dict
import gleam/list
import gleam/order
import gleam/set
import map/map_support
import qcheck
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/map_player_support as player_support
import support/map_spawn_support as spawns
import tools/owned_test

fn started(incarnation incarnation: Int) -> State {
  let state = map_support.empty(incarnation:)
  let #(state, _) = spawns.feed(state:, at_ms: 5000, event: OwnEvent(Started))
  state
}

// ---- the property ----

/// One input to a run: connection `connection` (1 to 4) joins, leaves or ends.
type Op {
  Joins(connection: Int)
  Leaves(connection: Int)
  Ends(connection: Int)
}

fn op_of(number: Int) -> Op {
  let connection = number % 4 + 1
  case number / 4 % 3 {
    0 -> Joins(connection:)
    1 -> Leaves(connection:)
    _ -> Ends(connection:)
  }
}

/// The addresses a run issues over the ops, in order, and the watch of each connection
/// that is in the map.
fn issued(ops ops: List(Op)) -> List(UnitAddress) {
  let #(_, _, addresses) =
    list.fold(ops, #(started(incarnation: 1), dict.new(), []), fn(held, op) {
      let #(state, watches, addresses) = held
      let at_ms = 6000 + list.length(addresses) * 10
      case op {
        Joins(connection:) -> {
          let #(state, taken) = spawns.join(state:, at_ms:, connection:, x: 0.0)
          let watches = case spawns.watch_of(taken) {
            Ok(watch) -> dict.insert(watches, connection, watch)
            Error(Nil) -> watches
          }
          case spawns.joined_address(taken) {
            Ok(address) -> #(state, watches, [address, ..addresses])
            Error(Nil) -> #(state, watches, addresses)
          }
        }
        Leaves(connection:) -> {
          let #(state, _) = spawns.leave(state:, at_ms:, connection:)
          #(state, dict.delete(watches, connection), addresses)
        }
        Ends(connection:) ->
          case dict.get(watches, connection) {
            Ok(watch) -> {
              let #(state, _) =
                spawns.feed(
                  state:,
                  at_ms:,
                  event: WatchEnded(watch, step.Crashed),
                )
              #(state, dict.delete(watches, connection), addresses)
            }
            Error(Nil) -> #(state, watches, addresses)
          }
      }
    })
  list.reverse(addresses)
}

pub fn a_map_run_never_issues_one_address_twice_over_any_sequence_of_joins_leaves_and_ends_test() -> Nil {
  use <- owned_test.run(10_000)
  use numbers <- qcheck.given(qcheck.generic_list(
    qcheck.bounded_int(from: 0, to: 1000),
    qcheck.bounded_int(from: 1, to: 40),
  ))
  let addresses = issued(ops: list.map(numbers, op_of))
  assert list.length(list.unique(addresses)) == list.length(addresses)
    as "every join of the run, a second join of one connection and a join after a leave or an end included, is given an address no other join had"
  assert list.map(addresses, fn(address) { unit_address.number(address:) })
    == list.index_map(addresses, fn(_, index) { index + 1 })
    as "the addresses are the run's own, numbered from 1 in the order of the joins"
}

// ---- the rows ----

pub fn a_restarted_run_that_reuses_a_wire_unit_id_names_another_address_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, first) =
    spawns.join(
      state: started(incarnation: 1),
      at_ms: 6000,
      connection: 1,
      x: 0.0,
    )
  let #(_, second) =
    spawns.join(
      state: started(incarnation: 2),
      at_ms: 6000,
      connection: 1,
      x: 0.0,
    )
  assert spawns.joined_unit_id(first) == 1 && spawns.joined_unit_id(second) == 1
    as "both runs give the unit id 1 to their first joiner"
  assert spawns.joined_address(first)
    == Ok(map_support.address_in(incarnation: 1, number: 1))
    as "the first run's address names its incarnation"
  assert spawns.joined_address(second)
    == Ok(map_support.address_in(incarnation: 2, number: 1))
    as "the restarted run's address names its own incarnation"
  assert spawns.joined_address(first) != spawns.joined_address(second)
    as "so a message for the first run's unit names no unit of the second"
}

pub fn a_join_issues_the_next_address_and_sends_the_notices_to_each_units_address_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, first) =
    spawns.join_hiding(
      state: started(incarnation: 1),
      at_ms: 6000,
      connection: 1,
      x: 0.0,
      alive: True,
      hidden: set.new(),
    )
  let #(_, second) =
    spawns.join_hiding(
      state:,
      at_ms: 6100,
      connection: 2,
      x: 10.0,
      alive: True,
      hidden: set.new(),
    )
  assert spawns.joined_address(first) == Ok(map_support.address(number: 1))
    && spawns.joined_address(second) == Ok(map_support.address(number: 2))
    as "each join is answered with the next address of the run"
  assert list.map(player_support.notices(taken: second), fn(sent) { sent.0 })
    == [1, 2]
    as "the notices of the second join go to the address of each player"
}

pub fn a_second_join_of_one_joiner_removes_its_first_unit_as_a_leave_does_and_joins_a_new_unit_test() -> Nil {
  use <- owned_test.run(5000)
  let state =
    spawns.started_with_spawns(spawns: [
      spawn_support.battle_beast(number: 1, x: 0.0),
    ])
  let #(state, first) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let #(state, _) = spawns.join(state:, at_ms: 6100, connection: 2, x: 10.0)
  let #(unit_id, life) = spawns.creature_of(state:, spawn: 1)
  // The map as a Leave of connection 1 leaves it, from the same state.
  let #(_, left) = spawns.leave(state:, at_ms: 6200, connection: 1)
  let #(_, again) =
    spawns.join_hiding(
      state:,
      at_ms: 6200,
      connection: 1,
      x: 0.0,
      alive: True,
      hidden: set.new(),
    )
  let old = map_support.address(number: 1)
  assert spawns.joined_address(first) == Ok(old)
  assert spawns.joined_address(again)
    == Ok(map_support.address_for(incarnation: 1, number: 3, rank: 1))
    as "the second join is a new unit under the next address of the run"
  assert spawns.joined_unit_id(again) != spawns.joined_unit_id(first)
    as "with a unit id of its own: the first unit is gone, the map keeps no unit for it"
  assert spawns.creatures_told(again)
    |> list.take(list.length(spawns.creatures_told(left)))
    == spawns.creatures_told(left)
    as "its creatures are told what a Leave tells them: Unseen and CasterGone of the old address, in the same order"
  assert list.contains(spawns.creatures_told(again), #(
    unit_id,
    life,
    "Seen by 1",
  ))
    as "and then Seen of the new address"
  assert support.logs_of(step: again, level: step.LogError) == []
    as "a join of a connection in the map is no error: the connection never sends it, and the rule is a leave and a join"
}

pub fn a_creature_relay_is_sent_to_the_unit_address_it_names_test() -> Nil {
  use <- owned_test.run(5000)
  let state =
    spawns.started_with_spawns(spawns: [
      spawn_support.battle_beast(number: 1, x: 0.0),
    ])
  let #(state, _) =
    spawns.join_hiding(
      state:,
      at_ms: 6000,
      connection: 7,
      x: 0.0,
      alive: True,
      hidden: set.new(),
    )
  let #(unit_id, life) = spawns.creature_of(state:, spawn: 1)
  let payload = map_message.Fight(told: strike_tell.Released(unit_id:))
  let #(_, taken) =
    spawns.feed(
      state:,
      at_ms: 7000,
      event: OwnEvent(
        Told(
          message: map_message.Tells(map_message.Relay(
            unit_id:,
            life:,
            to: map_support.address_for(incarnation: 1, number: 1, rank: 7),
            payload:,
          )),
        ),
      ),
    )
  assert support.sends(taken)
    == [
      #(7, map_message.Relayed(delivered: map_message.Tell(payload:))),
    ]
    as "the relay to the address is sent to that unit"
}

pub fn a_brought_units_address_comes_before_every_players_test() -> Nil {
  use <- owned_test.run(5000)
  let map = MapId(world_id: 3460, instance: 0)
  let brought = fn(unit_id) {
    unit_address.of_brought(map:, incarnation: 1, unit_id:)
  }
  assert unit_address.brought_unit(address: brought(40)) == Ok(40)
  // The first player a run admits, and one whose connection ranks lowest.
  list.each(
    [
      map_support.address(number: 1),
      map_support.address_for(incarnation: 1, number: 1, rank: 0),
    ],
    fn(player) {
      assert unit_address.compare(first: brought(40), second: player)
        == order.Lt
      assert unit_address.brought_unit(address: player) == Error(Nil)
    },
  )
  assert unit_address.compare(first: brought(40), second: brought(41))
    == order.Lt
    as "among brought units, the lower unit id, the earlier row's"
}
