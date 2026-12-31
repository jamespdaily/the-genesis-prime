//// Walking into a dungeon on the whole server: the move at the entrance, the 0x0164 that shows
//// the dialog, the client's 0x0163 and the map change into the character's own copy, over real
//// sockets, a real database and the content load's spawn. The entrance is Creature2 33528, the
//// world database's spawn 56704 in World 22, area 1551 (`test/fixture/world_data_dungeon`).
//// The boat to Skullcano, World 1263, is Creature2 32444, its spawn 26604 in World 51: a
//// right-click casts its spell for 4,000 ms, and the dialog follows.
//// Expected values come from these places.
//// - `opcode.0x164`: the dialog the server shows. `opcode.0x163`: the client's answer.
//// - `opcode.0xd2`: the client sends it with unit id 0 after Enter, and the server holds no
////   open dialog.
//// - `opcode.0xad`: the map change is the client's world change. `World 1336` is the Ruins of
////   Kel Voreth.
//// - `opcode.0x262`: the unit of another player, created for a client that sees it.
//// - `opcode.0x689`: the removal window of a player in a copy that is not its group's, and
////   `GameFormula 1123` its 30,000 ms. `opcode.0x688` closes it.
//// - `opcode.0x93c`: a unit's stand state. Grond's Gate (Creature2 32778) opens when the
////   Blood Pit's three kills are made; 3 is closed and 4 open.
//// - A death there: `opcode.0x1b3` offers flag 2, the Holocrypt, and flag 32, Exit Instance;
////   `opcode.0x15a` takes the Holocrypt to the start, `WorldLocation2 40297`, and Exit
////   Instance to the return place in World 22, `WorldLocation2 24997`. The reset:
////   genesis_prime/map/dungeon_copy.
//// - Infestation, World 1232: the shuttle is Creature2 22988, the world database's spawn
////   15477 in World 51, area 984. Its spell (Spell4Base 16198) and the exit portal's (16098) are
////   of castMethod 5, so each waits for the client's 0x805 (`opcode.0x805`). `opcode.0x132`: an objective's new
////   status (`opcode.0x135` its number needed). Its main objectives are 1005, 228, 1007,
////   1438, 230, 229 and 1500; the doors are Creature2 22494, the panel 22662, the vents
////   22493, the breaches 36844, the supplies 22489, the parasites 22669 and 26833, the exit
////   22806. `WorldLocation2 16585`: the Exiles' return place, in World 51.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/fight_bot
import bots/game_client.{type Game}
import bots/group_bot
import bots/quest_bot
import character/quest/quest_turn_in_support
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/group_invited
import genesis_prime/data/message/group_join
import genesis_prime/data/message/instance_settings_chosen.{
  InstanceSettingsChosen,
}
import genesis_prime/data/message/instance_settings_closed.{
  InstanceSettingsClosed,
}
import genesis_prime/data/message/instance_settings_show
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/interaction_result
import genesis_prime/data/message/pending_removal_cancel
import genesis_prime/data/message/pending_removal_start
import genesis_prime/data/message/public_event_end
import genesis_prime/data/message/public_event_objective
import genesis_prime/data/message/public_event_objective_status
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/quest_turn_in
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/spell_cast_confirmed.{type SpellCastConfirmed}
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/unit_create_door
import genesis_prime/data/message/unit_create_portal
import genesis_prime/data/message/unit_create_static
import genesis_prime/data/message/unit_dialog_open
import genesis_prime/data/message/unit_movement
import genesis_prime/data/message/unit_stand_state.{UnitStandState}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/start_place
import genesis_prime/map/message as map_message
import genesis_prime/map/registry as world_map_registry
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/service/service
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/unit/unit_fields
import gleam/dict
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/otp/system
import gleam/result
import gleam/set
import pog
import root/ask_support
import shared/creature/spawn_support
import support/character_support
import support/character_tables
import support/driven_time
import support/event_wait
import support/game_wire_support.{read_settled, send_play}
import support/join_support

import support/login_support
import support/path_unlock_support
import support/place_support
import support/quest_plan_support
import tools/open_wait
import tools/owned_test
import tools/stand_in

const folder = "test/fixture/world_data_dungeon"

/// The dungeon's start, WorldLocation2 40297.
const start = #(116.536, -873.839, 64.869)

/// The entrance's place, the world database's spawn 56704: World 22, area 1551.
const entrance = #(-756.6497, -794.9814, -435.6624)

/// The height of the stairs' floor in front of it (`WorldLocation2 24997`), where a player
/// walks in.
const stairs_floor_y = -817.8

/// Walks the player, 6 m from the entrance, up to it, chooses normal in the dialog it is
/// shown, whose existing difficulty is 0 (a copy in use) or 2 (none), and closes it: the frames of
/// the change into the dungeon.
fn walk_in(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
  existing existing: Int,
) -> #(List(Frame), BitArray) {
  game_client.move_to(
    game:,
    clock: 2000,
    x: entrance.0 +. 0.5,
    y: stairs_floor_y,
    z: entrance.2,
  )
  let #(asked, have) = read_settled(time:, game:, have:)
  let shown =
    dialog_in(frames: asked, why: "one for the walk into the entrance")
  assert shown.existing_difficulty == existing

  choose_normal(game:, unit_id: shown.unit_id)
  changed_to(world_id: 1336, time:, game:, have:)
}

/// The one dialog (opcode.0x164) the frames show.
fn dialog_in(
  frames frames: List(Frame),
  why why: String,
) -> instance_settings_show.InstanceSettingsShow {
  let assert [shown] =
    game_wire_support.of_id(frames, instance_settings_show.message_id)
    as why
  let assert Ok(shown) = instance_settings_show.decode(shown.body)
  shown
}

/// The client's Yes to the interaction of its one cast that the server confirmed.
fn say_yes(
  game game: Game,
  confirmed confirmed: List(SpellCastConfirmed),
  spell4_base spell4_base: Int,
) -> Nil {
  let assert [confirmed] = confirmed as "the server takes the press"
  let assert Ok(answer) =
    client_side_interaction_result.encode(ClientSideInteractionResult(
      cast_id: confirmed.server_cast_id,
      result: interaction_result.Succeeded,
      spell4_base_id_plus_one: spell4_base + 1,
    ))
  game_client.send_world(
    game:,
    message_id: client_side_interaction_result.message_id,
    body: answer,
  )
}

/// Chooses normal in the dialog of the portal `unit_id` and closes it.
fn choose_normal(game game: Game, unit_id unit_id: Int) -> Nil {
  let assert Ok(chosen) =
    instance_settings_chosen.encode(InstanceSettingsChosen(
      unit_id:,
      difficulty: 0,
      prime_level: 0,
      flags: 0,
    ))
  game_client.send_world(
    game:,
    message_id: instance_settings_chosen.message_id,
    body: chosen,
  )
  let assert Ok(closed) =
    instance_settings_closed.encode(InstanceSettingsClosed(unit_id: 0))
  game_client.send_world(
    game:,
    message_id: instance_settings_closed.message_id,
    body: closed,
  )
}

/// Whether the player the frames create stands at the dungeon's return place.
fn stands_at_the_return_place(frames: List(Frame)) -> Bool {
  let own = game_client.unit_create_player_in(frames:)
  let return_place = quest_plan_support.place_of(location_id: 24_997)
  game_wire_support.is_near(
    left: game_client.placed_by_tail(tail: own.tail),
    right: #(
      start_place.x(return_place),
      start_place.y(return_place),
      start_place.z(return_place),
    ),
  )
}

