//// The game connection's rule (`genesis_prime/connection/connection`) on the client's character
//// info request (0x0597): what the connection does with the frames around a lookup, with a
//// request the client's reader would refuse, and with one that arrives before the world.
//// Expected values come from these places.
//// - `client_connection.gleam` `drive`: the connection takes a frame at a time and none while an
////   ask is out, so the frames the client sent meanwhile are held as bytes and taken, in order,
////   the moment the answer comes (`step.EffectsThenAsk`; `game_connection_inventory_test`).
//// - `client_connection.held_limit`: bytes held untaken past it end the connection with an
////   error, nothing written and no place saved, the same end as the rate's.
//// - `opcode.0x597`: the request's body is 82 bits (kind 4, realm 14, character id 64); a body
////   shorter than that is one the client's reader refuses, and a refused frame ends the
////   connection, with the place saved first when a player is in the world (`state.end_with`).
//// - `connection.gleam` header: an id with no row at the stage is logged unhandled and the
////   connection goes on.
//// - `opcode.0x599`: the not found answer is result 1 and echoes the request's realm and id.
//// - Ids written: 0x0599 (the answer), 0x0001 (the pong of a ping, `opcode.0x1`), 0x01C2 (a chat
////   line is answered with the speaker's own line, `opcode.0x1c2`), 0x0092 (`camp_countdown`,
////   the camp's start) and 0x0569, 0x0933, 0x093A, 0x092F (an item move's answer,
////   `game_connection_inventory_test`).

import bots/game_client
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/item_place
import genesis_prime/platform/socket/exchange.{AskStore, FromStore} as _
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionStep, type Outcome, LogError,
}
import genesis_prime/platform/store/store.{
  ForInfo, ForItems, InfoNotFound, ItemsSaved,
}
import genesis_prime/unit/exchange.{type Answer, type Request}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/store/account_store_support
import support/character_info_support as info_support
import support/connection_rule_support as support
import support/game_connection_support
import tools/owned_test

/// The character the first lookup of a test is about, and the one the second is about.
const first_id = 4001

const second_id = 4002

/// The ids the server writes for the frames of the rows below.
const the_answer = 0x0599

const the_pong = 0x0001

const the_chat_line = 0x01C2

const the_camp_countdown = 0x0092

const the_move_answer = [0x0569, 0x0933, 0x093A, 0x092F]

/// The store's ask for a lookup of the character.
fn lookup_asked(character_id character_id: Int) -> Request {
  AskStore(
    store.Info(store.ReadInfo(character_id: store.character_id(character_id))),
  )
}

/// The store's answer that no character has the id.
fn not_found() -> Outcome(Answer) {
  step.Answer(FromStore(ForInfo(InfoNotFound)))
}

/// Every message the step writes, as the client reads it: the ones in a 0x3DC wrapper opened
/// under the session key, the bare ones (a pong) as they are.
fn frames_of(taken taken: ConnectionStep(Request)) -> List(Frame) {
  list.map(support.written_frames(taken), fn(written) {
    case written.message_id == 0x03DC {
      True ->
        game_client.in_the_game_wrapper(
          outer: written,
          cipher: game_connection_support.keyed(),
        )
      False -> written
    }
  })
}

fn ids_of(taken taken: ConnectionStep(Request)) -> List(Int) {
  list.map(frames_of(taken:), fn(written) { written.message_id })
}

/// What the client sends first: a lookup, or an item move, which asks the store too.
type First {
  FirstLookup
  FirstMove
}

type Behind {
  Behind(
    name: String,
    first: First,
    /// The frame the client sends right after the first, in the same read.
    second: BitArray,
    /// The ids the connection writes for the second frame on its own, with nothing out.
    alone: List(Int),
    /// The character the second frame asks the store about, when it is a lookup.
    asks_next: Option(Int),
  )
}

