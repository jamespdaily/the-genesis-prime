//// How a map shares a kill a creature tells it (`KillShared`): which of its players are sent
//// a credit. The rule of who is owed is `shared/combat/kill_share_test`'s; here are the players'
//// places, lives and groups as the map holds them. World 3460 is no dungeon; World 1336, the Ruins
//// of Kel Voreth, is one (World type 11).

import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{OwnEvent, Started, Told}
import genesis_prime/shared/combat/kill_credit.{type Credit, Full, QuestOnly}
import genesis_prime/shared/combat/kill_share.{type Hit, Hit}
import gleam/int
import gleam/list
import map/map_support
import shared/creature/spawn_support
import support/map_spawn_support as spawns
import support/public_event_support as news_of
import tools/owned_test

/// Trogun, a first-hit creature by its difficulty (12).
const first_hit_creature = 32_531

/// The Virtual Battle Beast, open to everyone.
const open_creature = 73_464

/// The map `map` with one spawn, and these players, each by its connection, x and group,
/// joined and ready.
fn map_with(map: MapId, players: List(#(Int, Float, Int))) -> State {
  let #(state, _) =
    spawns.feed(
      state: map_support.in_map(map:, spawns: [
        spawn_support.battle_beast(number: 1, x: 0.0),
      ]),
      at_ms: 5000,
      event: OwnEvent(Started),
    )
  list.fold(players, state, fn(state, player) {
    let #(connection, x, group_id) = player
    let #(state, _) = spawns.join(state:, at_ms: 6000, connection:, x:)
    let #(state, _) = spawns.ready(state:, at_ms: 6000, connection:)
    let #(state, _) =
      spawns.feed(
        state:,
        at_ms: 6000,
        event: OwnEvent(
          Told(
            message: map_message.Tells(map_message.GroupChanged(
              unit: map_support.unit(state:, connection:),
              group_id:,
            )),
          ),
        ),
      )
    state
  })
}

fn hit(address: UnitAddress, group_id: Int) -> Hit {
  Hit(address:, unit_id: 1, group_id:, away: False)
}

/// The credit of the spawn's creature as a creature of this kind, its corpse at x = 0.
fn credit(state: State, creature_id: Int) -> Credit {
  let #(unit_id, _) = spawns.creature_of(state:, spawn: 1)
  kill_credit.Credit(
    ..news_of.credit(unit_id:, creature_id:, faction_id: 874),
    place: spawns.at(0.0),
    checklist_index: 3,
  )
}

/// The credits the map sends when the spawn's creature shares its kill, each with the
/// connection's unit it goes to.
fn shared(
  state: State,
  creature_id creature_id: Int,
  hits hits: List(Hit),
  fights fights: Bool,
  life_offset life_offset: Int,
) -> List(#(step.Address, Credit)) {
  let #(_, life) = spawns.creature_of(state:, spawn: 1)
  let #(_, taken) =
    spawns.share_kill(
      state:,
      at_ms: 7000,
      life: life + life_offset,
      credit: credit(state, creature_id),
      hits:,
      fights:,
    )
  spawns.credits_sent(taken)
}

pub fn the_map_sends_each_player_owed_its_own_credit_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // Player 1 struck first and left the map. Players 2 and 3 are of its group, 3 far from the
  // corpse; player 4 struck too and is in no group.
  let state =
    map_with(MapId(world_id: 3460, instance: 0), [
      #(1, 1.0, 7),
      #(2, 2.0, 7),
      #(3, 500.0, 7),
      #(4, 3.0, 0),
    ])
  let first = map_support.unit(state:, connection: 1)
  let member = map_support.unit(state:, connection: 2)
  let stranger = map_support.unit(state:, connection: 4)
  let #(state, _) = spawns.leave(state:, at_ms: 6500, connection: 1)
  let to = fn(addresses: List(UnitAddress), creature_id) {
    list.map(addresses, fn(address) {
      #(step.Unit(address), credit(state, creature_id))
    })
  }
  let hits = [hit(first, 7), hit(member, 7), hit(stranger, 0)]
  assert shared(
      state,
      creature_id: first_hit_creature,
      hits:,
      fights: True,
      life_offset: 0,
    )
    == to([member], first_hit_creature)
    as "a first-hit creature pays the member near it, once, though it struck as well, and neither the one far off nor the stranger"
  assert shared(
      state,
      creature_id: open_creature,
      hits:,
      fights: True,
      life_offset: 0,
    )
    == to([member, stranger], open_creature)
    as "an open creature pays the stranger too"
  assert shared(
      state,
      creature_id: first_hit_creature,
      hits:,
      fights: False,
      life_offset: 0,
    )
    == to([member, stranger], first_hit_creature)
    as "a creature that does not fight counts as open"
  assert shared(
      state,
      creature_id: open_creature,
      hits:,
      fights: True,
      life_offset: 1,
    )
    == []
    as "a kill of another life is dropped"
  let assert [#(_, sent)] =
    shared(
      state,
      creature_id: first_hit_creature,
      hits:,
      fights: True,
      life_offset: 0,
    )
  assert #(sent.share, sent.checklist_index) == #(Full, 3)
  the_shares_by_world()
  the_first_hitters_life()
}

/// Player 1 struck first and died, and player 2, in no group either, struck after it: the
/// kill of a first-hit creature is player 2's while player 1 lies dead, and player 1's when it
/// woke before the kill.
fn the_first_hitters_life() -> Nil {
  let state =
    map_with(MapId(world_id: 3460, instance: 0), [#(1, 1.0, 0), #(2, 2.0, 0)])
  let first = map_support.unit(state:, connection: 1)
  let next = map_support.unit(state:, connection: 2)
  let paid = fn(state) {
    shared(
      state,
      creature_id: first_hit_creature,
      hits: [hit(first, 0), hit(next, 0)],
      fights: True,
      life_offset: 0,
    )
    |> list.map(fn(one) { one.0 })
  }
  let #(dead, _) = spawns.life(state:, at_ms: 6500, connection: 1, alive: False)
  assert paid(dead) == [step.Unit(next)] as "the first hitter lies dead"
  let #(woken, _) =
    spawns.life(state: dead, at_ms: 6600, connection: 1, alive: True)
  assert paid(woken) == [step.Unit(first)] as "it woke before the kill"
}

/// Player 1 struck. Player 2 of its group lies dead beside the corpse, player 3 is far off and
/// player 4 is near.
fn the_shares_by_world() -> Nil {
  let rows = [
    #(1336, [#(1, Full), #(2, QuestOnly), #(3, QuestOnly), #(4, Full)]),
    #(3460, [#(1, Full), #(4, Full)]),
  ]
  list.each(rows, fn(row) {
    let #(world_id, expected) = row
    let state =
      map_with(MapId(world_id:, instance: 7), [
        #(1, 1.0, 7),
        #(2, 2.0, 7),
        #(3, 500.0, 7),
        #(4, 3.0, 7),
      ])
    let #(state, _) =
      spawns.life(state:, at_ms: 6500, connection: 2, alive: False)
    let sent =
      shared(
        state,
        creature_id: first_hit_creature,
        hits: [hit(map_support.unit(state:, connection: 1), 7)],
        fights: True,
        life_offset: 0,
      )
    assert list.map(sent, fn(one) { #(one.0, { one.1 }.share) })
      == list.map(expected, fn(one) {
        #(step.Unit(map_support.unit(state:, connection: one.0)), one.1)
      })
      as {
        "World "
        <> int.to_string(world_id)
        <> ": the dead member and the far one are owed the quest in a dungeon and nothing elsewhere"
      }
  })
}
