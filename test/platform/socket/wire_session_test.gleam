//// The committed session (`test/wire_recording/2026-11-28-select-gear-session`)
//// replayed through the real server tree on a database of its own, with the
//// recorded seed, times and fixture, and compared byte for byte. Expected
//// values come from these places.
//// - The recordings: a live login of the real client through the STS, auth and
////   game servers, played into the world with a level-6 Medic character
////   (the playing-live skill's `session.sh`, with no person), recorded by the
////   server as wire recordings of the bytes, times, seeds and answers. The
////   client's own movement messages (0x0637, 0x063A, 0x00D5, 0x063B and
////   0x00F2) are in it, and its close at the end is answered by the save of the
////   player's place. Its verdict, beside it, checked the client's own report of
////   that character against its saved row. The character list (0x0117) lists, for
////   each entry, the worn visuals and the slot mask of the items its character
////   holds at location 0.
//// - The log lines the rules write when the session is replayed: one warning
////   for each message the game rule took and did not handle (opcode.0x38c: the
////   world messages inside 0x038C are logged under their own id), and one for
////   each STS request the STS rule has no handler for (`/Auth/PageVerifiedIps`).
//// - The rows the store answered: the account `genesis` and its eight
////   characters, the first of them `Grozim Vroc` (id 13, level 6, class 4 the
////   Medic, race 13, faction 166), the character the client played (verdict.txt:
////   strName = 'Grozim Vroc').
//// - The character list (0x0117) carries the FILETIME of the answer that made
////   it (character_select.list_effects), so a replay with another time for that
////   input writes other bytes.
//// - The game tables: the replay reads the client's, so a test is skipped where
////   `GENESIS_NO_CLIENT=1`.

import bots/game_client
import bots/login_client
import bots/socket_read
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/character_list
import genesis_prime/data/message/create_result
import genesis_prime/data/message/game_server_handoff
import genesis_prime/data/message/server_message
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/unit_create_creature.{type UnitCreateCreature}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world
import genesis_prime/platform/client_archive
import genesis_prime/platform/game_settings
import genesis_prime/platform/login/auth_connection
import genesis_prime/platform/login/sts_connection
import genesis_prime/platform/recording/recorder
import genesis_prime/platform/recording/wire_recording.{
  type Line, Answered, Header, Read, Recording, Took, Wrote,
}
import genesis_prime/platform/seed.{type Seed}
import genesis_prime/platform/socket/cipher
import genesis_prime/platform/socket/encrypted_frame
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{Now}
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/content/zone_welcome as content_zone_welcome
import genesis_prime/root/server
import genesis_prime/root/sitting
import genesis_prime/shared/unit/player_unit
import gleam/dict
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import mug
import pog
import simplifile
import support/client_tables
import support/content_support
import support/database_support
import support/driven_time
import support/event_wait
import support/game_wire_support
import support/login_support
import support/recording_support
import support/world_content_support
import tools/add_account
import tools/open_wait
import tools/owned_test
import tools/recorded_message.{Opened, ServerSent, ServerToClient}
import tools/wire_replay.{Differs}
import tools/wire_replay_support as support
import unitest

fn lines_of(
  connections: List(wire_replay.Logged),
  name: String,
) -> List(String) {
  list.filter_map(connections, fn(entry) {
    case string.contains(entry.connection, name), entry.level {
      True, "warning" | True, "error" -> Ok(entry.text)
      _, _ -> Error(Nil)
    }
  })
}

