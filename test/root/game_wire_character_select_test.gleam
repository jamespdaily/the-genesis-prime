//// The game server's listener of the real tree, on a migrated database of the
//// test's own, played by the scripted client (`game_client`): the hello, 0x058F
//// with a session key the hand-off holds, 0x07E0 and the list the store's rows
//// make. Expected values come from these places.
//// - The messages as the fact file records them (opcode.0x3, opcode.0x58f,
////   opcode.0x7e0, opcode.0x117, opcode.0x36a) and the rows the tests insert.
//// - The reasons of 0x036A: 19 "This account has been disconnected"
////   (0x1400168a0).
//// - The create path: 0x025C carries 0x025B (opcode.0x25c), the result is
////   0x00DC (opcode.0xdc, lua.Character.OnCreateCharacterFailed), and the
////   the account's slots 2 without an entitlement
////   (lua.CharacterSelection.OnLoadFromCharacter); the place a create saves is
////   the WorldLocation2 row of its start (`character_tables`).
//// - World entry: the client's 0x07DD is answered with 0xAD, 0x262, 0x19B,
////   0x25E, 0x6BC, 0x636, 0xF1 and 0x61 (opcode.0xad and the others), the refusal of
////   a play of a character the account does not have with 0x0162, 0x097F, 0x0968, 0x0966, 0x0036 and 0x0117
////   (opcode.0x162.after_create, opcode.0x36), and the end of the player's map
////   with 0x036A reason 8 (0x1400168a0).
//// - The delete path: 0x0352 is answered with 0x00E6 (opcode.0x352,
////   opcode.0xe6, lua.CharacterSelection.OnCharacterDeleteResult), and the
////   rename path: 0x0786 is answered with 0x014B for a character the entry's
////   rename bit marks (opcode.0x786, opcode.0x14b,
////   lua.CharacterSelection.OnCharacterRenameResult).
//// - The camp: 0xBF 1 is answered with 0x92, 0xC0 with 0x594 once the place is
////   saved and the player is out of its map, and the client's 0x07E0 on the
////   same connection with the list as at login (opcode.0xbf, opcode.0xc0,
////   opcode.0x92, opcode.0x594, opcode.0x594.character_select).
//// - The place a player leaves is saved and stands at the next login: on a move, a drop, the
////   stop and a crash (`character_tables`, the WorldLocation2 row).
//// Every wait is for bytes the server writes, with a deadline a passing test
//// never reaches.
//// The tree, the logins and the players come from `game_wire_support`.

import bots/bot_frames
import bots/fight_bot
import bots/game_client
import bots/login_client
import bots/socket_read
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/camp_countdown
import genesis_prime/data/message/character_list
import genesis_prime/data/message/create_result
import genesis_prime/data/message/disconnect_notice.{DisconnectNotice}
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/experience_gained
import genesis_prime/data/message/float32
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/public_event_end
import genesis_prime/data/message/public_event_join
import genesis_prime/data/message/public_event_objective
import genesis_prime/data/message/public_event_objective_status
import genesis_prime/data/message/public_event_unit_mark
import genesis_prime/data/message/public_event_unit_mark_kind
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/unit_create_player
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/message/unit_public_events
import genesis_prime/data/table/id
import genesis_prime/data/world/event_medal
import genesis_prime/data/world/public_event
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/game_settings.{GameSettings}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type AccountId, AccountId}
import genesis_prime/root/server
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/unit/unit_fields
import gleam/dynamic/decode
import gleam/erlang/atom
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import pog
import root/ask_support
import shared/creature/spawn_support
import support/character_support
import support/connection_rule_support as support
import support/driven_time
import support/event_record_support as event_records
import support/event_wait
import support/fixture_tables
import support/game_wire_support.{
  account_number, beast_place, bot_countdown_ms, burst_length, crash_map,
  create_request, created_result, health_in, hold_session_key, in_select,
  listed_entries, new_player_at_level, press_until_dead_reading, read_settled,
  send_move, send_play, session_key, start, without_paralytic_surges_recharge,
  world_with_events_in,
}
import support/login_support
import support/mailbox_support
import support/planted_table
import tools/open_wait
import tools/owned_test
import unit/cast/cast_support

/// Puts the session key in the tree's hand-off, held for the account.
fn put_session_key(started: login_support.Started, account: AccountId) -> Nil {
  hold_session_key(
    started:,
    account:,
    login_name: "jim",
    game_account_id: support.jim().game_account_id,
    key: support.guid_of(1),
  )
}

