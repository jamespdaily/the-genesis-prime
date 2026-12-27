//// The salvage tutorial quest on the whole server: a real connection, database and listener play
//// an Exile of level 8 who accepts quest 9035, salvages the item it gives and turns it in.
//// Expected values come from these places.
//// - Quest2 9035 "Breaking it Down": it pushes 1 of Item2 32895, and its objectives
////   (QuestObjective 16242, 16243) collect 1 of 32896 and 1 of 32897.
//// - Creature2 22691 names 9035 in `questIdGiven00`, and 52678 in `questIdReceive00`.
//// - Client texts 483378 and 485131: the prototype is salvaged into the two parts.
//// - 0x35C's state is 1 Accepted, 2 Achieved and 3 Completed (`opcode.0x35c`).
//// - The two spawns are stand-ins: each row's own display entry, faction 171.

import bots/game_client
import character/world_entry_support as entry_support
import genesis_prime/character/vendor/vendor
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_salvage_request.{ItemSalvageRequest}
import genesis_prime/data/message/quest_accept.{QuestAccept}
import genesis_prime/data/message/quest_state.{QuestState}
import genesis_prime/data/message/quest_turn_in.{QuestTurnIn}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/spawn
import gleam/dynamic/decode
import gleam/int
import gleam/list
import pog
import shared/creature/spawn_support
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{new_player_at_level, read_settled, send_play}
import support/login_support
import tools/owned_test

const quest = 9035

const giver = 22_691

const receiver = 52_678

const prototype = 32_895

const parts = [32_896, 32_897]

/// A stand-in spawn of the creature with its display row.
fn stand_in(
  number number: Int,
  creature creature: Int,
  display display: Int,
) -> spawn.Row {
  spawn.Row(
    ..spawn_support.beast_row(number:),
    creature_id: creature,
    display_info_id: display,
    outfit_info_id: 0,
    faction_id: 171,
    base_faction_id: 171,
  )
}

/// Whether an item of each of these Item2 ids was added.
fn added_all(frames frames: List(Frame), items items: List(Int)) -> Bool {
  let added =
    list.map(entry_support.items_added(frames:), fn(added) {
      added.held_item.item.item_id
    })
  list.all(items, list.contains(added, _))
}

fn quest_states(frames frames: List(Frame)) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case
      frame.message_id == quest_state.message_id,
      quest_state.decode(frame.body)
    {
      True, Ok(QuestState(quest_id:, state:, ..)) if quest_id == quest ->
        Ok(state)
      _, _ -> Error(Nil)
    }
  })
}

// Whole server: no test walks an accept that asks the store
pub fn a_player_accepts_the_salvage_quest_and_finishes_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let spawns =
    list.map(
      [
        stand_in(number: 1, creature: giver, display: 24_784),
        stand_in(number: 2, creature: receiver, display: 27_030),
      ],
      fn(row) {
        game_wire_support.beside_the_player(
          row:,
          vendors: vendor.none(),
          edge_gap: 2.0,
          ahead: row.creature_id == receiver,
        )
      },
    )
  let started =
    game_wire_support.world_with_spawns(
      spawns:,
      tables: character_tables.shared(),
      time:,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 8,
    )
  character_support.exile_at(
    pool:,
    character_id: character,
    world_id: 1387,
    world_zone_id: 1100,
    position: #(1.5, 2.5, 3.5),
  )
  send_play(game:, character_id: character)
  let #(_, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      let created =
        list.map(game_client.creatures_created_in(frames:), fn(unit) {
          unit.creature_id
        })
      game_client.entry_ended(frames)
      && list.contains(created, giver)
      && list.contains(created, receiver)
    })
  let assert Ok(accept) =
    quest_accept.encode(QuestAccept(
      item: ItemPlace(location: 300, bag_index: 4_294_967_295),
      quest_id: quest,
    ))
    as "the accept fits its fields"
  game_client.send_world(
    game:,
    message_id: quest_accept.message_id,
    body: accept,
  )
  let #(accepted, have) =
    game_client.read_until(game:, have:, found: fn(frames) {
      added_all(frames:, items: [prototype])
      && list.contains(quest_states(frames:), 1)
    })
  let assert Ok(given) =
    list.find(entry_support.items_added(frames: accepted), fn(added) {
      added.held_item.item.item_id == prototype
    })
    as "the accept gave the prototype"
  let item = given.held_item.item
  let assert Ok(salvage) =
    item_salvage_request.encode(ItemSalvageRequest(
      place: ItemPlace(location: item.location, bag_index: item.bag_index),
      item_guid: item.item_guid,
    ))
    as "the salvage fits its fields"
  game_client.send_world(
    game:,
    message_id: item_salvage_request.message_id,
    body: salvage,
  )
  let #(_, have) =
    game_client.read_until(game:, have:, found: fn(frames) {
      added_all(frames:, items: parts)
      && list.contains(quest_states(frames:), 2)
    })
  let assert Ok(turn_in) =
    quest_turn_in.encode(QuestTurnIn(
      quest_id: quest,
      reward_id: 0,
      by_communicator: 0,
    ))
    as "the turn-in fits its fields"
  game_client.send_world(
    game:,
    message_id: quest_turn_in.message_id,
    body: turn_in,
  )
  let #(turned, _) = read_settled(time:, game:, have:)
  assert quest_states(frames: turned) == [3] as "the quest is turned in"
  let assert Ok(stored) =
    pog.query(
      "select item2_id from character_item where character_id = $1 and item2_id in (32895, 32896, 32897) order by item2_id",
    )
    |> pog.parameter(pog.int(character))
    |> pog.returning({
      use item2_id <- decode.field(0, decode.int)
      decode.success(item2_id)
    })
    |> pog.execute(pool)
    as "the items were read"
  assert list.sort(stored.rows, int.compare) == parts
    as "the store holds the two parts, which stay in the bags, and no prototype"
  login_support.stop(started)
}