/// A level 22 player saved 6 m from the entrance, in the world.
fn at_the_entrance(
  time time: driven_time.Time,
  started started: login_support.Started,
  number number: Int,
  name name: String,
) -> #(Game, Int, BitArray) {
  let #(game, character, _, have) =
    saved_at(
      time:,
      started:,
      number:,
      name:,
      level: 22,
      world_id: 22,
      world_zone_id: 1551,
      position: #(entrance.0 +. 6.0, stairs_floor_y, entrance.2),
    )
  #(game, character, have)
}

/// A player of `level` saved at the position, in the world: with the frames of its entry.
fn saved_at(
  time time: driven_time.Time,
  started started: login_support.Started,
  number number: Int,
  name name: String,
  level level: Int,
  world_id world_id: Int,
  world_zone_id world_zone_id: Int,
  position position: #(Float, Float, Float),
) -> #(Game, Int, List(Frame), BitArray) {
  let #(game, character) =
    placed_at(
      started:,
      number:,
      name:,
      level:,
      world_id:,
      world_zone_id:,
      position:,
    )
  let #(entry, have) = entered(time:, game:, character:)
  #(game, character, entry, have)
}

/// A new player of the level, saved at the place, that has not yet entered.
fn placed_at(
  started started: login_support.Started,
  number number: Int,
  name name: String,
  level level: Int,
  world_id world_id: Int,
  world_zone_id world_zone_id: Int,
  position position: #(Float, Float, Float),
) -> #(Game, Int) {
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number:,
      character_name: name,
      class_id: 4,
      level:,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id:,
    world_zone_id:,
    position:,
  )
  #(game, character)
}

/// Waits until the map of the character's own copy holds no player, from which it counts the
/// copy's empty time. The listener's list of connections is no sign of it: the map takes the
/// connection's end by its own watch, which can come after the list is empty. The service
/// shell's `Running` holds the map's state as its third field, whose second is `players`.
fn await_no_player_in_the_copy(
  started started: login_support.Started,
  character character: Int,
) -> Nil {
  let assert Ok(copy) =
    open_wait.named("Maps to answer the find", fn() {
      world_map_registry.find_or_start(
        started.settings.world.maps,
        MapId(world_id: 1336, instance: character),
        deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
      )
    })
    as "the copy's map runs"
  event_wait.until("the copy's map holds no player", fn() {
    let assert Ok(players) =
      decode.run(
        system.get_state(copy.pid),
        decode.at([3, 2], decode.dict(decode.dynamic, decode.dynamic)),
      )
      as "the map's state holds its players"
    dict.is_empty(players)
  })
}

/// Saves the character in its own copy of the dungeon and leaves that copy in use: a player
/// of no client, connection and character 999, enters the copy's map and leaves it, so the map
/// counts its ten minutes from now, and the character's save is then dated a millisecond on,
/// after the map's start, so its next login enters its saved place.
fn saved_in_its_copy_in_use(
  time time: driven_time.Time,
  started started: login_support.Started,
  character character: Int,
) -> Nil {
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(map) =
    open_wait.named("Maps to answer the find", fn() {
      world_map_registry.find_or_start(
        started.settings.world.maps,
        MapId(world_id: 1336, instance: character),
        deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
      )
    })
    as "the copy's map runs"
  let _stand_in =
    stand_in.connect(
      registry: started.settings.registry,
      number: 999,
      deliveries: process.new_subject(),
      kept: fn(_) { Error(Nil) },
    )
  let ask = fn(message) {
    ask_support.ask_and_wait(send: fn(reply) {
      service.call_subject(map.subject, message, reply)
    }).1
  }
  let assert map_message.Joined(address:, ..) =
    ask(
      map_message.Join(
        joiner: ConnectionId(999),
        character: character_support.character(number: 999),
        place: place_support.live_character_place(),
        alive: True,
        hidden: set.new(),
        start: join_support.start(),
        ordinal: 1,
        stamp: step.Now(monotonic_ms: 0, filetime: 0),
        writer: None,
        plugs: [],
      ),
    )
  assert ask(map_message.Leave(unit: address)) == map_message.Left
  driven_time.advance(time:, ms: 1)
  let saved_at_ms = step.unix_milliseconds(now: driven_time.now(time))
  let assert Ok(_) =
    pog.query(
      "update character set copy_instance = $1, last_saved_at = 'epoch'::timestamptz + ($2::bigint::text || ' milliseconds')::interval where character_id = $1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(saved_at_ms))
    |> pog.execute(pool)
    as "the character is saved in its own copy"
  Nil
}

/// The messages among `frames` that close the removal window or change the world, in the
/// order read.
fn window_and_world(frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
  |> list.filter(fn(id) {
    id == pending_removal_cancel.message_id || id == enter_world.message_id
  })
}

// Whole server: the entrance's dialog, the client's answer and the map change cross the connection, the unit, the character and the map registry, over a real socket and a real database
pub fn walking_in_and_choosing_normal_puts_the_player_in_its_own_copy_test() -> Nil {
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
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 22,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 22,
    world_zone_id: 1551,
    position: #(entrance.0 +. 6.0, stairs_floor_y, entrance.2),
  )
  send_play(game:, character_id: character)
  let #(_, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(entry, have) = read_settled(time:, game:, have:)
  assert game_wire_support.of_id(entry, instance_settings_show.message_id) == []
    as "6 m from the entrance nothing is asked"

  let #(_, _) = walk_in(time:, game:, have:, existing: 2)
  let assert Ok(running) =
    world_map_registry.running(
      started.settings.world.maps,
      deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
    )
  assert list.filter_map(running, fn(run) {
      case run.map {
        MapId(world_id: 1336, instance:) -> Ok(instance)
        _ -> Error(Nil)
      }
    })
    == [character]
    as "one copy of the dungeon runs, the character's own"
  game_client.close(game:)
  login_support.stop(started)
}

/// The frames of the change of world the client has asked for, whose join is one millisecond
/// on: one 0x00AD, to the world `world_id`.
fn changed_to(
  world_id world_id: Int,
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
) -> #(List(Frame), BitArray) {
  let #(leaving, have) = read_settled(time:, game:, have:)
  driven_time.advance(time:, ms: 1)
  let #(after, have) = read_settled(time:, game:, have:)
  let frames = list.append(leaving, after)
  let assert [change] = game_wire_support.of_id(frames, enter_world.message_id)
    as "opcode.0xad: the player changes world once"
  let assert Ok(change) = enter_world.decode(change.body)
  assert change.world_id == world_id as "into the world asked for"
  #(frames, have)
}

/// Plays the character: the frames of its entry and of what follows until the server is quiet.
fn entered(
  time time: driven_time.Time,
  game game: game_client.Game,
  character character: Int,
) -> #(List(Frame), BitArray) {
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: game_client.entry_ended)
  let #(settled, have) = read_settled(time:, game:, have:)
  #(list.append(entry, settled), have)
}

/// The Creature2 ids of the creatures the frames create, in the order of the ids.
fn created(frames frames: List(Frame)) -> List(Int) {
  game_client.creatures_created_in(frames:)
  |> list.map(fn(creature) { creature.creature_id })
  |> list.sort(int.compare)
}