// Whole server: the hello and the character list of a client with a held session key come only from a real listener's connection
pub fn a_client_with_a_held_session_key_gets_the_hello_and_then_the_list_of_its_characters_test() -> Nil {
  use <- owned_test.run(60_000)
  // The list's path is the character's own: an entry built with path 0 fails the last assert.
  let time = driven_time.new()
  let #(started, port, account) = start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let id =
    character_support.insert(
      pool:,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  put_session_key(started, account)
  let game =
    game_client.connect(
      port:,
      account_id: account_number(account),
      session_key: session_key(),
      account_name: "jim",
      limit: socket_read.Open,
    )
  game_client.send(game:, message_id: 0x07E0, body: <<>>)
  let assert [_tier, _entitlements, _currencies, _level, listed] =
    game_client.read(game:, count: 5)
  assert listed.message_id == 0x0117
    as "opcode.0x97f, opcode.0x968, opcode.0x966, opcode.0x36 and opcode.0x117 follow 0x058F and 0x07E0"
  let assert Ok(list) = character_list.decode(listed.body)
  assert list.realm_id == 1 && list.max_characters == 12
    as "the realm's id and the character limit of the tree's game settings"
  let assert [entry] = list.characters
    as "the account's one character, from the store"
  assert entry.character_id == id && entry.name == "Zed Qu"
  assert entry.class_id == 4 && entry.path == 2 && entry.faction_id == 166
    as "the row's values, as character_support inserted them"
  game_client.close(game:)
  login_support.stop(started)
}

// Whole server: the stop's 0x036a reason 8 is written by the supervisor's exit to an open connection under a listener
pub fn an_open_game_connection_gets_0x036a_reason_8_when_the_server_stops_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, ports, account_id) = login_support.start_with_jim(time:)
  let game =
    in_select(started:, port: ports.game_port, account: AccountId(account_id))
  let stopping = ask_support.begin_stop_tree(started.tree)
  let assert [notice] = game_client.read(game:, count: 1)
  game_client.nothing_more(game:)
  assert notice.message_id == 0x036A as "opcode.0x36a"
  assert disconnect_notice.decode(notice.body)
    == Ok(DisconnectNotice(reason: LostUserServer))
    as "0x1400168a0: 8 is the server's own end, which the open connection is told when the stop reaches it"
  open_wait.named("the connection to close after the server's stop", fn() {
    game_client.await_closed(game:)
  })
  let _reason =
    ask_support.ended(
      watched: stopping,
      what: "the server's tree to end after its stop",
    )
  Nil
}

// Whole server: the stop closes every listener before any connection drains, which only a started server shows
/// The stop closes the STS, auth and game listeners to new sockets before it
/// stops any connection (`genesis_prime/platform/socket/closer`). The game
/// connection is held, so it takes no exit until the test lets it. The held
/// connection's own listener stops it only after that listener's socket is
/// closed and after the closer has ended, so the exit reaching it means the
/// stop has begun draining. Each port is then waited on until it refuses: the
/// operating system can take a moment past the owner's exit to close a socket
/// it had just accepted on, and the connection is still held, so every refusal
/// is seen before any connection drained.
pub fn the_stop_closes_every_listener_before_any_connection_drains_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let account = AccountId(login_support.insert_jim(started))
  let ports = login_support.ports(started)
  let _game = in_select(started:, port: ports.game_port, account:)
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "the game listener holds the one connection"
  let stopping =
    ask_support.while_suspended(process: connection, body: fn() {
      let stopping = ask_support.begin_stop_tree(started.tree)
      event_wait.until("the stop's exit reaches the held game connection", fn() {
        mailbox_support.tagged(connection, atom.create("EXIT")) > 0
      })
      event_wait.until(
        "the STS listener takes no socket once the stop is draining connections",
        fn() { login_client.refused(ports.sts_port) },
      )
      event_wait.until("the auth listener takes no socket either", fn() {
        login_client.refused(ports.auth_port)
      })
      event_wait.until("the game listener takes no socket either", fn() {
        login_client.refused(ports.game_port)
      })
      stopping
    })
  let _reason =
    ask_support.ended(
      watched: stopping,
      what: "the server's tree to end once the held connection takes its exit",
    )
  Nil
}

fn names_of(pool: pog.Connection) -> List(String) {
  let assert Ok(returned) =
    pog.query("select name from character order by character_id")
    |> pog.returning(decode.at([0], decode.string))
    |> pog.execute(pool)
    as "the names read"
  returned.rows
}

