//// How a map shares a kill a creature tells it (`KillShared`): which of its players are sent
//// a credit, and which of them its events score. The rule of who is owed is
//// `shared/combat/kill_share_test`'s; here are the players' places, lives and groups as the map
//// holds them. World 3460 is no dungeon; World 1336, the Ruins of Kel Voreth, is one (World
//// type 11).

import genesis_prime/data/world/event_medal.{Gold, Individual, NoMedal, Reward}
import genesis_prime/data/world/public_event.{type Record, Area, Circle, Record}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{OwnEvent, Started, Told}
import genesis_prime/shared/combat/kill_credit.{type Credit, Full, QuestOnly}
import genesis_prime/shared/combat/kill_share.{type Hit, Hit}
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/public_event/news.{Ended}
import gleam/int
import gleam/list
import gleam/option
import map/map_support
import shared/creature/spawn_support
import support/event_record_support as records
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
  with_players(state, players)
}

/// The started map `state` with these players joined and ready.
fn with_players(state: State, players: List(#(Int, Float, Int))) -> State {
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

/// The Prickly Cactus (a plant) and the Hive Pod (a destructible).
const plant_creature = 38_681

const pod_creature = 23_514

/// A map with a plant at spawn 1 and a destructible at spawn 2, both at x = 0.
fn map_with_a_plant(players: List(#(Int, Float, Int))) -> State {
  let place = spawn_support.battle_beast(number: 1, x: 0.0).place
  let stands = fn(spawn: creature_spawn.Spawn, number) {
    creature_spawn.Spawn(..spawn, id: SpawnId(number), place:)
  }
  let #(state, _) =
    spawns.feed(
      state: map_support.in_map(
        map: MapId(world_id: 3460, instance: 0),
        spawns: [
          stands(
            spawn_support.loaded(creature_id: plant_creature, level: 15),
            1,
          ),
          stands(spawn_support.stored_hive_pod(), 2),
        ],
      ),
      at_ms: 5000,
      event: OwnEvent(Started),
    )
  with_players(state, players)
}

pub fn the_share_of_a_plant_is_quest_only_test() -> Nil {
  use <- owned_test.run(60_000)
  // Players 1, 2 and 3 are group 7, 2 near and 3 far off, both idle. Player 4 is in no group
  // and 5 only watches. Players 1 and 4 hit, in the order of their first strikes.
  let state =
    map_with_a_plant([
      #(1, 1.0, 7),
      #(2, 2.0, 7),
      #(3, 500.0, 7),
      #(4, 3.0, 0),
      #(5, 4.0, 0),
    ])
  let at = fn(connection) { map_support.unit(state:, connection:) }
  let hits = [hit(at(1), 7), hit(at(4), 0)]
  let shares = fn(spawn, creature_id, hits) {
    let #(unit_id, life) = spawns.creature_of(state:, spawn:)
    let #(_, taken) =
      spawns.share_kill(
        state:,
        at_ms: 7000,
        life:,
        credit: kill_credit.Credit(..credit(state, creature_id), unit_id:),
        hits:,
        fights: False,
      )
    spawns.credits_sent(taken)
    |> list.map(fn(sent) { #(sent.0, { sent.1 }.share) })
  }
  assert shares(1, plant_creature, hits)
    == [#(step.Unit(at(1)), QuestOnly), #(step.Unit(at(2)), QuestOnly)]
    as "the first hitter and the party member near get the quest credit alone, though a stranger struck after; not the member far off, not the one who watched"
  assert shares(1, plant_creature, list.reverse(hits))
    == [#(step.Unit(at(4)), QuestOnly)]
    as "the stranger who hit first owns it alone, whoever struck after"
  assert shares(2, pod_creature, hits)
    == [
      #(step.Unit(at(1)), Full(2)),
      #(step.Unit(at(2)), Full(2)),
      #(step.Unit(at(4)), Full(1)),
    ]
    as "a destructible's kill still pays in full"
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
  assert #(sent.share, sent.checklist_index) == #(Full(1), 3)
    as "a member paid alone shares with nobody"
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
    #(1336, [#(1, Full(2)), #(2, QuestOnly), #(3, QuestOnly), #(4, Full(2))]),
    #(3460, [#(1, Full(2)), #(4, Full(2))]),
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

/// Event 262 rewarded by each one's share of the kills, its one kill a brought beast 5
/// metres east, in an area no player of the test leaves.
fn cave() -> Record {
  let record =
    records.record(
      event_id: 262,
      start: Area(Circle(x: 0.0, z: 0.0, radius: 100_000.0)),
      goals: [records.goal(1020, step: 1)],
      units: records.brought(1020, creature: open_creature, from: 1, count: 1)
        |> list.map(fn(unit) { public_event.UnitRecord(..unit, x: 5.0) }),
    )
  Record(..record, reward: Individual)
}

pub fn every_member_owed_the_winning_kill_earns_its_points_test() -> Nil {
  use <- owned_test.run(60_000)
  // Players 1 and 2 are a party near the corpse and player 3, of their party, is far off. Only
  // player 1 struck the brought beast, whose death wins the run.
  use state <- spawns.on_event(record: cave(), stored: [])
  let state = with_players(state, [#(1, 1.0, 7), #(2, 2.0, 7), #(3, 500.0, 7)])
  let #(unit_id, life) = spawns.creature_of(state:, spawn: -1)
  let striker = map_support.unit(state:, connection: 1)
  // As the creature tells it: the death first, then who had a part in it.
  let #(state, first) =
    spawns.feed(
      state:,
      at_ms: 7000,
      event: OwnEvent(
        Told(
          message: map_message.Tells(map_message.Slain(
            unit_id:,
            life:,
            shared: True,
          )),
        ),
      ),
    )
  let #(state, second) =
    spawns.share_kill(
      state:,
      at_ms: 7000,
      life:,
      credit: kill_credit.Credit(
        ..news_of.credit(unit_id:, creature_id: open_creature, faction_id: 219),
        place: spawns.at(0.0),
      ),
      hits: [hit(striker, 7)],
      fights: True,
    )
  let standing = fn(connection) {
    let ends =
      list.flat_map([first, second], news_of.noticed_to(_, state, connection))
      |> list.filter_map(fn(news) {
        case news {
          Ended(end:) -> option.to_result(end.standing, Nil)
          _ -> Error(Nil)
        }
      })
    let assert [standing] = ends as "the player is told of one end"
    #(standing.own_points, standing.reward)
  }
  let gold = #(10, Reward(kind: Individual, tier: Gold))
  assert standing(1) == gold as "the striker"
  assert standing(2) == gold
    as "the member that is owed the kill and never struck"
  assert standing(3) == #(0, Reward(kind: Individual, tier: NoMedal))
    as "the member too far off to be owed it"
}
