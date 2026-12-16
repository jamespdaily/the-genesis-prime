//// The client's add of an ignore or a rival by name (0x03B4) through the connection on the real
//// store: the store finds the name, writes one row, and the client is told after each answer.
//// Expected values come from these places.
//// - `opcode.0x3be`: the client's list holds only what a 0x03BE told it, so a row the store
////   holds must come back in the next login's list with the id 0x03B5 gave, the other
////   character, the note and the type (1 Ignore, 3 Rival: `lua.FriendshipLib.CharacterFriendshipType`).
//// - `CharacterNamed` (`store.FindCharacterByName`): the find reads the character table, so a
////   target that holds no session is found like any other, and a name no character has is
////   `CharacterNotFound`, which is result 0 (`lua.FriendshipLib.FriendshipResult`).
//// - `client_connection.gleam` `drive`: the connection takes a frame at a time and none while an
////   ask is out, so a second add the client sent meanwhile is held as bytes and taken the moment
////   the first is answered; it then sees the entry the first wrote, so it is told already ignored
////   (result 20) or already a rival (result 18) and writes nothing.
//// - CLAUDE.md, Every change: bytes the client's own reader would refuse end the connection, with
////   the place saved first; a whole frame the server does not know is logged as unhandled and the
////   connection goes on.
//// - `opcode.0x3c1`, `opcode.0x3c2`, `opcode.0x3c3`: the removal by identity (realm, character id,
////   type) or by name is told by one 0x03C3 with the id the 0x03B5 gave, after the store deleted
////   the row, and the next login's 0x03BE list lacks it; a row the store no longer holds (the
////   target was deleted, so the row cascaded) is `Missing`, and the entry still leaves the
////   client's window.
//// - `opcode.0x3bc`, `opcode.0x3c7`: the client's reader of the answer to an invite (the id in 64
////   bits, the answer in 3) and of the note (the identity, then a wide text) refuses a body that
////   ends inside a field, so such a body ends the connection like a short 0x03B4; a whole body is
////   taken. The answer to an invite is, until the rule for it exists, logged as unhandled with
////   nothing asked or written; the note is answered by the rule.
//// - A write whose answer is not seen may have committed, so the connection tells the client
////   nothing, ends with reason 8 after the place is saved, and the next login loads the rows
////   (`game_connection_schematic_test`).
//// - The same ask-at-a-time rule holds for a hundred adds sent in one read: each add asks the
////   store to find its name and then to write its row, the next add is taken only when the
////   write is answered, and the rows and the 0x03B5 come in the order the adds were sent.
//// - `friendship.gleam` `list_limit`: 100 entries of one kind is the server's own guess, since the
////   client holds no limit (`GameFormula.friend_list_limit`); the 101st add of a kind is refused
////   with the result for a full list, 12 for a rival and 13 for an ignore
////   (`lua.FriendshipLib.FriendshipResult`, MaxRivals and MaxIgnored), after the find and with no
////   write, and the other kind is counted apart. A login holding 100 entries is sent them all in
////   one 0x03BE (`opcode.0x3be`) in friendship id order.

import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/character/character_name
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/friendship_add_request
import genesis_prime/data/message/friendship_entry.{type FriendshipEntry}
import genesis_prime/data/message/friendship_list
import genesis_prime/data/message/friendship_removed.{FriendshipRemoved}
import genesis_prime/data/message/friendship_result.{FriendshipResult}
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogError}
import genesis_prime/platform/store/store.{type AccountId}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import platform/store/account_store_support.{type Stored}
import support/character_support
import support/character_tables
import support/connection_rule_support as rule_support
import support/friendship_support
import support/game_connection_support as support
import support/message_support
import tools/coverage/sent_message
import tools/owned_test

/// The result the client names for a name that is already ignored
/// (`lua.FriendshipLib.FriendshipResult`, PlayerAlreadyIgnored) and for one already a rival.
const already_ignored = 20

const already_rival = 18

/// The result for a name no character has (PlayerNotFound).
const not_found = 0

/// The results for a full list of rivals (MaxRivals) and of ignored characters (MaxIgnored).
const full_rival_list = 12

const full_ignore_list = 13

/// An account of its own in the stored account's store, which no connection holds: the owner of
/// the targets of the adds. (The support gives every login name but the first the same game
/// account id, so a test makes one such account.)
fn other_account(stored stored: Stored) -> AccountId {
  account_store_support.insert_account(
    store: stored.store,
    login_name: "login-2",
  )
}

/// A character row of the store that no one has logged in, on the account: the target of an add.
/// Its id is as the store numbered it.
fn target(
  stored stored: Stored,
  account account: AccountId,
  name name: String,
) -> store.CharacterId {
  store.character_id(number: character_support.insert(
    pool: stored.store.pool,
    account:,
    name:,
    class_id: 1,
    path: 2,
  ))
}

/// The ask of the step as the store's request.
fn store_asked(taken taken: step.ConnectionStep(_)) -> store.Request {
  store_support.store_request(request: support.ask_request(taken))
}

