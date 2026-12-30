//// The exits of the start zones on the whole server, over real sockets, a real database and
//// the content load: the last boss opens an exit, and a yes at one moves the player to the
//// next zone.
////
//// The boss's kill: a level 50 Dominion player beside Levian Bay's boss presses the
//// Navigation Controls and is refused, kills the boss, presses them again in the same session
//// and is accepted (spawns of `test/fixture/world_data_exit`).
//// - Creature2 46980 (Navigation Controls) casts its activate spell behind Prerequisite 19674,
////   `7, comparison 1, Achievement 1523, value 1`.
//// - Achievement 1523 is type 2 of value 1 on TargetGroup 2947, which holds Creature2 25992.
//// - `opcode.0x7fc` refuses a press, a 0x07FD confirms one, and `opcode.0xaf` tells the entries
////   a completion changed.
////
//// The yes: the exit is Northern Wilds' (Creature2 27196), stood at the marker of quest
//// 3963's objective 5201.
//// - `WorldLocation2` 45401: objective 5201's marker, in World 426, WorldZone 602.
////   12354: the landing, in World 51.
//// - Spell4 32386 is of Spell4Base 18613, whose activate cast opens the yes-or-no question
////   (ClientSideInteraction 266) the client answers with 0x805.
//// - The gate of the object is Prerequisite 12979: achievement 1296, and the question not
////   already open.
//// - `opcode.0xad`: the map change is the client's world change.
//// - Quest state 2 is Achieved (`quest_view.state`).
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/fight_bot
import bots/game_client
import bots/quest_bot
import bots/silence
import data/world/terrain_support
import genesis_prime/data/message/achievement_update
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/interaction_result
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/unit_create_static
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/player/place_save
import gleam/dynamic/decode
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/content_support
import support/driven_time
import support/event_wait
import support/game_wire_support.{
  await_settled, only_object_unit, read_settled, send_play,
}
import support/login_support
import support/quest_plan_support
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

const northern_wilds_exit = 27_196

/// WorldLocation2 45401.
const marker = #(4518.0458984375, -694.8516845703125, -5164.07421875)

fn execute(db db: pog.Connection, sql sql: String) -> Nil {
  let assert Ok(_) = pog.query(sql) |> pog.execute(db) as sql
  Nil
}

/// The exit object, which the planted spawn files do not hold, as a stored row.
fn stand_the_exit(db: pog.Connection) -> Nil {
  execute(
    db:,
    sql: "insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) values ('server_choice', 10, 27196, 426, 0, 4518.0458984375, -694.8516845703125, -5164.07421875, 0, 0, 0, 26276, 0, 219, 219, 0, 0)",
  )
}

// Whole server: the yes crosses the unit, the character and two maps, in an order no rule test walks for an exit
pub fn a_player_says_yes_at_the_exit_and_enters_the_next_zone_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(
      time:,
      change: game_wire_support.with_world_data_added(
        folder: content_support.fixture_folder,
        content: character_tables.content_tables(),
        terrain: terrain_support.flat_reader(),
        add: stand_the_exit,
        adjusted: game_wire_support.with_script_rows(settings: _),
      ),
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Exit Walker",
      class_id: 4,
      level: 6,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 426,
    world_zone_id: 602,
    position: #(marker.0 +. 2.5, marker.1, marker.2),
  )
  let held =
    "insert into character_achievement (character_id, achievement_id, word_a, word_b, completed_filetime) values ($1, 1296, 1, 0, 133000000000000000)"
  let quest =
    "insert into character_quest (character_id, quest_id, state, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 3963, 1, 0, true, 0, '{0}', 0, '{0}', '{0,0,0,0,0,0}', '{}', '{}')"
  list.each([held, quest], fn(sql) {
    let assert Ok(_) =
      pog.query(sql)
      |> pog.parameter(pog.int(character))
      |> pog.execute(pool)
      as sql
  })
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: game_client.entry_ended)
  let #(settled, have) = read_settled(time:, game:, have:)
  let assert [exit] =
    game_wire_support.creates(
      frames: list.append(entry, settled),
      decode: unit_create_static.decode,
    )
    |> list.filter(fn(object) { object.creature_id == northern_wilds_exit })
    as "the exit is in sight"

  let read = fn(game, have) { read_settled(time:, game:, have:) }
  let #(pressed, have) =
    quest_bot.activate(
      game:,
      have:,
      read:,
      client_cast_id: 1,
      unit_id: exit.unit_id,
    )
  let assert [confirmed] = pressed.confirmed as "the server takes the press"
  let #(answered, have) =
    quest_bot.answer_window(
      game:,
      have:,
      read:,
      cast_id: confirmed.server_cast_id,
      spell4_base_id: 18_613,
      result: interaction_result.Succeeded,
    )
  driven_time.advance(time:, ms: 1)
  let #(after, _) = read_settled(time:, game:, have:)
  let frames = list.append(answered.frames, after)

  let assert [change] = game_wire_support.of_id(frames, enter_world.message_id)
    as "opcode.0xad: the player changes world once"
  let assert Ok(change) = enter_world.decode(change.body)
  assert change.world_id == 51 as "into the next zone's world"
  let own = game_client.unit_create_player_in(frames:)
  let landing = quest_plan_support.place_of(location_id: 12_354)
  assert game_wire_support.is_near(
    left: game_client.placed_by_tail(tail: own.tail),
    right: #(
      start_place.x(landing),
      start_place.y(landing),
      start_place.z(landing),
    ),
  )
    as "the player stands at the landing"
  // The quest log is saved with the player when the save timer fires.
  driven_time.advance(time:, ms: place_save.save_period_ms)
  event_wait.until("quest 3963 is Achieved", fn() {
    let assert Ok(found) =
      pog.query(
        "select state from character_quest where character_id = $1 and quest_id = 3963",
      )
      |> pog.parameter(pog.int(character))
      |> pog.returning(decode.at([0], decode.int))
      |> pog.execute(pool)
      as "the quest row reads"
    found.rows == [2]
  })
  game_client.close(game:)
  login_support.stop(started)
}