fn behind_rows() -> List(Behind) {
  [
    Behind(
      name: "another lookup",
      first: FirstLookup,
      second: info_support.lookup_bytes(character_id: second_id),
      alone: [],
      asks_next: Some(second_id),
    ),
    Behind(
      name: "a ping",
      first: FirstLookup,
      second: support.ping(3),
      alone: [the_pong],
      asks_next: None,
    ),
    Behind(
      name: "a chat line",
      first: FirstLookup,
      second: game_connection_support.chat_line_message(
        type_id: 4,
        text: "Hello",
      ),
      alone: [the_chat_line],
      asks_next: None,
    ),
    Behind(
      name: "a camp request",
      first: FirstLookup,
      second: game_connection_support.camp_request_message(True),
      alone: [the_camp_countdown],
      asks_next: None,
    ),
    Behind(
      name: "a lookup behind an item move",
      first: FirstMove,
      second: info_support.lookup_bytes(character_id: first_id),
      alone: [],
      asks_next: Some(first_id),
    ),
  ]
}

pub fn frame_behind_a_lookup_waits_its_turn_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(behind_rows(), fn(row) {
    let Behind(name:, first:, second:, alone:, asks_next:) = row
    // The second frame on its own, so a row cannot pass by writing nothing.
    let #(_, on_its_own) =
      game_connection_support.read(game_connection_support.in_world(), second)
    assert ids_of(taken: on_its_own) == alone
      as {
        name <> ": the ids the connection writes for the frame with nothing out"
      }
    let first_bytes = case first {
      FirstLookup -> info_support.lookup_bytes(character_id: first_id)
      FirstMove ->
        // A 0x182 of the chest piece from the worn slot 0 to inventory slot 0.
        game_connection_support.item_moved_message(
          from: item_place.ItemPlace(location: 0, bag_index: 0),
          to: item_place.ItemPlace(location: 1, bag_index: 0),
        )
    }
    let #(state, asking) =
      game_connection_support.read(
        game_connection_support.in_world(),
        first_bytes,
      )
    case first {
      FirstLookup -> {
        assert game_connection_support.ask_request(asking)
          == lookup_asked(character_id: first_id)
          as { name <> ": the first frame asks the store about its character" }
      }
      FirstMove -> {
        let assert AskStore(store.Items(store.MoveItems(..))) =
          game_connection_support.ask_request(asking)
          as { name <> ": the item move asks the store" }
        Nil
      }
    }
    let #(state, held) = game_connection_support.read(state, second)
    assert support.writes(held) == [] && support.asked(held) == None
      as {
        name <> ": the second frame is held while the first waits for the store"
      }
    let #(state, answered) =
      game_connection_support.answer(
        state:,
        taken: asking,
        outcome: case first {
          FirstLookup -> not_found()
          FirstMove -> step.Answer(FromStore(ForItems(ItemsSaved)))
        },
      )
    let first_ids = case first {
      FirstLookup -> [the_answer]
      FirstMove -> the_move_answer
    }
    assert ids_of(taken: answered) == list.append(first_ids, alone)
      as {
        name
        <> ": the first frame's answer is written first, then what the second frame writes, none dropped"
      }
    case first {
      FirstLookup -> {
        let answer =
          info_support.the_answer_in(frames: frames_of(taken: answered))
        assert answer.result == 1 && answer.character_id == first_id
          as { name <> ": the first answer is not found for the first id" }
      }
      FirstMove -> Nil
    }
    case asks_next {
      None -> {
        assert support.asked(answered) == None && !support.stops(answered)
          as { name <> ": nothing is left out after the second frame" }
      }
      Some(next) -> {
        assert game_connection_support.ask_request(answered)
          == lookup_asked(character_id: next)
          as {
            name
            <> ": the held lookup asks the store once the first is answered"
          }
        let #(_, last) =
          game_connection_support.answer(
            state:,
            taken: answered,
            outcome: not_found(),
          )
        let answer = info_support.the_answer_in(frames: frames_of(taken: last))
        assert answer.result == 1
          && answer.character_id == next
          && ids_of(taken: last) == [the_answer]
          && support.asked(last) == None
          && !support.stops(last)
          as { name <> ": the second lookup is answered too" }
      }
    }
  })
}

