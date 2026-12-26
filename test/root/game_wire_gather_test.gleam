//// Gathering on the whole server: a player with a pickaxe breaks an Iron Node while another
//// watches, over real sockets, a real database and the content load's spawn. The node is
//// Creature2 18563, the world database's spawn 1061 in World 51, area 1886, of 2310 health
//// (`test/fixture/world_data_node`). Expected values come from these places.
//// - The pickaxe is Item2 12631 in the tool slot (bag index 6 of the equipped items), whose
////   spell 42389 pulses after 500 ms and then each 1000 ms, each pulse taking 0.15 of the
////   node's maximum health (Spell4Effects 96298): the seventh pulse breaks it.
//// - A broken node is told by 0x937, then 0x88C, then 0x355. The breaker is told the satchel
////   count (0x199) and the experience (0x860) once the store has saved them, before its 0x355.
//// - Quest 9031's objective 16238, its third, counts 5 of Item2 81821, which the satchel
////   holds; a node of 3 steps of health gives 3 or 4 of it.
//// - The satchel holds Item2 81821 as material 165. An iron node also gives Quartz (81823,
////   material 167) with chance 22479 of 134000, told by a second 0x199.
//// - A node is back within 5 minutes (a marked guess).
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_use.{ItemUse}
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/supply_satchel_update
import genesis_prime/data/message/unit_create_harvest
import genesis_prime/data/message/unit_death_state
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/message/unit_health
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{HeldTradeskill}
import gleam/erlang/process
import gleam/list
import load/load_wait_lock
import platform/store/account_store_support
import pog
import support/character_support
import support/character_tables
import support/content_support
import support/driven_time
import support/event_wait
import support/game_wire_support.{await_settled, read_settled, send_play}
import support/login_support
import tools/owned_test

const folder = "test/fixture/world_data_node"

const iron_node = 18_563

const pickaxe = 12_631

const mining = 13

const iron_material = 165

const quartz_material = 167

/// The node's place, the world database's spawn 1061.
const node_place = #(4723.16, -1016.501, -3925.908)

const health_told = 0x0937

const death_told = 0x088C

const removed_told = 0x0355

const satchel_told = 0x0199

const experience_told = 0x0860

const progress_told = 0x0361

const unit_created = 0x0262

fn run(
  pool pool: pog.Connection,
  sql sql: String,
  params params: List(Int),
) -> Nil {
  let assert Ok(_) =
    list.fold(params, pog.query(sql), fn(query, param) {
      pog.parameter(query, pog.int(param))
    })
    |> pog.execute(pool)
    as "the seed row was stored"
  Nil
}

/// The units the frames create as the node.
fn nodes_in(frames frames: List(Frame)) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == unit_created {
      False -> Error(Nil)
      True ->
        case unit_create_harvest.decode(frame.body) {
          Ok(unit) if unit.creature_id == iron_node -> Ok(unit.unit_id)
          Ok(_) | Error(_) -> Error(Nil)
        }
    }
  })
}

/// The node's news in the frames, as their opcodes in order.
fn told_of(frames frames: List(Frame), node node: Int) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    let unit = case frame.message_id {
      id if id == health_told -> {
        let assert Ok(message) = unit_health.decode(frame.body)
        Ok(message.unit_id)
      }
      id if id == death_told -> {
        let assert Ok(message) = unit_death_state.decode(frame.body)
        Ok(message.unit_id)
      }
      id if id == removed_told -> {
        let assert Ok(message) = unit_destroyed.decode(frame.body)
        Ok(message.unit_id)
      }
      _ -> Error(Nil)
    }
    case unit == Ok(node) {
      True -> Ok(frame.message_id)
      False -> Error(Nil)
    }
  })
}

/// What the frames tell the breaker of the node and of its gain, as opcodes in order.
fn breaking(frames frames: List(Frame), node node: Int) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      id if id == satchel_told || id == experience_told -> Ok(id)
      _ ->
        case told_of(frames: [frame], node:) {
          [id] -> Ok(id)
          _ -> Error(Nil)
        }
    }
  })
}

fn removed(frames frames: List(Frame), node node: Int) -> Bool {
  list.contains(told_of(frames:, node:), removed_told)
}

