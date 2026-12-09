//// The friendship add gate: how long a connection that sends a backlog of ignore and rival adds
//// (0x03B4) takes to have each answered, alone and among many connections.
////
//// ```
//// gleam run -m load/load_friendship             the accounts are `load-0` up to `load-51`
//// gleam run -m load/load_friendship -- 152      the accounts start at `load-152`
//// ```
////
//// A run's accounts are numbered from its first number. The 100 targets are named from the
//// numbers after its accounts' (a character name is made from a number), so a second run on
//// the same database starts at the number the last run printed at its end: a lower number
//// gives a player the name of an earlier run's target, and its character is refused.
////
//// The environment and the two nodes are `load/load_run`'s. The server's settings give an account 12
//// character slots (it has 2 unless `GENESIS_CHARACTER_SLOTS` says more), so nine accounts create the
//// 100 targets, never played, so every target is offline. Then each row's players are fresh accounts
//// that create a character and enter the world, so no row starts with a list another row filled.
////
//// ```
////  this node (the client)                              peer node (the server)
////   one write: N x 0x038C(0x03B4)  ── socket ───────▶   connection: one ask at a time
////   a ping and a chat line, sent right after           ──▶ the store's find, then its write
////   the write (rows 1 and 5)       ◀── reads ──        0x03B5, 0x03CB or 0x03C4 for each add
//// ```
////
//// - Row 1: one connection, 100 ignore adds of 100 distinct names in one write, a ping and a chat line.
//// - Row 2: 10 connections, each 100 adds at once. Row 3: 30 connections, the same.
//// - Row 4: one connection alternates a removal by name and an add of one name for 60 seconds,
////   an ask every few milliseconds, so the rate (`alternate_pause_ms`) does not end it. A
////   connection that ends stops the row, and the run goes on to row 5.
//// - Row 5: the largest backlog the limits allow in one write: 100 rival adds, 100 ignore adds
////   over them (each changes a held rival's type) and the rest repeats of a held ignore name.
//// A time is read from the socket as the client's process takes each read, in milliseconds from
//// just before the write; the frames of one read share its time. Rows 1 to 3 are judged
//// right after row 3 and the verdict ends the run after row 5, so rows 4 and 5 print after a
//// judged failure.

import argv
import bots/frame_reader
import bots/friend_bot
import bots/game_client.{type Game}
import bots/login_client.{type Ports}
import genesis_prime
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/disconnect_notice
import genesis_prime/data/message/disconnect_reason.{type DisconnectReason}
import genesis_prime/data/message/friendship_added
import genesis_prime/data/message/friendship_removed
import genesis_prime/data/message/friendship_result
import genesis_prime/data/message/friendship_type_changed
import genesis_prime/platform/game_settings
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import genesis_prime/root/server.{type Settings}
import gleam/bit_array
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import load/load_judged.{Judged}
import load/load_player.{type Account}
import load/load_run
import load/load_step
import load/load_wait_lock
import mug
import pog

/// How a burst's reading ended before it was settled.
pub type Ending {
  /// The socket closed, or a read of it failed, with the reason the socket gave.
  Closed(why: String)
  /// The server wrote 0x036A, which tells the client it is being disconnected.
  Disconnected(reason: DisconnectReason)
  /// A read waited `after_ms` milliseconds and got no frame, with the socket still open.
  TimedOut(after_ms: Int)
}

/// One frame the server wrote, or the end of the connection, as the burst reads it.
pub type Read {
  /// 0x03B5, the answer of an add: read at this many milliseconds from the write.
  Added(at_ms: Int)
  /// 0x03CB, the answer of an add that changed the type of a held entry.
  Retyped(at_ms: Int)
  /// 0x03C3, the answer of a removal.
  Removed(at_ms: Int)
  /// 0x03C4, the refusal of an add, with its result number.
  Refused(at_ms: Int, result: Int)
  /// The pong of the ping.
  Ponged(at_ms: Int)
  /// 0x01C2 or 0x01D3, the answer of the chat line.
  ChatAnswered(at_ms: Int)
  /// Any other frame.
  Other
  /// The connection ended.
  Ended(by: Ending)
}

