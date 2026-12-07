//// What a map answers to a `Look` (`genesis_prime/map/map`), run as the pure rule it is:
//// inputs in, new state and effects out. Expected values come from these places.
//// - Issue 1910 and Jim's decision of 2026-12-06 on it: a look is a read, so it changes
////   nothing and asks no creature process; a creature's dot is the spawn's own place (its
////   home), not where the creature walks; a dormant spawn, which has no entry in the map's
////   state, is not in the look.
//// - The doc comment of `map.SpawnState`: the six states a spawn that is not dormant is in,
////   and the scene of `map_spawn_support.with_a_spawn_in_each_state`, whose doc names the
////   state each of its seven spawns is in.
//// - The doc comment of `unit_address.compare`: addresses are ordered by their rank, the
////   number of the connection that joined, so the player of connection 2 comes before the
////   player of connection 5 whichever joined first.
//// - The issue that moved the order of the spawns out of the map: the map gives its spawns in
////   the order it holds them, and the looker orders them for the look file
////   (`look.assemble`). Sorting them in the map cost 4,952 us of the 7,160 us the rule takes
////   for one look of 26,977 spawns.
//// - The inputs of each test: the places the joins and moves carry, the spawns the map is
////   made with (`spawn_support.battle_beast`) and the incarnation the map is run as.

import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/map
import genesis_prime/map/message.{
  type MapLook, MapLook, PlayerLook, SpawnFailed, SpawnLive, SpawnLook,
  SpawnReleasing, SpawnRespawning, SpawnRetiring, SpawnWaitingForRestart,
} as map_message
import genesis_prime/platform/step/step.{
  type QuietServiceStep, Asked, CallerId, OwnEvent,
}
import gleam/dict
import gleam/int
import gleam/list
import gleam/set
import map/map_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/map_spawn_support as spawns
import support/number_support
import tools/owned_test

/// The caller of every look in these tests.
const asker = CallerId(7)

/// The time the looks are asked at: after every input of the tests' scenes.
const look_at_ms = 100_000

/// The map `state` asked for a look.
fn look(
  state: map.State,
) -> #(map.State, QuietServiceStep(map_message.Outgoing)) {
  spawns.feed(
    state:,
    at_ms: look_at_ms,
    event: OwnEvent(Asked(caller: asker, message: map_message.Look)),
  )
}

/// The one look a step answers to the asker.
fn the_look(taken: QuietServiceStep(map_message.Outgoing)) -> MapLook {
  let assert [#(caller, map_message.Looked(look))] = support.replies(taken)
    as "a look is answered once, with a Looked"
  assert caller == asker as "the answer goes to the asker"
  look
}

pub fn a_look_of_a_map_with_two_players_lists_each_ones_address_and_place_and_changes_nothing_else_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = spawns.started(at: [])
  let #(state, _) = spawns.join(state:, at_ms: 6000, connection: 5, x: 100.0)
  let #(state, _) = spawns.join(state:, at_ms: 6100, connection: 2, x: 300.0)
  let #(after, taken) = look(state)
  assert list.length(support.effects_of(taken)) == 1
    as "the step's only effect is the reply: no creature is asked and nothing is sent"
  assert after == state as "a look changes nothing in the map"
  assert the_look(taken).players
    == [
      PlayerLook(
        address: map_support.unit(state:, connection: 2),
        place: spawns.at(300.0),
      ),
      PlayerLook(
        address: map_support.unit(state:, connection: 5),
        place: spawns.at(100.0),
      ),
    ]
    as "each player by the address its join was given and the place its join carried, in the order of the addresses (rank 2 before rank 5, though 5 joined first)"
}

pub fn a_look_after_a_moved_tell_shows_the_place_of_that_move_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = spawns.started(at: [])
  let #(state, _) = spawns.join(state:, at_ms: 6000, connection: 1, x: 100.0)
  let address = map_support.unit(state:, connection: 1)
  assert the_look(look(state).1).players
    == [PlayerLook(address:, place: spawns.at(100.0))]
    as "before the move, the place the join carried"
  let #(state, _) = spawns.move(state:, at_ms: 7000, connection: 1, x: 700.0)
  assert the_look(look(state).1).players
    == [PlayerLook(address:, place: spawns.at(700.0))]
    as "after the move, the place the move named"
}

