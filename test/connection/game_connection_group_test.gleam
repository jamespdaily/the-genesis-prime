//// The client's seven group requests (0x416, 0x422, 0x41A, 0x42B, 0x428, 0x446, 0x453) at the
//// connection, before the groups service exists: a body the client's own writer would not make
//// ends the connection, and a whole one is taken with nothing asked, written or ended. Expected
//// values come from these places.
//// - CLAUDE.md, Every change: bytes the client's own reader would refuse end the connection, with
////   the place saved first; a whole frame the server does not know is logged as unhandled and the
////   connection goes on.
//// - The writers' layouts (`opcode.0x416`, `opcode.0x422`, `opcode.0x41a`, `opcode.0x42b`,
////   `opcode.0x428`, `opcode.0x446`, `opcode.0x453`); the bodies below are their widths in order.
//// - WriteWideText 0x140336040 counts a text's units in 15 bits after a one-bit flag, and the
////   client has no shorter limit for an invite name, so the longest name is 32,767 units and a
////   body that declares more units than it holds is not one the client wrote.
//// - 0x42E is sent by GroupLib.SetLootRules (0x140743ff0, a function of the GroupLib table
////   0x140b74d50) and no row takes it yet.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/bit_stream.{TextTooLong}
import genesis_prime/data/message/group_invite.{GroupInvite}
import genesis_prime/platform/step/step.{LogError}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/message_support
import tools/coverage/sent_message
import tools/owned_test

fn text_bits(text text: String) -> List(#(Int, Int)) {
  message_support.wide_text_bits(units: message_support.basic_units(text))
}

pub fn group_codec_overlong_name_ends_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  // The whole bodies of the client's writers.
  let messages = [
    #(
      0x0416,
      message_support.packed(
        list.flatten([text_bits("Zed Qu"), text_bits("Aurin")]),
      ),
    ),
    #(
      0x0422,
      message_support.packed(
        list.flatten([text_bits("Zed Qu"), text_bits("Aurin")]),
      ),
    ),
    #(0x041A, message_support.packed([#(64, 0x1234), #(1, 1), #(32, 3)])),
    #(0x042B, message_support.packed([#(64, 0xABCDEF), #(1, 1)])),
    #(0x0428, message_support.packed([#(64, 0xABCDEF), #(14, 7), #(64, 0x99)])),
    #(0x0446, message_support.packed([#(64, 0xABCDEF), #(14, 7), #(64, 0x99)])),
    #(
      0x0453,
      message_support.packed(
        list.flatten([
          [#(64, 0x77), #(1, 1)],
          text_bits("Bo"),
          [#(1, 1)],
        ]),
      ),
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
      expect_refused(message_id:, name:, what:, body:)
    })
    // The control: the same frame whole is taken, and nothing happens.
    let #(_, taken) =
      support.read(
        state: support.in_world(),
        bytes: support.keyed_world_message(message_id:, body: whole),
      )
    assert rule_support.asked(taken) == None
      && rule_support.writes(taken) == []
      && !rule_support.stops(taken)
      as {
        name
        <> " whole: the refusal above is the length, nothing is asked, written or ended"
      }
  })
  // A name that declares more units than the body holds: the count of 32,767 units is the most a
  // name can declare, and three units follow it.
  let declares_too_many =
    message_support.packed([
      #(1, 1),
      #(15, 32_767),
      #(16, 0x61),
      #(16, 0x62),
      #(16, 0x63),
    ])
  expect_refused(
    message_id: 0x0416,
    name: "0x416",
    what: "a name that declares 32,767 units and holds three",
    body: declares_too_many,
  )
  // The longest name the client can write is 32,767 units; one more has no count.
  let longest = string.repeat("a", times: 32_767)
  assert bit_stream.must(
      GroupInvite(name: longest, realm_name: ""),
      group_invite.encode,
    )
    == message_support.packed(list.flatten([text_bits(longest), text_bits("")]))
    as "a name of 32,767 units is written with its 15-bit count"
  assert group_invite.encode(GroupInvite(
      name: string.repeat("a", times: 32_768),
      realm_name: "",
    ))
    == Error(TextTooLong(field: "name", units: 32_768, limit: 32_767))
    as "a name of 32,768 units has no count in the client's 15 bits"
  // A whole frame the server does not know: logged as unhandled, and the connection goes on.
  let unknown = 0x042E
  assert list.contains(sent_message.all(), unknown)
    && !list.contains(game_connection.taken_message_ids(), unknown)
    as "0x042E is a message the client sends and the server takes no row of"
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

/// A body the client's own writer would not make ends the connection, the player's place saved
/// first, with one error line and nothing written.
fn expect_refused(
  message_id message_id: Int,
  name name: String,
  what what: String,
  body body: BitArray,
) -> Nil {
  let #(state, taken) =
    support.read(
      state: support.in_world(),
      bytes: support.keyed_world_message(message_id:, body:),
    )
  assert support.ask_request(taken)
    == support.save_asked(sequence: 1, place: support.entry_place())
    as {
      name
      <> " with "
      <> what
      <> ": a body the client's writer would not make ends the connection, the player's place saved first"
    }
  assert rule_support.writes(taken) == [] && !rule_support.stops(taken)
  assert list.length(rule_support.logs_of(step: taken, level: LogError)) == 1
    as "and one error line says what the client did"
  let #(_, ended) =
    support.answer(state:, taken:, outcome: support.place_saved())
  assert rule_support.effects_of(ended) == [step.Stop]
    as { name <> ": nothing is written to a client that is no client" }
}