/// What the client read of the server in one burst: the time of each 0x03B5 (an answer), the
/// retypes, the removals, the result of each refusal, the time of the last read that settled an
/// ask, the times of the pong and of the chat answer, the other frames, and how the burst's
/// reading ended.
pub type Heard {
  Heard(
    answers: List(Int),
    retyped: Int,
    removed: Int,
    refused: List(Int),
    last_ms: Int,
    pong_ms: Option(Int),
    chat_ms: Option(Int),
    others: Int,
    ended: Option(Ending),
  )
}

/// A burst that has read nothing.
pub fn nothing_heard() -> Heard {
  Heard(
    answers: [],
    retyped: 0,
    removed: 0,
    refused: [],
    last_ms: 0,
    pong_ms: None,
    chat_ms: None,
    others: 0,
    ended: None,
  )
}

/// What the burst has read once it has read `read`. The first end is the connection's.
pub fn take(heard heard: Heard, read read: Read) -> Heard {
  case read {
    Added(at_ms:) ->
      Heard(..heard, answers: [at_ms, ..heard.answers], last_ms: at_ms)
    Retyped(at_ms:) ->
      Heard(..heard, retyped: heard.retyped + 1, last_ms: at_ms)
    Removed(at_ms:) ->
      Heard(..heard, removed: heard.removed + 1, last_ms: at_ms)
    Refused(at_ms:, result:) ->
      Heard(..heard, refused: [result, ..heard.refused], last_ms: at_ms)
    Ponged(at_ms:) -> Heard(..heard, pong_ms: Some(at_ms))
    ChatAnswered(at_ms:) -> Heard(..heard, chat_ms: Some(at_ms))
    Other -> Heard(..heard, others: heard.others + 1)
    Ended(by:) -> Heard(..heard, ended: option.or(heard.ended, Some(by)))
  }
}

/// How many of the burst's asks the server answered, with an add, a retype, a removal or a
/// refusal.
pub fn settled(heard heard: Heard) -> Int {
  list.length(heard.answers)
  + heard.retyped
  + heard.removed
  + list.length(heard.refused)
}

/// How many of `asked` asks no answer was read for.
pub fn lost(heard heard: Heard, asked asked: Int) -> Int {
  int.max(0, asked - settled(heard:))
}

/// The most bytes a connection holds untaken (`client_connection.held_limit`): one whole frame
/// at the client's limit and one read.
fn held_limit_bytes() -> Int {
  frame.size_limit + frame.read_limit
}

/// The rate's burst, in frames (`genesis_prime.gleam`).
const rate_burst_frames = 6300

/// The longest an add of rows 1 to 3 may take to be answered, in milliseconds from the write: a
/// guess of this project's, under the 5,000 ms an ask is given (`ask_deadline_ms` in
/// `genesis_prime.gleam`) and far over the 105 to 347 ms the last answer took in the first runs.
const answer_limit_ms = 2000

/// The adds one connection sends in rows 1 to 3.
const adds_per_connection = 100

/// The accounts that hold the targets, and the character slots each has in this run's server
/// (`with_slots`).
const target_accounts = 9

const characters_per_account = 12

/// The connections of rows 2 and 3.
const small_crowd = 10

const large_crowd = 30

/// The fresh accounts the five rows play: one each in rows 1, 4 and 5, and the crowds of rows 2
/// and 3.
const players_needed = 43

/// How long row 4 alternates, in milliseconds.
const alternate_ms = 60_000

/// How long row 4 waits after each ask's answer, in milliseconds. An ask is one frame, and the
/// rate refills 600 frames a second (`game_rate` in `genesis_prime.gleam`), so the wait keeps the
/// asks under it: the first runs of this row asked as fast as the answers came, and the rate ended
/// the connection.
const alternate_pause_ms = 4

/// How long the client waits for the server to write before it gives a burst up, in
/// milliseconds.
const listen_ms = 30_000

/// How long a player is given to enter the world with 30 others at once, in milliseconds.
const enter_ms = 120_000

