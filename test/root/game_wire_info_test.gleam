//// The server's answer to the client's 0x0597 on the real tree, played by the scripted client
//// (`game_client`): a character looked up in the registry's world and the store's rows, and the
//// lookup's ends that only the whole server shows (a deadline passed, a close behind a backlog,
//// the server's stop). Expected values come from these places.
//// - The layouts the generated codecs hold (`opcode.0x597`, `opcode.0x599`): result 0 found and
////   1 not found, the first flag 1 for every found character, the offline flag 0 online and 1
////   offline, and a last-online float of 0 or more for an online character and below 0 for an
////   offline one (`opcode.0x599.last_online`).
//// - The rows the tests insert: `character_support.insert_at_level` stores faction 166.
//// - The end of an ask that is not answered: 0x036A reason 8 once the place is saved
////   (`opcode.0x597.no_answer`, `opcode.0x36a`).
//// The store's read is held by a lock on the character table, taken by a connection of a pool of
//// the test's own, so a lookup, a stop or a deadline is exactly at the point the test names:
//// each wait for the lock to hold a statement is for a count the database reports, with a bound
//// no passing test reaches (a lookup that never reaches the store fails by it, naming what did
//// not happen, in place of waiting for the test's deadline).
//// The deadline tests need the node's own clock: the shells count an ask's deadline on it, which
//// the driven clock leaves alone (`ask_deadline_ms` of 1,000 ms below).

import bots/bot_frames
import bots/game_client
import bots/socket_read
import genesis_prime/character/character_name
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/character_info_full_answer.{
  type CharacterInfoFullAnswer, CharacterInfoFullAnswer,
}
import genesis_prime/data/message/character_info_request
import genesis_prime/data/message/disconnect_notice.{
  type DisconnectNotice, DisconnectNotice,
}
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/socket/registry
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/root/server
import gleam/erlang/atom
import gleam/erlang/process
import gleam/list
import gleam/result
import load/load_wait_lock
import mug
import pog
import root/ask_support
import support/character_info_support as info_support
import support/character_support
import support/connection_rule_support as support
import support/content_support
import support/driven_time
import support/event_wait
import support/game_wire_support
import support/login_support
import support/mailbox_support
import support/stop_save_support
import support/table_lock_support
import tools/open_wait
import tools/owned_test

/// How long a wait for the lock to hold a statement may take: the store's read reaches the
/// database in a few milliseconds, so a passing test never nears it.
const reach_bound_ms = 5000

/// Where the player of the stop's rows stands when it is stopped: the position and the rotation
/// its last 0x0637 held.
const moved_to = #(100.5, -20.25, 300.125)

const turned_to = #(1.5, -0.25, 0.5)

// ---- the helpers ----

/// The settings with the ask deadline of the connections cut to 1,000 real milliseconds on the
/// node's clock (a literal, which the real-time rule reads).
fn with_a_short_ask_deadline(settings: server.Settings) -> server.Settings {
  server.Settings(
    ..settings,
    game: server.Served(
      ..settings.game,
      settings: connection_state.Settings(
        ..settings.game.settings,
        ask_deadline_ms: 1000,
      ),
    ),
  )
}

/// The ask deadline the tree's connections run with.
fn deadline_of(started: login_support.Started) -> Int {
  started.settings.game.settings.ask_deadline_ms
}

/// The realm the tree's game server holds, which a request names.
fn realm_of(started: login_support.Started) -> Int {
  started.settings.game.settings.realm_id
}

/// The player of the account `number`, of this name, class and level, in the world: its play is
/// sent and the entry read. The connection, the character's id and the bytes read beyond the
/// entry.
fn in_the_world(
  started started: login_support.Started,
  number number: Int,
  name name: String,
  class_id class_id: Int,
  level level: Int,
) -> #(game_client.Game, Int, BitArray) {
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number:,
      character_name: name,
      class_id:,
      level:,
    )
  game_wire_support.send_play(game:, character_id: character)
  let #(_entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  #(game, character, have)
}