// Whole server: the kill, the death, the Holocrypt's leave and join of the copy and its reset cross the creature, the map, the unit and the character, which no rule test joins
pub fn what_a_player_kills_in_its_copy_stays_dead_until_the_copy_has_stood_empty_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  let time = driven_time.new()
  let #(x, y, z) = start
  let at = fn(along) {
    place_support.at(world_id: 1336, world_zone_id: 1662, x:, y:, z: z +. along)
  }
  // A is a Beast 3 m in front of the player (a character with no stored facing faces -z),
  // which leaves a Dominion player alone; B a Dagun whose blow kills, out of its aggro range.
  let prey = spawn_support.beast_without_deflect_at(number: 1, place: at(37.0))
  let dagun = spawn_support.dagun(number: 2, x: 0.0)
  let killer = spawn_support.spawn_dealing(spawn: dagun, damage: 100_000)
  let started =
    game_wire_support.world_with_spawns_in(
      world_id: 1336,
      spawns: [prey, creature_spawn.Spawn(..killer, place: at(80.0))],
      respawn_ms: 1000,
      tables:,
      time:,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 1336,
    world_zone_id: 1662,
    position: #(x, y, z +. 40.0),
  )
  saved_in_its_copy_in_use(time:, started:, character:)
  let #(entry, have) = entered(time:, game:, character:)
  let assert [beast] =
    list.filter(game_client.creatures_created_in(frames: entry), fn(creature) {
      creature.creature_id == 73_464
    })
  let assert Ok(loaded) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: 1662))
  game_client.send_world(
    game:,
    message_id: terrain_loaded.message_id,
    body: loaded,
  )
  let #(_, have) = read_settled(time:, game:, have:)
  let #(have, _, fight) =
    game_wire_support.press_until_dead_reading(
      time:,
      game:,
      have:,
      bag_index: fight_bot.paralytic_surge.bag_index,
      cast_ms: fight_bot.paralytic_surge.cast_ms,
      lingers_ms: fight_bot.paralytic_surge.lingers_ms,
      beast: beast.unit_id,
      cast_id: 1,
    )
  driven_time.advance(time:, ms: 5000)
  let #(later, have) = read_settled(time:, game:, have:)
  let after_kill = list.append(fight, later)
  assert list.contains(
    game_wire_support.destroyed_units(after_kill),
    beast.unit_id,
  )
    as "A's corpse is removed"
  assert created(after_kill) == [] as "past 1,000 ms A is not created again"

  game_client.move_to(game:, clock: 200, x:, y:, z: z +. 76.0)
  let #(_, have) = read_settled(time:, game:, have:)
  let blows_ms = 5 * game_wire_support.dagun_attack_interval_ms()
  driven_time.advance(time:, ms: blows_ms)
  let #(died, have) = read_settled(time:, game:, have:)
  let offers = game_client.offers_in(frames: died)
  assert list.unique(list.map(offers, fn(offer) { offer.choices })) == [34]
    as "B's blow kills, and the Holocrypt and Exit Instance are offered"
  let unit_id = game_client.unit_create_player_in(frames: entry).unit_id
  game_client.choose_resurrection(game:, unit_id:, choice: 2)
  let #(back, _) = changed_to(world_id: 1336, time:, game:, have:)
  let own = game_client.unit_create_player_in(frames: back)
  assert game_wire_support.is_near(
    left: game_client.placed_by_tail(tail: own.tail),
    right: start,
  )
    as "at the dungeon's start"
  assert created(back) == [73_465]
    as "A, in sight of the start, is still dead and B stands"

  game_client.close(game:)
  login_support.await_no_game_connection(started)
  await_no_player_in_the_copy(started:, character:)
  driven_time.advance(time:, ms: 600_000)
  let again =
    game_wire_support.in_select(
      started:,
      port: login_support.ports(started).game_port,
      account: AccountId(path_unlock_support.account_of(pool:, character:)),
    )
  let #(fresh, _) = entered(time:, game: again, character:)
  assert stands_at_the_return_place(fresh)
    as "after 600,000 ms the copy is not in use: the login stands outside"
  game_client.close(game: again)
  login_support.stop(started)
}

// Whole server: a dead player changing world is a flow no test walks
pub fn a_dead_player_who_exits_the_dungeon_enters_the_world_outside_alive_test() -> Nil {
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
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 22,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 1336,
    world_zone_id: 1662,
    position: start,
  )
  // Saved dead, so the entry is a dead player's with no fight.
  let assert Ok(_) =
    pog.query("update character set health = 0 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character is saved dead"
  saved_in_its_copy_in_use(time:, started:, character:)
  let #(entry, have) = entered(time:, game:, character:)
  assert list.unique(
      list.map(game_client.offers_in(frames: entry), fn(offer) { offer.choices }),
    )
    == [34]
    as "the window offers the Holocrypt and Exit Instance"

  let unit_id = game_client.unit_create_player_in(frames: entry).unit_id
  game_client.choose_resurrection(game:, unit_id:, choice: 32)
  let #(outside, _) = changed_to(world_id: 22, time:, game:, have:)
  assert stands_at_the_return_place(outside)
    as "on the stairs beside the entrance"
  let own = game_client.unit_create_player_in(frames: outside)
  let assert Ok(health) = unit_fields.stat(tail: own.tail, stat_id: 0)
  assert health > 0 as "alive"
  game_client.close(game:)
  login_support.stop(started)
}

// Whole server: a new message, 0x93c, which the map sends the player's unit and its connection writes
pub fn a_dungeon_door_opens_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  let time = driven_time.new()
  let #(x, y, z) = start
  let at = fn(across, along) {
    place_support.at(
      world_id: 1336,
      world_zone_id: 1662,
      x: x +. across,
      y:,
      z: z +. along,
    )
  }
  // Three creatures of the Blood Pit's races, gladiators (Creature2 51068), 3 m in front of
  // the player, and one of each boss far off, so the event has a creature for each step.
  let creature = fn(number, creature_id, place) {
    creature_spawn.Spawn(
      ..spawn_support.beast_without_deflect_at(number:, place:),
      creature_id: Creature2Id(creature_id),
    )
  }
  let pit = [
    creature(1, 51_068, at(-1.0, 37.0)),
    creature(2, 51_068, at(0.0, 37.0)),
    creature(3, 51_068, at(1.0, 37.0)),
  ]
  let bosses = [
    creature(4, 32_534, at(5000.0, 0.0)),
    creature(5, 32_536, at(5100.0, 0.0)),
    creature(6, 32_531, at(5200.0, 0.0)),
  ]
  let started =
    game_wire_support.world_with_objects_in(
      world_id: 1336,
      spawns: list.append(pit, bosses),
      objects: [
        spawn_support.door(number: 7, creature_id: 32_778, place: at(0.0, 20.0)),
      ],
      respawn_ms: 1000,
      tables:,
      time:,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 1336,
    world_zone_id: 1662,
    position: #(x, y, z +. 40.0),
  )
  saved_in_its_copy_in_use(time:, started:, character:)
  let #(entry, have) = entered(time:, game:, character:)
  let assert [door] =
    list.filter_map(
      game_wire_support.of_id(entry, unit_create_door.message_id),
      fn(frame) { unit_create_door.decode(frame.body) },
    )
    as "the gate is the one door"
  assert unit_fields.stat(tail: door.tail, stat_id: 12) == Ok(3)
    as "it is created closed"
  let pit_units =
    game_client.creatures_created_in(frames: entry)
    |> list.filter(fn(creature) { creature.creature_id == 51_068 })
    |> list.map(fn(creature) { creature.unit_id })
  assert list.length(pit_units) == 3 as "the pit's creatures are in sight"
  let assert Ok(loaded) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: 1662))
  game_client.send_world(
    game:,
    message_id: terrain_loaded.message_id,
    body: loaded,
  )
  let #(_, have) = read_settled(time:, game:, have:)

  let #(_, frames) =
    kill_each(time:, game:, have:, beasts: pit_units, approach: fn(_, have) {
      #(have, [])
    })
  assert list.map(
      game_wire_support.of_id(frames, unit_stand_state.message_id),
      fn(frame) { unit_stand_state.decode(frame.body) },
    )
    == [Ok(UnitStandState(unit_id: door.unit_id, stand_state: 4, emote_id: 0))]
    as "opcode.0x93c: the gate opens once, on the Blood Pit's third kill"
  game_client.close(game:)
  login_support.stop(started)
}