/// The client's number for a kind of entry (`lua.FriendshipLib.CharacterFriendshipType`).
const ignore = 1

const rival = 3

/// The number of the ping, and the id of the chat line the client keeps its slot by.
const ping_number = 7

const chat_line_id = 1

/// What one burst came to: the login name of the account that sent it, what it read, how many
/// asks it sent, and when its writes ended.
pub type Burst {
  Burst(
    login_name: String,
    heard: Heard,
    asked: Int,
    write_ms: Int,
    ping_sent_ms: Option(Int),
    chat_sent_ms: Option(Int),
  )
}

/// A player with its character in the world: its account's login name, its game connection, the
/// auth connection that goes with it and the bytes the entry's read kept.
type Player {
  Player(login_name: String, game: Game, auth: mug.Socket, have: BitArray)
}

/// The settings on free ports, with the characters an account may have raised from the base 2
/// (`game_settings.client_base_character_slots`) to `characters_per_account`, so nine accounts
/// hold the 100 targets.
fn with_slots(settings: Settings) -> Settings {
  let settings = load_run.on_free_ports(settings)
  let game = settings.game
  server.Settings(
    ..settings,
    game: server.Served(
      ..game,
      settings: connection_state.Settings(
        ..game.settings,
        game: game_settings.GameSettings(
          ..game.settings.game,
          character_slots: characters_per_account,
        ),
      ),
    ),
  )
}

pub fn main() -> Nil {
  let first = case argv.load().arguments {
    [] -> 0
    [number] ->
      case int.parse(number) {
        Ok(first) -> first
        Error(Nil) -> panic as "the argument is the number of the first account"
      }
    _ -> panic as "the only argument is the number of the first account"
  }
  load_run.start_clients()
  let peer = load_run.start_peer()
  let started =
    load_wait_lock.expect(
      pog.start(genesis_prime.pool()),
      "the pool for the accounts started",
    )
  let #(holders, players) =
    load_player.accounts(first:, count: target_accounts + players_needed)
    |> list.split(target_accounts)
  load_player.seed(pool: started.data, accounts: list.append(holders, players))
  let settings =
    load_run.in_peer(peer, fn() {
      load_run.start_server_with(change: with_slots)
    })
  let ports = load_run.in_peer(peer, fn() { load_run.ports_of(settings) })
  // The targets are named as accounts from `load-N` on are, past the players' own.
  let names =
    load_player.accounts(
      first: first + target_accounts + players_needed,
      count: target_accounts * characters_per_account,
    )
    |> list.map(fn(account) { account.character_name })
    |> list.take(adds_per_connection)
  create_targets(holders:, names:, ports:)
  let #(row_one, players) = list.split(players, 1)
  let #(row_two, players) = list.split(players, small_crowd)
  let #(row_three, players) = list.split(players, large_crowd)
  let #(row_four, row_five) = list.split(players, 1)
  io.println(
    "row 1: 100 ignore adds of 100 names on one connection, then a ping and a chat line:",
  )
  let row_one =
    one_connection(
      account: only(row_one),
      ports:,
      asking: adds(names, ignore),
      others: True,
    )
  report(bursts: [row_one])
  io.println("row 2: 10 connections, each with 100 ignore adds:")
  let row_two = crowd(accounts: row_two, ports:, asking: adds(names, ignore))
  report(bursts: row_two)
  io.println("row 3: 30 connections, each with 100 ignore adds:")
  let row_three =
    crowd(accounts: row_three, ports:, asking: adds(names, ignore))
  report(bursts: row_three)
  use <-
    judge_rows(bursts: [row_one, ..list.append(row_two, row_three)], then: _)
  io.println(
    "row 4: one connection alternates a removal and an add of one name for 60 seconds:",
  )
  alternate(account: only(row_four), ports:, name: first_of(names))
  io.println(
    "row 5: the largest backlog the limits allow, then a ping and a chat line:",
  )
  report(bursts: [largest(account: only(row_five), ports:, names:)])
  load_run.stop_peer(peer)
  let next = int.to_string(next_first(first:, names:))
  io.println(
    "the next run on this database starts at "
    <> next
    <> ": gleam run -m load/load_friendship -- "
    <> next,
  )
}