pub fn burst_of_lookups_is_answered_in_order_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  // Ids no character has, so each lookup is one read that finds no row.
  let ids =
    int.range(from: 0, to: 100, with: [], run: fn(ids, offset) {
      [7_000_001 + offset, ..ids]
    })
    |> list.reverse
  let burst =
    bit_array.concat(
      list.map(ids, fn(character_id) {
        info_support.lookup_bytes(character_id:)
      }),
    )
  let #(state, taken) =
    game_connection_support.read(game_connection_support.in_world(), burst)
  let answered_ids = ask_each(state:, taken:, stored:, ids:, answered: [])
  assert answered_ids == ids
    as "100 frames in one read are 100 lookups, answered in the order they were sent"
}

/// The lookups of `ids` the connection asks in turn, each answered by the real store, with the
/// character id each answer names, in order. Each step asks the next id, writes only its own
/// 0x0599, and the last asks nothing.
fn ask_each(
  state state: game_connection.State,
  taken taken: ConnectionStep(Request),
  stored stored: account_store_support.Stored,
  ids ids: List(Int),
  answered answered: List(Int),
) -> List(Int) {
  case ids {
    [] -> {
      assert support.asked(taken) == None && !support.stops(taken)
        as "after the last answer nothing is out"
      list.reverse(answered)
    }
    [id, ..rest] -> {
      assert game_connection_support.ask_request(taken)
        == lookup_asked(character_id: id)
        as "the connection asks about the next character in the burst, one ask for each frame"
      let #(state, written) =
        game_connection_support.answer(
          state:,
          taken:,
          outcome: store_support.stored_answer(stored:, taken:),
        )
      let answer = info_support.the_answer_in(frames: frames_of(taken: written))
      assert answer.result == 1
        as "the real store has no row for the id, so the answer is not found"
      ask_each(state:, taken: written, stored:, ids: rest, answered: [
        answer.character_id,
        ..answered
      ])
    }
  }
}

pub fn lookup_flood_past_held_limit_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let one = info_support.lookup_bytes(character_id: first_id)
  let size = bit_array.byte_size(one)
  let #(state, asking) =
    game_connection_support.read(game_connection_support.in_world(), one)
  assert game_connection_support.ask_request(asking)
    == lookup_asked(character_id: first_id)
    as "the first lookup asks the store and the rest are held"
  // Whole frames up to the limit, in reads of one socket read each.
  let fit = support.held_limit / size
  let per_read = frame.read_limit / size
  let #(state, reads) = flood(state:, frames: fit, per_read:, one:)
  assert reads > 1 as "the flood is more than one read"
  let #(state, past) = game_connection_support.read(state, one)
  assert game_connection_support.ask_request(past)
    == game_connection_support.save_asked(
      1,
      game_connection_support.entry_place(),
    )
    as "one frame past the held limit ends the connection, and the place is saved first, the lookup still out"
  assert support.writes(past) == [] && !support.stops(past)
    as "nothing is written to a client that is no client, and the connection stays until the save is answered"
  assert list.length(support.logs_of(step: past, level: LogError)) == 1
    as "and one error line says what the client did"
  let #(_, saved) =
    game_connection_support.answer(
      state:,
      taken: past,
      outcome: game_connection_support.place_saved(),
    )
  assert support.stops(saved)
    as "once the place is saved, the connection stops"
}