// Whole server: a created character is stored, answered with create OK, listed and played into the world over one connection, the store and the map
pub fn a_created_character_is_stored_at_its_start_place_answered_with_create_ok_listed_and_played_into_the_world_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, port, account) = start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let game = in_select(started:, port:, account:)
  game_client.send_create(game:, body: create_request("Ab Cd"))
  let created = created_result(game)
  assert created.result == create_result.CreateOk
    as "opcode.0xdc: a valid request is created"
  assert names_of(pool) == ["Ab Cd"] as "the character is stored"
  let assert [entry] = listed_entries(game)
    as "the list holds the new character"
  assert entry.character_id == created.character_id
    && entry.name == "Ab Cd"
    && entry.level == 1
    && entry.race_id == 1
    && entry.gender == 1
    && entry.class_id == 1
    && entry.faction_id == 167
    && entry.path == 1
    as "CharacterCreation row 466 and the request: class 1, race 1, sex 1, faction 167, path 1, level 1"
  assert entry.bone_values == character_support.bones(46)
    as "the bones come back as sent"
  assert entry.world_id == 3460
    && entry.world_zone_id == 6009
    && entry.position_x == 0x41E9075F
    && entry.position_y == 0xC45577C8
    && entry.position_z == 0xC40C0C08
    as "row 466 is a PreTutorial start, WorldLocation2 row 51596: World 3460, zone 6009, and its position as 32-bit floats; the database kept them"
  send_play(game:, character_id: created.character_id)
  let burst = game_client.read_entry(game:)
  assert cast_support.ids(frames: burst) == game_client.world_entry_ids
    as "the player enters the world: the messages in the client's order (opcode.0xad, opcode.0x262, opcode.0x19b, opcode.0x6bc, opcode.0x636, opcode.0xf1, opcode.0x61)"
  let assert [Frame(body: world, ..), Frame(body: unit, ..), ..] = burst
  let assert Ok(entered) = enter_world.decode(world)
  assert entered.world_id == 3460
    && entered.position_x == entry.position_x
    && entered.position_z == entry.position_z
    as "0xAD carries the place the database saved"
  assert entered.position_x == 0x41E9075F
    && entered.position_y == 0xC45577C8
    && entered.position_z == 0xC40C0C08
    as "0xAD carries the position of WorldLocation2 row 51596 as 32-bit floats"
  assert game_client.unit_create_player_in(frames: burst).tail.movement_commands
    == [
      start_movement.Position(UnitPositionCommand(
        x: 0x41E9075F,
        y: 0xC45577C8,
        z: 0xC40C0C08,
        blends: 0,
      )),
      start_movement.Rotation(MovementRotation(
        yaw: 0xC03017E2,
        pitch: 0x80000000,
        roll: 0,
        blends: 0,
      )),
    ]
    as "0x262 places the player at row 51596 facing the yaw the client's QuaternionToEulerAngles (0x1401b2fe0) gives the row's facing, 0xc03017e2, pitch -0.0 (0x80000000) and roll 0"
  let assert Ok(player) = unit_create_player.decode(unit)
  assert player.character_id == created.character_id
    && player.name == "Ab Cd"
    && player.realm_id == 1
    && player.unit_id == 1
    as "0x262 is the character, in the realm of the settings, as the first unit of its map"
  assert list.contains(
    player.tail.stats,
    unit_fields.integer_stat(stat_id: 15, value: 1),
  )
    as "unit.weapon_sheathed: the entering player is created sheathed, stat 15 in the integer form"
  game_client.close(game:)
  login_support.stop(started)
}

// Whole server: a map's crash ends the connections of its players and the server goes on, which needs the map, the connections and the supervisor together
pub fn map_crash_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  // The player's map crashes: the connection stays open and the client is sent the world-entry
  // burst again (the in-world 0xAD, which the client takes as a new load: its handler
  // 0x1403b6de0 removes the units, loads the world and shows the loading screen), at the place
  // the unit last reported, in the map Maps started again. The player first moves off the place
  // it entered at, so the place of the burst tells the unit's last report from the entry place.
  let time = driven_time.new()
  let #(started, port, account) = start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let character =
    character_support.insert_at_level(
      pool:,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
      level: 1,
    )
  let game = in_select(started:, port:, account:)
  send_play(game:, character_id: character)
  let first = game_client.read_entry(game:)
  assert list.length(first) == burst_length() as "the player entered the world"
  let moved_to = #(100.5, -20.25, 300.125)
  send_move(game:, position: moved_to, rotation: #(1.5, -0.25, 0.5))
  game_client.send_ping(game:, number: 1)
  assert game_client.read_pong(game:) == 1
    as "the connection answers after it took the move, which came first on its one socket"
  // The player's map is the run the real Maps holds for the character's world.
  crash_map(started:, map: MapId(world_id: 1387, instance: 0))
  let again = game_client.read_entry(game:)
  assert list.map(again, fn(frame) { frame.message_id })
    == game_wire_support.with_challenges(ids: game_client.holocrypt_entry_ids())
    as "the client is sent the burst of a join inside the world again: the entry's messages but those that its game object keeps, as a move to a place gives, with the challenge list of the zone (0xC7)"
  let assert [Frame(body: world, ..), ..] = first
  let assert [Frame(body: world_again, ..), ..] = again
  let assert Ok(entered) = enter_world.decode(world)
  let assert Ok(entered_again) = enter_world.decode(world_again)
  assert entered_again.position_x == float32.to_bits(moved_to.0)
    && entered_again.position_y == float32.to_bits(moved_to.1)
    && entered_again.position_z == float32.to_bits(moved_to.2)
    as "0xAD names the place the unit last reported before the crash"
  assert entered_again.position_x != entered.position_x
    as "and not the place the character entered at"
  assert list.contains(
    game_client.unit_create_player_in(frames: again).tail.movement_commands,
    start_movement.Position(UnitPositionCommand(
      x: float32.to_bits(moved_to.0),
      y: float32.to_bits(moved_to.1),
      z: float32.to_bits(moved_to.2),
      blends: 0,
    )),
  )
    as "0x262 stands the player where the unit last reported"
  game_client.nothing_more(game:)
  game_client.close(game:)
  login_support.stop(started)
}

/// A Virtual Battle Beast standing at `place` with the creature and the faction of a Squirg
/// zombie of Whitevale (Creature2 24039, faction 874), which TargetGroup 6490 holds through
/// its group 6481.
fn squirg_at(number number: Int, z z: Float) -> creature_spawn.Spawn {
  creature_spawn.Spawn(
    ..spawn_support.beast_without_deflect_at(
      number:,
      place: beast_place(x: 1.5, z:),
    ),
    creature_id: id.Creature2Id(24_039),
    faction_id: 874,
  )
}