/// The number the next run on the same database starts at: past the accounts of a run that
/// started at `first` (its players' and the target holders') and the character names the run
/// made with the numbers after them, one for each of the `names` of the targets.
fn next_first(first first: Int, names names: List(String)) -> Int {
  first + target_accounts + players_needed + list.length(names)
}

/// What rows 1 to 3 together say: every add of every connection was answered with 0x03B5 on a
/// connection that stayed open, so none was refused, retyped or lost to a close, and the
/// longest answer read was within `answer_limit_ms`. The verdict's lines are printed at once,
/// `rest` (rows 4 and 5) runs after them, and the verdict is required last, so a close in a
/// later row cannot hide it and a failing verdict still ends the run with exit 1.
fn judge_rows(bursts bursts: List(Burst), then rest: fn() -> Nil) -> Nil {
  let verdict =
    load_judged.judge(
      judged: [
        Judged(
          event: load_judged.AddsAnswered,
          count: answered_on_open(bursts:),
          minimum: int.sum(list.map(bursts, fn(burst) { burst.asked })),
        ),
      ],
      conditions: [
        load_judged.answers_within_limit(
          longest_ms: list.flat_map(bursts, fn(burst) { burst.heard.answers })
            |> list.reduce(int.max)
            |> option.from_result,
          limit_ms: answer_limit_ms,
        ),
      ],
    )
  list.each(verdict.lines, io.println)
  rest()
  load_judged.require(verdict: verdict)
}

/// How many 0x03B5 answers the judged count takes: those of the connections that stayed open. A
/// connection that was closed or disconnected drops all its answers from the count. One whose
/// read timed out (a late pong or chat line, with the socket still open) keeps them, and the
/// count falls short of the asks if an add was not answered.
pub fn answered_on_open(bursts bursts: List(Burst)) -> Int {
  let open =
    list.filter(bursts, fn(burst) {
      case burst.heard.ended {
        None | Some(TimedOut(..)) -> True
        Some(Closed(..)) | Some(Disconnected(..)) -> False
      }
    })
  int.sum(list.map(open, fn(burst) { list.length(burst.heard.answers) }))
}

fn only(accounts: List(Account)) -> Account {
  load_wait_lock.expect(
    list.first(accounts),
    "the row has the account of its one connection",
  )
}

fn first_of(names: List(String)) -> String {
  load_wait_lock.expect(list.first(names), "a target was named")
}

/// The adds of the `names`, each of the kind `friendship_type`, in an empty realm name (this
/// realm), as the world messages the client sends.
fn adds(names: List(String), friendship_type: Int) -> List(#(Int, BitArray)) {
  list.map(names, fn(name) {
    friend_bot.add_message(name:, realm_name: "", friendship_type:, note: "")
  })
}

/// Creates the target characters over the wire, `characters_per_account` to an account, and
/// leaves them offline.
fn create_targets(
  holders holders: List(Account),
  names names: List(String),
  ports ports: Ports,
) -> Nil {
  list.zip(holders, list.sized_chunk(names, characters_per_account))
  |> list.each(fn(holder) {
    let #(game, auth) = load_player.log_in(account: holder.0, ports:)
    load_player.list_characters(game)
    list.each(holder.1, fn(name) {
      let _character_id =
        load_player.create_character(
          game:,
          name:,
          creation_id: load_player.warrior_creation_id,
          labels: load_player.exile_labels,
        )
      Nil
    })
    game_client.close(game:)
    let _closed = mug.shutdown(auth)
    Nil
  })
}

/// The player's game connection with its character in the world and the auth connection that
/// goes with it. A frame the server still writes after the entry's last message (0x01BC) is
/// taken here, so a burst's count of other frames is its own; no message ends those writes,
/// so this waits for the time, not an event, and what it waits for is not measured.
fn enter(account account: Account, ports ports: Ports) -> Player {
  let #(game, auth, _character_id, kept) = load_player.enter(account:, ports:)
  process.sleep(1000)
  let #(_late, have) = game_client.drain(game:, have: kept)
  Player(login_name: account.login_name, game:, auth:, have:)
}

