//// What a sitting (genesis_prime/root/sitting) changes in the server's settings: each
//// STS, auth and game connection is recorded on the wire when
//// `GENESIS_RECORD_DIR` names a folder, and nothing is recorded when it is not
//// set. Expected values come from these places.
//// - The switch's contract: `GENESIS_RECORD_DIR` names the folder, `GENESIS_PLAY_ACCOUNT`
////   the account whose rows the fixture keeps; the lookup is planted here, since the
////   environment is shared by every test.
//// - The recording's layout in `genesis_prime/platform/recording/wire_recording`: one file for
////   each connection, named after its rule, whose header names the rule and
////   whose closing line ends it when the server stops. A header holds what its
////   rule reads or writes: the game rule reads the game tables (their digest),
////   the auth rule writes the realm it hands the client to (the auth settings'
////   own `realm`), and the STS rule reads and writes neither.
//// - The rules' names (`rule_name` of each connection rule) and the three
////   listeners the server opens: the STS, the auth and the game server.
//// - The scripted client's login (`login_client`, `game_client`), written from
////   the fact file's records, which is what puts a connection on each listener.

import bots/game_client
import bots/login_client
import bots/socket_read
import genesis_prime
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/content/manifest.{Manifest}
import genesis_prime/data/message/game_server_handoff
import genesis_prime/platform/game_settings
import genesis_prime/platform/login/auth_connection
import genesis_prime/platform/login/sts_connection
import genesis_prime/platform/login/sts_xml
import genesis_prime/platform/recording/fixture
import genesis_prime/platform/recording/recorder
import genesis_prime/platform/recording/wire_recording.{type Header, Recording}
import genesis_prime/platform/seed
import genesis_prime/root/server
import genesis_prime/root/sitting
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import mug
import pog
import simplifile
import support/character_tables
import support/content_support
import support/database_support
import support/driven_time
import support/login_support
import support/login_vectors as vector
import support/recording_support
import tools/owned_test
import unitest

pub fn a_sitting_records_each_sts_auth_and_game_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) {
      sitting.recorded(
        settings: server.Settings(
          ..settings,
          game: server.Served(
            ..settings.game,
            settings: connection_state.Settings(
              ..settings.game.settings,
              game: game_settings.GameSettings(
                ..settings.game.settings.game,
                character_slots: 14,
              ),
            ),
          ),
        ),
        folder:,
        client_build: 16_042,
        tables_digest: "C3D4",
        content: None,
      )
    })
  let ports = login_support.ports(started)
  let _account = login_support.insert_jim(started)
  let login =
    login_client.sts_login(
      ports:,
      name: vector.name,
      password: vector.password,
      seed: 7,
      limit: socket_read.Open,
    )
  let auth =
    login_client.auth_login(
      ports:,
      login:,
      build: 16_042,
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
      account_name: vector.name,
      limit: socket_read.Open,
    )
  game_client.send(game:, message_id: 0x07E0, body: <<>>)
  let answer = game_client.read(game:, count: 4)
  assert list.map(answer, fn(message) { message.message_id })
    == [0x097F, 0x0968, 0x0036, 0x0117]
    as "opcode.0x97f, opcode.0x968, opcode.0x36 and opcode.0x117 answer 0x07E0, the last the account's character list"
  game_client.nothing_more(game:)
  game_client.close(game:)
  // The tree's stop ends every connection, so each file has its closing line.
  login_support.stop(started)
  let assert Ok(names) = simplifile.read_directory(folder)
    as "the recording folder reads"
  let headers =
    list.map(list.sort(names, string.compare), fn(name) {
      let assert Ok(text) = simplifile.read(folder <> "/" <> name)
        as "a recording reads"
      let assert Ok(Recording(header:, ..)) = wire_recording.read(text)
        as { name <> " is a whole recording" }
      assert header.client_build == 16_042
        as "each header names the build the recorder was given"
      header
    })
  assert list.map(headers, fn(header) { header.rule })
    == [
      game_connection.rule_name,
      auth_connection.rule_name,
      sts_connection.rule_name,
    ]
    as "one file for each of the three connections, named after its rule"
  assert list.map(headers, fn(header) { header.tables_digest })
    == [Some("C3D4"), None, None]
    as "the game rule reads the tables and its header holds their digest; the auth and the STS rules read none"
  assert list.map(headers, fn(header) { header.character_slots })
    == [14, 14, 14]
    as "each header holds the character slots the server ran with, 14 here, not the client's base 2"
  let realm = started.settings.login.auth.settings.realm
  assert list.map(headers, fn(header) { header.realm })
    == [
      None,
      Some(wire_recording.Realm(
        id: realm.id,
        name: realm.name,
        address: realm.game_server.address,
        port: realm.game_server.port,
      )),
      None,
    ]
    as "the auth rule writes the realm its settings hold, so its header holds it"
}