/// A copy of the recorded session in `session` in `folder`, with every sequence
/// number doubled so that a test can put a line between two (the order of the
/// lines stays the same), and the path of the recording of `rule` in it.
fn copy_of_the_session(
  session session: String,
  folder folder: String,
  rule rule: String,
) -> String {
  let assert Ok(Nil) = simplifile.copy_directory(session, folder)
    as "the recorded session was copied"
  let assert Ok(names) = simplifile.read_directory(folder) as "the copy reads"
  list.each(
    list.filter(names, string.ends_with(_, recorder.file_suffix)),
    fn(name) {
      let path = folder <> "/" <> name
      let assert Ok(text) = simplifile.read(path) as "a recording reads"
      let assert Ok(Recording(header:, lines:, closing: Some(closing))) =
        wire_recording.read(text)
        as "a recording is whole"
      let doubled =
        wire_recording.encode_header(header)
        <> string.concat(
          list.map(lines, fn(line) {
            wire_recording.encode_line(case line {
              Took(sequence:, at:, input:) ->
                Took(sequence: sequence * 2, at:, input:)
              wire_recording.TookBy(sequence:, at:, input:, shell:) ->
                wire_recording.TookBy(
                  sequence: sequence * 2,
                  at:,
                  input:,
                  shell:,
                )
              Wrote(sequence:, bytes:) -> Wrote(sequence: sequence * 2, bytes:)
            })
          }),
        )
        <> wire_recording.encode_closing(
          wire_recording.Closing(..closing, sequence: closing.sequence * 2),
        )
      let assert Ok(Nil) = simplifile.write(path, doubled)
        as "a recording was written"
      Nil
    },
  )
  let assert Ok(connection) =
    list.find(support.load(folder).connections, fn(connection) {
      connection.recording.header.rule == rule
    })
    as "the session holds a recording of the rule"
  folder <> "/" <> connection.name
}

fn changed(path: String, change: fn(List(Line)) -> List(Line)) -> Nil {
  let assert Ok(text) = simplifile.read(path) as "the recording reads"
  let assert Ok(Recording(header:, lines:, closing: Some(closing))) =
    wire_recording.read(text)
    as "the recording is whole"
  let rewritten =
    wire_recording.encode_header(header)
    <> string.concat(list.map(change(lines), wire_recording.encode_line))
    <> wire_recording.encode_closing(closing)
  let assert Ok(Nil) = simplifile.write(path, rewritten)
    as "the changed recording was written"
  Nil
}

/// The recording at `path` with its header changed by `change`.
fn with_header(
  path: String,
  change: fn(wire_recording.Header) -> wire_recording.Header,
) -> Nil {
  let assert Ok(text) = simplifile.read(path) as "the recording reads"
  let assert Ok(Recording(header:, lines:, closing: Some(closing))) =
    wire_recording.read(text)
    as "the recording is whole"
  let rewritten =
    wire_recording.encode_header(change(header))
    <> string.concat(list.map(lines, wire_recording.encode_line))
    <> wire_recording.encode_closing(closing)
  let assert Ok(Nil) = simplifile.write(path, rewritten)
    as "the changed recording was written"
  Nil
}

/// The recording at `path` with the seed of its header replaced by `seed`.
fn reseeded(path: String, seed: Seed) -> Nil {
  with_header(path, fn(header) { Header(..header, seed:) })
}

/// The game connection's seed is the root of every draw its rule makes. The
/// committed session holds no byte that depends on it: replayed under two other
/// seeds (a draw that reached a byte would change it), each writes the bytes
/// the live session did. This says no sub-seed reaches a byte, not that no draw
/// is made.
pub fn no_byte_of_the_committed_session_depends_on_the_game_connections_seed_test() -> Nil {
  use <- owned_test.run(240_000)
  use <- unitest.guard(client_tables.present())
  use folder <- recording_support.in_folder
  list.each([#("one", support.seed(1)), #("two", support.seed(2))], fn(named) {
    let #(name, seed) = named
    let copy = folder <> "/" <> name
    let game =
      copy_of_the_session(
        session: support.committed_session,
        folder: copy,
        rule: game_connection.rule_name,
      )
    reseeded(game, seed)
    let #(result, _logged) = support.replay_tree(folder: copy)
    assert result == Ok(Nil)
      as "the bytes of every connection are the live session's under another game seed"
  })
}

pub fn the_committed_session_replays_to_its_recorded_bytes_with_the_recorded_seed_and_times_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let session = support.load(support.committed_session)
  assert list.map(session.connections, fn(connection) {
      connection.recording.header.rule
    })
    == [
      sts_connection.rule_name,
      auth_connection.rule_name,
      game_connection.rule_name,
    ]
    as "the three connections of the live session, in the order they were accepted"
  let ordinals =
    list.map(session.connections, fn(connection) {
      connection.recording.header.accept_ordinal
    })
  assert list.all(list.window_by_2(ordinals), fn(pair) { pair.0 < pair.1 })
    as "the accept ordinals the live session's recordings hold (their headers) grow with the order it accepted the connections in; their values are the node's own counts, which differ from one session to the next"
  let assert Ok(fixture) = simplifile.read(session.fixture)
    as "the fixture reads"
  assert string.contains(fixture, "'genesis'")
    && string.contains(fixture, "'Grozim Vroc'")
    && string.contains(fixture, "'Faniana Sagewalk'")
    as "the rows the store answered the live session with"
  let #(result, _logged) =
    support.replay_tree(folder: support.committed_session)
  assert result == Ok(Nil)
    as "every connection wrote the bytes the live session did, the character list's FILETIME included"
}