fn leave(player player: Player) -> Nil {
  game_client.close(game: player.game)
  let _closed = mug.shutdown(player.auth)
  Nil
}

/// One fresh player's burst of `asking`, with a ping and a chat line right after it when `others`.
fn one_connection(
  account account: Account,
  ports ports: Ports,
  asking asking: List(#(Int, BitArray)),
  others others: Bool,
) -> Burst {
  let player = enter(account:, ports:)
  let burst = burst(player:, asking:, others:)
  leave(player:)
  burst
}

/// The bursts of fresh players, each of `asking`, that all start at once: each player enters the
/// world in a process of its own and waits there for the go, so no burst starts while another
/// player is still entering. A player's process may only receive on a subject it made, so each
/// sends its own go subject to this one before it waits.
fn crowd(
  accounts accounts: List(Account),
  ports ports: Ports,
  asking asking: List(#(Int, BitArray)),
) -> List(Burst) {
  let ready = process.new_subject()
  let done = process.new_subject()
  list.each(accounts, fn(account) {
    process.spawn(fn() {
      let player = enter(account:, ports:)
      let go = process.new_subject()
      process.send(ready, go)
      load_wait_lock.expect(
        process.receive(go, within: enter_ms),
        "the players were all in the world",
      )
      process.send(done, burst(player:, asking:, others: False))
      leave(player:)
    })
  })
  let goes =
    list.map(accounts, fn(_account) {
      load_wait_lock.expect(
        process.receive(ready, within: enter_ms),
        "a player entered the world",
      )
    })
  list.each(goes, fn(go) { process.send(go, Nil) })
  list.map(accounts, fn(_account) {
    load_wait_lock.expect(
      process.receive(done, within: listen_ms + enter_ms),
      "a connection's burst ended",
    )
  })
}

/// Writes the asks in one socket write, then the ping and the chat line when `others`
/// says so, and reads until the burst is settled.
fn burst(
  player player: Player,
  asking asking: List(#(Int, BitArray)),
  others others: Bool,
) -> Burst {
  let game = player.game
  let asked = list.length(asking)
  let begin_ms = runtime.now().monotonic_ms
  game_client.send_worlds(game:, messages: asking)
  let write_ms = runtime.now().monotonic_ms - begin_ms
  let #(ping_sent_ms, chat_sent_ms) = case others {
    True -> {
      game_client.send_ping(game:, number: ping_number)
      let ping_sent_ms = runtime.now().monotonic_ms - begin_ms
      game_client.say(game:, text: "hello", chat_message_id: chat_line_id)
      #(Some(ping_sent_ms), Some(runtime.now().monotonic_ms - begin_ms))
    }
    False -> #(None, None)
  }
  let #(heard, _rest) =
    listen(
      game:,
      have: player.have,
      begin_ms:,
      asked:,
      others:,
      heard: nothing_heard(),
    )
  Burst(
    login_name: player.login_name,
    heard:,
    asked:,
    write_ms:,
    ping_sent_ms:,
    chat_sent_ms:,
  )
}

/// One ask of row 4: sends `asking` and reads until the server has answered it or the
/// connection ended, and gives what it read (the time of the answer is in milliseconds from the
/// write, or the ending) and the bytes beyond the last whole frame. A connection that ends is an
/// ending in what it read, as in a burst, and never a crash.
pub fn ask_once(
  game game: Game,
  have have: BitArray,
  asking asking: #(Int, BitArray),
) -> #(Heard, BitArray) {
  let begin_ms = runtime.now().monotonic_ms
  game_client.send_world(game:, message_id: asking.0, body: asking.1)
  listen(
    game:,
    have:,
    begin_ms:,
    asked: 1,
    others: False,
    heard: nothing_heard(),
  )
}

/// Reads the socket until the burst is settled, or the server stops writing or ends the
/// connection, and gives what it read and the bytes beyond the last whole frame.
fn listen(
  game game: Game,
  have have: BitArray,
  begin_ms begin_ms: Int,
  asked asked: Int,
  others others: Bool,
  heard heard: Heard,
) -> #(Heard, BitArray) {
  let others_heard =
    !others || { heard.pong_ms != None && heard.chat_ms != None }
  case heard.ended, settled(heard:) >= asked && others_heard {
    Some(_), _ | None, True -> #(heard, have)
    None, False ->
      case mug.receive(game.socket, timeout_milliseconds: listen_ms) {
        Ok(more) -> {
          let at_ms = runtime.now().monotonic_ms - begin_ms
          let #(outers, rest) =
            load_wait_lock.expect(
              frame_reader.decode(received: <<have:bits, more:bits>>),
              "the server wrote bytes that are frames",
            )
          let heard =
            list.fold(outers, heard, fn(heard, outer) {
              take(heard:, read: read_of(game:, outer:, at_ms:))
            })
          listen(game:, have: rest, begin_ms:, asked:, others:, heard:)
        }
        Error(mug.Timeout) -> #(
          take(heard:, read: Ended(by: TimedOut(after_ms: listen_ms))),
          have,
        )
        Error(error) -> #(
          take(heard:, read: Ended(by: Closed(why: mug.describe_error(error)))),
          have,
        )
      }
  }
}