pub fn a_look_lists_a_spawn_that_has_a_creature_by_its_home_place_and_leaves_out_a_dormant_one_test() -> Nil {
  use <- owned_test.run(10_000)
  let near = spawn_support.battle_beast(number: 1, x: 0.0)
  let far = spawn_support.battle_beast(number: 2, x: spawns.far)
  let state = spawns.started_with_spawns(spawns: [near, far])
  let #(state, _) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let assert Ok(map.Live(..)) = map.spawn_state(state:, spawn: near.id)
    as "the player at the near spawn made its creature start"
  assert map.spawn_state(state:, spawn: far.id) == Error(Nil)
    as "no player saw the far spawn, so it is dormant"
  let #(_, taken) = look(state)
  assert the_look(taken).spawns
    == [SpawnLook(spawn: near.id, place: near.place, state: SpawnLive)]
    as "the spawn with a creature, at the place the spawn table gives it; the dormant one is left out"
}

pub fn each_spawn_state_has_its_own_word_in_a_look_test() -> Nil {
  use <- owned_test.run(10_000)
  let scene = spawns.with_a_spawn_in_each_state()
  let #(_, taken) = look(scene.state)
  let words =
    list.map(the_look(taken).spawns, fn(spawn) { #(spawn.spawn, spawn.state) })
  let rows = [
    #(1, SpawnLive, "its creature runs and a player sees it"),
    #(2, SpawnRespawning, "its creature expired and the next life waits"),
    #(3, SpawnReleasing, "a use released it, so it waits to respawn"),
    #(
      4,
      SpawnRetiring,
      "no one saw it for the idle stop, so it was told Retire",
    ),
    #(5, SpawnWaitingForRestart, "its creature crashed"),
    #(6, SpawnFailed, "its creature did not start"),
  ]
  list.each(rows, fn(row) {
    let #(number, word, reason) = row
    assert list.key_find(words, SpawnId(number)) == Ok(word) as reason
  })
  assert list.length(words) == 6
    as "the seventh spawn is dormant and is not in the look"
}

pub fn a_look_of_a_map_with_no_player_and_no_spawn_is_an_empty_look_not_a_refusal_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = spawns.started(at: [])
  let #(_, taken) = look(state)
  assert the_look(taken)
    == MapLook(map: spawns.ship, incarnation: 1, players: [], spawns: [])
    as "an empty map answers a look with nothing in it, which is a measurement and not an error"
}

pub fn a_look_names_the_map_and_its_incarnation_it_answered_for_test() -> Nil {
  use <- owned_test.run(10_000)
  let looks =
    list.map([1, 4], fn(incarnation) {
      the_look(look(map_support.empty(incarnation:)).1)
    })
  assert list.map(looks, fn(look) { #(look.map, look.incarnation) })
    == [#(spawns.ship, 1), #(spawns.ship, 4)]
    as "the map of the World row it is made of, and the run it is made as: a page tells a restarted map by it"
}

pub fn a_look_of_forty_players_lists_forty_and_none_twice_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, _) = spawns.started(at: [])
  let connections =
    list.reverse(int.range(from: 1, to: 41, with: [], run: list.prepend))
  let place_of = fn(connection) { spawns.at(int.to_float(connection * 10)) }
  let state =
    list.fold(connections, state, fn(state, connection) {
      let #(state, _) =
        spawns.join(
          state:,
          at_ms: 6000 + connection,
          connection:,
          x: int.to_float(connection * 10),
        )
      state
    })
  let players = the_look(look(state).1).players
  assert players
    == list.map(connections, fn(connection) {
      PlayerLook(
        address: map_support.unit(state:, connection:),
        place: place_of(connection),
      )
    })
    as "each of the forty connections' players, once, by its address and place"
  assert list.length(
      list.unique(list.map(players, fn(player) { player.address })),
    )
    == 40
    as "no address twice"
}

pub fn a_look_of_a_hundred_spawns_lists_each_one_that_has_a_creature_once_and_does_not_sort_them_by_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let numbers = number_support.counting(from: 1, count: 100)
  let ids = list.map(numbers, SpawnId)
  let state =
    spawns.started_with_spawns(
      spawns: list.map(numbers, fn(number) {
        spawn_support.battle_beast(number:, x: 0.0)
      }),
    )
  let #(state, _) = spawns.join(state:, at_ms: 6000, connection: 1, x: 0.0)
  let held_order =
    dict.keys(dict.from_list(list.map(ids, fn(id) { #(id, Nil) })))
  assert held_order != ids
    as "control: a Dict of 100 ids lists them in the order of their hashes, which is not the order of the ids, so a look in the order of the ids was sorted"
  let #(_, taken) = look(state)
  let listed = list.map(the_look(taken).spawns, fn(spawn) { spawn.spawn })
  assert list.length(listed) == 100
    && set.from_list(listed) == set.from_list(ids)
    as "each of the 100 spawns that has a creature is in the look once"
  assert listed == held_order
    as "the map gives its spawns in the order it holds them, and sorts none: the order of the file is made outside the map"
}