/// The add the client's bytes make, carried out in the order the connection asks: the find of
/// the name, then the write, each answered by the real store, the client told only after the
/// write. Gives the connection after it and the frames the write's answer wrote.
fn added(
  state state: game_connection.State,
  stored stored: Stored,
  bytes bytes: BitArray,
) -> #(game_connection.State, List(Frame)) {
  let #(state, finding) = support.read(state:, bytes:)
  assert support.written_ids(finding) == []
    as "nothing is written before the find has answered"
  let assert store.Friendships(store.FindCharacterByName(..)) =
    store_asked(taken: finding)
    as "the first ask is the find of the name"
  let #(state, writing) =
    support.answer(
      state:,
      taken: finding,
      outcome: store_support.stored_answer(stored:, taken: finding),
    )
  assert support.written_ids(writing) == []
    as "nor before the write has answered"
  let assert store.Friendships(store.AddFriendship(..)) =
    store_asked(taken: writing)
    as "the second ask is the write of the row"
  let #(state, done) =
    support.answer(
      state:,
      taken: writing,
      outcome: store_support.stored_answer(stored:, taken: writing),
    )
  assert rule_support.asked(done) == None && !rule_support.stops(done)
    as "the connection is out of asks and goes on"
  #(state, support.heard(taken: done, cipher: support.keyed()))
}

/// One ask of the store the connection made, with the frames the step that made it had already
/// written: the client is told of an add or a removal only when the last ask is answered.
type Served {
  Served(asked: store.Request, written_before: List(Frame))
}

/// The asks the connection makes from `taken` on, each answered by the real store in the order
/// it was asked, until it asks nothing more. Gives the connection after them, the asks and the
/// step of the last answer. A step asks one thing at a time, and an ask past `most` stops the
/// test.
fn served(
  state state: game_connection.State,
  stored stored: Stored,
  taken taken: step.ConnectionStep(_),
  most most: Int,
  asked asked: List(Served),
) -> #(game_connection.State, List(Served), step.ConnectionStep(_)) {
  case rule_support.asked(taken) {
    None -> {
      assert !rule_support.stops(taken) as "the connection goes on"
      #(state, list.reverse(asked), taken)
    }
    Some(_) -> {
      assert list.length(asked) < most
        as "the connection asked the store more often than the test allows"
      let asked = [
        Served(
          asked: store_asked(taken:),
          written_before: support.heard(taken:, cipher: support.keyed()),
        ),
        ..asked
      ]
      let #(state, next) =
        support.answer(
          state:,
          taken:,
          outcome: store_support.stored_answer(stored:, taken:),
        )
      served(state:, stored:, taken: next, most:, asked:)
    }
  }
}

/// The removal the client's bytes make, carried out in the order the connection asks: each ask
/// answered by the real store, the client told only after the last. Gives the connection after
/// it, the store's requests in the order they were asked and the step of the last answer. A
/// removal asks the store at most twice (the find of a name, then the removal): a third ask
/// stops the test.
fn removed(
  state state: game_connection.State,
  stored stored: Stored,
  bytes bytes: BitArray,
) -> #(game_connection.State, List(store.Request), step.ConnectionStep(_)) {
  let #(state, taken) = support.read(state:, bytes:)
  let #(state, asked, taken) =
    served(state:, stored:, taken:, most: 2, asked: [])
  assert list.all(asked, fn(each) { each.written_before == [] })
    as "nothing is written before the last answer"
  #(state, list.map(asked, fn(each) { each.asked }), taken)
}

/// The one 0x03B5 among the frames, as the entry it names.
fn the_entry(frames frames: List(Frame)) -> FriendshipEntry {
  let assert [added] = friendship_support.added_in(frames:)
    as "one 0x03B5 tells the client of the entry"
  added.entry
}

/// A kind of entry with the target the test adds it for and the note it sends.
type Add {
  Add(row: friendship_support.Row, name: String, note: String)
}

fn adds() -> List(Add) {
  [
    Add(
      row: friendship_support.row_of(number: 1),
      name: "Zed Qu",
      note: "keeps spamming",
    ),
    Add(
      row: friendship_support.row_of(number: 3),
      name: "Yan Ro",
      note: "a rematch",
    ),
  ]
}

/// The add of `add` the client's bytes make, the target a character of `account` the store holds:
/// the client sends the names in lower case and, for the rival, the realm's own name. Gives the
/// connection after it, the target and the frames the add's write wrote.
fn added_for(
  state state: game_connection.State,
  stored stored: Stored,
  account account: AccountId,
  add add: Add,
) -> #(game_connection.State, store.CharacterId, List(Frame)) {
  let Add(row:, name:, note:) = add
  let other = target(stored:, account:, name:)
  let realm_name = case row.number {
    1 -> ""
    _ -> friendship_support.realm_name()
  }
  let #(state, frames) =
    added(
      state:,
      stored:,
      bytes: friendship_support.client_bytes(
        message: friendship_support.message(
          name: string.lowercase(name),
          realm_name:,
          number: row.number,
          note:,
        ),
      ),
    )
  #(state, other, frames)
}