/// What one frame the server wrote is, read at `at_ms`.
fn read_of(game game: Game, outer outer: Frame, at_ms at_ms: Int) -> Read {
  case outer.message_id {
    0x0001 -> Ponged(at_ms:)
    _ -> {
      let inner = game_client.in_the_game_wrapper(outer:, cipher: game.cipher)
      case inner.message_id {
        id if id == friendship_added.message_id -> Added(at_ms:)
        id if id == friendship_type_changed.message_id -> Retyped(at_ms:)
        id if id == friendship_removed.message_id -> Removed(at_ms:)
        id if id == friendship_result.message_id ->
          Refused(
            at_ms:,
            result: load_wait_lock.expect(
              friendship_result.decode(inner.body),
              "0x03C4 decodes",
            ).result,
          )
        id if id == disconnect_notice.message_id ->
          Ended(by: Disconnected(
            reason: load_wait_lock.expect(
              disconnect_notice.decode(inner.body),
              "0x036A decodes",
            ).reason,
          ))
        // 0x01C2 accepts the line, 0x01D3 refuses it.
        0x01C2 | 0x01D3 -> ChatAnswered(at_ms:)
        _ -> Other
      }
    }
  }
}

/// What row 4 came to: how many asks it made, how many of them the server did not answer as
/// asked, the longest answer it read in milliseconds, and how its connection ended, if it did.
type Alternated {
  Alternated(asks: Int, unanswered: Int, longest_ms: Int, ended: Option(Ending))
}

/// Row 4: a fresh player alternates an add of `name` and its removal by name until
/// `alternate_ms` has passed, each ask read until its answer, and prints how many asks it made,
/// how many a second, the longest answer and how many were not answered as asked. A connection
/// that ends stops the row, which prints how, and the run goes on to row 5.
fn alternate(
  account account: Account,
  ports ports: Ports,
  name name: String,
) -> Nil {
  let player = enter(account:, ports:)
  let begin_ms = runtime.now().monotonic_ms
  let alternated =
    alternating(
      player:,
      adding: friend_bot.add_message(
        name:,
        realm_name: "",
        friendship_type: ignore,
        note: "",
      ),
      removing: friend_bot.remove_by_name_message(
        name:,
        realm_name: "",
        friendship_type: ignore,
      ),
      until_ms: begin_ms + alternate_ms,
      asks: 0,
      unanswered: 0,
      longest_ms: 0,
    )
  let took_ms = runtime.now().monotonic_ms - begin_ms
  let tenths = took_ms * 10 / alternated.asks
  io.println(
    "  "
    <> int.to_string(alternated.asks)
    <> " asks in "
    <> int.to_string(took_ms)
    <> " ms: one ask every "
    <> int.to_string(tenths / 10)
    <> "."
    <> int.to_string(tenths % 10)
    <> " ms (a pause of "
    <> int.to_string(alternate_pause_ms)
    <> " ms after each answer, plus the answer's round trip); the longest answer took "
    <> int.to_string(alternated.longest_ms)
    <> " ms; "
    <> int.to_string(alternated.unanswered)
    <> " not answered as asked",
  )
  case alternated.ended {
    Some(ending) ->
      io.println(
        "  the connection of "
        <> player.login_name
        <> " ended after "
        <> int.to_string(alternated.asks)
        <> " asks: "
        <> describe(ending),
      )
    None -> Nil
  }
  leave(player:)
}