/// The ids of the public event messages among the frames, in order (0x0D6, 0x112, 0x113,
/// 0x132).
fn public_event_ids(frames: List(Frame)) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      0x00D6 | 0x0112 | 0x0113 | 0x0132 -> Ok(frame.message_id)
      _ -> Error(Nil)
    }
  })
}

/// The id, the status and the count of each objective of each join of the event among the
/// frames.
fn joined_objectives(
  frames: List(Frame),
  event event: Int,
) -> List(#(Int, public_event_objective_status.PublicEventObjectiveStatus, Int)) {
  bot_frames.decoded(frames, 0x0112, public_event_join.decode)
  |> list.flat_map(fn(join) {
    assert join.event_id == event
    list.map(join.objectives, fn(update) {
      #(update.objective_id, update.status, update.count)
    })
  })
}

/// The status, the count and the ratio of each update of the kill objective (1665) among
/// the frames: the timed objective (1666) may end while the player fights.
fn kill_updates(
  frames: List(Frame),
) -> List(#(public_event_objective_status.PublicEventObjectiveStatus, Int, Int)) {
  bot_frames.decoded(frames, 0x0132, public_event_objective.decode)
  |> list.filter_map(fn(message) {
    case message.objective.objective_id {
      1665 ->
        Ok(#(
          message.objective.status,
          message.objective.count,
          message.objective.ratio,
        ))
      _ -> Error(Nil)
    }
  })
}

/// Sends the client's terrain loaded (0xF2) in the test character's zone and reads what the
/// server writes until it is quiet.
fn terrain_is_loaded(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
) -> #(List(Frame), BitArray) {
  let assert Ok(body) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: 1100))
  game_client.send_world(game:, message_id: terrain_loaded.message_id, body:)
  read_settled(time:, game:, have:)
}

/// The unit the player presses Paralytic Surge on until it dies: the frames of the fight and
/// of what follows it until the server is quiet.
fn killed(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  unit unit: Int,
  cast_id cast_id: Int,
) -> #(List(Frame), BitArray) {
  let #(have, _healths, fight) =
    press_until_dead_reading(
      time:,
      game:,
      have:,
      bag_index: 2,
      cast_ms: fight_bot.paralytic_surge_cast_ms,
      lingers_ms: fight_bot.paralytic_surge_lingers_ms,
      beast: unit,
      cast_id:,
    )
  let #(after, have) = read_settled(time:, game:, have:)
  #(list.append(fight, after), have)
}

