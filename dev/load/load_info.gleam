//// The character info gate: how long a connection that is asked for a backlog of character
//// infos (0x597) takes to answer it, and how long a ping and a chat line wait behind it.
////
//// ```
//// gleam run -m load/load_info             the account is `load-0`
//// gleam run -m load/load_info -- 40       the account is `load-40` (a database that holds `load-0`)
//// ```
////
//// The environment, the two nodes and the account are `load/load_run`'s: one player logs in,
//// creates a character and enters the world of a server started with every table loaded, and
//// is the only connection.
////
//// ```
////  this node (the client)                              peer node (the server)
////   one write: N x 0x038C(0x0597)  ── socket ───────▶   connection: one ask at a time
////   a ping and a chat line, sent right after           ──▶ the store worker reads one row, a
////   each 0x0599, the pong and the 0x01C2  ◀── reads ──     registry call says whether it is online
////   stamped as the socket read them
//// ```
////
//// Three bursts, each in one socket write of the client:
//// - 100 lookups of the player's own character (found, and online: one store read and one
////   presence read each), then a ping and a chat line right after the write.
//// - 100 lookups of an id no character holds (not found: one store read each).
//// - the largest backlog the limits allow: the most whole requests that fit the bytes a
////   connection holds untaken (`client_connection.held_limit`, 131,070 + 16,384), or the rate's
////   burst of 6,300 frames (`genesis_prime.gleam`), the fewer; with a ping and a chat line.
//// A burst's time is read from the socket as the client's process takes each read, in
//// milliseconds from just before the write; the frames of one read share its time.

import argv
import bots/frame_reader
import bots/game_client.{type Game}
import bots/login_client.{type Ports}
import genesis_prime
import genesis_prime/data/message/character_info_full_answer
import genesis_prime/data/message/character_info_request.{CharacterInfoRequest}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import gleam/bit_array
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import load/load_player.{type Account}
import load/load_run
import load/load_wait_lock
import mug
import pog

/// The most bytes a connection holds untaken (`client_connection.held_limit`): one whole frame
/// at the client's limit and one read.
fn held_limit_bytes() -> Int {
  frame.size_limit + frame.read_limit
}

/// The rate's burst, in frames (`genesis_prime.gleam`).
const rate_burst_frames = 6300

/// How long the client waits for the server to write before it gives the burst up, in
/// milliseconds.
const listen_ms = 120_000

/// The request kind the client's tests ask with (`character_info_support.lookup_bytes`).
const request_kind = 1

/// The number of the ping, and the id of the chat line the client keeps its slot by.
const ping_number = 7

const chat_line_id = 1

/// What the client read of the server in one burst.
type Heard {
  Heard(
    answers: List(Int),
    results: List(Int),
    online: Int,
    pong_ms: Option(Int),
    chat_ms: Option(Int),
    others: Int,
    ended: Option(String),
  )
}

/// One frame the server wrote, by what the burst is after.
type What {
  Answer(result: Int, offline_flag: Int)
  Pong
  ChatAnswer
  Other
}

pub fn main() -> Nil {
  let first = case argv.load().arguments {
    [] -> 0
    [number] ->
      case int.parse(number) {
        Ok(first) -> first
        Error(Nil) -> panic as "the argument is the number of the account"
      }
    _ -> panic as "the only argument is the number of the account"
  }
  load_run.start_clients()
  let peer = load_run.start_peer()
  let started =
    load_wait_lock.expect(
      pog.start(genesis_prime.pool()),
      "the pool for the account started",
    )
  let account = case load_player.accounts(first:, count: 1) {
    [account] -> account
    _ -> panic as "one account was asked for"
  }
  load_player.seed(pool: started.data, accounts: [account])
  let settings =
    load_run.in_peer(peer, fn() {
      load_run.start_server_with(change: load_run.on_free_ports)
    })
  let ports = load_run.in_peer(peer, fn() { load_run.ports_of(settings) })
  let realm = settings.game.settings.realm_id
  let #(game, auth, character_id, kept) = enter(account:, ports:)
  let bytes = frame_bytes(game:, character_id:, realm:)
  let largest =
    int.min(rate_burst_frames, held_limit_bytes() / bit_array.byte_size(bytes))
  io.println(
    "a request is "
    <> int.to_string(bit_array.byte_size(bytes))
    <> " bytes on the wire; the largest backlog the limits allow is "
    <> int.to_string(largest)
    <> " (the held bytes allow "
    <> int.to_string(held_limit_bytes() / bit_array.byte_size(bytes))
    <> ", the rate's burst "
    <> int.to_string(rate_burst_frames)
    <> ")",
  )
  let own = #(0x0597, request_body(realm:, character_id:))
  let unknown = #(0x0597, request_body(realm:, character_id: 0x7FFF_FFFF))
  // A frame the server still writes after the entry's last message (0x01BC) is taken here, so the
  // first burst's count of other frames is its own. No message ends those writes, so this waits
  // for the time, not an event, and what it waits for is not measured.
  process.sleep(1000)
  let #(_entry, have) = game_client.drain(game:, have: kept)
  io.println("100 lookups of the own character, then a ping and a chat line:")
  let have = burst(game:, have:, asking: list.repeat(own, 100), others: True)
  io.println("100 lookups of an id no character holds:")
  let have =
    burst(game:, have:, asking: list.repeat(unknown, 100), others: False)
  // No wait for the rate's bucket (600 frames a second): the first two bursts spend 202 of its
  // 6,300 frames, and the held bytes, not the burst, bind the largest backlog (the line printed
  // above gives both), so the third burst's frames and its two others fit the 6,098 left.
  io.println(
    int.to_string(largest)
    <> " lookups of the own character, then a ping and a chat line:",
  )
  let _have =
    burst(game:, have:, asking: list.repeat(own, largest), others: True)
  game_client.close(game:)
  let _closed = mug.shutdown(auth)
  load_run.stop_peer(peer)
}