/// The message of a lookup of the character, of kind 1, in the tree's realm.
fn lookup_of(
  started started: login_support.Started,
  character_id character_id: Int,
) -> #(Int, BitArray) {
  #(
    character_info_request.message_id,
    info_support.body_of(request: info_support.request(
      kind: 1,
      realm: realm_of(started),
      character_id:,
    )),
  )
}

/// Waits until the registry holds the folded name's character or no longer does: the group
/// the character joins at its entry, and leaves when its connection ends.
fn await_in_registry(
  started started: login_support.Started,
  name name: String,
  present present: Bool,
) -> Nil {
  let what = case present {
    True -> name <> " is in the registry"
    False -> name <> " is out of the registry"
  }
  event_wait.until(what, fn() {
    result.is_ok(registry.find_named(
      started.settings.registry,
      character_name.fold(name:),
    ))
    == present
  })
}

/// A pool of the test's own for the lock and for the counts of what waits for it: the server's
/// pool holds two connections, and its statements are what the lock holds.
fn lock_pool(started: login_support.Started) -> pog.Connection {
  content_support.connect_with(
    config: pog.Config(
      ..started.settings.pool,
      pool_name: process.new_name("lock_pool"),
      pool_size: 3,
    ),
  )
}

/// Waits until at least `statements` statements of the database wait for a lock, and fails
/// naming `what` when that has not happened `within_ms` of real time after the call.
fn await_waiting(
  pool pool: pog.Connection,
  statements statements: Int,
  within_ms within_ms: Int,
  what what: String,
) -> Nil {
  let limit = ask_support.monotonic_ms() + within_ms
  event_wait.until(what, fn() {
    load_wait_lock.waiting(pool:) >= statements || past(limit:, what:)
  })
}

/// Whether `limit`, a moment of the node's clock, has passed; it fails naming `what` when it
/// has, so a wait that never ends ends the test at once.
fn past(limit limit: Int, what what: String) -> Bool {
  case ask_support.monotonic_ms() > limit {
    True -> panic as { "no passing test waits this long for this: " <> what }
    False -> False
  }
}

/// Shuts the writing side of the client's socket, the half a client that has stopped sending
/// closes: the server's socket reads the end of the stream, and the client still reads.
@external(erlang, "gen_tcp", "shutdown")
fn shutdown(socket: mug.Socket, how: atom.Atom) -> atom.Atom

/// Every frame the server writes until it closes the connection.
fn written_until_the_close(
  game game: game_client.Game,
  have have: BitArray,
) -> List(Frame) {
  open_wait.named("the game server to close the connection", fn() {
    read_to_the_close(game:, have:, written: [])
  })
}

