//// The exit of a start zone on the whole server: a level 50 Dominion player beside Levian
//// Bay's boss presses the Navigation Controls and is refused, kills the boss, presses them
//// again in the same session and is accepted, over real sockets, a real database and the
//// content load's spawns (`test/fixture/world_data_exit`). Expected values come from these
//// places.
//// - Creature2 46980 (Navigation Controls) casts its activate spell behind Prerequisite 19674,
////   `7, comparison 1, Achievement 1523, value 1`.
//// - Achievement 1523 is type 2 of value 1 on TargetGroup 2947, which holds Creature2 25992.
//// - `opcode.0x7fc` refuses a press, a 0x07FD confirms one, and `opcode.0xaf` tells the entries
////   a completion changed.
//// Every wait is for bytes the server writes.

import bots/bot_frames
import bots/fight_bot
import bots/game_client
import bots/silence
import genesis_prime/data/message/achievement_update
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import pog
import support/character_support
import support/driven_time
import support/game_wire_support.{
  await_settled, only_object_unit, read_settled, send_play,
}
import support/login_support
import tools/owned_test
import unit/cast/cast_support

const folder = "test/fixture/world_data_exit"

/// The boss's place, the world database's spawn 70863: World 1387, zone 1307.
const boss_place = #(-2434.241, -972.0621, -4910.984)

const boss_creature = 25_992

fn ids(frames frames: List(Frame)) -> List(Int) {
  cast_support.ids(frames:)
}

fn press(game game: game_client.Game, unit unit: Int, cast_id cast_id: Int) {
  let assert Ok(body) =
    cast_activate.encode(CastActivate(
      client_cast_id: cast_id,
      target_unit_id: unit,
    ))
    as "the 0x0097 encodes"
  game_client.send_world(game:, message_id: cast_activate.message_id, body:)
}

// Whole server: the boss's kill crosses the unit, the character, the unit's copy of the achievements and the press, in an order no layer below walks
pub fn the_kill_of_the_last_boss_opens_the_exit_in_the_same_session_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- game_wire_support.on_rows_without_paralytic_surges_recharge
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(folder:, tables:, time:, tutorial: False)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 50,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 1387,
    world_zone_id: 1307,
    position: #(boss_place.0 +. 12.0, boss_place.1, boss_place.2),
  )
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  let seen = list.append(entry, settled)
  let player = game_client.unit_create_player_in(frames: seen).unit_id
  let assert [boss] =
    list.filter(game_client.creatures_created_in(frames: seen), fn(creature) {
      creature.creature_id == boss_creature
    })
    as "the entry creates the boss"
  let controls = only_object_unit(frames: seen)
  let assert Ok(loaded) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: 1307))
    as "the 0x00F2 encodes"
  game_client.send_world(
    game:,
    message_id: terrain_loaded.message_id,
    body: loaded,
  )

  press(game:, unit: controls, cast_id: 1)
  let #(early, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the answer of the press before the kill",
      found: fn(frames) {
        list.contains(ids(frames:), spell_cast_refused.message_id)
      },
    )
  assert !list.contains(ids(frames: early), spell_cast_confirmed.message_id)
    as "without the achievement the controls take no press"

  game_client.face(
    game:,
    yaw: game_client.yaw_toward(
      from: #(boss_place.0 +. 12.0, boss_place.2),
      target: #(boss_place.0, boss_place.2),
    ),
    clock: 100,
  )
  let assert Ok(#(fight, have)) =
    fight_bot.presses_until_the_target_dies(
      ability: fight_bot.paralytic_surge,
      aim: fn(_) { Nil },
      reading: fn(game, have) { read_settled(time:, game:, have:) },
      advance: driven_time.advance(time:, ms: _),
      recharge_ms: 0,
      game:,
      have:,
      caster: player,
      target: boss.unit_id,
      cast_id: 2,
      seen: [],
      silence: silence.Final,
    )
    as "a level 50 player kills the boss"
  let #(after, have) = read_settled(time:, game:, have:)
  let changed =
    bot_frames.decoded(
      list.append(fight, after),
      achievement_update.message_id,
      achievement_update.decode,
    )
    |> list.flat_map(fn(update) { update.entries })
    |> list.map(fn(entry) { entry.achievement_id })
  assert list.contains(changed, 1523) as "the kill earns Levian Bay's last boss"

  // The global cooldown of the last Paralytic Surge runs out first.
  driven_time.advance(time:, ms: 2000)
  press(game:, unit: controls, cast_id: 1000)
  let #(opened, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the answer of the press after the kill",
      found: fn(frames) {
        list.contains(ids(frames:), spell_cast_confirmed.message_id)
        || list.contains(ids(frames:), spell_cast_refused.message_id)
      },
    )
  assert !list.contains(ids(frames: opened), spell_cast_refused.message_id)
    && list.contains(ids(frames: opened), spell_cast_confirmed.message_id)
    as "the controls take the press in the same session"
  game_client.close(game:)
  login_support.stop(started)
}