pub fn game_connection_friendship_add_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let account = other_account(stored:)
  let #(_, entries) =
    list.fold(adds(), #(support.in_world(), []), fn(held, add) {
      let #(state, entries) = held
      let Add(row:, name:, note:) = add
      let #(state, other, frames) = added_for(state:, stored:, account:, add:)
      let entry = the_entry(frames:)
      assert entry.friendship_id >= friendship_support.first_id
        as "the id is the table's, 2^48 or more: below it the client draws (Temporary)"
      assert entry.character_id == store.character_id_number(id: other)
        && entry.note == note
        && entry.friendship_type == row.number
        && entry.realm_id == friendship_support.realm()
        as {
          name
          <> ": the entry names the target, the note, the type and the realm"
        }
      assert friendship_support.results_in(frames:) == []
        && friendship_support.changed_in(frames:) == []
        as "an add that is stored is told by the 0x03B5 alone"
      #(state, [entry, ..entries])
    })
  let told = list.reverse(entries)
  // The store holds the rows the client was told of.
  let held = store_support.friendships_found(stored:)
  assert held
    == list.map(told, fn(entry) {
      store.HeldFriendship(
        friendship_id: entry.friendship_id,
        other_character_id: entry.character_id,
        friendship_type: entry.friendship_type,
        note: entry.note,
      )
    })
    as "the next login's load holds each row with the id the 0x03B5 gave"
  // The relog: the play sends the rows in one 0x03BE.
  let #(effects, _) =
    world_entry_support.entry_after_the_stored_load(
      tables: character_tables.shared(),
      answer: store_support.found(stored:),
    )
  let assert [listing] =
    world_entry_support.friendship_lists(frames: world_entry_support.frames_of(
      effects:,
    ))
    as "the play sends one 0x03BE"
  assert list.map(listing.entries, without_realm)
    == list.map(told, without_realm)
    as "the list holds the entries the client was told of: the id, the other character, the note and the type 1 or 3"
  account_store_support.stop(stored.store)
}

/// An entry without its realm id: the add is told with the realm the connection serves, and the
/// load of the world entry tests is built on realm 1.
fn without_realm(entry entry: FriendshipEntry) -> #(Int, Int, String, Int) {
  #(entry.friendship_id, entry.character_id, entry.note, entry.friendship_type)
}

pub fn game_connection_friendship_offline_target_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  // A character of another account that no connection holds: no session of it exists to find.
  let zed = target(stored:, account: other_account(stored:), name: "Zed Qu")
  let #(state, frames) =
    added(
      state: support.in_world(),
      stored:,
      bytes: friendship_support.menu_bytes(name: "ZED qu", number: 1),
    )
  let entry = the_entry(frames:)
  assert entry.character_id == store.character_id_number(id: zed)
    && entry.friendship_type == 1
    as "the target is found by its stored row and added, a name in any case"
  // A name no character has: the find answers not found and nothing is written.
  let #(state, finding) =
    support.read(
      state:,
      bytes: friendship_support.menu_bytes(name: "Nobody Here", number: 3),
    )
  let #(_, answered) =
    support.answer(
      state:,
      taken: finding,
      outcome: store_support.stored_answer(stored:, taken: finding),
    )
  assert rule_support.asked(answered) == None
    as "no character has the name, so no write is asked"
  assert friendship_support.results_in(frames: support.heard(
      taken: answered,
      cipher: support.keyed(),
    ))
    == [FriendshipResult(name: "Nobody Here", result: not_found)]
    as "the client is told result 0 with the name as it sent it"
  assert list.length(store_support.friendships_found(stored:)) == 1
    as "the one row is the first add's"
  account_store_support.stop(stored.store)
}

pub fn game_connection_friendship_one_at_a_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let account = other_account(stored:)
  list.each(adds(), fn(add) {
    let Add(row:, name:, ..) = add
    let other = target(stored:, account:, name:)
    let bytes = friendship_support.menu_bytes(name:, number: row.number)
    let #(state, first) = support.read(state: support.in_world(), bytes:)
    let assert store.Friendships(store.FindCharacterByName(..)) =
      store_asked(taken: first)
      as { name <> ": the first add asks the store to find the name" }
    // The same add again, while the first waits for the store.
    let #(state, held) = support.read(state:, bytes:)
    assert rule_support.writes(held) == [] && rule_support.asked(held) == None
      as {
        name <> ": the second add is held while the first waits for the store"
      }
    let #(state, writing) =
      support.answer(
        state:,
        taken: first,
        outcome: store_support.stored_answer(stored:, taken: first),
      )
    let assert store.Friendships(store.AddFriendship(..)) =
      store_asked(taken: writing)
      as { name <> ": the first add writes the row" }
    let #(state, second) =
      support.answer(
        state:,
        taken: writing,
        outcome: store_support.stored_answer(stored:, taken: writing),
      )
    let told =
      the_entry(frames: support.heard(taken: second, cipher: support.keyed()))
    assert told.character_id == store.character_id_number(id: other)
      as { name <> ": the first add is told first" }
    // The held add is taken now, and finds the entry the first wrote.
    let assert store.Friendships(store.FindCharacterByName(..)) =
      store_asked(taken: second)
      as {
        name
        <> ": the held add asks the store to find the name once the first is told"
      }
    let #(_, last) =
      support.answer(
        state:,
        taken: second,
        outcome: store_support.stored_answer(stored:, taken: second),
      )
    assert rule_support.asked(last) == None && !rule_support.stops(last)
      as { name <> ": the second add writes nothing" }
    let expected = case row.number {
      1 -> already_ignored
      _ -> already_rival
    }
    assert friendship_support.results_in(frames: support.heard(
        taken: last,
        cipher: support.keyed(),
      ))
      == [FriendshipResult(name:, result: expected)]
      as {
        name
        <> ": the second add is told already ignored (20) or already a rival (18)"
      }
  })
  assert list.length(store_support.friendships_found(stored:)) == 2
    as "each name has one row, not two"
  account_store_support.stop(stored.store)
}

/// A 0x038C of kind 11 carrying 0x03B4 with this body, under the session key.
fn request_with_body(body body: BitArray) -> BitArray {
  support.keyed_world_message(
    message_id: friendship_add_request.message_id,
    body:,
  )
}

