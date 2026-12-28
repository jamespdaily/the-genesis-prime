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
import genesis_prime/character/character_frame
import genesis_prime/character/item/currency
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/loot_notify
import genesis_prime/data/message/loot_taken
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/take_loot
import genesis_prime/data/message/unit_create_pinata
import genesis_prime/data/table/loader/store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/root/server
import genesis_prime/shared/creature/creature_drop.{Row}
import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import pog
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

/// Omni-Plasm, the item of TradeskillMaterial row 11 and of the type 4 objective 16380 of quest
/// 9077 (count 5).
const omni_plasm = 14_781

/// A Medic of level 1 has killed the planted Beast whose list holds one stimpack, and every frame
/// is read up to the loot notify and the pickup unit.
type Killed {
  Killed(
    started: login_support.Started,
    game: game_client.Game,
    frames: List(Frame),
    beast_unit_id: Int,
    character_id: Int,
  )
}

/// The kill of the planted Beast whose list holds one `item2_id`, for a character the rows of
/// `planted` (given the pool and the character's id, before the play) are written for.
fn killed_for_a_drop(
  tables tables: store.Tables,
  item2_id item2_id: Int,
  planted planted: fn(pog.Connection, Int) -> Nil,
) -> Killed {
  let assert Ok(lists) =
    creature_drop.select(
      rows: [
        Row(
          creature_id: 73_464,
          list_id: 1,
          kills: 20,
          rank_guess: False,
          item2_id: Some(item2_id),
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
        game: server.Served(..settings.game, settings: fn() {
          connection_state.Settings(
            ..settings.game.settings(),
            tables:,
            drops: lists,
          )
        }),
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
  planted(pog.named_connection(started.settings.pool.pool_name), character)
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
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
    character_id: character,
  )
}

// Whole server: the loot of a kill and its take need the holder, the store's ask and the frames' order together under a listener, which no layer below holds
pub fn a_kill_sends_loot_notify_and_pickup_units_and_leaves_the_bags_alone_through_the_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
  ])
  let Killed(started:, game:, frames:, beast_unit_id:, ..) =
    killed_for_a_drop(tables:, item2_id: stimpack, planted: fn(_, _) { Nil })
  let notifies =
    bot_frames.decoded(frames, loot_notify.message_id, loot_notify.decode)
  let assert [notify, money] = notifies
    as "one loot notify for the item's drop, then one for the kill's money"
  assert money.owner_unit_id == beast_unit_id && list.length(money.items) == 1
    as "the money is loot of the same corpse"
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
  let assert [pickup, _money] = pickups
    as "two 0x262s of type 18, the item's and the money's: the other 0x262s are of other types, which the pinata's reader refuses"
  assert pickup.unit_id == item.loot_id && pickup.item_id == stimpack
    as "the pickup unit's id is the loot id (0x1403a64f0), and it stands for the item"
  assert item_bot.answer_in(frames:).added == []
    as "the kill adds no item to the bags: no 0x111, reason 15 or other"
  game_client.close(game:)
  login_support.stop(started)
}

// Whole server: the loot of a kill and its take need the holder, the store's ask and the frames' order together under a listener, which no layer below holds
pub fn a_kill_then_a_take_sends_the_bag_update_and_the_0x8a5_in_order_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
  ])
  let Killed(started:, game:, frames:, beast_unit_id:, ..) =
    killed_for_a_drop(tables:, item2_id: stimpack, planted: fn(_, _) { Nil })
  // The item's notify, then the money's.
  let assert [notify, _money] =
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