pub fn a_read_of_a_table_the_server_does_not_load_has_the_digest_the_committed_session_was_recorded_on_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  assert client_tables.digest_of_a_read_of([world.entry()])
    == table_store.digest(client_tables.shared())
    as "the digest is of the client's files, so a read of any one table, one the server's tables hold or not, has the digest the server's tables have, which the committed session's header holds"
}

pub fn every_recorded_session_replays_to_its_recorded_bytes_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  assert list.any(support.recorded_sessions(), fn(folder) {
    wire_replay.recorded_content(support.load(folder)) != None
  })
    as "a committed session is of a sitting whose header holds a manifest of its content, so it is replayed over the content the sitting ran over (it needs GENESIS_WORLD_DATA and GENESIS_TERRAIN_DIR)"
  list.each(support.recorded_sessions(), fn(folder) {
    let #(result, _logged) = support.replay_tree(folder:)
    assert result == Ok(Nil)
      as { folder <> ": every connection wrote the bytes the live session did" }
  })
}

pub fn another_time_for_the_answer_that_makes_the_character_list_changes_the_bytes_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  use folder <- recording_support.in_folder
  let copy = folder <> "/session"
  let game =
    copy_of_the_session(
      session: support.committed_session,
      folder: copy,
      rule: game_connection.rule_name,
    )
  // Every answer of the game connection is taken 100 ns later than it was.
  changed(game, fn(lines) {
    list.map(lines, fn(line) {
      case line {
        Took(sequence:, at:, input: Answered(..) as input) ->
          Took(sequence:, at: Now(..at, filetime: at.filetime + 1), input:)
        Took(..) | wire_recording.TookBy(..) | Wrote(..) -> line
      }
    })
  })
  let #(result, _logged) = support.replay_tree(folder: copy)
  let assert Error(Differs(connection:, ..)) = result
    as "the list carries the time of its answer, so the bytes differ"
  assert string.contains(connection, "game.connection")
    as "on the game connection, where the list is written"
}

pub fn the_replay_logs_the_unhandled_messages_the_live_session_logged_and_nothing_else_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let #(result, logged) = support.replay_tree(folder: support.committed_session)
  assert result == Ok(Nil)
  let sts_lines = lines_of(logged, "sts_connection")
  assert sts_lines != []
    && list.all(sts_lines, fn(line) {
      line == "unhandled STS request /Auth/PageVerifiedIps"
    })
    as "the STS request the rule has no handler for, logged once for each time the live session's STS connection holds one: the client sends it a different number of times in different sessions, so only what the lines say is checked"
  assert lines_of(logged, "auth_connection") == []
    as "the auth connection logged no warning and no error"
  assert list.sort(lines_of(logged, "game.connection"), string.compare)
    == list.sort(
      list.map(["0x082D", "0x07CC"], fn(id) { "unhandled game message " <> id }),
      string.compare,
    )
    as "each world message the game rule took and did not handle, once, by its id; the movement messages of the player (0x0637, 0x063A, 0x00D5, 0x063B and 0x00F2, which the live client sent) are handled, so none is logged, and the client's 0x07EA is taken by the interaction rule, so it is not logged as unhandled; the order the live client sent them in differs from one session to the next, so only the set is checked"
}

pub fn every_message_a_recorded_session_replays_is_handled_or_logged_as_unhandled_by_its_id_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let sessions = support.recorded_sessions()
  assert list.any(sessions, fn(folder) {
    wire_replay.recorded_content(support.load(folder)) != None
  })
    as "a committed session holds a manifest, so the messages of a replay over the content its sitting ran over are checked"
  list.each(sessions, fn(folder) {
    let #(result, logged) = support.replay_tree(folder:)
    assert result == Ok(Nil)
    let problems =
      list.filter(logged, fn(entry) {
        { entry.level == "warning" || entry.level == "error" }
        && !string.starts_with(entry.text, "unhandled ")
      })
    assert problems == []
      as {
        folder
        <> ": a connection logged something other than a message nothing handles"
      }
  })
}