// Whole server: new messages on the wire, and a flow across a creature's process, the map and the player's unit that a crash of the map starts again
pub fn a_player_ends_an_event_by_kills_and_is_told_it_anew_after_a_map_crash_test() -> Nil {
  use <- owned_test.run(60_000)
  // The rows of PublicEvent 401 and its objectives 1665 and 1666, with two kills in place of
  // 25, in the test character's world with the anchor (WorldLocation2 18766) at its place.
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
    #("PublicEvent", 401, [#("worldId", planted_table.Integer(1387))]),
    #("PublicEventObjective", 1665, [#("count", planted_table.Integer(2))]),
    #("WorldLocation2", 18_766, [
      #("position0", planted_table.Float(1.5)),
      #("position2", planted_table.Float(3.5)),
    ]),
  ])
  let time = driven_time.new()
  let started =
    world_with_events_in(
      world_id: 1387,
      spawns: [squirg_at(number: 1, z: 0.5), squirg_at(number: 2, z: -40.0)],
      events: [event_records.zombie_invasion_at_origin()],
      respawn_ms: 600_000,
      tables:,
      time:,
    )
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  send_play(game:, character_id: character)
  let #(entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  let #(shown, have) = read_settled(time:, game:, have:)
  let seen = list.append(entry, shown)
  assert public_event_ids(seen) == []
    as "nothing of the event before the client's terrain is loaded"
  let squirg = fn(z: Float) {
    let assert Ok(created) =
      list.find(game_client.creatures_created_in(frames: seen), fn(created) {
        game_client.placed_by_tail(tail: created.tail).2 == z
      })
      as "the player is sent the Squirg"
    created.unit_id
  }
  let #(near, far) = #(squirg(0.5), squirg(-40.0))

  let #(joined, have) = terrain_is_loaded(time:, game:, have:)
  assert public_event_ids(joined) == [0x0113, 0x0112]
  assert joined_objectives(joined, event: 401)
    == [
      #(1665, public_event_objective_status.Active, 0),
      #(1666, public_event_objective_status.Active, 0),
    ]

  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(1.5, 3.5), target: #(1.5, 0.5)),
    clock: 100,
  )
  let #(first, have) = killed(time:, game:, have:, unit: near, cast_id: 1)
  assert kill_updates(first)
    == [#(public_event_objective_status.Active, 1, 0x3F000000)]
  assert bot_frames.decoded(first, 0x00D6, public_event_end.decode) == []

  send_move(game:, position: #(1.5, 2.5, -37.0), rotation: #(0.0, 0.0, 0.0))
  let #(_, have) = read_settled(time:, game:, have:)
  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(1.5, -37.0), target: #(1.5, -40.0)),
    clock: 20_000,
  )
  let #(second, have) = killed(time:, game:, have:, unit: far, cast_id: 101)
  assert kill_updates(second)
    == [#(public_event_objective_status.Succeeded, 2, 0x3F800000)]
  assert list.filter(public_event_ids(second), fn(id) { id == 0x00D6 })
    == [0x00D6]
  assert list.last(public_event_ids(second)) == Ok(0x00D6)
    as "the end follows the winning objective's update"

  // The map crashes. Its rest is lost with it, so the player joins a run of its own start.
  crash_map(started:, map: MapId(world_id: 1387, instance: 0))
  let #(_, have) = game_client.read_entry_kept(game:, have:)
  let #(anew, _have) = terrain_is_loaded(time:, game:, have:)
  assert public_event_ids(anew) == [0x0113, 0x0112]
  assert joined_objectives(anew, event: 401)
    == [
      #(1665, public_event_objective_status.Active, 0),
      #(1666, public_event_objective_status.Active, 0),
    ]
  game_client.close(game:)
  login_support.stop(started)
}

// Whole server: a new order across a creature's process, the map, each player's unit and its
// character, which the store saves: the end names who is paid, and the one who left is not
pub fn a_won_event_pays_each_player_once_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
    #("PublicEvent", 262, [#("worldId", planted_table.Integer(1387))]),
  ])
  let cave =
    public_event.Record(
      ..event_records.record(
        event_id: 262,
        start: public_event.Area(event_records.here()),
        goals: [event_records.goal(1020, step: 1)],
        units: [marauder(1, 0.5), marauder(2, -40.0)],
      ),
      reward: event_medal.Speed,
    )
  let time = driven_time.new()
  let started =
    world_with_events_in(
      world_id: 1387,
      spawns: [],
      events: [cave],
      respawn_ms: 60_000,
      tables:,
      time:,
    )
  let entered = fn(number: Int, name: String) {
    let #(game, character) =
      new_player_at_level(
        started:,
        number:,
        character_name: name,
        class_id: 4,
        level: 8,
      )
    send_play(game:, character_id: character)
    let #(_, have) = game_client.read_entry_kept(game:, have: <<>>)
    let #(_, have) = read_settled(time:, game:, have:)
    let #(joined, have) = terrain_is_loaded(time:, game:, have:)
    assert public_event_ids(joined) == [0x0113, 0x0112]
    #(game, have, character, joined)
  }
  let #(stays, stays_have, stays_id, joined) = entered(1, "Zed Qu")
  let #(leaves, leaves_have, leaves_id, _) = entered(2, "Amy Qu")
  let creature = fn(z: Float) {
    let assert Ok(created) =
      list.find(game_client.creatures_created_in(frames: joined), fn(created) {
        game_client.placed_by_tail(tail: created.tail).2 == z
      })
      as "the player is sent the event's marauder"
    created.unit_id
  }
  let #(near, far) = #(creature(0.5), creature(-40.0))

  // The second player walks out of the circle of 100 units before the end.
  send_move(game: leaves, position: #(300.0, 2.5, 3.5), rotation: #(
    0.0,
    0.0,
    0.0,
  ))
  let #(left, leaves_have) =
    read_settled(time:, game: leaves, have: leaves_have)
  assert public_event_ids(left) == [0x0113]

  game_client.face(
    game: stays,
    yaw: game_client.yaw_toward(from: #(1.5, 3.5), target: #(1.5, 0.5)),
    clock: 100,
  )
  let #(first, stays_have) =
    killed(time:, game: stays, have: stays_have, unit: near, cast_id: 1)
  send_move(game: stays, position: #(1.5, 2.5, -37.0), rotation: #(
    0.0,
    0.0,
    0.0,
  ))
  let #(_, stays_have) = read_settled(time:, game: stays, have: stays_have)
  game_client.face(
    game: stays,
    yaw: game_client.yaw_toward(from: #(1.5, -37.0), target: #(1.5, -40.0)),
    clock: 20_000,
  )
  let #(second, _) =
    killed(time:, game: stays, have: stays_have, unit: far, cast_id: 101)

  let assert [end] =
    bot_frames.decoded(
      list.append(first, second),
      0x00D6,
      public_event_end.decode,
    )
    as "the player that stayed is told of one end"
  // One participant, who made both kills (10 points each), and a gold for speed.
  assert list.map(end.participants, fn(one) {
      #(one.character_id, one.stats.values)
    })
    == [#(stays_id, [20])]
  assert #(end.reward_tier, end.reward_type) == #(3, 2)
  // Level 8's gold: XpPerLevel 245 times 2, and 8 to the power of GameFormula 530 times 25.
  let event_gains = fn(frames) {
    bot_frames.decoded(frames, 0x01AC, experience_gained.decode)
    |> list.filter_map(fn(gain) {
      case gain.source_kind {
        17 -> Ok(gain.experience)
        _ -> Error(Nil)
      }
    })
  }
  assert event_gains(list.append(first, second)) == [490]

  let #(after, _) = read_settled(time:, game: leaves, have: leaves_have)
  assert public_event_ids(after) == []
  assert event_gains(after) == []
  let pool = pog.named_connection(started.settings.pool.pool_name)
  assert credits_saved(pool, stays_id) == [1383]
  assert credits_saved(pool, leaves_id) == []
  game_client.close(game: stays)
  game_client.close(game: leaves)
  login_support.stop(started)
}

/// The credits the store holds of the character, none when it holds no row.
fn credits_saved(pool: pog.Connection, character_id: Int) -> List(Int) {
  let assert Ok(pog.Returned(rows:, ..)) =
    pog.query(
      "select amount from character_currency where character_id = $1 and currency_type_id = 1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use amount <- decode.field(0, decode.int)
      decode.success(amount)
    })
    |> pog.execute(pool)
    as "the credits are read"
  rows
}