/// Kills each of the units that still lives, one after another, `approach` called with its
/// place in the list first: the bytes left to read and every frame of the fights.
fn kill_each(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  beasts beasts: List(Int),
  approach approach: fn(Int, BitArray) -> #(BitArray, List(Frame)),
) -> #(BitArray, List(Frame)) {
  list.index_fold(beasts, #(have, []), fn(held, beast, index) {
    let #(have, frames) = held
    case list.contains(game_wire_support.destroyed_units(frames), beast) {
      True -> held
      False -> {
        let #(have, near) = approach(index, have)
        let #(have, _, fight) =
          game_wire_support.press_until_dead_reading(
            time:,
            game:,
            have:,
            bag_index: fight_bot.paralytic_surge.bag_index,
            cast_ms: fight_bot.paralytic_surge.cast_ms,
            lingers_ms: fight_bot.paralytic_surge.lingers_ms,
            beast:,
            cast_id: 1 + index * 100,
          )
        driven_time.advance(time:, ms: 5000)
        let #(later, have) = read_settled(time:, game:, have:)
        #(have, list.flatten([frames, near, fight, later]))
      }
    }
  })
}

/// 0x0137 of PublicEvent 161 with these points: the event id in 14 bits, then a stats block
/// whose mask holds stat 13, MedalPoints, alone (`opcode.0x137`, the record 0x14007b930).
fn points_body(points: Int) -> BitArray {
  let assert Ok(body) =
    bit_stream.new_writer()
    |> bit_stream.write_unsigned("event_id", 161, 14)
    |> bit_stream.write_unsigned("mask", 8192, 32)
    |> bit_stream.write_unsigned("values", 1, 5)
    |> bit_stream.write_unsigned("value", points, 32)
    |> bit_stream.finish
  body
}

// Whole server: a new message, 0x137, and a new order of messages at a dungeon's end, which the map sends the player's unit and its connection writes
pub fn a_dungeons_points_and_medal_reach_the_client_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  let time = driven_time.new()
  let #(x, y, z) = start
  // Where the player stands for each: the three gladiators together, then each boss 30 m
  // from the next, so no strike reaches the one after.
  let stands = [0.0, 0.0, 0.0, 30.0, 60.0, -30.0, -60.0]
  let creature = fn(number, creature_id, across) {
    creature_spawn.Spawn(
      ..spawn_support.beast_without_deflect_at(
        number:,
        place: place_support.at(
          world_id: 1336,
          world_zone_id: 1662,
          x: x +. across,
          y:,
          z: z +. 37.0,
        ),
      ),
      creature_id: Creature2Id(creature_id),
    )
  }
  // The Blood Pit's three gladiators, Grond, Darkwitch Gurka, Drokk and Trogun, each in
  // front of the player, killed in this order.
  let ids = [51_068, 51_068, 51_068, 32_534, 33_049, 32_536, 32_531]
  let spawns =
    list.index_map(list.zip(ids, stands), fn(one, index) {
      // The gladiators stand side by side.
      let beside = case index < 3 {
        True -> int.to_float(index - 1)
        False -> 0.0
      }
      creature(index + 1, one.0, one.1 +. beside)
    })
  let started =
    game_wire_support.world_with_objects_in(
      world_id: 1336,
      spawns:,
      objects: [],
      respawn_ms: 1000,
      tables:,
      time:,
    )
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
    world_id: 1336,
    world_zone_id: 1662,
    position: #(x, y, z +. 40.0),
  )
  saved_in_its_copy_in_use(time:, started:, character:)
  let #(entry, have) = entered(time:, game:, character:)
  let shown = game_client.creatures_created_in(frames: entry)
  // In the order of `ids`, the three of one id in the order shown.
  let units =
    list.flat_map(list.unique(ids), fn(creature_id) {
      list.filter(shown, fn(one) { one.creature_id == creature_id })
      |> list.map(fn(one) { one.unit_id })
    })
  assert list.length(units) == list.length(ids) as "each is in sight"
  let assert Ok(loaded) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: 1662))
  game_client.send_world(
    game:,
    message_id: terrain_loaded.message_id,
    body: loaded,
  )
  let #(_, have) = read_settled(time:, game:, have:)

  let #(_, frames) =
    kill_each(time:, game:, have:, beasts: units, approach: fn(index, have) {
      let assert [across, ..] = list.drop(stands, index)
      game_client.send_world(
        game:,
        message_id: 0x0637,
        body: game_client.moves_body(client_clock: index, commands: [
          game_client.position_command(x: x +. across, y:, z: z +. 40.0),
        ]),
      )
      let #(seen, have) = read_settled(time:, game:, have:)
      #(have, seen)
    })
  // Each points message, the goal 453's success and the event's end, in the order sent.
  let told =
    list.filter_map(frames, fn(frame) {
      case frame.message_id {
        0x0137 -> Ok(Points(frame.body))
        0x0132 ->
          case public_event_objective.decode(frame.body) {
            Ok(message)
              if message.objective.objective_id == 453
              && message.objective.status
              == public_event_objective_status.Succeeded
            -> Ok(GurkaDone)
            _ -> Error(Nil)
          }
        0x00D6 -> {
          let assert Ok(end) = public_event_end.decode(frame.body)
          Ok(EndOfEvent(end.reward_type, end.reward_tier))
        }
        _ -> Error(Nil)
      }
    })
  // Grond's 500, Gurka's 500, Drokk's 500 with the 400 of goal 976, which his death wins for a
  // player his Homing Barrage never hit (`PublicEventObjective.medalPointValue`), then
  // Trogun's 500 with the time bonus's 2500: Bronze, tier 1, of reward type 5, Script
  // (`0x140687d40`).
  assert told
    == [
      Points(points_body(500)),
      GurkaDone,
      Points(points_body(1000)),
      Points(points_body(1900)),
      Points(points_body(4900)),
      EndOfEvent(5, 1),
    ]
  game_client.close(game:)
  login_support.stop(started)
}

/// What a dungeon's run tells of its points.
type OfPoints {
  Points(body: BitArray)
  GurkaDone
  EndOfEvent(reward_type: Int, reward_tier: Int)
}

// Whole server: new messages and a flow none walks yet, a party's entry into one copy and its removal from it, across two connections, their units and characters, the groups service and the map
pub fn a_party_plays_one_dungeon_copy_and_is_moved_out_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder:,
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let #(first, first_character, first_have) =
    at_the_entrance(time:, started:, number: 1, name: "Zed Qu")
  let #(second, second_character, second_have) =
    at_the_entrance(time:, started:, number: 2, name: "Ann Qu")
  group_bot.invite(game: first, name: "ann qu", realm_name: "")
  let #(invite, second_have) =
    group_bot.await(
      game: second,
      have: second_have,
      message_id: group_invited.message_id,
      decode: group_invited.decode,
    )
  group_bot.accept(game: second, invite_id: invite.invite_id)
  // The second player sent the accept, so its settled read comes first (`read_settled`).
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  let #(grouped, first_have) =
    read_settled(time:, game: first, have: first_have)
  let assert [joined] =
    bot_frames.decoded(grouped, group_join.message_id, group_join.decode)
    as "the two are a party"
  let #(_, first_have) =
    walk_in(time:, game: first, have: first_have, existing: 2)

  let #(second_entry, second_have) =
    walk_in(time:, game: second, have: second_have, existing: 0)
  let #(seen, first_have) = read_settled(time:, game: first, have: first_have)
  assert list.contains(
    game_wire_support.players_in(second_entry),
    first_character,
  )
    as "the second member sees the first in the copy"
  assert list.contains(game_wire_support.players_in(seen), second_character)
    as "and the first sees the second"

  group_bot.leave(game: first, group_id: joined.group.group_id, disband: 0)
  let #(first_told, first_have) =
    read_settled(time:, game: first, have: first_have)
  let #(second_told, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert list.length(game_wire_support.of_id(
      first_told,
      pending_removal_start.message_id,
    ))
    == 1
    as "opcode.0x689: the one who left is told it will be removed"
  assert list.length(game_wire_support.of_id(
      second_told,
      pending_removal_start.message_id,
    ))
    == 1
    as "and so is the one whose party is gone"

  driven_time.advance(time:, ms: 30_000)
  let #(first_out, _) =
    changed_to(world_id: 22, time:, game: first, have: first_have)
  let #(second_out, _) =
    changed_to(world_id: 22, time:, game: second, have: second_have)
  list.each([first_out, second_out], fn(frames) {
    assert window_and_world(frames)
      == [pending_removal_cancel.message_id, enter_world.message_id]
      as "0x688 closes the window before the one change of world"
    assert stands_at_the_return_place(frames) as "outside, on the stairs"
  })
  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}