pub fn a_client_message_nothing_handles_is_reported_by_its_id_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  use folder <- recording_support.in_folder
  // The client sends one more message after its login: 0x0FFF, which no rule
  // takes, inside the auth wrapper under the base key.
  let assert Ok(unknown) =
    encrypted_frame.wrap(
      encrypted_frame.ClientWrapper,
      Frame(message_id: 0x0FFF, body: <<>>),
      cipher.base(),
    )
    as "the frame wraps"
  list.index_map(support.recorded_sessions(), fn(recorded, index) {
    let copy = folder <> "/session" <> int.to_string(index)
    let auth =
      copy_of_the_session(
        session: recorded,
        folder: copy,
        rule: auth_connection.rule_name,
      )
    changed(auth, fn(lines) {
      let assert Ok(last) = list.last(lines) as "the connection has lines"
      let assert Took(sequence:, at:, ..) = last
        as "the connection's last line is its close"
      list.flatten([
        list.take(lines, list.length(lines) - 1),
        [Took(sequence: sequence - 1, at:, input: Read(unknown))],
        [last],
      ])
    })
    let #(result, logged) = support.replay_tree(folder: copy)
    assert result == Ok(Nil)
      as {
        recorded
        <> ": the message is logged and the connection goes on, as the rule says"
      }
    assert lines_of(logged, "auth_connection")
      == ["unhandled auth message 0x0FFF"]
      as { recorded <> ": reported by its id" }
  })
  Nil
}

