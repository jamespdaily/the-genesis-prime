//// The link's intents (`genesis_prime/link/intent/link`): the body of each
//// message the link takes decodes to its intent, and the same body cut one byte
//// short is refused under that message's own id. Expected values come from
//// these places.
//// - `vector.opcode.0x58f.body`, `vector.opcode.0x7dd.body`,
////   `vector.opcode.0x352.body` (written as 0x7dd's is), `vector.opcode.0x786.body`
////   and `vector.opcode.0x25b.body`: the client's own bytes, as in
////   `message_vector_test` and `character_message_vector_test`.
//// - `opcode.0x38c`: the value 3 in 5 bits, then the whole frame of the message
////   inside, which is the frame of 0x7e0 (`opcode.0x7e0`).
//// - `opcode.0x25c`: the frame of a 0x25B, whole, in the carrier.
//// - The bodies of the thirteen dropped messages the client sent
////   (`dropped_support`).
//// - The bodies of the seven group requests, the widths of the client's writers in order
////   (`opcode.0x416`, `opcode.0x422`, `opcode.0x41a`, `opcode.0x42b`, `opcode.0x428`,
////   `opcode.0x446`, `opcode.0x453`), as `game_connection_group_test` builds them.
//// - The reader of the client stops with 0x80070026 when a body ends inside a
////   field (`character_message_vector_test`), so a body cut short is refused,
////   except where the body is empty (a row says so).
//// - The routing table (`genesis_prime/link/routing`) is the second source of
////   the rows: the link's ids in it are exactly the rows here.

import connection/intent_support
import genesis_prime/connection/intent
import genesis_prime/data/message/create_character.{CreateCharacter}
import genesis_prime/data/message/delete_character.{DeleteCharacter}
import genesis_prime/data/message/game_hello_reply.{GameHelloReply}
import genesis_prime/data/message/group_invite.{GroupInvite}
import genesis_prime/data/message/group_invite_response.{GroupInviteResponse}
import genesis_prime/data/message/group_kick.{GroupKick}
import genesis_prime/data/message/group_leave.{GroupLeave}
import genesis_prime/data/message/group_promote.{GroupPromote}
import genesis_prime/data/message/group_request_answer.{GroupRequestAnswer}
import genesis_prime/data/message/group_request_join.{GroupRequestJoin}
import genesis_prime/data/message/play_character.{PlayCharacter}
import genesis_prime/data/message/rename_character.{RenameCharacter}
import genesis_prime/data/message/world_message.{WorldMessage}
import genesis_prime/link/dropped
import genesis_prime/link/intent/link
import genesis_prime/link/routing.{InsideWorldMessage, OnItsOwn}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/result
import link/dropped_support
import support/message_support
import tools/owned_test

/// What the body cut one byte short gives.
type Cut {
  /// The client's reader refuses it, under the row's own id.
  Refused
  /// The body is empty, so there is no byte to cut.
  NothingToCut
}

type Row {
  Row(
    message_id: Int,
    body: BitArray,
    expected: fn(link.Intent) -> Bool,
    cut: Cut,
    why: String,
  )
}

fn is(expected: link.Intent) -> fn(link.Intent) -> Bool {
  fn(intent) { intent == expected }
}

/// The body of a 0x025B and the carrier 0x025C that holds its whole frame.
fn create_body() -> BitArray {
  message_support.hex("070000000a41006200200043006400000000000000000000")
}

fn carrier_body() -> BitArray {
  let inner = create_body()
  <<{ 6 + bit_array.byte_size(inner) }:little-size(32), 0x5B, 0x02, inner:bits>>
}

fn inner_frame_of_0x7e0() -> BitArray {
  message_support.hex("06 00 00 00 e0 07")
}

/// The first body the client sent of a dropped message, and the variant of the
/// report it is.
fn recorded(
  message_id message_id: Int,
  report report: fn(dropped.Report) -> Bool,
) -> Row {
  let assert Ok(sent) =
    list.find(dropped_support.recorded(), fn(sent) {
      sent.message_id == message_id
    })
    as "the client was seen to send this message"
  Row(
    message_id:,
    body: sent.body,
    expected: fn(intent) {
      case intent {
        link.Dropped(report: held) -> report(held)
        link.HelloReplied(..)
        | link.WorldCarried(..)
        | link.CharacterListAsked
        | link.CharacterCreateAsked(..)
        | link.CharacterDeleteAsked(..)
        | link.CharacterRenameAsked(..)
        | link.PlayAsked(..) -> False
      }
    },
    cut: case sent.body {
      <<>> -> NothingToCut
      _ -> Refused
    },
    why: sent.what <> " (" <> sent.seen_in <> ")",
  )
}