/// The player's game connection with its character in the world, the auth connection that
/// goes with it, the character's id and the bytes the entry's read kept beyond its last
/// message.
fn enter(
  account account: Account,
  ports ports: Ports,
) -> #(Game, mug.Socket, Int, BitArray) {
  let #(game, auth) = load_player.log_in(account:, ports:)
  load_player.list_characters(game)
  let character_id =
    load_player.create_character(
      game:,
      name: account.character_name,
      creation_id: load_player.warrior_creation_id,
    )
  let #(_entry, have) = load_player.play_into_world(game:, character_id:)
  #(game, auth, character_id, have)
}

fn request_body(realm realm: Int, character_id character_id: Int) -> BitArray {
  load_wait_lock.expect(
    character_info_request.encode(CharacterInfoRequest(
      kind: request_kind,
      realm:,
      character_id:,
    )),
    "the request encodes",
  )
}

/// The bytes the client writes for one request.
fn frame_bytes(
  game game: Game,
  character_id character_id: Int,
  realm realm: Int,
) -> BitArray {
  game_client.client_bytes(
    message_id: 0x038C,
    body: game_client.world_message_body(
      message_id: 0x0597,
      body: request_body(realm:, character_id:),
    ),
    cipher: game.cipher,
  )
}

/// Writes the requests in one socket write, then the ping and the chat line when `others`
/// says so, reads until the burst is answered and prints what it came to. The bytes read
/// beyond are given back.
fn burst(
  game game: Game,
  have have: BitArray,
  asking requests: List(#(Int, BitArray)),
  others others: Bool,
) -> BitArray {
  let asked = list.length(requests)
  let begin_ms = runtime.now().monotonic_ms
  game_client.send_worlds(game:, messages: requests)
  let write_ms = runtime.now().monotonic_ms - begin_ms
  let #(ping_sent_ms, chat_sent_ms) = case others {
    True -> {
      game_client.send_ping(game:, number: ping_number)
      let ping_sent_ms = runtime.now().monotonic_ms - begin_ms
      game_client.say(game:, text: "gate", chat_message_id: chat_line_id)
      #(Some(ping_sent_ms), Some(runtime.now().monotonic_ms - begin_ms))
    }
    False -> #(None, None)
  }
  let #(heard, rest) =
    listen(
      game:,
      have:,
      begin_ms:,
      asked:,
      others:,
      heard: Heard(
        answers: [],
        results: [],
        online: 0,
        pong_ms: None,
        chat_ms: None,
        others: 0,
        ended: None,
      ),
    )
  report(heard:, asked:, write_ms:, ping_sent_ms:, chat_sent_ms:)
  rest
}

/// Reads the socket until the burst is answered, or the server stops writing or ends the
/// connection.
fn listen(
  game game: Game,
  have have: BitArray,
  begin_ms begin_ms: Int,
  asked asked: Int,
  others others: Bool,
  heard heard: Heard,
) -> #(Heard, BitArray) {
  let answered = list.length(heard.answers) >= asked
  let others_heard =
    !others || { heard.pong_ms != None && heard.chat_ms != None }
  case answered && others_heard {
    True -> #(heard, have)
    False ->
      case mug.receive(game.socket, timeout_milliseconds: listen_ms) {
        Ok(more) -> {
          let at_ms = runtime.now().monotonic_ms - begin_ms
          let #(outers, rest) = frames_of(received: <<have:bits, more:bits>>)
          let heard =
            list.fold(outers, heard, fn(heard, outer) {
              take(heard:, at_ms:, what: what(game:, outer:))
            })
          listen(game:, have: rest, begin_ms:, asked:, others:, heard:)
        }
        Error(error) -> #(
          Heard(..heard, ended: Some(mug.describe_error(error))),
          have,
        )
      }
  }
}