// Whole server: the click, the 4,000 ms cast, the dialog and the client's answer cross the connection, the unit, the character and the map registry, which no rule test joins
pub fn a_boat_is_clicked_and_leads_into_the_dungeon_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder:,
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let #(game, _, entry, have) =
    saved_at(
      time:,
      started:,
      number: 1,
      name: "Zed Qu",
      level: 32,
      world_id: 51,
      world_zone_id: 227,
      position: #(3386.781, -949.5827, -390.7496),
    )
  let assert [boat] =
    list.filter_map(
      game_wire_support.of_id(entry, unit_create_portal.message_id),
      fn(frame) { unit_create_portal.decode(frame.body) },
    )
    |> list.filter(fn(portal) { portal.creature_id == 32_444 })
    as "the boat is in sight"

  let #(cast, have) =
    quest_bot.activate(
      game:,
      have:,
      read: fn(game, have) { read_settled(time:, game:, have:) },
      client_cast_id: 1,
      unit_id: boat.unit_id,
    )
  assert cast.confirmed != [] as "the click casts the boat's spell"
  assert game_wire_support.of_id(cast.frames, instance_settings_show.message_id)
    == []
    as "no dialog before the cast is over"
  driven_time.advance(time:, ms: 4000)
  let #(finished, have) = read_settled(time:, game:, have:)
  let shown = dialog_in(frames: finished, why: "one at the cast's end")
  assert shown.unit_id == boat.unit_id

  choose_normal(game:, unit_id: shown.unit_id)
  let #(_, _) = changed_to(world_id: 1263, time:, game:, have:)
  game_client.close(game:)
  login_support.stop(started)
}