fn rows() -> List(Row) {
  [
    Row(
      0x058F,
      message_support.hex(
        "d4c3b2a1 0102030405060708090a0b0c0d0e0f10 0000000000000000 06 6a00 6900 6d00 03000000",
      ),
      is(
        link.HelloReplied(GameHelloReply(
          account_id: 0xA1B2C3D4,
          session_key: message_support.session_key(),
          zero: 0,
          account_name: "jim",
          three: 3,
        )),
      ),
      Refused,
      "vector.opcode.0x58f.body",
    ),
    Row(
      0x038C,
      <<3, inner_frame_of_0x7e0():bits>>,
      is(
        link.WorldCarried(WorldMessage(
          send_kind: 3,
          inner_frame: inner_frame_of_0x7e0(),
        )),
      ),
      Refused,
      "opcode.0x38c: 5 bits, then the whole frame of 0x7e0",
    ),
    Row(
      0x07E0,
      <<>>,
      is(link.CharacterListAsked),
      NothingToCut,
      "vector.opcode.0x7e0.frame: the body is empty",
    ),
    Row(
      0x025C,
      carrier_body(),
      is(
        link.CharacterCreateAsked(
          CreateCharacter(
            creation_id: 7,
            name: "Ab Cd",
            path: 0,
            customisation_labels: [],
            customisation_values: [],
            bone_values: [],
          ),
        ),
      ),
      Refused,
      "opcode.0x25c carries the frame of vector.opcode.0x25b.body",
    ),
    Row(
      0x0352,
      message_support.hex("0807060504030201"),
      is(
        link.CharacterDeleteAsked(DeleteCharacter(
          character_id: 0x0102030405060708,
        )),
      ),
      Refused,
      "0x352 is written as 0x7dd is (vector.opcode.0x7dd.body)",
    ),
    Row(
      0x0786,
      message_support.hex("08070605040302010a45006600200047006800"),
      is(
        link.CharacterRenameAsked(RenameCharacter(
          character_id: 0x0102030405060708,
          name: "Ef Gh",
        )),
      ),
      Refused,
      "vector.opcode.0x786.body",
    ),
    Row(
      0x07DD,
      message_support.hex("0807060504030201"),
      is(link.PlayAsked(PlayCharacter(character_id: 0x0102030405060708))),
      Refused,
      "vector.opcode.0x7dd.body",
    ),
    recorded(message_id: 0x023C, report: fn(report) {
      case report {
        dropped.Watchdog(..) -> True
        _ -> False
      }
    }),
    recorded(message_id: 0x0240, report: fn(report) {
      case report {
        dropped.FrameTime(..) -> True
        _ -> False
      }
    }),
    recorded(message_id: 0x023F, report: fn(report) {
      case report {
        dropped.Network(..) -> True
        _ -> False
      }
    }),
    recorded(message_id: 0x023E, report: fn(report) {
      case report {
        dropped.Graphics(..) -> True
        _ -> False
      }
    }),
    recorded(message_id: 0x023D, report: fn(report) {
      case report {
        dropped.Statistic(..) -> True
        _ -> False
      }
    }),
    recorded(message_id: 0x0241, report: fn(report) {
      case report {
        dropped.PreGame(..) -> True
        _ -> False
      }
    }),
    recorded(message_id: 0x012B, report: fn(report) {
      case report {
        dropped.Setting(..) -> True
        _ -> False
      }
    }),
    recorded(message_id: 0x0180, report: fn(report) {
      case report {
        dropped.Scanbot(..) -> True
        _ -> False
      }
    }),
    recorded(message_id: 0x03ED, report: fn(report) {
      case report {
        dropped.OwnAuctions(..) -> True
        _ -> False
      }
    }),
    recorded(message_id: 0x03EC, report: fn(report) {
      case report {
        dropped.OwnCommodityOrders(..) -> True
        _ -> False
      }
    }),
    recorded(message_id: 0x0269, report: fn(report) {
      case report {
        dropped.CreddExchange(..) -> True
        _ -> False
      }
    }),
    recorded(message_id: 0x018F, report: fn(report) {
      case report {
        dropped.Trade(..) -> True
        _ -> False
      }
    }),
    recorded(message_id: 0x0570, report: fn(report) {
      case report {
        dropped.InputKeySet(..) -> True
        _ -> False
      }
    }),
    group_row(
      0x0416,
      packed_text_pair("Zed Qu", "Aurin"),
      dropped.Invites(GroupInvite(name: "Zed Qu", realm_name: "Aurin")),
      "the writer of opcode.0x416: a name and a realm name",
    ),
    group_row(
      0x0422,
      packed_text_pair("Zed Qu", "Aurin"),
      dropped.AsksToJoin(GroupRequestJoin(name: "Zed Qu", realm_name: "Aurin")),
      "the writer of opcode.0x422: a name and a realm name",
    ),
    group_row(
      0x041A,
      message_support.packed([#(64, 0x1234), #(1, 1), #(32, 3)]),
      dropped.AnswersInvite(GroupInviteResponse(
        invite_id: 0x1234,
        accepted: 1,
        roles: 3,
      )),
      "the writer of opcode.0x41a: an invite id, one bit and a 32-bit roles word",
    ),
    group_row(
      0x042B,
      message_support.packed([#(64, 0xABCDEF), #(1, 1)]),
      dropped.Leaves(GroupLeave(group_id: 0xABCDEF, disband: 1)),
      "the writer of opcode.0x42b: a group id and one bit",
    ),
    group_row(
      0x0428,
      message_support.packed([#(64, 0xABCDEF), #(14, 7), #(64, 0x99)]),
      dropped.Kicks(GroupKick(
        group_id: 0xABCDEF,
        realm_id: 7,
        character_id: 0x99,
      )),
      "the writer of opcode.0x428: a group id, a realm id and a character id",
    ),
    group_row(
      0x0446,
      message_support.packed([#(64, 0xABCDEF), #(14, 7), #(64, 0x99)]),
      dropped.Promotes(GroupPromote(
        group_id: 0xABCDEF,
        realm_id: 7,
        character_id: 0x99,
      )),
      "the writer of opcode.0x446: a group id, a realm id and a character id",
    ),
    group_row(
      0x0453,
      message_support.packed(
        list.flatten([
          [#(64, 0x77), #(1, 1)],
          text_bits("Bo"),
          [#(1, 1)],
        ]),
      ),
      dropped.AnswersRequest(GroupRequestAnswer(
        request_token: 0x77,
        accepted: 1,
        requester_name: "Bo",
        answers_request: 1,
      )),
      "the writer of opcode.0x453: a token, one bit, a name and one bit",
    ),
  ]
}

fn text_bits(text text: String) -> List(#(Int, Int)) {
  message_support.wide_text_bits(units: message_support.basic_units(text))
}

fn packed_text_pair(first: String, second: String) -> BitArray {
  message_support.packed(list.flatten([text_bits(first), text_bits(second)]))
}

/// A group request the link takes and drops, whole as the client's writer makes it.
fn group_row(
  message_id: Int,
  body: BitArray,
  request: dropped.GroupRequest,
  why: String,
) -> Row {
  Row(
    message_id:,
    body:,
    expected: is(link.Dropped(report: dropped.Group(request:))),
    cut: Refused,
    why:,
  )
}

pub fn every_row_of_the_routing_table_the_link_owns_decodes_to_its_intent_or_is_refused_by_its_own_id_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(rows(), fn(row) {
    let named = "0x" <> int.to_base16(row.message_id) <> ": " <> row.why
    let assert Ok(taken) =
      intent.for_link(message_id: row.message_id, body: row.body)
      as { named <> " decodes" }
    assert row.expected(taken) as { named <> " is the row's intent" }
    case row.cut {
      NothingToCut -> Nil
      Refused -> {
        assert intent_support.refused_as_undecoded(
          outcome: intent.for_link(
            message_id: row.message_id,
            body: intent_support.cut_short(row.body),
          ),
          message_id: row.message_id,
        )
          as { named <> " cut short is refused under its own id" }
      }
    }
  })
  // The rows are the table's rows of the link, no more and no fewer.
  let owned =
    [OnItsOwn, InsideWorldMessage]
    |> list.flat_map(fn(arrival) {
      list.filter(routing.message_ids(arrival:), fn(message_id) {
        result.map(routing.placed(arrival:, message_id:), fn(routed) {
          routed.owner
        })
        == Ok(routing.Link)
      })
    })
    |> list.sort(int.compare)
  assert owned
    == list.map(rows(), fn(row) { row.message_id }) |> list.sort(int.compare)
    as "the link's rows of the routing table are the rows of this test"
}