/// The whole frames in the bytes read, and the bytes of a frame not yet whole.
fn frames_of(received received: BitArray) -> #(List(Frame), BitArray) {
  load_wait_lock.expect(
    frame_reader.decode(received:),
    "the server wrote bytes that are frames",
  )
}

fn what(game game: Game, outer outer: Frame) -> What {
  case outer.message_id {
    0x0001 -> Pong
    _ -> {
      let inner = game_client.in_the_game_wrapper(outer:, cipher: game.cipher)
      case inner.message_id {
        0x0599 -> {
          let answer =
            load_wait_lock.expect(
              character_info_full_answer.decode(inner.body),
              "0x0599 decodes",
            )
          Answer(result: answer.result, offline_flag: answer.offline_flag)
        }
        // 0x01C2 accepts the line, 0x01D3 refuses it.
        0x01C2 | 0x01D3 -> ChatAnswer
        _ -> Other
      }
    }
  }
}

fn take(heard heard: Heard, at_ms at_ms: Int, what what: What) -> Heard {
  case what {
    Answer(result:, offline_flag:) ->
      Heard(
        ..heard,
        answers: [at_ms, ..heard.answers],
        results: [result, ..heard.results],
        online: case result == 0 && offline_flag == 0 {
          True -> heard.online + 1
          False -> heard.online
        },
      )
    Pong -> Heard(..heard, pong_ms: Some(at_ms))
    ChatAnswer -> Heard(..heard, chat_ms: Some(at_ms))
    Other -> Heard(..heard, others: heard.others + 1)
  }
}

fn report(
  heard heard: Heard,
  asked asked: Int,
  write_ms write_ms: Int,
  ping_sent_ms ping_sent_ms: Option(Int),
  chat_sent_ms chat_sent_ms: Option(Int),
) -> Nil {
  let times = list.sort(heard.answers, int.compare)
  let found = list.count(heard.results, fn(result) { result == 0 })
  io.println(
    "  "
    <> int.to_string(list.length(times))
    <> " of "
    <> int.to_string(asked)
    <> " answered ("
    <> int.to_string(found)
    <> " found, "
    <> int.to_string(heard.online)
    <> " online, "
    <> int.to_string(list.length(heard.results) - found)
    <> " not found), "
    <> int.to_string(heard.others)
    <> " other frames; the write took "
    <> int.to_string(write_ms)
    <> " ms",
  )
  case times {
    [] -> Nil
    _ ->
      io.println(
        "  answered at (ms): first "
        <> at(times, 0)
        <> ", 50th percentile "
        <> at(times, list.length(times) / 2)
        <> ", 90th percentile "
        <> at(times, list.length(times) * 9 / 10)
        <> ", last "
        <> at(times, list.length(times) - 1),
      )
  }
  case ping_sent_ms, heard.pong_ms {
    Some(sent), Some(pong) ->
      io.println(
        "  the ping, sent at "
        <> int.to_string(sent)
        <> " ms, was ponged at "
        <> int.to_string(pong)
        <> " ms: it waited "
        <> int.to_string(pong - sent)
        <> " ms",
      )
    Some(sent), None ->
      io.println(
        "  the ping, sent at " <> int.to_string(sent) <> " ms, was not ponged",
      )
    None, _ -> Nil
  }
  case chat_sent_ms, heard.chat_ms {
    Some(sent), Some(answered) ->
      io.println(
        "  the chat line, sent at "
        <> int.to_string(sent)
        <> " ms, was answered at "
        <> int.to_string(answered)
        <> " ms: it waited "
        <> int.to_string(answered - sent)
        <> " ms",
      )
    Some(sent), None ->
      io.println(
        "  the chat line, sent at "
        <> int.to_string(sent)
        <> " ms, was not answered",
      )
    None, _ -> Nil
  }
  case heard.ended {
    Some(reason) ->
      io.println(
        "  the read ended before the burst was answered: "
        <> string.lowercase(reason),
      )
    None -> Nil
  }
}

/// The time at `index` of the sorted times, as text.
fn at(times times: List(Int), index index: Int) -> String {
  times
  |> list.drop(index)
  |> list.first
  |> result.map(int.to_string)
  |> result.unwrap("none")
}