pub fn the_servers_own_settings_record_nothing_and_a_sitting_turns_it_on_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("registry")
  let settings = login_support.servers_settings()
  assert settings.login.sts.wire_recorder == None
    && settings.login.auth.wire_recorder == None
    && settings.game.wire_recorder == None
    as "the server's own settings turn no wire recording on"
  let recorded =
    sitting.recorded(
      settings:,
      folder: "unused",
      client_build: 16_042,
      tables_digest: "C3D4",
      content: None,
    )
  assert option.is_some(recorded.login.sts.wire_recorder)
    && option.is_some(recorded.login.auth.wire_recorder)
    && option.is_some(recorded.game.wire_recorder)
    as "a sitting turns it on for the STS, the auth and the game listener"
  assert server.Settings(..recorded, login: settings.login, game: settings.game)
    == settings
    as "and changes nothing but those three listeners"
}

pub fn a_set_record_directory_is_the_folder_a_sitting_records_into_test() -> Nil {
  use <- owned_test.run(5000)
  assert sitting.record_folder(read: list.key_find(
      [#("GENESIS_RECORD_DIR", "/sittings/one")],
      _,
    ))
    == Some("/sittings/one")
    as "GENESIS_RECORD_DIR names the folder"
}

pub fn an_unset_or_empty_record_directory_records_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  assert sitting.record_folder(read: list.key_find([], _)) == None
    as "no GENESIS_RECORD_DIR, no recording"
  assert sitting.record_folder(read: list.key_find(
      [#("GENESIS_RECORD_DIR", "")],
      _,
    ))
    == None
    as "an empty GENESIS_RECORD_DIR is no folder"
}

/// A sitting's configuration for a pool on `database`.
fn pool_config(
  shared: database_support.Shared,
  database: String,
) -> pog.Config {
  database_support.config(
    for: shared.settings,
    database:,
    pool_name: process.new_name("sitting_pool"),
    pool_size: 2,
  )
}

pub fn a_sitting_keeps_the_play_accounts_rows_in_a_folder_it_makes_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let _inserted =
    content_support.psql(
      database:,
      sql: "insert into account (login_name, srp_salt, srp_verifier, game_account_id) values ('genesis', '\\x01'::bytea, '\\x02'::bytea, '01234567-89ab-cdef-0123-456789abcdef')",
    )
  let sitting_folder = folder <> "/a/sitting"
  let assert Ok(Nil) =
    sitting.begin(
      folder: sitting_folder,
      database: pool_config(shared, database),
      read: list.key_find([#("GENESIS_PLAY_ACCOUNT", "Genesis")], _),
    )
    as "a sitting begins when the account is in the database"
  let assert Ok(text) =
    simplifile.read(sitting_folder <> "/" <> fixture.file_name)
    as "the fixture was saved into the folder the sitting made"
  assert string.contains(text, "'genesis'")
    as "the fixture holds the account, named in lower case as the STS login names it"
}

pub fn a_sitting_with_no_play_account_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let started =
    sitting.begin(
      folder:,
      database: pool_config(shared, database),
      read: list.key_find([], _),
    )
  assert started == Error(sitting.NoPlayAccount)
    as "the fixture would keep no account, so the sitting does not begin"
}

pub fn a_sitting_whose_account_the_database_lacks_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let started =
    sitting.begin(
      folder:,
      database: pool_config(shared, database),
      read: list.key_find([#("GENESIS_PLAY_ACCOUNT", "nobody")], _),
    )
  assert started
    == Error(
      sitting.FixtureNotSaved(fixture.NoSuchAccount(login_name: "nobody")),
    )
    as "the fixture's own refusal of an account the database has none of"
}

pub fn the_servers_start_records_a_connection_when_the_record_directory_is_set_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let _inserted =
    content_support.psql(
      database:,
      sql: "insert into account (login_name, srp_salt, srp_verifier, game_account_id) values ('genesis', '\\x01'::bytea, '\\x02'::bytea, '01234567-89ab-cdef-0123-456789abcdef')",
    )
  let sitting_folder = folder <> "/sitting"
  let time = driven_time.new()
  let started =
    login_support.start_on(time:, shared:, database:, change: fn(settings) {
      genesis_prime.with_sitting(
        settings:,
        tables: character_tables.shared(),
        database: pool_config(shared, database),
        read: list.key_find(
          [
            #("GENESIS_RECORD_DIR", sitting_folder),
            #("GENESIS_PLAY_ACCOUNT", "genesis"),
          ],
          _,
        ),
        content: None,
      )
    })
  let client = login_client.sts_connect(login_support.ports(started))
  // The connection opens its recording when the listener accepts it, before it
  // reads the clock; an answer to its first request shows it was accepted, and
  // so a participant the wait covers.
  let answered =
    login_client.ask(
      client:,
      protocol: "Auth",
      command: "LoginStart",
      body: sts_xml.Parent("Request", [
        sts_xml.Text("LoginName", "genesis"),
        sts_xml.Text("NetAddress", "192.168.1.5"),
      ]),
    )
  driven_time.wait_for(
    time:,
    what: "the connection's recording is made",
    condition: fn() {
      simplifile.read_directory(sitting_folder)
      |> result.map(list.any(_, string.ends_with(_, ".jsonl")))
      |> result.unwrap(False)
    },
  )
  let _closed = mug.shutdown(answered.client.socket)
  // The tree's stop ends the connection, so its file has its closing line.
  login_support.stop(started)
  let assert Ok(names) = simplifile.read_directory(sitting_folder)
    as "the server's start made the sitting's folder"
  assert list.contains(names, fixture.file_name)
    as "the fixture of the play account was saved before the first connection"
  let recordings = list.filter(names, string.ends_with(_, ".jsonl"))
  assert list.length(recordings) == 1
    as "the one connection made was recorded, into the folder GENESIS_RECORD_DIR named"
  let assert [name] = recordings
  let assert Ok(text) = simplifile.read(sitting_folder <> "/" <> name)
    as "the recording reads"
  let assert Ok(Recording(header:, ..)) = wire_recording.read(text)
    as "the recording is whole"
  assert header.rule == sts_connection.rule_name as "it is the STS connection's"
}

pub fn the_servers_start_records_nothing_when_the_record_directory_is_not_set_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = login_support.servers_settings()
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  assert genesis_prime.with_sitting(
      settings:,
      tables: character_tables.shared(),
      database: pool_config(shared, database),
      read: list.key_find([], _),
      content: None,
    )
    == settings
    as "the settings are the server's own, with no recorder on any listener"
}