fn alternating(
  player player: Player,
  adding adding: #(Int, BitArray),
  removing removing: #(Int, BitArray),
  until_ms until_ms: Int,
  asks asks: Int,
  unanswered unanswered: Int,
  longest_ms longest_ms: Int,
) -> Alternated {
  let start_ms = runtime.now().monotonic_ms
  case start_ms >= until_ms {
    True -> Alternated(asks:, unanswered:, longest_ms:, ended: None)
    False -> {
      let is_add = asks % 2 == 0
      let #(heard, have) =
        ask_once(game: player.game, have: player.have, asking: case is_add {
          True -> adding
          False -> removing
        })
      let answered = case is_add {
        True -> heard.answers != []
        False -> heard.removed > 0
      }
      let took_ms = runtime.now().monotonic_ms - start_ms
      let asks = asks + 1
      let unanswered = case answered {
        True -> unanswered
        False -> unanswered + 1
      }
      // An ask the server never answered has no answer time.
      let longest_ms = case settled(heard:) {
        0 -> longest_ms
        _ -> int.max(longest_ms, took_ms)
      }
      case heard.ended {
        Some(_) ->
          Alternated(asks:, unanswered:, longest_ms:, ended: heard.ended)
        None -> {
          process.sleep(alternate_pause_ms)
          alternating(
            player: Player(..player, have:),
            adding:,
            removing:,
            until_ms:,
            asks:,
            unanswered:,
            longest_ms:,
          )
        }
      }
    }
  }
}

/// Row 5: the most whole add frames that fit the bytes a connection holds untaken, or the
/// rate's burst, the fewer, in one write: the rival adds of the `names`, the ignore adds of the
/// same names (each over a held rival, so each changes its type) and then repeats of the
/// ignore adds of the names in turn (each is refused, as the entry is held).
fn largest(
  account account: Account,
  ports ports: Ports,
  names names: List(String),
) -> Burst {
  let player = enter(account:, ports:)
  let #(message_id, body) =
    friend_bot.add_message(
      name: first_of(names),
      realm_name: "",
      friendship_type: ignore,
      note: "",
    )
  let bytes =
    bit_array.byte_size(game_client.client_bytes(
      message_id: 0x038C,
      body: game_client.world_message_body(message_id:, body:),
      cipher: player.game.cipher,
    ))
  let by_bytes = held_limit_bytes() / bytes
  let most = int.min(rate_burst_frames, by_bytes)
  io.println(
    "  an add is "
    <> int.to_string(bytes)
    <> " bytes on the wire; the largest backlog the limits allow is "
    <> int.to_string(most)
    <> " (the held bytes allow "
    <> int.to_string(by_bytes)
    <> ", the rate's burst "
    <> int.to_string(rate_burst_frames)
    <> ")",
  )
  let ignores = adds(names, ignore)
  let asking =
    list.flatten([
      adds(names, rival),
      ignores,
      list.flatten(list.repeat(ignores, most / adds_per_connection + 1)),
    ])
    |> list.take(most)
  let burst = burst(player:, asking:, others: True)
  leave(player:)
  burst
}

