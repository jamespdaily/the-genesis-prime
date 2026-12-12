//// A kill puts its drop in the killer's holder on the whole server: a Medic of level 1 kills a
//// planted Beast whose drop list holds one item, and the client is written the kill's 0x1AC, the
//// loot notify 0x07F2 of the drop and the pickup unit 0x0262 of type 18, and no item frame 0x111.
//// Expected values come from these places.
//// - `Item.CodeEnumItemUpdateReason` 15 is Loot (client-facts "item.update_reason"): the 0x111's
////   reason, which the drop no longer sends: the item reaches the bags only by the take.
//// - The loot notify names the corpse as its owner and the loot of the pickup unit
////   (`opcode.0x7f2`, 0x1403daf90), and the pickup unit's id is the loot id (0x1403a64f0).
//// - A list of one item picks that item whatever the connection's seed is
////   (`creature_drop_test`): the entropy is fixed by the list.
//// - The kill and its 0x1AC are as in `game_wire_item_test`.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/fight_bot
import bots/game_client
import bots/item_bot
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/loot_notify
import genesis_prime/data/message/loot_taken
import genesis_prime/data/message/take_loot
import genesis_prime/data/message/unit_create_pinata
import genesis_prime/data/table/loader/store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/root/server
import genesis_prime/shared/creature/creature_drop.{Row}
import gleam/list
import gleam/option.{Some}
import gleam/result
import shared/creature/spawn_support
import support/character_tables
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  beast_place, new_player_at_level, press_until_dead_reading, send_play,
  without_paralytic_surges_recharge,
}
import support/login_support
import tools/owned_test

const stimpack = 14_838

/// A Medic of level 1 has killed the planted Beast whose list holds one stimpack, and every frame
/// is read up to the loot notify and the pickup unit.
type Killed {
  Killed(
    started: login_support.Started,
    game: game_client.Game,
    frames: List(Frame),
    beast_unit_id: Int,
  )
}

fn killed_for_a_drop(tables tables: store.Tables) -> Killed {
  let assert Ok(lists) =
    creature_drop.select(
      rows: [
        Row(
          creature_id: 73_464,
          list_id: 1,
          kills: 20,
          rank_guess: False,
          item2_id: Some(stimpack),
          drops: Some(3),
        ),
      ],
      tables: character_tables.shared(),
    )
    as "the planted list is of rows the tables hold"
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        game: server.Served(
          ..settings.game,
          settings: connection_state.Settings(
            ..settings.game.settings,
            tables:,
            drops: lists,
          ),
        ),
        world: server.World(
          ..settings.world,
          spawns: spawn_support.key_in(
            world_id: 1387,
            spawns: [
              spawn_support.beast_without_deflect_at(
                number: 1,
                place: beast_place(x: 1.5, z: 0.5),
              ),
            ],
            respawn_ms: 1000,
          ),
        ),
      )
    })
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == 0x01BC })
      && list.length(game_client.creatures_created_in(frames:)) >= 1
    })
  let assert [beast] = game_client.creatures_created_in(frames: entry)
    as "the Beast is in sight"
  let own = game_client.unit_create_player_in(frames: entry)
  let own_place = game_client.placed_at(unit: own)
  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(own_place.0, own_place.2), target: #(
      1.5,
      0.5,
    )),
    clock: 100,
  )
  let #(have, _, fight) =
    press_until_dead_reading(
      time:,
      game:,
      have:,
      bag_index: 2,
      cast_ms: fight_bot.paralytic_surge_cast_ms,
      lingers_ms: fight_bot.paralytic_surge_lingers_ms,
      beast: beast.unit_id,
      cast_id: 1,
    )
  let #(more, _) =
    game_client.read_until(game:, have:, found: fn(frames) {
      let ids =
        list.map(list.append(fight, frames), fn(frame) { frame.message_id })
      list.contains(ids, loot_notify.message_id)
      && list.contains(ids, unit_create_pinata.message_id)
    })
  Killed(
    started:,
    game:,
    frames: list.append(fight, more),
    beast_unit_id: beast.unit_id,
  )
}

pub fn a_kill_sends_loot_notify_and_pickup_units_and_leaves_the_bags_alone_through_the_whole_server_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
  ])
  let Killed(started:, game:, frames:, beast_unit_id:) =
    killed_for_a_drop(tables:)
  let notifies =
    bot_frames.decoded(frames, loot_notify.message_id, loot_notify.decode)
  let assert [notify] = notifies as "one loot notify for the one drop"
  assert notify.owner_unit_id == beast_unit_id
    as "opcode.0x7f2: the loot is of the corpse, the unit the kill left"
  let assert [item] = notify.items as "one item"
  assert #(item.item_id, item.can_loot, item.explosion) == #(stimpack, 1, 0)
    as "the list's one item, lootable, with no explosion (0x1403a64f0)"
  let pickups =
    list.filter_map(frames, fn(frame) {
      case frame.message_id == unit_create_pinata.message_id {
        True ->
          unit_create_pinata.decode(frame.body) |> result.replace_error(Nil)
        False -> Error(Nil)
      }
    })
  let assert [pickup] = pickups
    as "one 0x262 of type 18: the other 0x262s are of other types, which the pinata's reader refuses"
  assert pickup.unit_id == item.loot_id && pickup.item_id == stimpack
    as "the pickup unit's id is the loot id (0x1403a64f0), and it stands for the item"
  assert item_bot.answer_in(frames:).added == []
    as "the kill adds no item to the bags: no 0x111, reason 15 or other"
  game_client.close(game:)
  login_support.stop(started)
}

pub fn a_kill_then_a_take_sends_the_bag_update_and_the_0x8a5_in_order_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
  ])
  let Killed(started:, game:, frames:, beast_unit_id:) =
    killed_for_a_drop(tables:)
  let assert [notify] =
    bot_frames.decoded(frames, loot_notify.message_id, loot_notify.decode)
  let assert [item] = notify.items
  let assert Ok(body) =
    take_loot.encode(take_loot.TakeLoot(
      owner_unit_id: notify.owner_unit_id,
      loot_id: item.loot_id,
      one_item: 0,
    ))
  game_client.send_world(game:, message_id: take_loot.message_id, body:)
  let #(taking, _) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == loot_taken.message_id })
    })
  let ids = list.map(taking, fn(frame) { frame.message_id })
  assert list.filter(ids, fn(id) { id == 0x0111 || id == loot_taken.message_id })
    == [0x0111, loot_taken.message_id]
    as "the take writes the bag's item frame, then the answer to the looter, once each"
  let added = item_bot.answer_in(frames: taking).added
  assert list.map(added, fn(held) { #(held.item.item_id, held.reason) })
    == [#(stimpack, 15)]
    as "the stimpack is in the bags with the loot reason 15 (the take is sent by 0x14039cff0, 0x14039d0f0 or 0x140516ae0; Item.CodeEnumItemUpdateReason 15)"
  let assert [taken] =
    bot_frames.decoded(taking, loot_taken.message_id, loot_taken.decode)
  assert taken.owner_unit_id == beast_unit_id
    as "the answer names the corpse, the owner the notify named"
  assert taken.item.loot_id == item.loot_id
    as "and the loot id of the pickup unit the client destroys on it (0x1403db050)"
  game_client.close(game:)
  login_support.stop(started)
}