/// How many times the fixture's text names the account, quoted as an insert
/// statement quotes a login name.
fn times_named(text: String, login_name: String) -> Int {
  list.length(string.split(text, "'" <> login_name <> "'")) - 1
}

pub fn a_sitting_saves_every_configured_account_and_refuses_one_the_database_lacks_test() -> Nil {
  use <- owned_test.run(120_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let _inserted =
    content_support.psql(
      database:,
      sql: "insert into account (login_name, srp_salt, srp_verifier, game_account_id) values ('genesis', '\\x01'::bytea, '\\x02'::bytea, '01234567-89ab-cdef-0123-456789abcdef'), ('sitting-bot', '\\x01'::bytea, '\\x02'::bytea, '01234567-89ab-cdef-0123-456789abcdee')",
    )
  let play = #("GENESIS_PLAY_ACCOUNT", "Genesis")
  // Each row: the environment, then what the fixture holds of the play account
  // and of the bot's (the play account and every account of the list, each once), or why the sitting is
  // refused.
  let rows = [
    #([play], Ok(#(1, 0)), "no list: the play account alone"),
    #(
      [play, #("GENESIS_RECORD_ACCOUNTS", "genesis,Sitting-Bot")],
      Ok(#(1, 1)),
      "the play account and the bot's, named in any case",
    ),
    #(
      [play, #("GENESIS_RECORD_ACCOUNTS", "sitting-bot")],
      Ok(#(1, 1)),
      "a list without the play account adds it: the list is extra accounts",
    ),
    #(
      [#("GENESIS_RECORD_ACCOUNTS", "sitting-bot")],
      Ok(#(0, 1)),
      "with no play account set, the list alone is kept",
    ),
    #(
      [play, #("GENESIS_RECORD_ACCOUNTS", "genesis, Genesis ,genesis")],
      Ok(#(1, 0)),
      "a name repeated is saved once",
    ),
    #(
      [play, #("GENESIS_RECORD_ACCOUNTS", "genesis,nobody")],
      Error(
        sitting.FixtureNotSaved(fixture.NoSuchAccount(login_name: "nobody")),
      ),
      "a name the database lacks refuses the sitting",
    ),
    #(
      [play, #("GENESIS_RECORD_ACCOUNTS", "")],
      Error(sitting.EmptyAccountName),
      "an empty list names no account",
    ),
    #(
      [play, #("GENESIS_RECORD_ACCOUNTS", "genesis,,sitting-bot")],
      Error(sitting.EmptyAccountName),
      "an empty entry of the list is refused",
    ),
  ]
  list.each(rows, fn(row) {
    let #(environment, expected, reason) = row
    use folder <- recording_support.in_folder
    let began =
      sitting.begin(
        folder:,
        database: pool_config(shared, database),
        read: list.key_find(environment, _),
      )
    case expected {
      Ok(#(play_times, bot_times)) -> {
        assert began == Ok(Nil) as reason
        let assert Ok(text) =
          simplifile.read(folder <> "/" <> fixture.file_name)
          as "the fixture was saved"
        assert #(times_named(text, "genesis"), times_named(text, "sitting-bot"))
          == #(play_times, bot_times)
          as reason
      }
      Error(failure) -> {
        assert began == Error(failure) as reason
        assert simplifile.is_file(folder <> "/" <> fixture.file_name)
          == Ok(False)
          as "a refused sitting leaves no fixture"
      }
    }
  })
}

pub fn a_fixture_write_that_fails_stops_the_server_before_it_serves_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let _inserted =
    content_support.psql(
      database:,
      sql: "insert into account (login_name, srp_salt, srp_verifier, game_account_id) values ('genesis', '\\x01'::bytea, '\\x02'::bytea, '01234567-89ab-cdef-0123-456789abcdef')",
    )
  let environment = [
    #("GENESIS_RECORD_DIR", folder),
    #("GENESIS_PLAY_ACCOUNT", "genesis"),
  ]
  let path = folder <> "/" <> fixture.file_name
  let assert Ok(Nil) = simplifile.write(path, "-- a fixture already here\n")
    as "a fixture is planted"
  let settings = login_support.servers_settings()
  let refused =
    genesis_prime.try_sitting(
      settings:,
      tables: character_tables.shared(),
      database: pool_config(shared, database),
      read: list.key_find(environment, _),
      content: None,
    )
  let assert Error(reason) = refused
    as "a fixture file already there refuses the sitting, so the server is not started"
  assert string.contains(sitting.describe(reason), path)
    as "the reason names the file the fixture could not be written to"
  assert simplifile.read(path) == Ok("-- a fixture already here\n")
    as "the file already there is never overwritten"
  let missing =
    genesis_prime.try_sitting(
      settings:,
      tables: character_tables.shared(),
      database: pool_config(shared, database),
      read: list.key_find([#("GENESIS_RECORD_DIR", folder <> "/b")], _),
      content: None,
    )
  let assert Error(reason) = missing as "a sitting with no account is refused"
  assert reason == sitting.NoPlayAccount
}

/// The header the recorder writes for the connection of `rule_name`, read back from its file.
fn header_written_by(
  folder folder: String,
  recorder recorder: option.Option(recorder.WireRecorder),
  rule_name rule_name: String,
) -> Header {
  let assert Ok(seed) = seed.from_bytes(<<0:size(256)>>)
    as "32 bytes are a seed"
  let assert Ok(Some(_)) =
    recorder.open_if(
      recorder:,
      rule_name:,
      connection: 1,
      accept_ordinal: 1,
      seed:,
    )
    as "the recording opens"
  let assert Ok(text) =
    simplifile.read(
      folder <> "/" <> recorder.file_name(rule_name:, connection: 1),
    )
    as "the recording's file reads"
  let assert Ok(Recording(header:, ..)) = wire_recording.read_so_far(text)
    as "the recording reads as far as its writer got"
  header
}

const planted_sha =
  "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

const changed_sha =
  "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"

fn plant_import(database database: String, sha256 sha256: String) -> Nil {
  content_support.change(
    database:,
    sql: "insert into content_import (file, sha256, rows, imported_at) values ('spawn.tsv', '"
      <> sha256
      <> "', 77794, now()) on conflict (file) do update set sha256 = excluded.sha256",
  )
}

pub fn a_sitting_records_the_manifest_the_load_read_not_the_database_as_it_stands_when_the_sitting_begins_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let database = database_support.new_database(on: database_support.shared())
  plant_import(database:, sha256: planted_sha)
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
  let assert Some(read_by_the_load) = manifest.of(key)
    as "the load recorded a manifest of the spawn file it read"
  // The import changes after the load and before the sitting begins.
  plant_import(database:, sha256: changed_sha)
  let recorded =
    sitting.recorded(
      settings: login_support.servers_settings(),
      folder:,
      client_build: 16_042,
      tables_digest: "C3D4",
      content: manifest.of(key),
    )
  let header =
    header_written_by(
      folder:,
      recorder: recorded.game.wire_recorder,
      rule_name: game_connection.rule_name,
    )
  assert header.content == Some(read_by_the_load)
    as "the game header holds what the load read"
  let assert Some(Manifest(spawn_sha256:, ..)) = header.content
  assert spawn_sha256 == planted_sha
    as "the digest of the file the load read, not the one the database holds now"
}

pub fn a_sitting_records_the_camp_countdown_and_the_dev_commands_setting_it_ran_with_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let settings = login_support.servers_settings()
  let recorded =
    sitting.recorded(
      settings: server.Settings(
        ..settings,
        game: server.Served(
          ..settings.game,
          settings: connection_state.Settings(
            ..settings.game.settings,
            game: game_settings.GameSettings(
              camp_countdown_ms: 20_000,
              character_slots: 14,
              dev_commands: True,
            ),
          ),
        ),
      ),
      folder:,
      client_build: 16_042,
      tables_digest: "C3D4",
      content: None,
    )
  let game =
    header_written_by(
      folder:,
      recorder: recorded.game.wire_recorder,
      rule_name: game_connection.rule_name,
    )
  assert game.camp_countdown_ms == Some(20_000)
    && game.dev_commands == Some(True)
    && game.character_slots == 14
    as "the game header holds the camp countdown and the dev commands setting beside the slots"
  let sts =
    header_written_by(
      folder:,
      recorder: recorded.login.sts.wire_recorder,
      rule_name: sts_connection.rule_name,
    )
  let auth =
    header_written_by(
      folder:,
      recorder: recorded.login.auth.wire_recorder,
      rule_name: auth_connection.rule_name,
    )
  assert [sts, auth]
    |> list.all(fn(header) {
      header.camp_countdown_ms == None
      && header.dev_commands == None
      && header.content == None
    })
    as "the STS and auth rules write neither setting, so their headers hold none of the new fields"
}