// Whole server: a kill's money reaching the saved wallet needs the map's share, the holder, the store's commit and the frames' order together, which no layer below holds
pub fn a_kills_money_is_taken_and_saved_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
  ])
  let Killed(started:, game:, frames:, beast_unit_id:, character_id:) =
    killed_for_a_drop(tables:, item2_id: stimpack, planted: fn(_, _) { Nil })
  // Two pickups: the list's item, then the money.
  let #(more, _) =
    game_client.read_until(game:, have: <<>>, found: fn(more) {
      list.count(list.append(frames, more), fn(frame) {
        frame.message_id == unit_create_pinata.message_id
      })
      >= 2
    })
  let assert [_, money] =
    bot_frames.decoded(
      list.append(frames, more),
      loot_notify.message_id,
      loot_notify.decode,
    )
    as "a loot notify for the item and one for the money"
  let assert [cash] = money.items
  assert #(cash.loot_type, cash.item_id) == #(2, currency.credits_type)
    as "0x1405fe2f0: loot type 2 is cash, its item id the CurrencyType"
  assert cash.amount >= 1 as "0x1403a6440: a loot of amount 0 cannot be taken"
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let before = credits(pool:, character_id:)
  let assert Ok(body) =
    take_loot.encode(take_loot.TakeLoot(
      owner_unit_id: money.owner_unit_id,
      loot_id: cash.loot_id,
      one_item: 0,
    ))
  game_client.send_world(game:, message_id: take_loot.message_id, body:)
  let #(taking, _) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == loot_taken.message_id })
    })
  assert list.filter(list.map(taking, fn(frame) { frame.message_id }), fn(id) {
      id == 0x0919 || id == 0x00DD || id == loot_taken.message_id
    })
    == [0x0919, 0x00DD, loot_taken.message_id]
    as "the new total, the notice of the gain, then the answer to the looter"
  let assert [taken] =
    bot_frames.decoded(taking, loot_taken.message_id, loot_taken.decode)
  assert taken.owner_unit_id == beast_unit_id && taken.item == cash
  assert credits(pool:, character_id:) == before + cash.amount
    as "the money is saved"
  game_client.close(game:)
  login_support.stop(started)
}

/// The character's saved credits.
fn credits(pool pool: pog.Connection, character_id character_id: Int) -> Int {
  let assert Ok(pog.Returned(rows: [amount], ..)) =
    pog.query(
      "select coalesce(sum(amount), 0)::bigint from character_currency where currency_type_id = 1 and character_id = $1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use amount <- decode.field(0, decode.int)
      decode.success(amount)
    })
    |> pog.execute(pool)
    as "the purse is read"
  amount
}

/// Quest 9077 accepted with its objective 16380 (Omni-Plasm, count 5) at 0.
fn the_collect_quest_is_accepted(
  pool: pog.Connection,
  character_id: Int,
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, completed_at, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 9077, 1, null, 0, false, 0, '{0,0,0}', 0, '{0,0,0}', '{0,0,0,0,0,0}', '{}', '{}')",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.execute(pool)
    as "the quest row is inserted"
  Nil
}

// Whole server: a taken crafting material: no layer below holds the socket, the store's commit of the count and the quest's objective frame together
pub fn a_taken_material_raises_the_satchel_count_and_the_collect_objective_test() -> Nil {
  use <- owned_test.run(60_000)
  // A Medic with quest 9077 accepted kills the Beast whose list holds Omni-Plasm, material 11,
  // and takes the drop: the client is written the satchel's 0x0199 (`opcode.0x199`) and the
  // objective's 0x0361 with the count the satchel holds (`0x1403ac840` adds the satchel to the
  // count of the objective's item), and no 0x017F or 0x0111 for the material: the client raises
  // its own toast from the rise of the count.
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
  ])
  let Killed(started:, game:, frames:, ..) =
    killed_for_a_drop(
      tables:,
      item2_id: omni_plasm,
      planted: the_collect_quest_is_accepted,
    )
  // The item's notify, then the money's.
  let assert [notify, _money] =
    bot_frames.decoded(frames, loot_notify.message_id, loot_notify.decode)
  let assert [item] = notify.items as "one item"
  assert item.item_id == omni_plasm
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
  let updates = list.filter(taking, fn(frame) { frame.message_id == 0x0199 })
  assert updates
    == [
      character_frame.supply_satchel_update_frame(
        material_id: 11,
        stack_count: item.amount,
      ),
    ]
    as "opcode.0x199: one update for the one material the take changed, the count it holds now"
  assert !list.contains(ids, 0x017F) && !list.contains(ids, 0x0111)
    as "no item frame for a material the satchel took"
  let progress =
    bot_frames.decoded(
      taking,
      quest_objective_progress.message_id,
      quest_objective_progress.decode,
    )
  assert list.any(progress, fn(message) {
    message.quest_id == 9077
    && message.objective_index == 2
    && message.progress == int.min(item.amount, 5)
  })
    as "the objective counts the satchel's count, up to its 5"
  game_client.close(game:)
  login_support.stop(started)
}