/// What a walker of Infestation has read: its bytes beyond the last read, the clock of its
/// next move, the units in its picture by their unit id and every frame since it boarded.
type Walker {
  Walker(
    time: driven_time.Time,
    game: Game,
    have: BitArray,
    clock: Int,
    casts: Int,
    units: dict.Dict(Int, #(Int, #(Float, Float, Float))),
    frames: List(Frame),
  )
}

/// The Creature2 id of the unit a 0x262 creates, its unit id and place; `Error(Nil)` for a
/// unit of no creature.
fn creature_shown(
  body: BitArray,
) -> Result(#(Int, #(Int, #(Float, Float, Float))), Nil) {
  let of = fn(creature_id, unit_id, tail) {
    #(unit_id, #(creature_id, game_client.placed_by_tail(tail:)))
  }
  case game_client.created_unit(body:) {
    Ok(game_client.CreatureCreated(unit:)) ->
      Ok(of(unit.creature_id, unit.unit_id, unit.tail))
    Ok(game_client.ObjectCreated(unit_type: static_object.Door, ..)) -> {
      let assert Ok(unit) = unit_create_door.decode(body)
      Ok(of(unit.creature_id, unit.unit_id, unit.tail))
    }
    Ok(game_client.ObjectCreated(unit_type: static_object.InstancePortal, ..)) -> {
      let assert Ok(unit) = unit_create_portal.decode(body)
      Ok(of(unit.creature_id, unit.unit_id, unit.tail))
    }
    Ok(game_client.ObjectCreated(..)) -> {
      let assert Ok(unit) = unit_create_static.decode(body)
      Ok(of(unit.creature_id, unit.unit_id, unit.tail))
    }
    _ -> Error(Nil)
  }
}

/// The walker with these frames read.
fn saw(walker: Walker, frames: List(Frame), have: BitArray) -> Walker {
  // In the frames' order: a unit that left sight and was shown again is in the picture.
  let units =
    list.fold(frames, walker.units, fn(units, frame) {
      case frame.message_id == 0x0262 {
        True ->
          case creature_shown(frame.body) {
            Ok(#(unit_id, unit)) -> dict.insert(units, unit_id, unit)
            Error(Nil) -> units
          }
        False ->
          list.fold(
            game_wire_support.destroyed_units([frame]),
            units,
            dict.delete,
          )
      }
    })
  Walker(..walker, have:, units:, frames: list.append(walker.frames, frames))
}

/// Reads until the server is quiet.
fn settle(walker: Walker) -> Walker {
  let #(frames, have) =
    read_settled(time: walker.time, game: walker.game, have: walker.have)
  saw(walker, frames, have)
}

fn walk_to(walker: Walker, x: Float, y: Float, z: Float) -> Walker {
  let clock = walker.clock + 1000
  game_client.move_to(game: walker.game, clock:, x:, y:, z:)
  settle(Walker(..walker, clock:))
}

/// The units shown of the creature, by unit id.
fn shown_of(
  walker: Walker,
  creature_id: Int,
) -> List(#(Int, #(Float, Float, Float))) {
  dict.to_list(walker.units)
  |> list.filter_map(fn(unit) {
    case unit.1.0 == creature_id {
      True -> Ok(#(unit.0, unit.1.1))
      False -> Error(Nil)
    }
  })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

/// Walks beside the unit, right-clicks it and waits out the longest cast here, the vents'
/// 4,000 ms.
fn use_unit(walker: Walker, unit: #(Int, #(Float, Float, Float))) -> Walker {
  let #(unit_id, #(x, y, z)) = unit
  let walker = walk_to(walker, x +. 1.0, y, z)
  let casts = walker.casts + 1
  let #(cast, have) =
    quest_bot.activate(
      game: walker.game,
      have: walker.have,
      read: fn(game, have) { read_settled(time: walker.time, game:, have:) },
      client_cast_id: casts,
      unit_id:,
    )
  assert cast.confirmed != [] as "the server takes the press"
  let walker = saw(Walker(..walker, casts:), cast.frames, have)
  driven_time.advance(time: walker.time, ms: 4000)
  settle(walker)
}

/// Each objective message the walker was sent, in the order sent.
fn objectives_told(
  walker: Walker,
) -> List(public_event_objective.PublicEventObjective) {
  bot_frames.decoded(
    walker.frames,
    public_event_objective.message_id,
    public_event_objective.decode,
  )
}

/// The objectives the walker was told succeeded, in the order told.
fn succeeded(walker: Walker) -> List(Int) {
  objectives_told(walker)
  |> list.filter_map(fn(told) {
    case told.objective.status {
      public_event_objective_status.Succeeded -> Ok(told.objective.objective_id)
      _ -> Error(Nil)
    }
  })
  |> list.unique
}

/// Each status and count the walker was told of the objective, in the order told.
fn counts_told(
  walker: Walker,
  objective_id: Int,
) -> List(#(public_event_objective_status.PublicEventObjectiveStatus, Int)) {
  objectives_told(walker)
  |> list.filter(fn(told) { told.objective.objective_id == objective_id })
  |> list.map(fn(told) { #(told.objective.status, told.objective.count) })
}

/// The units, the nearest to the place first.
fn nearest(
  units: List(#(Int, #(Float, Float, Float))),
  x: Float,
  z: Float,
) -> List(#(Int, #(Float, Float, Float))) {
  list.sort(units, fn(first, second) {
    let away = fn(unit: #(Int, #(Float, Float, Float))) {
      float.absolute_value(unit.1.0 -. x) +. float.absolute_value(unit.1.2 -. z)
    }
    float.compare(away(first), away(second))
  })
}

/// The unit ids of the doors the walker was told have opened.
fn opened(walker: Walker) -> List(Int) {
  bot_frames.decoded(
    walker.frames,
    unit_stand_state.message_id,
    unit_stand_state.decode,
  )
  |> list.filter_map(fn(state) {
    case state.stand_state {
      4 -> Ok(state.unit_id)
      _ -> Error(Nil)
    }
  })
}

/// The door of the creature shown nearest the place.
fn door_at(walker: Walker, creature_id: Int, x: Float, z: Float) -> Int {
  let assert [#(unit_id, _), ..] =
    shown_of(walker, creature_id) |> nearest(x, z)
    as "a door is shown"
  unit_id
}

/// Where the creature of the unit id stands: the end of its last move, else where it was
/// shown.
fn stands_at(
  walker: Walker,
  unit_id: Int,
  shown_at shown_at: #(Float, Float, Float),
) -> #(Float, Float, Float) {
  game_client.moves_of(
    events: game_client.fight_in(frames: walker.frames),
    unit: unit_id,
  )
  |> list.filter_map(fn(move) { option.to_result(move.1, Nil) })
  |> list.last
  |> result.unwrap(shown_at)
}

/// Kills each creature shown of this Creature2 id that still lives, one after another. A dead
/// one stands until its body is removed, the boss's for longer than the walk to the next place.
fn kill_all(walker: Walker, creature_id: Int) -> Walker {
  list.fold(shown_of(walker, creature_id), walker, fn(walker, unit) {
    let #(unit_id, #(x, y, z)) = unit
    case
      !dict.has_key(walker.units, unit_id)
      || list.any(game_client.health_in(frames: walker.frames), fn(health) {
        health.0 == unit_id && health.1 == 0
      })
    {
      True -> walker
      False -> {
        // Beside where the creature stands now: one that ran at the walker has left its first
        // place, a step there can pass it, and a press after a miss then touches nobody.
        let #(x, y, z) = stands_at(walker, unit_id, shown_at: #(x, y, z))
        let walker = walk_to(walker, x, y, z +. 3.0)
        let casts = walker.casts + 100
        let #(have, _, frames) =
          game_wire_support.press_until_dead_reading(
            time: walker.time,
            game: walker.game,
            have: walker.have,
            bag_index: fight_bot.paralytic_surge.bag_index,
            cast_ms: fight_bot.paralytic_surge.cast_ms,
            lingers_ms: fight_bot.paralytic_surge.lingers_ms,
            beast: unit_id,
            cast_id: casts,
          )
        let walker = saw(Walker(..walker, casts:), frames, have)
        driven_time.advance(time: walker.time, ms: 1000)
        settle(walker)
      }
    }
  })
}

/// How a walk into an expedition begins: the Exile is placed by the portal that stands in
/// the world outside, the portal's creature is clicked and answered yes, the dialog's
/// Normal is chosen and the terrain of the copy is loaded.
type Boarding {
  Boarding(
    /// The world outside, its zone and the place the player stands in, by the portal.
    outside_world_id: Int,
    outside_world_zone_id: Int,
    position: #(Float, Float, Float),
    portal_creature_id: Int,
    /// The Spell4Base of the portal's activate spell.
    spell4_base: Int,
    world_id: Int,
    world_zone_id: Int,
    /// The quests of one objective each that the walker holds, none of it done.
    holds: List(Int),
  )
}

/// The walker of a level 50 Exile aboard the expedition, so the walk's fights are short.
fn boarded(
  started started: login_support.Started,
  time time: driven_time.Time,
  name name: String,
  boarding boarding: Boarding,
) -> Walker {
  let #(game, character) =
    placed_at(
      started:,
      number: 1,
      name:,
      level: 50,
      world_id: boarding.outside_world_id,
      world_zone_id: boarding.outside_world_zone_id,
      position: boarding.position,
    )
  // An Exile (Faction2 167), whose portal this is: the return place goes by faction.
  let assert Ok(_) =
    pog.query("update character set faction_id = 167 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.execute(pog.named_connection(started.settings.pool.pool_name))
  list.each(boarding.holds, fn(quest_id) {
    let assert Ok(_) =
      pog.query(
        "insert into character_quest (character_id, quest_id, state, completed_at, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, $2, 1, null, 0, false, 0, '{0}', 0, '{0}', '{0,0,0,0,0,0}', '{}', '{}')",
      )
      |> pog.parameter(pog.int(character))
      |> pog.parameter(pog.int(quest_id))
      |> pog.execute(pog.named_connection(started.settings.pool.pool_name))
      as "the quest's row was inserted"
  })
  let #(entry, have) = entered(time:, game:, character:)
  let assert [portal] =
    list.filter_map(
      game_wire_support.of_id(entry, unit_create_portal.message_id),
      fn(frame) { unit_create_portal.decode(frame.body) },
    )
    |> list.filter(fn(portal) {
      portal.creature_id == boarding.portal_creature_id
    })
    as "the portal is in sight"
  let #(cast, have) =
    quest_bot.activate(
      game:,
      have:,
      read: fn(game, have) { read_settled(time:, game:, have:) },
      client_cast_id: 1,
      unit_id: portal.unit_id,
    )
  say_yes(game:, confirmed: cast.confirmed, spell4_base: boarding.spell4_base)
  let #(finished, have) = read_settled(time:, game:, have:)
  let shown =
    dialog_in(
      frames: list.append(cast.frames, finished),
      why: "one at the cast's end",
    )
  choose_normal(game:, unit_id: shown.unit_id)
  let #(aboard, have) =
    changed_to(world_id: boarding.world_id, time:, game:, have:)
  let assert Ok(loaded) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: boarding.world_zone_id))
  game_client.send_world(
    game:,
    message_id: terrain_loaded.message_id,
    body: loaded,
  )
  let #(landed, have) = read_settled(time:, game:, have:)
  let walker =
    Walker(
      time:,
      game:,
      have:,
      clock: 3000,
      casts: 1,
      units: dict.new(),
      frames: [],
    )
  saw(walker, list.append(aboard, landed), have)
}

/// The walker clicks the exit of the creature, answers yes and stands, in the world
/// `world_id`, at the WorldLocation2 `return_location_id`.
fn leaves_by_the_exit(
  walker: Walker,
  creature_id creature_id: Int,
  spell4_base spell4_base: Int,
  world_id world_id: Int,
  return_location_id return_location_id: Int,
) -> Nil {
  let Walker(time:, game:, ..) = walker
  let assert [exit] = shown_of(walker, creature_id)
  let walker = walk_to(walker, exit.1.0 +. 1.0, exit.1.1, exit.1.2)
  let #(cast, have) =
    quest_bot.activate(
      game:,
      have: walker.have,
      read: fn(game, have) { read_settled(time:, game:, have:) },
      client_cast_id: walker.casts + 1,
      unit_id: exit.0,
    )
  say_yes(game:, confirmed: cast.confirmed, spell4_base:)
  let #(outside, _) = changed_to(world_id:, time:, game:, have:)
  let own = game_client.unit_create_player_in(frames: outside)
  let back = quest_plan_support.place_of(location_id: return_location_id)
  assert game_wire_support.is_near(
    left: game_client.placed_by_tail(tail: own.tail),
    right: #(start_place.x(back), start_place.y(back), start_place.z(back)),
  )
}

/// Walks beside the unit and asks to talk to it, the client's request of kind 37: the
/// server answers with the dialog's opening.
fn talk_to(walker: Walker, unit: #(Int, #(Float, Float, Float))) -> Walker {
  let #(unit_id, #(x, y, z)) = unit
  let walker = walk_to(walker, x +. 1.0, y, z)
  let assert Ok(body) =
    interaction_request.encode(InteractionRequest(unit_id:, kind: 37))
    as "the 0x07EA encodes"
  game_client.send_world(
    game: walker.game,
    message_id: interaction_request.message_id,
    body:,
  )
  let walker = settle(walker)
  assert list.contains(
    bot_frames.decoded(
      walker.frames,
      unit_dialog_open.message_id,
      unit_dialog_open.decode,
    )
      |> list.map(fn(opened) { opened.unit_id }),
    unit_id,
  )
    as "the talk opens the dialog"
  walker
}

/// The states the walker was told the quest has come to, in order.
fn states_of(walker: Walker, quest_id quest_id: Int) -> List(Int) {
  bot_frames.decoded(walker.frames, quest_state.message_id, quest_state.decode)
  |> list.filter(fn(told) { told.quest_id == quest_id })
  |> list.map(fn(told) { told.state })
}

/// How the event ends, once.
fn event_ended(walker: Walker, event_id event_id: Int) -> Nil {
  let assert [end] =
    bot_frames.decoded(
      walker.frames,
      public_event_end.message_id,
      public_event_end.decode,
    )
    as "the event ends once"
  assert end.event_id == event_id
}

// Whole server: the use's cast, the map's tell and the tracker's message are one client flow that no rule test joins, from the shuttle's click to the exit
pub fn infestation_is_walked_from_its_shuttle_to_its_exit_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  let time = driven_time.new()
  // A world that `tutorial` is on reads the held objectives, as the server does; without
  // them the walker's expedition goal counts as a stand-in when it enters.
  let started =
    game_wire_support.world_on(folder:, tables:, time:, tutorial: True)
  let walker =
    boarded(
      started:,
      time:,
      name: "Zed Qu",
      boarding: Boarding(
        outside_world_id: 51,
        outside_world_zone_id: 984,
        position: #(5826.0, -861.45, -2291.7),
        portal_creature_id: 22_988,
        spell4_base: 16_198,
        world_id: 1232,
        world_zone_id: 1157,
        holds: [10_127],
      ),
    )

  // Step 1 and the three vents, after which the airlock opens.
  let walker = walk_to(walker, -0.2, -500.0, 87.6)
  assert succeeded(walker) == [1005]
  let walker = walk_to(walker, -0.2, -500.0, 60.0)
  let vents = shown_of(walker, 22_493)
  assert list.length(vents) == 3
  assert shown_of(walker, 36_844) == [] as "no breach yet"
  let walker = list.fold(vents, walker, use_unit)
  assert list.contains(succeeded(walker), 228)
  let walker = walk_to(walker, 0.0, -500.0, 95.0)
  let airlock = door_at(walker, 22_494, 0.0, 100.8)
  assert list.contains(opened(walker), airlock)

  // The six breaches, after which the hallway's door opens.
  let walker =
    list.fold(
      [
        #(-101.7, -502.2, 171.7),
        #(-141.3, -510.3, 117.8),
        #(-132.4, -503.3, 185.6),
        #(-132.7, -505.4, 90.8),
        #(-123.6, -510.2, 103.3),
        #(-83.0, -509.1, 160.1),
      ],
      walker,
      fn(walker, at) {
        let walker = walk_to(walker, at.0 +. 1.0, at.1, at.2)
        let assert [breach, ..] =
          list.filter(shown_of(walker, 36_844), fn(unit) {
            float.absolute_value(unit.1.0 -. at.0) <. 0.5
            && float.absolute_value(unit.1.2 -. at.2) <. 0.5
          })
          as "the breach stands at its place"
        use_unit(walker, breach)
      },
    )
  assert list.contains(succeeded(walker), 1007)
  let walker = walk_to(walker, -72.4, -512.7, 134.0)
  assert list.contains(opened(walker), door_at(walker, 22_494, -72.4, 139.2))

  // The panel opens the Medical Bay, which the walker then finds.
  let walker = walk_to(walker, -27.0, -521.0, 89.0)
  let assert [panel] = shown_of(walker, 22_662)
  let walker = use_unit(walker, panel)
  assert list.contains(opened(walker), door_at(walker, 22_494, -34.1, 86.6))
  let walker = walk_to(walker, -34.5, -522.7, 69.1)
  assert list.contains(succeeded(walker), 1438)

  // The supplies, after which the parasites and their boss stand.
  let walker = walk_to(walker, -77.0, -525.6, 52.0)
  let assert [supplies] = shown_of(walker, 22_489)
  let walker = use_unit(walker, supplies)
  assert list.contains(succeeded(walker), 230)
  let walker =
    list.fold(
      [
        #(0.0, -500.0, 84.0),
        #(-124.0, -510.2, 114.0),
        #(-67.0, -512.9, 139.0),
        #(1.0, -497.2, 114.0),
        #(-71.0, -512.9, 117.0),
        #(-33.0, -500.0, 60.0),
        #(-0.3, -500.0, 35.1),
      ],
      walker,
      fn(walker, at) {
        walk_to(walker, at.0, at.1, at.2 +. 6.0)
        |> kill_all(22_669)
        |> kill_all(26_833)
      },
    )
  assert list.contains(succeeded(walker), 229)
    && list.contains(succeeded(walker), 1500)
    as "the parasites and their boss are dead"
  event_ended(walker, event_id: 95)

  // The win does the goal of the expedition's quest (QuestObjective 19346), which the
  // walker hands in over the communicator (Quest2 flags 0x20008; Captain Tolben, Creature2
  // 71764, receives it).
  assert states_of(walker, quest_id: 10_127) == [2] as "Achieved at the win"
  game_client.send_world(
    game: walker.game,
    message_id: quest_turn_in.message_id,
    body: quest_turn_in_support.body(
      scene: quest_turn_in_support.Scene(
        ..quest_turn_in_support.scene(quest_id: 10_127),
        // Quest2Reward 8628, one of the items the player picks from.
        reward_id: 8628,
        by_communicator: 1,
      ),
    ),
  )
  let walker = settle(walker)
  assert states_of(walker, quest_id: 10_127) == [2, 3] as "handed in"

  // The exit returns the walker beside the Exiles' shuttle.
  let walker = walk_to(walker, 4.0, -500.0, -12.1)
  leaves_by_the_exit(
    walker,
    creature_id: 22_806,
    spell4_base: 16_098,
    world_id: 51,
    return_location_id: 16_585,
  )
  game_client.close(game: walker.game)
  login_support.stop(started)
}

/// Captain Hugo's way back after the talk at the airlock, as waypoints no more than 45
/// units apart: the nodes of the client's splines 21842 and 21920 with points between
/// those far apart, and the Creature2 of the Skeech that lie in wait there.
const hugos_way_back = [
  #(9861.4, -781.1, -6220.8, []),
  #(9866.1, -782.2, -6189.3, []),
  #(9870.9, -783.4, -6157.8, [69_062]),
  #(9869.8, -783.2, -6126.2, []),
  #(9864.9, -782.9, -6092.8, []),
  #(9885.7, -783.1, -6071.3, [69_063]),
  #(9896.7, -783.6, -6047.6, []),
  #(9888.0, -781.2, -6017.7, []),
  #(9879.3, -778.7, -5987.7, [69_064, 69_065]),
  #(9874.0, -769.4, -5944.7, []),
  #(9868.2, -766.2, -5906.3, []),
  #(9858.9, -765.8, -5880.7, []),
  #(9856.0, -766.0, -5856.7, []),
  #(9848.1, -766.0, -5838.6, []),
]

/// The walker keeps with Hugo to the ship, and kills the Skeech of each ambush. Hugo runs 38.5
/// units in the 5.5 s at each waypoint, so he has come to each ambush when its Skeech are
/// looked for. Every second driven costs the whole server's timers, so no more are given.
fn keeps_with_hugo(walker: Walker) -> Walker {
  list.fold(hugos_way_back, walker, fn(walker, waypoint) {
    let #(x, y, z, ambush) = waypoint
    let walker = walk_to(walker, x, y, z)
    driven_time.advance(time: walker.time, ms: 5500)
    list.fold(ambush, settle(walker), kill_all)
  })
}

/// Whether the walker was sent a run (a 0x638 holding a command of kind 4) of the unit.
fn ran(walker: Walker, unit_id: Int) -> Bool {
  bot_frames.decoded(
    walker.frames,
    unit_movement.message_id,
    unit_movement.decode,
  )
  |> list.any(fn(moved) {
    moved.unit_id == unit_id
    && list.any(moved.commands, fn(command) {
      case command {
        relayed_movement.Path(..) -> True
        _ -> False
      }
    })
  })
}

// Whole server: a talk joins the unit's mark, the character's answer and the map's count, and Hugo's walk the map's clock and his creature's sends, which no lower test joins, from the transport's click to the exit
pub fn a_walk_past_the_marker_still_frees_captain_hugo_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(folder:, tables:, time:, tutorial: False)
  // Celestion's transport, the second of the Exiles' two: a walker whose click is lost is
  // returned to Algoroc's.
  let walker =
    boarded(
      started:,
      time:,
      name: "Zed Qu",
      boarding: Boarding(
        outside_world_id: 51,
        outside_world_zone_id: 1570,
        position: #(1036.2, -948.032, -2476.8),
        portal_creature_id: 69_030,
        spell4_base: 54_008,
        world_id: 3180,
        world_zone_id: 4619,
        holds: [],
      ),
    )

  // The walk to the ambush, which its eight end; the Incubation's outer door opens.
  let walker = walk_to(walker, 9870.3, -766.1, -5920.8)
  assert succeeded(walker) == [4397]
  let walker = walk_to(walker, 9894.7, -783.4, -6032.5)
  assert list.contains(succeeded(walker), 4422)
  let walker =
    walker
    |> kill_all(67_999)
    |> kill_all(68_000)
  assert list.contains(succeeded(walker), 4425)
  assert list.contains(opened(walker), door_at(walker, 65_769, 9696.0, -6097.0))

  // The Incubation: its airlock, the find, the three creatures and Jo.
  let walker = walk_to(walker, 9685.7, -767.6, -6098.1)
  let walker = walk_to(walker, 9400.1, -789.6, -6081.3)
  assert list.contains(succeeded(walker), 4421)
  let walker =
    list.fold(
      [
        #(67_526, #(9455.1, -790.9, -6143.0)),
        #(67_527, #(9401.4, -787.8, -6085.2)),
        #(67_528, #(9468.9, -776.3, -6051.7)),
      ],
      walker,
      fn(walker, row) {
        let #(creature_id, #(x, y, z)) = row
        walk_to(walker, x, y, z +. 6.0) |> kill_all(creature_id)
      },
    )
  let walker = walk_to(walker, 9400.1, -789.6, -6081.3)
  let assert [jo] = shown_of(walker, 67_966)
  let walker = use_unit(walker, jo)
  list.each([4423, 4449, 4450, 4424], fn(goal) {
    assert list.contains(succeeded(walker), goal) as int.to_string(goal)
  })

  // The Biomatics chamber: its airlock, the find, the creature and Syrus's gear.
  let walker = walk_to(walker, 9685.9, -767.6, -6098.4)
  // 4429 is open now, and the cargo crates' goal with it: a crate's click reaches the count
  // the client is told, and the crate leaves sight. 10049, -6011 is where one stands.
  let walker = walk_to(walker, 10_049.0, -757.68, -6011.0)
  let assert [crate, ..] =
    shown_of(walker, 67_965) |> nearest(10_049.0, -6011.0)
    as "the cargo crates stand"
  let walker = use_unit(walker, crate)
  assert list.last(counts_told(walker, 4431))
    == Ok(#(public_event_objective_status.Active, 1))
  assert !dict.has_key(walker.units, crate.0) as "the crate leaves sight"
  let walker = walk_to(walker, 10_121.3, -776.5, -6117.8)
  let walker = walk_to(walker, 10_474.8, -841.8, -6171.1)
  assert list.contains(succeeded(walker), 4420)
  let walker = walk_to(walker, 10_467.0, -842.0, -6148.1)
  let walker = kill_all(walker, 69_088)
  let assert [gear] = shown_of(walker, 67_931)
  let walker = use_unit(walker, gear)
  assert list.contains(succeeded(walker), 4417)
    && list.contains(succeeded(walker), 4432)

  // The Creche: its airlock, the overseer and Hugo's three goals, two of them talks.
  let walker = walk_to(walker, 10_117.3, -774.7, -6117.8)
  // Past the markers of the two goals on the way to Hugo: the walker crosses a room of the
  // Creche far from both and stands, and only then does its client name the room, as it does
  // after the move that took it there.
  let walker = walk_to(walker, 9752.8, -817.2, -6443.3)
  game_client.report_zone(game: walker.game, old: 4619, new: 4633)
  let walker = settle(walker)
  assert list.contains(succeeded(walker), 4430)
    && list.contains(succeeded(walker), 4443)
  let walker = walk_to(walker, 9618.2, -815.5, -6481.9) |> kill_all(67_522)
  let walker = walk_to(walker, 9597.2, -817.0, -6525.6)
  let assert [hugo] = shown_of(walker, 67_961)
  let walker = use_unit(walker, hugo)
  assert list.contains(succeeded(walker), 4445)
  // Hugo leaves his cell, runs to the door of his room, pauses, 13 s in all, and runs to the
  // airlock, some 67 s.
  driven_time.advance(time: walker.time, ms: 15_000)
  let walker = settle(walker)
  assert list.contains(succeeded(walker), 4655)
  assert shown_of(walker, 67_961) == [] as "the found Hugo has left his cell"
  let walker = walk_to(walker, 9830.7, -780.8, -6316.0)
  assert list.contains(succeeded(walker), 4446)
  let walker = walk_to(walker, 9853.2, -779.3, -6263.2)
  driven_time.advance(time: walker.time, ms: 70_000)
  let walker = settle(walker)
  let assert [#(hugo_id, _)] = shown_of(walker, 68_886)
  assert ran(walker, hugo_id)
  let walker = talk_to(walker, #(hugo_id, #(9853.2, -779.35, -6263.22)))
  assert list.contains(succeeded(walker), 4641)

  // The way back: another Hugo runs it, and the goal is done when he reaches the ship.
  assert !list.contains(succeeded(walker), 4447)
  assert shown_of(walker, 68_886) == [] as "one Hugo stands at the airlock"
  let assert [#(hugo_id, _)] = shown_of(walker, 68_860)
  let walker = keeps_with_hugo(walker)
  assert ran(walker, hugo_id)
  assert list.contains(succeeded(walker), 4447)
  assert shown_of(walker, 68_860) == [] as "one Hugo stands at the ship"
  let assert [#(hugo_id, _)] = shown_of(walker, 68_854)
  let walker = talk_to(walker, #(hugo_id, #(9848.11, -765.96, -5838.61)))
  assert list.contains(succeeded(walker), 4642)
  event_ended(walker, event_id: 680)

  // The transport back returns the walker beside Celestion's.
  leaves_by_the_exit(
    walker,
    creature_id: 69_013,
    spell4_base: 54_011,
    world_id: 51,
    return_location_id: 49_363,
  )
  game_client.close(game: walker.game)
  login_support.stop(started)
}