// ---- delete and rename ----

// Whole server: a player who moves and drops is saved by the store and stands where it left at the next login
pub fn a_player_who_moves_and_drops_is_saved_and_stands_where_it_left_at_the_next_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, port, account) = start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let character =
    character_support.insert(
      pool:,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  let game = in_select(started:, port:, account:)
  send_play(game:, character_id: character)
  let first = game_client.read_entry(game:)
  let entered_health = Some(health_in(frames: first))
  assert game_client.unit_create_player_in(frames: first).tail.movement_commands
    == [
      start_movement.Position(UnitPositionCommand(
        x: float32.to_bits(1.5),
        y: float32.to_bits(2.5),
        z: float32.to_bits(3.5),
        blends: 0,
      )),
      start_movement.Rotation(MovementRotation(
        yaw: 0,
        pitch: 0,
        roll: 0,
        blends: 0,
      )),
    ]
    as "a character never saved starts where the test inserted it, facing 0, 0, 0"
  send_move(game:, position: #(100.5, -20.25, 300.125), rotation: #(
    1.5,
    -0.25,
    0.5,
  ))
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  assert character_support.place_row(pool:, character_id: character)
    == character_support.PlaceRow(
      world_id: 1387,
      world_zone_id: 1100,
      position: #(100.5, -20.25, 300.125),
      rotation: #(1.5, -0.25, 0.5),
      session_epoch: 1,
      save_sequence: 1,
      health: entered_health,
    )
    as "the drop saved the place the client last sent, at the epoch its login raised and as its first save, with the health the client was created with (stat 0 of its 0x262)"
  let game = in_select(started:, port:, account:)
  send_play(game:, character_id: character)
  let second = game_client.read_entry(game:)
  let assert [Frame(body: world, ..), ..] = second
  let assert Ok(entered) = enter_world.decode(world)
  assert entered.position_x == float32.to_bits(100.5)
    && entered.position_y == float32.to_bits(-20.25)
    && entered.position_z == float32.to_bits(300.125)
    as "0xAD loads the world where the player left"
  assert game_client.unit_create_player_in(frames: second).tail.movement_commands
    == [
      start_movement.Position(UnitPositionCommand(
        x: float32.to_bits(100.5),
        y: float32.to_bits(-20.25),
        z: float32.to_bits(300.125),
        blends: 0,
      )),
      start_movement.Rotation(MovementRotation(
        yaw: float32.to_bits(1.5),
        pitch: float32.to_bits(-0.25),
        roll: float32.to_bits(0.5),
        blends: 0,
      )),
    ]
    as "0x262 places the player there at once, facing the way it faced"
  assert Some(health_in(frames: second)) == entered_health
    as "and with the health the drop saved, the one the first login was created with"
  game_client.close(game:)
  login_support.stop(started)
}

// Whole server: a server stop with a player in the world saves the place it last stood at before the tree ends, the supervisor's exit meeting the connection's wait
pub fn a_stop_with_a_player_in_the_world_saves_the_place_it_last_stood_at_before_the_tree_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let account = AccountId(login_support.insert_jim(started))
  let port = login_support.ports(started).game_port
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let character =
    character_support.insert(
      pool:,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  let game = in_select(started:, port:, account:)
  send_play(game:, character_id: character)
  let burst = game_client.read_entry(game:)
  let entered_health = Some(health_in(frames: burst))
  send_move(game:, position: #(100.5, -20.25, 300.125), rotation: #(
    1.5,
    -0.25,
    0.5,
  ))
  game_client.send_ping(game:, number: 1)
  assert game_client.read_pong(game:) == 1
    as "the connection answers after it took the move, which came first on its one socket"
  login_support.stop(started)
  let assert [notice] = game_client.read(game:, count: 1)
  assert disconnect_notice.decode(notice.body)
    == Ok(DisconnectNotice(reason: LostUserServer))
    as "0x1400168a0: 8 is the server's own end, which the player in the world is told once its place is saved"
  let assert Ok(after) =
    pog.start(
      pog.Config(
        ..started.settings.pool,
        pool_name: process.new_name("after_the_stop"),
      ),
    )
    as "a pool of its own reads the database the stopped tree had"
  process.unlink(after.pid)
  assert character_support.place_row(pool: after.data, character_id: character)
    == character_support.PlaceRow(
      world_id: 1387,
      world_zone_id: 1100,
      position: #(100.5, -20.25, 300.125),
      rotation: #(1.5, -0.25, 0.5),
      session_epoch: 1,
      save_sequence: 1,
      health: entered_health,
    )
    as "the stop saved the place the client last sent, as the login's first save, before the tree ended, with the health the client was created with"
  process.kill(after.pid)
  game_client.close(game:)
}