fn read_to_the_close(
  game game: game_client.Game,
  have have: BitArray,
  written written: List(Frame),
) -> List(Frame) {
  case game_client.poll(game:, have:, wait_ms: socket_read.look_ms) {
    Ok(#(frames, have)) ->
      read_to_the_close(game:, have:, written: list.append(written, frames))
    Error(mug.Closed)
    | Error(mug.Econnreset)
    | Error(mug.Econnaborted)
    | Error(mug.Enotconn) -> written
    Error(error) ->
      panic as {
        "the game server's connection failed while a test read to its close: "
        <> mug.describe_error(error)
      }
  }
}

/// The 0x036A frames among these frames, each read back into its reason.
fn notices_in(frames frames: List(Frame)) -> List(DisconnectNotice) {
  bot_frames.decoded(frames, 0x036A, disconnect_notice.decode)
}

// ---- 23. a bot asks and decodes ----

// Whole server: the character info request (0x597) needs the connection, the character, the store and the registry under a listener; no layer below holds the socket's arming, the lock's wait or the registry's removal after a close
pub fn bot_asks_about_its_own_character_and_decodes_the_0x599_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let realm = realm_of(started)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  // The player itself (a Medic of level 9, path 2), a second player in the world (a Warrior of
  // level 5), a character stored and never played (an Esper of level 3, path 1) and an id no
  // row holds.
  let #(zed, zed_id, have) =
    in_the_world(started:, number: 1, name: "Zed Qu", class_id: 4, level: 9)
  let #(ann, ann_id, _ann_have) =
    in_the_world(started:, number: 2, name: "Ann Qu", class_id: 1, level: 5)
  let bob_account =
    AccountId(login_support.insert_other(
      started:,
      login_name: "player3",
      game_account_id: support.guid_of(0x23),
    ))
  let bob_id =
    character_support.insert_at_level(
      pool:,
      account: bob_account,
      name: "Bob Ef",
      class_id: 3,
      path: 1,
      level: 3,
    )
  let unknown_id = 999_999
  await_in_registry(started:, name: "Ann Qu", present: True)
  // One write holds the four lookups, so the answers come in the order asked.
  game_client.send_worlds(
    game: zed,
    messages: list.map([zed_id, ann_id, bob_id, unknown_id], fn(id) {
      lookup_of(started:, character_id: id)
    }),
  )
  let #(frames, _have) =
    game_wire_support.await_settled(
      time:,
      game: zed,
      have:,
      what: "the four 0x0599 answers of the four lookups",
      found: fn(frames) { list.length(info_support.answers_in(frames:)) == 4 },
    )
  let assert [own, online, offline, unknown] = info_support.answers_in(frames:)
  assert own
    == found(
      own,
      realm:,
      id: zed_id,
      name: "Zed Qu",
      class: 4,
      path: 2,
      level: 9,
    )
    as "the player's own character: the stored row's name, faction 166, class 4, path 2 and level 9"
  assert online
    == found(
      online,
      realm:,
      id: ann_id,
      name: "Ann Qu",
      class: 1,
      path: 2,
      level: 5,
    )
    as "a second player in the world: its row's class and level"
  assert offline
    == found(
      offline,
      realm:,
      id: bob_id,
      name: "Bob Ef",
      class: 3,
      path: 1,
      level: 3,
    )
    as "a character stored and never played: its row's class, path and level"
  assert unknown
    == CharacterInfoFullAnswer(
      result: 1,
      realm:,
      character_id: unknown_id,
      name: "",
      faction: 0,
      online: 0,
      path: 0,
      class: 0,
      level: 0,
      offline_flag: 0,
      last_online_days: unknown.last_online_days,
    )
    as "an id no row holds is answered not found, the realm and the id echoed and no name"
  assert own.offline_flag == 0 && online.offline_flag == 0
    as "the two characters in the world are online"
  assert info_support.days_of(answer: own) >=. 0.0
    && info_support.days_of(answer: online) >=. 0.0
    as "an online character's last-online float is 0 or more"
  assert offline.offline_flag == 1
    && info_support.days_of(answer: offline) <. 0.0
    as "the stored character is offline: the offline flag and a float below 0"
  game_client.close(game: ann)
  game_client.close(game: zed)
  login_support.stop(started)
}

/// What the 0x0599 of a found character holds: the row's fields, the first flag 1, and the
/// online state `answer` itself carries, which the test asserts on its own.
fn found(
  answer answer: CharacterInfoFullAnswer,
  realm realm: Int,
  id id: Int,
  name name: String,
  class class: Int,
  path path: Int,
  level level: Int,
) -> CharacterInfoFullAnswer {
  CharacterInfoFullAnswer(
    result: 0,
    realm:,
    character_id: id,
    name:,
    faction: 166,
    online: 1,
    path:,
    class:,
    level:,
    offline_flag: answer.offline_flag,
    last_online_days: answer.last_online_days,
  )
}

// ---- 11. the registry decides ----