/// A sitting whose list holds the play account and a second account, in which
/// the second account creates a character through one connection and logs in
/// again: the live server's own recording of it, replayed.
pub fn an_account_that_saves_and_logs_in_again_replays_from_the_one_fixture_test() -> Nil {
  use <- owned_test.run(240_000)
  use <- unitest.guard(client_tables.present())
  use folder <- recording_support.in_folder
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let pool_name = process.new_name("sitting_pool")
  let assert Ok(_) =
    pog.start(database_support.config(
      for: shared.settings,
      database:,
      pool_name:,
      pool_size: 2,
    ))
    as "the pool started"
  let pool = pog.named_connection(pool_name)
  // The play account, which no connection uses, and the second account, which
  // logs in twice.
  let #(_game_account_id, play) =
    add_account.new_account(login_name: "genesis", password: "genesis")
  let assert Ok(_) = play(pool) as "the play account was inserted"
  let #(_game_account_id, second) =
    add_account.new_account(login_name: "second", password: "second")
  let assert Ok(_) = second(pool) as "the second account was inserted"
  let sitting_folder = folder <> "/sitting"
  let assert Ok(Nil) =
    sitting.begin(
      folder: sitting_folder,
      database: database_support.config(
        for: shared.settings,
        database:,
        pool_name: process.new_name("sitting_begin_pool"),
        pool_size: 2,
      ),
      read: list.key_find(
        [
          #("GENESIS_PLAY_ACCOUNT", "genesis"),
          #("GENESIS_RECORD_ACCOUNTS", "genesis,second"),
        ],
        _,
      ),
    )
    as "the sitting saves both accounts before it serves"
  let time = driven_time.new()
  let started =
    login_support.start_on(time:, shared:, database:, change: fn(settings) {
      let recorded =
        sitting.recorded(
          settings:,
          folder: sitting_folder,
          client_build: client_archive.target_build,
          tables_digest: table_store.digest(client_tables.shared()),
          content: None,
        )
      // The live server reads the tables the replay reads, so the character
      // list carries the same visuals in both.
      server.Settings(
        ..recorded,
        game: server.Served(
          ..recorded.game,
          settings: support.on_the_clients_tables(recorded.game.settings),
        ),
      )
    })
  let ports = login_support.ports(started)
  let log_in = fn() {
    // The STS socket belongs to the process that logs in, which ends when it
    // has the login, as the real client's STS connection ends: a connection
    // the test kept open would end by the tree's stop, as a shutdown.
    let logins = process.new_subject()
    let _login_process =
      process.spawn(fn() {
        process.send(
          logins,
          login_client.sts_login(
            ports:,
            name: "second",
            password: "second",
            seed: 7,
            limit: socket_read.Open,
          ),
        )
      })
    let login = open_wait.received(from: logins, what: "the STS login")
    let auth =
      login_client.auth_login(
        ports:,
        login:,
        build: client_archive.target_build,
        limit: socket_read.Open,
      )
    let assert [_accepted, handoff] =
      login_client.read_frames(
        client: auth,
        have: <<>>,
        count: 2,
        limit: socket_read.Open,
      )
      as "the auth server answers a login with 0x0591 and 0x03DB"
    let assert Ok(handed) =
      game_server_handoff.decode(login_client.in_the_auth_wrapper(handoff).body)
      as "0x03DB decodes"
    let game =
      game_client.connect(
        port: ports.game_port,
        account_id: handed.account_id,
        session_key: handed.session_key,
        account_name: "second",
        limit: socket_read.Open,
      )
    game_client.send(game:, message_id: 0x07E0, body: <<>>)
    let assert [_, _, _, listed] = game_client.read(game:, count: 4)
      as "0x07E0 is answered by four messages, the last the character list"
    let _closed = mug.shutdown(auth)
    #(game, listed)
  }
  let #(first, _empty) = log_in()
  game_client.send_create(
    game: first,
    body: game_wire_support.create_request("Second Saved"),
  )
  assert game_wire_support.created_result(first).result
    == create_result.CreateOk
    as "the first connection saves a new character"
  game_client.close(game: first)
  login_support.await_no_game_connection(started)
  let #(second, listed) = log_in()
  let assert Ok(list) = character_list.decode(listed.body) as "0x0117 decodes"
  assert list.map(list.characters, fn(entry) { entry.name }) == ["Second Saved"]
    as "the second connection reads what the first saved"
  game_client.close(game: second)
  // Each connection ends by the client's close and so holds the closing line a
  // replay needs; a tree's stop would end them as a shutdown, which a replay
  // refuses.
  event_wait.until("every connection's recording is closed", fn() {
    let assert Ok(names) = simplifile.read_directory(sitting_folder)
      as "the sitting's folder reads"
    list.all(
      list.filter(names, string.ends_with(_, recorder.file_suffix)),
      fn(name) {
        let assert Ok(text) = simplifile.read(sitting_folder <> "/" <> name)
          as "a recording reads"
        wire_recording.read(text)
        |> result.map(fn(recording) { recording.closing != None })
        |> result.unwrap(False)
      },
    )
  })
  login_support.stop(started)
  let #(result, _logged) = support.replay_tree(folder: sitting_folder)
  assert result == Ok(Nil)
    as "replayed from the one fixture, the later login reads the character the earlier connection saved"
}

pub fn a_session_whose_game_header_holds_14_slots_is_replayed_with_14_slots_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let copy = folder <> "/session"
  let game =
    copy_of_the_session(
      session: support.committed_session,
      folder: copy,
      rule: game_connection.rule_name,
    )
  let servers = game_settings.defaults()
  // The committed session was recorded with the default 2 slots, and a header without the key
  // reads as 2, so its replay runs with the client's base.
  assert support.recorded_game_settings(
      session: support.load(support.committed_session),
      servers:,
    )
    == servers
    as "a session recorded with the default slots replays with the server's own settings"
  with_header(game, fn(header) {
    Header(
      ..header,
      character_slots: 14,
      camp_countdown_ms: Some(20_000),
      dev_commands: Some(True),
    )
  })
  assert support.recorded_game_settings(session: support.load(copy), servers:)
    == game_settings.GameSettings(
      camp_countdown_ms: 20_000,
      character_slots: 14,
      dev_commands: True,
    )
    as "the replay's game settings hold the slots, the camp countdown and the dev commands setting the game header records"
}