// Whole server: a connection that crashes saves nothing and Ranch does not restart it, so the place saved before stands in the store
pub fn a_connection_that_crashes_saves_nothing_is_not_restarted_and_the_place_saved_before_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, port, account) = start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let character =
    character_support.insert(
      pool:,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  let game = in_select(started:, port:, account:)
  send_play(game:, character_id: character)
  let _burst = game_client.read_entry(game:)
  send_move(game:, position: #(100.5, -20.25, 300.125), rotation: #(
    1.5,
    -0.25,
    0.5,
  ))
  // A read of the connection's state after the move, so the move is taken
  // before the connection is killed: the ping's answer comes after it.
  game_client.send_ping(game:, number: 1)
  assert game_client.read_pong(game:) == 1
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "the game listener holds the one connection"
  process.kill(connection)
  login_support.await_no_game_connection(started)
  open_wait.named("the connection to close after its process was killed", fn() {
    game_client.await_closed(game:)
  })
  assert character_support.place_row(pool:, character_id: character)
    == character_support.PlaceRow(
      world_id: 1387,
      world_zone_id: 1100,
      position: #(1.5, 2.5, 3.5),
      rotation: #(0.0, 0.0, 0.0),
      session_epoch: 1,
      save_sequence: 0,
      health: None,
    )
    as "a crash runs no save: the row holds the place it had, and no save was made at this login's epoch (the 60 s save would have been the last)"
  assert ask_support.connections_of(started.settings.game.listener) == []
    as "Ranch starts connections as temporary children, so nothing restarts it"
  login_support.stop(started)
}

// Whole server: a player camps, returns to character select and plays the same character again at the place it camped at, over one connection and the store
pub fn a_player_camps_returns_to_character_select_and_plays_the_same_character_again_at_the_place_it_camped_at_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) {
      let game = settings.game
      server.Settings(
        ..settings,
        game: server.Served(..game, settings: fn() {
          connection_state.Settings(
            ..game.settings(),
            game: GameSettings(
              ..game.settings().game,
              camp_countdown_ms: bot_countdown_ms,
            ),
          )
        }),
      )
    })
  let account = AccountId(login_support.insert_jim(started))
  let port = login_support.ports(started).game_port
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let character =
    character_support.insert_at_level(
      pool:,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
      level: 1,
    )
  let game = in_select(started:, port:, account:)
  send_play(game:, character_id: character)
  let first_burst = game_client.read_entry(game:)
  let first = game_client.unit_create_player_in(frames: first_burst)
  assert first.unit_id == 1 as "the first unit of its map"
  // The player walks to a place of its own, then camps there.
  game_client.send_world(
    game:,
    message_id: 0x0637,
    body: game_client.moves_body(client_clock: 0x1234, commands: [
      game_client.position_command(x: 100.5, y: 50.25, z: -200.75),
    ]),
  )
  game_client.send_world(game:, message_id: 0x00BF, body: <<1>>)
  let assert [Frame(message_id: 0x0092, body: countdown)] =
    game_client.read(game:, count: 1)
    as "opcode.0xbf: the server answers a start with the camp's countdown, 0x92"
  let assert Ok(counting) = camp_countdown.decode(countdown)
  assert counting.countdown_ms == bot_countdown_ms && counting.cancel == 0
    as "the settings' countdown, with the cancel bit clear"
  game_client.send_world(game:, message_id: 0x00C0, body: <<>>)
  let assert [Frame(message_id: 0x0594, body: leaving)] =
    game_client.read(game:, count: 1)
    as "opcode.0xc0: the server saves, takes the player out of its map and answers 0x594"
  assert leaving == <<1>>
    as "vector.opcode.0x594.body: the bit set and reason 0 return the client to character select"
  // The client's new character select sends 0x7E0 and is answered as at login.
  game_client.send(game:, message_id: 0x07E0, body: <<>>)
  let assert [_tier, _entitlements, _currencies, level, listed] =
    game_client.read(game:, count: 5)
  assert level.message_id == 0x0036 && listed.message_id == 0x0117
    as "opcode.0x594.character_select: 0x36 then 0x117, as at login, on the same connection"
  let assert Ok(listing) = character_list.decode(listed.body)
  assert list.map(listing.characters, fn(entry) { entry.character_id })
    == [character]
    as "the account's character is listed, and no longer held in the world"
  send_play(game:, character_id: character)
  let second_burst = game_client.read_entry(game:)
  assert list.map(second_burst, fn(frame) { frame.message_id })
    == game_wire_support.with_challenges(ids: game_client.world_entry_ids)
    as "the play enters the world again as at the first entry, with the challenge list of the zone it is at (0xC7)"
  let second = game_client.unit_create_player_in(frames: second_burst)
  assert second.unit_id == 2
    as "opcode.0x262: the camp took the first unit out of the map, and the map never gives a unit id twice"
  let assert Ok(start_movement.Position(position)) =
    list.first(second.tail.movement_commands)
    as "0x262 places the unit first"
  assert position
    == UnitPositionCommand(
      x: float32.to_bits(100.5),
      y: float32.to_bits(50.25),
      z: float32.to_bits(-200.75),
      blends: 0,
    )
    as "the place the player camped at, saved before 0x594: the camp's save is done before the client can pick the character again"
  game_client.close(game:)
  login_support.stop(started)
}

/// The status and the count of each update of the hidden cave's kill objective (1020)
/// among the frames.
fn cave_updates(
  frames: List(Frame),
) -> List(#(public_event_objective_status.PublicEventObjectiveStatus, Int)) {
  bot_frames.decoded(frames, 0x0132, public_event_objective.decode)
  |> list.map(fn(message) {
    assert message.objective.objective_id == 1020
    #(message.objective.status, message.objective.count)
  })
}