// Whole server: the character info request (0x597) needs the connection, the character, the store and the registry under a listener; no layer below holds the socket's arming, the lock's wait or the registry's removal after a close
pub fn registry_decides_online_not_the_stored_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let #(zed, _zed_id, have) =
    in_the_world(started:, number: 1, name: "Zed Qu", class_id: 4, level: 9)
  let #(ann, ann_id, _ann_have) =
    in_the_world(started:, number: 2, name: "Ann Qu", class_id: 1, level: 5)
  await_in_registry(started:, name: "Ann Qu", present: True)
  game_client.send_worlds(game: zed, messages: [
    lookup_of(started:, character_id: ann_id),
  ])
  let #(first, have) =
    game_wire_support.await_settled(
      time:,
      game: zed,
      have:,
      what: "the 0x0599 for Ann while she is in the world",
      found: fn(frames) { info_support.answers_in(frames:) != [] },
    )
  let during = info_support.the_answer_in(frames: first)
  assert during.name == "Ann Qu" && during.offline_flag == 0
    as "a character in the world is online"
  assert info_support.days_of(answer: during) >=. 0.0
    as "and its last-online float is 0 or more"
  // The stored row is the same before and after: only the registry changes.
  game_client.close(game: ann)
  await_in_registry(started:, name: "Ann Qu", present: False)
  game_client.send_worlds(game: zed, messages: [
    lookup_of(started:, character_id: ann_id),
  ])
  let #(second, _have) =
    game_wire_support.await_settled(
      time:,
      game: zed,
      have:,
      what: "the 0x0599 for Ann after she left",
      found: fn(frames) { info_support.answers_in(frames:) != [] },
    )
  let after = info_support.the_answer_in(frames: second)
  assert after.name == "Ann Qu" && after.result == 0
    as "the character is still found: its row did not change"
  assert after.offline_flag == 1 && info_support.days_of(answer: after) <. 0.0
    as "after it left the world it is offline"
  game_client.close(game: zed)
  login_support.stop(started)
}

// ---- 13. a late answer ----

// Whole server: the character info request (0x597) needs the connection, the character, the store and the registry under a listener; no layer below holds the socket's arming, the lock's wait or the registry's removal after a close
pub fn late_answer_after_the_deadline_sends_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: with_a_short_ask_deadline)
  let #(zed, zed_id, have) =
    in_the_world(started:, number: 1, name: "Zed Qu", class_id: 4, level: 9)
  let locks = lock_pool(started)
  let lock = table_lock_support.lock_table(pool: locks, table: "character")
  game_client.send_worlds(game: zed, messages: [
    lookup_of(started:, character_id: zed_id),
  ])
  await_waiting(
    pool: locks,
    statements: 1,
    within_ms: reach_bound_ms,
    what: "the lookup's read waits for the character table's lock",
  )
  await_waiting(
    pool: locks,
    statements: 2,
    within_ms: deadline_of(started) + reach_bound_ms,
    what: "the save of the place, which the end of the unanswered lookup makes, waits for the lock",
  )
  table_lock_support.release_lock(lock)
  let written = written_until_the_close(game: zed, have:)
  assert info_support.answers_in(frames: written) == []
    as "the answer the store gave after the deadline is dropped: no 0x0599 is written, before the end or after it (asking.gleam drops a late answer)"
  assert notices_in(frames: written)
    == [DisconnectNotice(reason: LostUserServer)]
    as "an unanswered lookup ends the connection with 0x036A reason 8, once, the client never asking again (opcode.0x597.no_answer)"
  game_client.close(game: zed)
  login_support.stop(started)
}

// ---- 17. a close behind a backlog ----