/// The connection after `frames` of `one` are read, `per_read` in each read, none of which may
/// end it, and the number of reads.
fn flood(
  state state: game_connection.State,
  frames frames: Int,
  per_read per_read: Int,
  one one: BitArray,
) -> #(game_connection.State, Int) {
  case frames > 0 {
    False -> #(state, 0)
    True -> {
      let count = int.min(frames, per_read)
      let #(state, held) =
        game_connection_support.read(
          state,
          bit_array.concat(list.repeat(one, count)),
        )
      assert !support.stops(held) && support.asked(held) == None
        as "bytes within the held limit are kept while the lookup waits"
      let #(state, reads) =
        flood(state:, frames: frames - count, per_read:, one:)
      #(state, reads + 1)
    }
  }
}

/// A 0x038C of kind 11 carrying 0x0597 with this body, under the session key.
fn request_with_body(body body: BitArray) -> BitArray {
  game_connection_support.keyed_message(
    message_id: 0x038C,
    body: game_client.world_message_body(message_id: 0x0597, body:),
  )
}

pub fn short_request_body_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let whole =
    info_support.body_of(request: info_support.request(
      kind: 1,
      realm: info_support.realm(),
      character_id: first_id,
    ))
  assert bit_array.byte_size(whole) == 11
    as "opcode.0x597: 82 bits are 11 bytes on the wire"
  let assert Ok(ten) = bit_array.slice(whole, 0, 10)
    as "the whole body is 11 bytes"
  // A body of 80 bits is the longest the whole bytes can make that is under 82.
  let short = [
    #("an empty body", <<>>),
    #("one byte", <<1>>),
    #("80 bits", ten),
  ]
  list.each(short, fn(row) {
    let #(what, body) = row
    let #(state, taken) =
      game_connection_support.read(
        game_connection_support.in_world(),
        request_with_body(body:),
      )
    assert game_connection_support.ask_request(taken)
      == game_connection_support.save_asked(
        1,
        game_connection_support.entry_place(),
      )
      as {
        what
        <> ": a request the client's reader refuses ends the connection, the player's place saved first"
      }
    assert support.writes(taken) == [] && !support.stops(taken)
    assert list.length(support.logs_of(step: taken, level: LogError)) == 1
      as "and one error line says what the client did"
    let #(_, ended) =
      game_connection_support.answer(
        state:,
        taken:,
        outcome: game_connection_support.place_saved(),
      )
    assert support.effects_of(ended) == [step.Stop]
      as { what <> ": nothing is written to a client that is no client" }
  })
  // The control: the same frame with the whole 82 bits is a lookup.
  let #(_, taken) =
    game_connection_support.read(
      game_connection_support.in_world(),
      request_with_body(body: whole),
    )
  assert game_connection_support.ask_request(taken)
    == lookup_asked(character_id: first_id)
    as "a body of 82 bits is accepted: the refusal above is the length, not the frame"
}

pub fn request_before_the_world_is_logged_unhandled_test() -> Nil {
  use <- owned_test.run(60_000)
  let lookup = info_support.lookup_bytes(character_id: first_id)
  let rows = [
    #("character select before the list", game_connection_support.in_select()),
    #(
      "character select with the list written",
      game_connection_support.listed(characters: []).0,
    ),
  ]
  list.each(rows, fn(row) {
    let #(stage, state) = row
    let #(state, taken) = game_connection_support.read(state, lookup)
    assert support.unhandled_ids(taken) == [Some(#("unhandled", 0x0597))]
      as { stage <> ": a lookup before the world has no row at the stage" }
    assert support.asked(taken) == None
      && support.writes(taken) == []
      && !support.stops(taken)
      as {
        stage
        <> ": no answer is written, nothing is asked, and the connection goes on"
      }
    let #(_, pinged) = game_connection_support.read(state, support.ping(0))
    assert support.writes(pinged) == [support.pong(0)]
      as { stage <> ": the connection still answers a ping" }
  })
  // The control: the same frame with the player in the world is a lookup.
  let #(_, taken) =
    game_connection_support.read(game_connection_support.in_world(), lookup)
  assert game_connection_support.ask_request(taken)
    == lookup_asked(character_id: first_id)
    as "in the world the same frame asks the store"
}