/// Every 0x0262 creature create the server wrote on the session's game connection.
fn created_creatures(session: wire_replay.Session) -> List(UnitCreateCreature) {
  let assert Ok(connection) =
    list.find(session.connections, fn(connection) {
      connection.recording.header.rule == game_connection.rule_name
    })
    as "the session holds a game connection"
  recorded_message.exchange(
    name: connection.name,
    recording: connection.recording,
  ).opened
  |> list.filter_map(fn(opened) {
    case opened {
      Opened(
        direction: ServerToClient,
        reading: ServerSent(server_message.UnitCreateCreature(message:)),
        ..,
      ) -> Ok(message)
      Opened(..) -> Error(Nil)
    }
  })
}

pub fn every_unit_a_recorded_session_creates_from_a_spawn_is_in_the_replays_world_426_term_with_the_same_creature_position_rotation_and_faction_test() -> Nil {
  // deadline: about 20 s measured for the first load of the run's world content
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  let session = support.load(support.world_session())
  let content = world_content_support.world_content()
  let spawns =
    dict.values(content_spawn.world(key: content.key, world_id: 426).by_id)
  let created = created_creatures(session)
  assert created != []
    as "the sitting's game connection created creatures around the player"
  list.each(created, fn(unit) {
    let position_and_rotation =
      list.filter_map(unit.tail.movement_commands, fn(command) {
        case command {
          start_movement.Position(position) -> Ok(#(Some(position), None))
          start_movement.Rotation(rotation) -> Ok(#(None, Some(rotation)))
          _ -> Error(Nil)
        }
      })
    let assert [#(Some(position), None), #(None, Some(rotation))] =
      position_and_rotation
      as "a creature is created with a position and a rotation"
    let found =
      list.filter(spawns, fn(spawn) {
        spawn.creature_id == Creature2Id(unit.creature_id)
        && player_unit.standing(place: spawn.place).0 == position
      })
    let assert [spawn, ..] = found
      as {
        "the creature "
        <> int.to_string(unit.creature_id)
        <> " the sitting created is a spawn of World 426's term"
      }
    assert player_unit.standing(place: spawn.place).1 == rotation
      as "the spawn's rotation is the one the create carries"
    assert spawn.faction_id == unit.tail.faction_id
      && spawn.base_faction_id == unit.tail.base_faction_id
      as "the spawn's factions are the ones the create carries"
  })
}

pub fn a_replay_over_world_content_missing_a_creature_row_writes_other_bytes_test() -> Nil {
  use <- owned_test.run(900_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  let session = support.load(support.world_session())
  let assert [first, ..] = created_creatures(session)
    as "the sitting's game connection created a creature"
  // The world database imported with every row of the first creature the sitting saw
  // deleted: its content differs, and the bytes the replay writes differ with it.
  let content =
    world_content_support.loaded_after(change: fn(database) {
      content_support.change(
        database:,
        sql: "delete from spawn where world_id = 426 and creature_id = "
          <> int.to_string(first.creature_id),
      )
    })
  let #(result, _logged) =
    support.replay_over(
      session:,
      content: Some(content),
      wait_ms: support.give_up_wait_ms,
    )
  let assert Error(Differs(connection:, ..)) = result
    as "a world with a creature row fewer writes other bytes than the sitting did"
  assert string.contains(connection, "game.connection")
    as "on the game connection, where the creature is created"
}

pub fn a_session_whose_header_holds_a_manifest_is_replayed_over_the_real_content_key_and_every_content_derived_setting_comes_from_that_key_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  let session = support.load(support.world_session())
  let content = world_content_support.world_content()
  let time = driven_time.new()
  let servers =
    login_support.servers_settings_on_over(time:, spawns: content.key)
  let replay = support.start_replay(session)
  let realm = servers.login.auth.settings.realm
  let settings =
    support.session_settings(
      settings: login_support.servers_settings_on(time:),
      servers:,
      replay:,
      realm:,
      game: servers.game.settings.game,
      content: Some(content.key),
    )
  assert settings.game.settings.zone_welcomes
    == content_zone_welcome.zone_welcomes(key: content.key)
    as "the zone welcomes are the load's zone_welcome term, not the recorded stand-in"
  assert settings.world.spawns == content.key
    as "the maps start from the spawns the replay's load put"
  assert settings.game.settings.loaded_spawns
    == content_spawn.loaded_spawns(key: content.key)
    as "the spawns a saved quest is checked against are the load's"
}