pub fn game_connection_friendship_bad_bytes_test() -> Nil {
  use <- owned_test.run(60_000)
  let message =
    friendship_support.message(
      name: "Zed Qu",
      realm_name: "",
      number: 1,
      note: "ab",
    )
  let assert Ok(whole) = friendship_add_request.encode(message)
    as "the request encodes"
  let assert Ok(cut) = bit_array.slice(whole, 0, bit_array.byte_size(whole) - 1)
    as "the whole body is more than a byte"
  let short = [
    #("an empty body", <<>>),
    #("one byte", <<1>>),
    #("the body without its last byte", cut),
  ]
  list.each(short, fn(row) {
    let #(what, body) = row
    let #(state, taken) =
      support.read(state: support.in_world(), bytes: request_with_body(body:))
    assert support.ask_request(taken)
      == support.save_asked(sequence: 1, place: support.entry_place())
      as {
        what
        <> ": a request the client's reader refuses ends the connection, the player's place saved first"
      }
    assert rule_support.writes(taken) == [] && !rule_support.stops(taken)
    assert list.length(rule_support.logs_of(step: taken, level: LogError)) == 1
      as "and one error line says what the client did"
    let #(_, ended) =
      support.answer(state:, taken:, outcome: support.place_saved())
    assert rule_support.effects_of(ended) == [step.Stop]
      as { what <> ": nothing is written to a client that is no client" }
  })
  // The control: the same frame whole is a find of the name.
  let #(_, taken) =
    support.read(
      state: support.in_world(),
      bytes: request_with_body(body: whole),
    )
  assert store_asked(taken:)
    == store.Friendships(
      store.FindCharacterByName(folded_name: character_name.fold(name: "Zed Qu")),
    )
    as "the whole body is accepted: the refusal above is the length, not the frame"
  // A whole frame the server does not know: logged as unhandled, and the connection goes on.
  let unknown = 0x0103
  assert list.contains(sent_message.all(), unknown)
    && !list.contains(game_connection.taken_message_ids(), unknown)
    as "0x0103 is a message the client sends and the server takes no row of"
  let #(state, ignored) =
    support.read(
      state: support.in_world(),
      bytes: support.keyed_message(message_id: unknown, body: <<>>),
    )
  assert rule_support.unhandled_ids(ignored) == [Some(#("unhandled", unknown))]
    as "the frame is logged as unhandled"
  assert rule_support.asked(ignored) == None
    && rule_support.writes(ignored) == []
    && !rule_support.stops(ignored)
    as "nothing is asked or written, and the connection goes on"
  let #(_, pinged) = support.read(state:, bytes: rule_support.ping(0))
  assert rule_support.writes(pinged) == [rule_support.pong(0)]
    as "the connection still answers a ping"
}

/// A 0x038C of kind 11 carrying the message `message_id` with this body, under the session key.
fn friend_frame(message_id message_id: Int, body body: BitArray) -> BitArray {
  support.keyed_world_message(message_id:, body:)
}

pub fn game_connection_friend_bad_bytes_test() -> Nil {
  use <- owned_test.run(60_000)
  let note =
    message_support.wide_text_bits(units: message_support.basic_units("ab"))
  // The whole bodies of the client's writers: 0x03BC (id, 3-bit answer) and 0x03C7 (realm,
  // character id, note).
  let messages = [
    #(0x03BC, message_support.packed([#(64, 77), #(3, 0)])),
    #(
      0x03C7,
      message_support.packed(list.flatten([[#(14, 5), #(64, 1234)], note])),
    ),
  ]
  list.each(messages, fn(row) {
    let #(message_id, whole) = row
    let name = "0x" <> int.to_base16(message_id)
    assert list.contains(game_connection.taken_message_ids(), message_id)
      as { name <> " has a row: the connection takes the frame" }
    let assert Ok(cut) =
      bit_array.slice(whole, 0, bit_array.byte_size(whole) - 1)
      as "the whole body is more than a byte"
    let short = [
      #("an empty body", <<>>),
      #("one byte", <<1>>),
      #("the body without its last byte", cut),
    ]
    list.each(short, fn(row) {
      let #(what, body) = row
      let #(state, taken) =
        support.read(
          state: support.in_world(),
          bytes: friend_frame(message_id:, body:),
        )
      assert support.ask_request(taken)
        == support.save_asked(sequence: 1, place: support.entry_place())
        as {
          name
          <> " with "
          <> what
          <> ": a body the client's reader refuses ends the connection, the player's place saved first"
        }
      assert rule_support.writes(taken) == [] && !rule_support.stops(taken)
      assert list.length(rule_support.logs_of(step: taken, level: LogError))
        == 1
        as "and one error line says what the client did"
      let #(_, ended) =
        support.answer(state:, taken:, outcome: support.place_saved())
      assert rule_support.effects_of(ended) == [step.Stop]
        as { name <> ": nothing is written to a client that is no client" }
    })
    // The control: the same frame whole is taken. The invite answer is logged as unhandled; the
    // note is built: the player lists no character 1234, so the one answer is the 0x03C4 of the
    // result "no entry", and nothing is asked or ended.
    let #(_, taken) =
      support.read(
        state: support.in_world(),
        bytes: friend_frame(message_id:, body: whole),
      )
    assert rule_support.asked(taken) == None && !rule_support.stops(taken)
      as { name <> " whole: nothing is asked or ended" }
    case message_id {
      0x03C7 -> {
        assert support.written_ids(taken) == [0x03C4]
          as {
            name
            <> " whole: one 0x03C4 answers a note on a character with no entry"
          }
        assert rule_support.logs_of(step: taken, level: step.LogWarning) == []
          as { name <> " whole: and nothing is logged" }
      }
      _ -> {
        assert rule_support.writes(taken) == []
          as { name <> " whole: nothing is written" }
        let lines = rule_support.logs_of(step: taken, level: step.LogWarning)
        assert list.length(lines) == 1
          && list.all(lines, fn(line) {
            rule_support.says(line:, words: "unhandled")
          })
          as { name <> " whole: one line says it is unhandled" }
      }
    }
  })
  // A whole frame the server does not know: logged as unhandled, and the connection goes on.
  let unknown = 0x0103
  assert list.contains(sent_message.all(), unknown)
    && !list.contains(game_connection.taken_message_ids(), unknown)
    as "0x0103 is a message the client sends and the server takes no row of"
  let #(state, ignored) =
    support.read(
      state: support.in_world(),
      bytes: support.keyed_message(message_id: unknown, body: <<>>),
    )
  assert rule_support.unhandled_ids(ignored) == [Some(#("unhandled", unknown))]
    as "the frame is logged as unhandled"
  assert rule_support.asked(ignored) == None
    && rule_support.writes(ignored) == []
    && !rule_support.stops(ignored)
    as "nothing is asked or written, and the connection goes on"
  let #(_, pinged) = support.read(state:, bytes: rule_support.ping(0))
  assert rule_support.writes(pinged) == [rule_support.pong(0)]
    as "the connection still answers a ping"
}

pub fn game_connection_friendship_store_down_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let zed = target(stored:, account: other_account(stored:), name: "Zed Qu")
  let bytes = friendship_support.menu_bytes(name: "Zed Qu", number: 1)
  // The find has no answer: nothing was written, and the connection ends.
  let #(state, finding) = support.read(state: support.in_world(), bytes:)
  let #(state, lost) =
    support.answer(state:, taken: finding, outcome: step.NoAnswerInTime)
  assert support.written_ids(lost) == []
    as "no 0x03B5 or 0x03C4 is written for a find that no answer came to"
  let #(_, saved) =
    support.answer(
      state:,
      taken: lost,
      outcome: store_support.stored_answer(stored:, taken: lost),
    )
  assert support.disconnect(saved, support.keyed()) == LostUserServer
    as "the connection ends with reason 8 after the place is saved"
  assert store_support.friendships_found(stored:) == []
    as "the find wrote nothing"
  // The write ran and committed, and its answer is not seen.
  let #(state, finding) = support.read(state: support.in_world(), bytes:)
  let #(state, writing) =
    support.answer(
      state:,
      taken: finding,
      outcome: store_support.stored_answer(stored:, taken: finding),
    )
  let assert store.Friendships(store.AddFriendship(..)) =
    store_asked(taken: writing)
    as "the second ask is the write"
  let _committed = store_support.stored_answer(stored:, taken: writing)
  let #(state, lost) =
    support.answer(state:, taken: writing, outcome: step.NoAnswerInTime)
  assert support.written_ids(lost) == []
    as "the connection never wrote the entry: no 0x03B5 for a write it was not told of"
  let #(_, saved) =
    support.answer(
      state:,
      taken: lost,
      outcome: store_support.stored_answer(stored:, taken: lost),
    )
  assert support.disconnect(saved, support.keyed()) == LostUserServer
    as "the connection ends with reason 8 after the place is saved"
  assert rule_support.stops(saved)
  let assert [row] = store_support.friendships_found(stored:)
    as "the database holds the committed row, which the next login's load gives"
  assert row.other_character_id == store.character_id_number(id: zed)
    && row.friendship_type == 1
  account_store_support.stop(stored.store)
}

/// The ignore and the rival `adds` makes, the connection after them, and for each the target, the
/// entry the client was told of and the add itself, the rival first.
fn both_added(
  stored stored: Stored,
  account account: AccountId,
) -> #(game_connection.State, List(#(Add, store.CharacterId, FriendshipEntry))) {
  list.fold(adds(), #(support.in_world(), []), fn(held, add) {
    let #(state, entries) = held
    let #(state, other, frames) = added_for(state:, stored:, account:, add:)
    #(state, [#(add, other, the_entry(frames:)), ..entries])
  })
}

pub fn game_connection_friendship_remove_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let account = other_account(stored:)
  let #(state, held) = both_added(stored:, account:)
  let assert [#(rival, _, rival_entry), #(ignore, ignore_target, ignore_entry)] =
    held
    as "the ignore and the rival were added"
  assert list.length(store_support.friendships_found(stored:)) == 2
    as "the store holds both rows"
  // The ignore goes by the character's identity: one ask, the removal, since the entry is held.
  let #(state, asked, taken) =
    removed(
      state:,
      stored:,
      bytes: friendship_support.remove_by_identity_bytes(
        realm_id: friendship_support.realm(),
        character_id: store.character_id_number(id: ignore_target),
        number: ignore.row.number,
      ),
    )
  let assert [store.Friendships(store.RemoveFriendship(friendship_id:, ..))] =
    asked
    as "a removal by identity asks the store only to remove the row"
  assert friendship_id == ignore_entry.friendship_id
    as "the row removed is the one the 0x03B5 gave"
  assert support.written_ids(taken) == [0x03C3]
    as "the client is told by one 0x03C3 and nothing else"
  assert friendship_support.removed_in(frames: support.heard(
      taken:,
      cipher: support.keyed(),
    ))
    == [FriendshipRemoved(friendship_id: ignore_entry.friendship_id)]
    as "the 0x03C3 names the ignore's id"
  assert list.map(store_support.friendships_found(stored:), fn(held) {
      held.friendship_id
    })
    == [rival_entry.friendship_id]
    as "the store holds the rival alone"
  // The rival goes by name, as the client sends it: lower case and the realm's own name.
  let #(_, asked, taken) =
    removed(
      state:,
      stored:,
      bytes: friendship_support.remove_by_name_bytes(
        name: string.lowercase(rival.name),
        realm_name: friendship_support.realm_name(),
        number: rival.row.number,
      ),
    )
  let assert [
    store.Friendships(store.FindCharacterByName(..)),
    store.Friendships(store.RemoveFriendship(friendship_id:, ..)),
  ] = asked
    as "a removal by name asks the store to find the name, then to remove the row"
  assert friendship_id == rival_entry.friendship_id
    as "the row removed is the one the 0x03B5 gave"
  assert support.written_ids(taken) == [0x03C3]
    as "the client is told by one 0x03C3 and nothing else"
  assert friendship_support.removed_in(frames: support.heard(
      taken:,
      cipher: support.keyed(),
    ))
    == [FriendshipRemoved(friendship_id: rival_entry.friendship_id)]
    as "the 0x03C3 names the rival's id"
  assert store_support.friendships_found(stored:) == []
    as "the store holds no row: the next login's load is empty"
  // The relog: the play sends an empty list, a count of 0.
  let #(effects, _) =
    world_entry_support.entry_after_the_stored_load(
      tables: character_tables.shared(),
      answer: store_support.found(stored:),
    )
  assert world_entry_support.friendship_lists(
      frames: world_entry_support.frames_of(effects:),
    )
    == [friendship_list.FriendshipList(entries: [])]
    as "the play sends one 0x03BE with no entry"
  account_store_support.stop(stored.store)
}

pub fn game_connection_friendship_remove_of_a_deleted_character_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let account = other_account(stored:)
  let assert [add, ..] = adds() as "the first add is the ignore"
  let Add(row:, name:, ..) = add
  let #(state, other, frames) =
    added_for(state: support.in_world(), stored:, account:, add:)
  let entry = the_entry(frames:)
  assert list.length(store_support.friendships_found(stored:)) == 1
    as "the store holds the row"
  // The target is deleted, and the row goes with it (the cascade of the foreign key).
  let assert store.ForSelect(store.Deleted(store.CharacterDeleted)) =
    account_store_support.ask(
      store: stored.store,
      request: store.Select(store.DeleteCharacter(account, other)),
    )
    as "the store deletes the target"
  assert store_support.friendships_found(stored:) == []
    as "the row went with the character"
  // The connection still holds the entry: a removal by identity asks the removal of the row.
  let #(state, taken) =
    support.read(
      state:,
      bytes: friendship_support.remove_by_identity_bytes(
        realm_id: friendship_support.realm(),
        character_id: store.character_id_number(id: other),
        number: row.number,
      ),
    )
  let assert store.Friendships(
    store.RemoveFriendship(friendship_id:, ..) as asked,
  ) = store_asked(taken:)
    as "the removal by identity asks the store to remove the row"
  assert friendship_id == entry.friendship_id
    as "the row asked is the one the 0x03B5 gave"
  let answer =
    store_support.through_the_store(stored:, request: store.Friendships(asked))
  assert answer == store.ForFriendships(store.FriendshipMissing)
    as "the store no longer holds the row"
  let #(state, told) =
    support.answer(
      state:,
      taken:,
      outcome: step.Answer(connection_exchange.FromStore(answer)),
    )
  assert rule_support.asked(told) == None && !rule_support.stops(told)
    as "the connection goes on"
  assert friendship_support.removed_in(frames: support.heard(
      taken: told,
      cipher: support.keyed(),
    ))
    == [FriendshipRemoved(friendship_id: entry.friendship_id)]
    as "the entry leaves the client's window: one 0x03C3 with its id"
  assert support.written_ids(told) == [0x03C3] as "and nothing else is written"
  // A removal by that name: no character has it now, so the find answers not found.
  let sent = string.lowercase(name)
  let #(_, asked, taken) =
    removed(
      state:,
      stored:,
      bytes: friendship_support.remove_by_name_bytes(
        name: sent,
        realm_name: "",
        number: row.number,
      ),
    )
  let assert [store.Friendships(store.FindCharacterByName(..))] = asked
    as "the removal by name stops at the find"
  assert friendship_support.results_in(frames: support.heard(
      taken:,
      cipher: support.keyed(),
    ))
    == [FriendshipResult(name: sent, result: not_found)]
    as "the client is told result 0 with the name as it sent it"
  assert support.written_ids(taken) == [0x03C4] as "and nothing else"
  assert store_support.friendships_found(stored:) == []
    as "the store holds no row"
  let #(effects, _) =
    world_entry_support.entry_after_the_stored_load(
      tables: character_tables.shared(),
      answer: store_support.found(stored:),
    )
  assert world_entry_support.friendship_lists(
      frames: world_entry_support.frames_of(effects:),
    )
    == [friendship_list.FriendshipList(entries: [])]
    as "the relog's list is empty"
  account_store_support.stop(stored.store)
}

/// A character of the store that no one has logged in, which a test adds by name.
type Target {
  Target(name: String, id: store.CharacterId)
}

/// A number under 676 as two lower-case letters, since a character's name holds no digit
/// (`character_name_follows_rule_0`): 0 is "aa" and 27 is "bb".
fn letters(number number: Int) -> String {
  let alphabet = "abcdefghijklmnopqrstuvwxyz"
  string.slice(alphabet, at_index: number / 26, length: 1)
  <> string.slice(alphabet, at_index: number % 26, length: 1)
}

/// `count` characters of `account`, named "Target " and the letters of a number from `first` up,
/// so that two calls with numbers that do not meet make no name twice. Gives them in the order
/// made.
fn targets(
  stored stored: Stored,
  account account: AccountId,
  count count: Int,
  first first: Int,
) -> List(Target) {
  int.range(from: first, to: first + count, with: [], run: fn(made, number) {
    let name = "Target " <> letters(number:)
    [target_besides_the_player(stored:, account:, name:), ..made]
  })
  |> list.reverse
}

/// The target named `name`, or, when the store numbers its row as the tests' player, whom the add
/// of oneself refuses, the same name with an "x" after it on the next row, that first row left
/// unused.
fn target_besides_the_player(
  stored stored: Stored,
  account account: AccountId,
  name name: String,
) -> Target {
  let id = target(stored:, account:, name:)
  case id == support.world_character().character_id {
    True -> target_besides_the_player(stored:, account:, name: name <> "x")
    False -> Target(name:, id:)
  }
}

/// What an ask of the store is about: the folded name a find holds, or the character a write of
/// a row holds.
type Aimed {
  Finds(folded_name: String)
  Writes(other: Int)
}

fn aimed(asked asked: store.Request) -> Aimed {
  case asked {
    store.Friendships(store.FindCharacterByName(folded_name:)) ->
      Finds(folded_name:)
    store.Friendships(store.AddFriendship(other_character_id:, ..)) ->
      Writes(other: store.character_id_number(id: other_character_id))
    _ -> panic as "an add asks the store only to find a name and to write a row"
  }
}

/// The adds of `kind` for each target, one after the other as the client sends them, each carried
/// out by the real store: the connection after them and the entry the client was told of for each
/// target, in order.
fn filled(
  state state: game_connection.State,
  stored stored: Stored,
  kind kind: friendship_support.Row,
  targets targets: List(Target),
) -> #(game_connection.State, List(FriendshipEntry)) {
  let #(state, entries) =
    list.fold(targets, #(state, []), fn(held, other) {
      let #(state, entries) = held
      let #(state, frames) =
        added(
          state:,
          stored:,
          bytes: friendship_support.menu_bytes(
            name: other.name,
            number: kind.number,
          ),
        )
      let entry = the_entry(frames:)
      assert entry.character_id == store.character_id_number(id: other.id)
        && entry.friendship_type == kind.number
        as { other.name <> ": the entry names the target and the kind" }
      #(state, [entry, ..entries])
    })
  #(state, list.reverse(entries))
}

/// The add of `name` of the type `number` carried out by the real store when the list of that
/// kind is full: the find is the only ask, the one 0x03C4 carries `result` with the name as sent,
/// and the connection goes on. Gives the connection after it.
fn refused(
  state state: game_connection.State,
  stored stored: Stored,
  name name: String,
  number number: Int,
  result result: Int,
) -> game_connection.State {
  let #(state, finding) =
    support.read(state:, bytes: friendship_support.menu_bytes(name:, number:))
  let assert store.Friendships(store.FindCharacterByName(..)) =
    store_asked(taken: finding)
    as { name <> ": the add asks the store to find the name" }
  let #(state, answered) =
    support.answer(
      state:,
      taken: finding,
      outcome: store_support.stored_answer(stored:, taken: finding),
    )
  assert rule_support.asked(answered) == None && !rule_support.stops(answered)
    as { name <> ": the refusal asks nothing more and the connection goes on" }
  assert support.written_ids(answered) == [0x03C4]
    as { name <> ": nothing is written but the refusal" }
  assert friendship_support.results_in(frames: support.heard(
      taken: answered,
      cipher: support.keyed(),
    ))
    == [FriendshipResult(name:, result:)]
    as {
      name
      <> ": the 0x03C4 holds the result for a full list and the name as sent"
    }
  state
}

pub fn a_hundred_adds_in_one_read_are_answered_0x3b5_in_order_one_ask_at_a_time_and_each_is_saved_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let account = other_account(stored:)
  let count = friendship_support.list_limit
  let others = targets(stored:, account:, count:, first: 1)
  // One read holds the hundred add frames.
  let bytes =
    bit_array.concat(
      list.map(others, fn(other) {
        friendship_support.menu_bytes(name: other.name, number: 1)
      }),
    )
  let #(state, first) = support.read(state: support.in_world(), bytes:)
  let #(_, asked, last) =
    served(state:, stored:, taken: first, most: 2 * count, asked: [])
  // Each add asks the find of its name, then the write of its row: the asks come in the order
  // the adds were sent, and every step asks at most one thing.
  assert list.map(asked, fn(each) { aimed(asked: each.asked) })
    == list.flat_map(others, fn(other) {
      [
        Finds(folded_name: character_name.fold(name: other.name)),
        Writes(other: store.character_id_number(id: other.id)),
      ]
    })
    as "200 asks: a find and a write for each target, in the order sent"
  // A write's answer tells the client of its entry, in the step that also takes the next add,
  // so the next find has the one 0x03B5 before it and a write has none.
  assert list.map(asked, fn(each) { list.length(each.written_before) })
    == list.append([0, 0], list.flatten(list.repeat([1, 0], count - 1)))
    as "the 0x03B5 of an add is written when its write is answered, and not before"
  let told =
    list.append(
      list.flat_map(asked, fn(each) { each.written_before }),
      support.heard(taken: last, cipher: support.keyed()),
    )
  assert list.map(told, fn(frame) { frame.message_id })
    == list.repeat(0x03B5, count)
    as "the client is told 100 times by the 0x03B5 alone"
  let entries =
    list.map(friendship_support.added_in(frames: told), fn(added) {
      added.entry
    })
  assert list.map(entries, fn(entry) { entry.character_id })
    == list.map(others, fn(other) { store.character_id_number(id: other.id) })
    as "the 0x03B5 name the targets in the order the adds were sent"
  // The store holds the 100 rows, in friendship id order, with the ids the client was told.
  let held = store_support.friendships_found(stored:)
  assert list.map(held, fn(row) { #(row.friendship_id, row.other_character_id) })
    == list.map(entries, fn(entry) {
      #(entry.friendship_id, entry.character_id)
    })
    as "100 rows are saved, each with the id and the target its 0x03B5 gave"
  assert list.sort(
      list.map(held, fn(row) { row.friendship_id }),
      by: int.compare,
    )
    == list.map(held, fn(row) { row.friendship_id })
    as "and the load gives them in friendship id order"
  account_store_support.stop(stored.store)
}

pub fn the_101st_add_of_a_kind_is_refused_and_the_other_kind_still_adds_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let account = other_account(stored:)
  let limit = friendship_support.list_limit
  let ignore = friendship_support.row_of(number: 1)
  let rival = friendship_support.row_of(number: 3)
  // 101 targets for each kind, none the other's.
  let assert #(ignores, [extra_ignore]) =
    targets(stored:, account:, count: limit + 1, first: 1)
    |> list.split(limit)
    as "the first 100 targets are added and the last is refused"
  let assert #(rivals, [extra_rival]) =
    targets(stored:, account:, count: limit + 1, first: limit + 2)
    |> list.split(limit)
    as "the first 100 targets are added and the last is refused"
  let #(state, told) =
    filled(state: support.in_world(), stored:, kind: ignore, targets: ignores)
  assert list.length(told) == limit as "100 ignores are added"
  // The 101st ignore: the store finds the name and nothing is written.
  let state =
    refused(
      state:,
      stored:,
      name: extra_ignore.name,
      number: ignore.number,
      result: full_ignore_list,
    )
  assert list.length(store_support.friendships_found(stored:)) == limit
    as "the refused ignore wrote no row"
  // With 100 ignores held, rivals still add: 100 of them.
  let #(state, told) = filled(state:, stored:, kind: rival, targets: rivals)
  assert list.length(told) == limit
    as "100 rivals are added while 100 ignores are held"
  let state =
    refused(
      state:,
      stored:,
      name: extra_rival.name,
      number: rival.number,
      result: full_rival_list,
    )
  let held = store_support.friendships_found(stored:)
  assert list.count(held, fn(row) { row.friendship_type == ignore.number })
    == limit
    && list.count(held, fn(row) { row.friendship_type == rival.number })
    == limit
    && list.length(held) == 2 * limit
    as "the store holds 100 rows of each kind and none for the refused adds"
  let #(_, pinged) = support.read(state:, bytes: rule_support.ping(0))
  assert rule_support.writes(pinged) == [rule_support.pong(0)]
    as "the connection goes on after the refusals: it still answers a ping"
  account_store_support.stop(stored.store)
}

pub fn a_full_list_is_sent_whole_in_the_0x3be_of_the_next_login_and_the_next_add_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let account = other_account(stored:)
  let limit = friendship_support.list_limit
  let assert #(seeded, [extra]) =
    targets(stored:, account:, count: limit + 1, first: 1)
    |> list.split(limit)
    as "the first 100 targets are seeded and the last is refused"
  // The rows are written by the store, as an earlier session left them.
  list.each(seeded, fn(other) {
    let assert store.ForFriendships(store.FriendshipSaved(..)) =
      store_support.through_the_store(
        stored:,
        request: store.Friendships(store.AddFriendship(
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch: character_support.epoch(1),
          other_character_id: other.id,
          friendship_type: store.Ignore,
          note: "",
        )),
      )
      as { other.name <> ": the store saves the row" }
  })
  let held = store_support.friendships_found(stored:)
  assert list.length(held) == limit as "the store holds 100 rows"
  // The next login: one 0x03BE holds the 100 entries, in friendship id order.
  let #(effects, _) =
    world_entry_support.entry_after_the_stored_load(
      tables: character_tables.shared(),
      answer: store_support.found(stored:),
    )
  let assert [listing] =
    world_entry_support.friendship_lists(frames: world_entry_support.frames_of(
      effects:,
    ))
    as "the play sends one 0x03BE"
  let ids = list.map(listing.entries, fn(entry) { entry.friendship_id })
  assert list.length(ids) == limit && list.sort(ids, by: int.compare) == ids
    as "the 0x03BE holds 100 entries in friendship id order"
  assert list.map(listing.entries, without_realm)
    == list.map(held, fn(row) {
      #(
        row.friendship_id,
        row.other_character_id,
        row.note,
        row.friendship_type,
      )
    })
    as "each entry is the stored row: the id, the other character, the note and the type"
  // The connection that loaded them refuses the 101st add of the kind.
  let #(state, _) = support.entered_holding_friendships(friendships: held)
  let _after_the_refusal =
    refused(
      state:,
      stored:,
      name: extra.name,
      number: 1,
      result: full_ignore_list,
    )
  assert list.length(store_support.friendships_found(stored:)) == limit
    as "the refused add wrote no row"
  account_store_support.stop(stored.store)
}