/// Prints what the bursts of one row came to: the asks settled, the times the answers were read
/// at, the ping and the chat line's wait, and each connection that ended before it was settled.
fn report(bursts bursts: List(Burst)) -> Nil {
  let heards = list.map(bursts, fn(burst) { burst.heard })
  let asked = int.sum(list.map(bursts, fn(burst) { burst.asked }))
  let times = list.flat_map(heards, fn(heard) { heard.answers })
  let refusals = list.flat_map(heards, fn(heard) { heard.refused })
  io.println(
    "  "
    <> int.to_string(list.length(times))
    <> " of "
    <> int.to_string(asked)
    <> " asks answered, "
    <> int.to_string(int.sum(list.map(heards, fn(heard) { heard.retyped })))
    <> " retyped, "
    <> int.to_string(list.length(refusals))
    <> " refused"
    <> refusal_results(refusals)
    <> ", "
    <> int.to_string(
      int.sum(
        list.map(bursts, fn(burst) {
          lost(heard: burst.heard, asked: burst.asked)
        }),
      ),
    )
    <> " lost, "
    <> int.to_string(int.sum(list.map(heards, fn(heard) { heard.others })))
    <> " other frames; the longest write took "
    <> int.to_string(
      list.fold(bursts, 0, fn(longest, burst) {
        int.max(longest, burst.write_ms)
      }),
    )
    <> " ms",
  )
  case times {
    [] -> Nil
    _ ->
      io.println(
        "  answered at (ms): first "
        <> int.to_string(load_step.percentile(values: times, percent: 0))
        <> ", 50th percentile "
        <> int.to_string(load_step.percentile(values: times, percent: 50))
        <> ", 90th percentile "
        <> int.to_string(load_step.percentile(values: times, percent: 90))
        <> ", last "
        <> int.to_string(load_step.percentile(values: times, percent: 100)),
      )
  }
  io.println(
    "  the last ask was settled at "
    <> int.to_string(
      list.fold(heards, 0, fn(last, heard) { int.max(last, heard.last_ms) }),
    )
    <> " ms",
  )
  list.each(bursts, fn(burst) {
    wait_line(
      what: "ping",
      verb: "ponged",
      sent: burst.ping_sent_ms,
      heard: burst.heard.pong_ms,
    )
    wait_line(
      what: "chat line",
      verb: "answered",
      sent: burst.chat_sent_ms,
      heard: burst.heard.chat_ms,
    )
  })
  list.each(bursts, fn(burst) {
    case burst.heard.ended {
      Some(ending) ->
        io.println(
          "  the connection of "
          <> burst.login_name
          <> " ended with "
          <> int.to_string(settled(heard: burst.heard))
          <> " of "
          <> int.to_string(burst.asked)
          <> " asks settled: "
          <> describe(ending),
        )
      None -> Nil
    }
  })
}

/// Prints how long the ping or the chat line (`what`) waited for the answer the `verb` names,
/// or that it had none; nothing when it was not sent.
fn wait_line(
  what what: String,
  verb verb: String,
  sent sent: Option(Int),
  heard heard: Option(Int),
) -> Nil {
  case sent, heard {
    Some(sent), Some(at) ->
      io.println(
        "  the "
        <> what
        <> ", sent at "
        <> int.to_string(sent)
        <> " ms, was "
        <> verb
        <> " at "
        <> int.to_string(at)
        <> " ms: it waited "
        <> int.to_string(at - sent)
        <> " ms",
      )
    Some(sent), None ->
      io.println(
        "  the "
        <> what
        <> ", sent at "
        <> int.to_string(sent)
        <> " ms, was not "
        <> verb,
      )
    None, _ -> Nil
  }
}

/// The results of the refusals, as the text after their count, or none.
fn refusal_results(refusals: List(Int)) -> String {
  case list.unique(refusals) {
    [] -> ""
    results ->
      " (result " <> string.join(list.map(results, int.to_string), ", ") <> ")"
  }
}

fn describe(ending: Ending) -> String {
  case ending {
    Closed(why:) -> "the connection closed: " <> string.lowercase(why)
    Disconnected(reason:) ->
      "0x036A, reason " <> int.to_string(disconnect_reason.to_value(reason))
    TimedOut(after_ms:) ->
      "no frame for "
      <> int.to_string(after_ms)
      <> " ms; the socket was still open"
  }
}