/// The unit and the marks of each 0x8BB that follows its unit's 0x262 among the frames.
fn marks_after_creation(
  frames: List(Frame),
) -> List(#(Int, List(public_event_unit_mark.PublicEventUnitMark))) {
  case frames {
    [] -> []
    [frame, ..rest] -> {
      let marked =
        game_client.creatures_created_in(frames: [frame])
        |> list.flat_map(fn(created) {
          bot_frames.decoded(rest, 0x08BB, unit_public_events.decode)
          |> list.filter_map(fn(message) {
            case message.unit_id == created.unit_id {
              True -> Ok(#(created.unit_id, message.marks))
              False -> Error(Nil)
            }
          })
        })
      list.append(marked, marks_after_creation(rest))
    }
  }
}

/// A marauder of event 262's record (Creature2 12740, at level 8) at the test's place.
fn marauder(number: Int, z: Float) -> public_event.UnitRecord {
  public_event.UnitRecord(
    number:,
    objective_id: id.PublicEventObjectiveId(1020),
    creature_id: id.Creature2Id(12_740),
    origin: public_event.Brought,
    x: 1.5,
    y: 2.5,
    z:,
    facing: 0.0,
    level: Some(8),
  )
}

// Whole server: a new message (0x8BB) and a new flow, an event that brings its own creatures: the map starts their processes, the player's unit is sent each with its mark, their deaths reach the event and its end removes them
pub fn a_player_wins_a_hidden_cave_event_test() -> Nil {
  use <- owned_test.run(60_000)
  // PublicEvent 262 (a hidden cave, objective 1020: PublicEventObjective type 20 with no
  // count, so the tracker reads how many are left) in the test character's world, with two
  // of its record's six marauders (Creature2 12740, at level 8) at the test's places.
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
    #("PublicEvent", 262, [#("worldId", planted_table.Integer(1387))]),
  ])
  let cave =
    event_records.record(
      event_id: 262,
      start: public_event.Area(event_records.here()),
      goals: [event_records.goal(1020, step: 1)],
      units: [marauder(1, 0.5), marauder(2, -40.0)],
    )
  let time = driven_time.new()
  let started =
    world_with_events_in(
      world_id: 1387,
      spawns: [],
      events: [cave],
      respawn_ms: 60_000,
      tables:,
      time:,
    )
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 8,
    )
  send_play(game:, character_id: character)
  let #(_, have) = game_client.read_entry_kept(game:, have: <<>>)
  let #(_, have) = read_settled(time:, game:, have:)

  let #(joined, have) = terrain_is_loaded(time:, game:, have:)
  assert public_event_ids(joined) == [0x0113, 0x0112]
  assert joined_objectives(joined, event: 262)
    == [#(1020, public_event_objective_status.Active, 2)]
  let creature = fn(z: Float) {
    let assert Ok(created) =
      list.find(game_client.creatures_created_in(frames: joined), fn(created) {
        game_client.placed_by_tail(tail: created.tail).2 == z
      })
      as "the player is sent the event's marauder"
    created.unit_id
  }
  let #(near, far) = #(creature(0.5), creature(-40.0))
  let marks = [
    public_event_unit_mark.PublicEventUnitMark(
      id: 262,
      kind: public_event_unit_mark_kind.PublicEventMark,
    ),
    public_event_unit_mark.PublicEventUnitMark(
      id: 1020,
      kind: public_event_unit_mark_kind.PublicEventObjectiveMark,
    ),
  ]
  assert list.sort(marks_after_creation(joined), fn(left, right) {
      int.compare(left.0, right.0)
    })
    == list.sort([#(near, marks), #(far, marks)], fn(left, right) {
      int.compare(left.0, right.0)
    })
    as "opcode.0x8bb: each unit is marked once, after its 0x262"

  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(1.5, 3.5), target: #(1.5, 0.5)),
    clock: 100,
  )
  let #(first, have) = killed(time:, game:, have:, unit: near, cast_id: 1)
  assert cave_updates(first) == [#(public_event_objective_status.Active, 1)]
  assert bot_frames.decoded(first, 0x00D6, public_event_end.decode) == []

  send_move(game:, position: #(1.5, 2.5, -37.0), rotation: #(0.0, 0.0, 0.0))
  let #(_, have) = read_settled(time:, game:, have:)
  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(1.5, -37.0), target: #(1.5, -40.0)),
    clock: 20_000,
  )
  let #(second, have) = killed(time:, game:, have:, unit: far, cast_id: 101)
  assert cave_updates(second) == [#(public_event_objective_status.Succeeded, 0)]
  assert list.length(bot_frames.decoded(second, 0x00D6, public_event_end.decode))
    == 1
  // Each corpse goes at its time, and the ended event starts no creature anew.
  driven_time.advance(time:, ms: 60_000)
  let #(after, _) =
    game_client.read_until(game:, have:, found: fn(frames) {
      let gone = game_wire_support.destroyed_units(list.append(second, frames))
      list.contains(gone, near) && list.contains(gone, far)
    })
  assert game_client.creatures_created_in(frames: after) == []
}