// Whole server: the character info request (0x597) needs the connection, the character, the store and the registry under a listener; no layer below holds the socket's arming, the lock's wait or the registry's removal after a close
pub fn close_behind_a_lookup_backlog_ends_after_the_lookup_in_flight_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let #(zed, zed_id, have) =
    in_the_world(started:, number: 1, name: "Zed Qu", class_id: 4, level: 9)
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "the game listener holds the one connection"
  let locks = lock_pool(started)
  let lock = table_lock_support.lock_table(pool: locks, table: "character")
  game_client.send_worlds(
    game: zed,
    messages: list.repeat(lookup_of(started:, character_id: zed_id), 100),
  )
  await_waiting(
    pool: locks,
    statements: 1,
    within_ms: reach_bound_ms,
    what: "the first lookup's read waits for the character table's lock",
  )
  assert shutdown(zed.socket, atom.create("write")) == atom.create("ok")
    as "the client shut the writing side of its socket"
  // The close must reach the connection's port while the first lookup is in flight: the socket
  // is armed again during an ask, or its port sees no close until the 99 frames behind are read.
  // The ask's wait does not select the `tcp_closed` message; it stays in the mailbox.
  let limit = ask_support.monotonic_ms() + reach_bound_ms
  event_wait.until(
    "the client's close reaches the connection's mailbox while its first lookup is in flight",
    fn() {
      mailbox_support.tagged(connection, atom.create("tcp_closed")) == 1
      || past(
        limit:,
        what: "the client's close reached the connection while its first lookup was in flight",
      )
    },
  )
  table_lock_support.release_lock(lock)
  let written = written_until_the_close(game: zed, have:)
  // The armed socket that saw the close closed its port (gen_tcp's exit_on_close, on by default),
  // so the connection ends at its first write that fails as closed, the one of the lookup in
  // flight. The assertion allows that lookup's one reply; the 99 behind it are never asked.
  assert list.length(info_support.answers_in(frames: written)) <= 1
    as "the close ends the connection after the one lookup in flight, not after the 100 (the backlog's 99 are not answered)"
  login_support.stop(started)
}

// ---- 19. the server's stop during a lookup ----

/// Where the server's stop comes: while the read still runs, or after the deadline has passed
/// and the end of the unanswered lookup is saving the place.
type Stop {
  WhileTheReadRuns
  WhileTheDeadlineRuns
}

// Whole server: the character info request (0x597) needs the connection, the character, the store and the registry under a listener; no layer below holds the socket's arming, the lock's wait or the registry's removal after a close
pub fn server_stop_during_a_lookup_saves_the_place_test() -> Nil {
  use <- owned_test.run(60_000)
  stopped_during_a_lookup(WhileTheReadRuns)
  stopped_during_a_lookup(WhileTheDeadlineRuns)
}

/// A player that moved asks about itself while the character table is locked, the tree is
/// stopped at the point `stop` names, and the lock is released after the connection has taken
/// the stop's exit (its wait for the store's worker goes on past the exit): the connection tells
/// the client reason 8 once, writes no answer, and the place the client last sent is saved.
fn stopped_during_a_lookup(stop: Stop) -> Nil {
  let time = driven_time.new()
  let started = case stop {
    WhileTheReadRuns -> login_support.start(time:)
    WhileTheDeadlineRuns ->
      login_support.start_with(time:, change: with_a_short_ask_deadline)
  }
  let #(zed, zed_id, have) =
    in_the_world(started:, number: 1, name: "Zed Qu", class_id: 4, level: 9)
  game_wire_support.send_move(
    game: zed,
    position: moved_to,
    rotation: turned_to,
  )
  let locks = lock_pool(started)
  let lock = table_lock_support.lock_table(pool: locks, table: "character")
  game_client.send_worlds(game: zed, messages: [
    lookup_of(started:, character_id: zed_id),
  ])
  await_waiting(
    pool: locks,
    statements: 1,
    within_ms: reach_bound_ms,
    what: "the lookup's read waits for the character table's lock",
  )
  case stop {
    WhileTheReadRuns -> Nil
    WhileTheDeadlineRuns ->
      await_waiting(
        pool: locks,
        statements: 2,
        within_ms: deadline_of(started) + reach_bound_ms,
        what: "the save of the place, which the end of the unanswered lookup makes, waits for the lock",
      )
  }
  stop_save_support.stop_then_release(started:, lock:)
  let written = written_until_the_close(game: zed, have:)
  assert info_support.answers_in(frames: written) == []
    as "the lookup's answer is not written once the stop or the deadline has ended the connection"
  assert notices_in(frames: written)
    == [DisconnectNotice(reason: LostUserServer)]
    as "0x1400168a0: reason 8, told once, the server's own end"
  let saved = character_support.place_row(pool: locks, character_id: zed_id)
  assert saved.position == moved_to && saved.rotation == turned_to
    as "the place the client last sent is saved, though the stop or the deadline came during the lookup"
  game_client.close(game: zed)
}