// Whole server: the press crosses connection, unit, creature, map, character and store, and no lower layer crosses all of them
pub fn a_player_with_a_pickaxe_gathers_an_iron_node_and_it_returns_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder:,
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let place = fn(character, beside) {
    character_support.move_to(
      pool:,
      character_id: character,
      world_id: 51,
      world_zone_id: 1886,
      position: #(node_place.0 +. beside, node_place.1, node_place.2),
    )
  }
  let #(game, breaker) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  place(breaker, 2.0)
  // The breaker faces the node, along -x: the tool's channel holds only while the node is in
  // the 90 degrees ahead (Prerequisite 7295, type 108, PositionalRequirement 1).
  run(
    pool:,
    sql: "update character set rotation_yaw = 1.5707964 where character_id = $1",
    params: [breaker],
  )
  run(
    pool:,
    sql: "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 0, 6, 1, 0)",
    params: [breaker, pickaxe],
  )
  run(
    pool:,
    sql: "insert into character_tradeskill (character_id, tradeskill_id, experience, active) values ($1, $2, 0, true)",
    params: [breaker, mining],
  )
  run(
    pool:,
    sql: "insert into character_quest (character_id, quest_id, state, completed_at, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 9031, 1, null, 0, false, 3, '{1,1,0}', 0, '{0,0,0}', '{0,0,0,0,0,0}', '{}', '{}')",
    params: [breaker],
  )
  send_play(game:, character_id: breaker)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  let assert [node] = nodes_in(frames: list.append(entry, settled))
    as "the node stands for the player"
  let #(watcher, second) =
    game_wire_support.new_player(started:, number: 2, character_name: "Ann Qu")
  place(second, -2.0)
  send_play(game: watcher, character_id: second)
  let #(watcher_entry, watched) =
    game_client.read_until(game: watcher, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(watcher_settled, watched) =
    read_settled(time:, game: watcher, have: watched)
  assert nodes_in(frames: list.append(watcher_entry, watcher_settled)) == [node]
    as "the watcher sees the same unit"
  let assert Ok(press) =
    item_use.encode(ItemUse(
      client_cast_id: 9,
      item: ItemPlace(location: 0, bag_index: 6),
      target_unit_id: node,
      second_item: ItemPlace(location: 300, bag_index: 0xffffffff),
      position_x: 0,
      position_y: 0,
      position_z: 0,
    ))
    as "the 0x0943 encodes"
  game_client.send_world(game:, message_id: item_use.message_id, body: press)
  let #(pressed, have) = read_settled(time:, game:, have:)
  assert told_of(frames: pressed, node:) == [] as "no pulse yet"
  // Six pulses, which the node survives.
  let #(have, watched) =
    list.fold(
      [500, 1000, 1000, 1000, 1000, 1000],
      #(have, watched),
      fn(held, ms) {
        let #(have, watched) = held
        driven_time.advance(time:, ms:)
        let #(frames, have) = read_settled(time:, game:, have:)
        assert told_of(frames:, node:) == [health_told]
          as "one pulse takes health"
        let #(_, watched) =
          await_settled(
            time:,
            game: watcher,
            have: watched,
            what: "the pulse's 0x937",
            found: fn(frames) { told_of(frames:, node:) != [] },
          )
        #(have, watched)
      },
    )
  // Two connections: the holder's, and the one that watches for the statement that waits.
  let locks =
    content_support.connect_with(
      config: pog.Config(
        ..started.settings.pool,
        pool_name: process.new_name("gather_lock_pool"),
        pool_size: 2,
      ),
    )
  let release = load_wait_lock.hold(pool: locks, character_ids: [breaker])
  // The breaker's connection is held in its save until the release, and an advance returns only
  // once every participant of the clock has answered, so the clock moves in a process of its own.
  let advanced = process.new_subject()
  process.spawn(fn() {
    driven_time.advance(time:, ms: 1000)
    process.send(advanced, Nil)
  })
  let #(seen, watched) =
    game_client.read_until(game: watcher, have: watched, found: removed(_, node))
  assert told_of(frames: seen, node:) == [health_told, death_told, removed_told]
    as "the watcher has the death and the removal while the breaker's save waits"
  event_wait.until("the breaker's save waits for the row", fn() {
    load_wait_lock.waiting(pool: locks) == 1
  })
  release()
  process.receive_forever(advanced)
  let #(gained, have) =
    game_client.read_until(game:, have:, found: removed(_, node))
  let satchel =
    list.filter_map(gained, fn(frame) {
      case frame.message_id == satchel_told {
        False -> Error(Nil)
        True -> {
          let assert Ok(message) = supply_satchel_update.decode(frame.body)
            as "the 0x199 decodes"
          Ok(#(message.material_id, message.stack_count))
        }
      }
    })
  assert breaking(frames: gained, node:)
    == list.flatten([
      [health_told, death_told],
      list.repeat(satchel_told, list.length(satchel)),
      [experience_told, removed_told],
    ])
    as "the breaker is told the gain before the removal"
  let assert Ok(iron) = list.key_find(satchel, iron_material)
    as "the satchel is told the iron"
  assert iron == 3 || iron == 4 as "3 steps of health give 3 or 4"
  assert list.map(satchel, fn(told) { told.0 }) == [iron_material]
    || satchel == [#(iron_material, iron), #(quartz_material, 1)]
    as "the iron, then the quartz when it rolls"
  let #(after, have) = read_settled(time:, game:, have:)
  let assert [progress] =
    list.filter(list.append(gained, after), fn(frame) {
      frame.message_id == progress_told
    })
    as "the collect objective counts once"
  let assert Ok(progress) = quest_objective_progress.decode(progress.body)
  assert #(progress.quest_id, progress.objective_index, progress.progress)
    == #(9031, 2, iron)
  assert account_store_support.tradeskills_of(pool:, character_id: breaker)
    == [
      account_store_support.cooking,
      HeldTradeskill(tradeskill_id: mining, experience: 60, active: True),
    ]
  // The node returns to both.
  let #(back, _, back_watched, _) =
    list.fold(
      [60_000, 60_000, 60_000, 60_000, 60_000],
      #([], have, [], watched),
      fn(held, ms) {
        let #(mine, have, theirs, watched) = held
        driven_time.advance(time:, ms:)
        let #(frames, have) = read_settled(time:, game:, have:)
        let #(seen, watched) = read_settled(time:, game: watcher, have: watched)
        #(list.append(mine, frames), have, list.append(theirs, seen), watched)
      },
    )
  assert list.length(nodes_in(frames: back)) == 1
    && list.length(nodes_in(frames: back_watched)) == 1
    as "the node is created once again for each within 5 minutes"
  game_client.close(game:)
  game_client.close(game: watcher)
  login_support.stop(started)
}
