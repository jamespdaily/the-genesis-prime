//// The link's intents (`genesis_prime/game/intent/link`): the body of each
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
//// - The reader of the client stops with 0x80070026 when a body ends inside a
////   field (`character_message_vector_test`), so a body cut short is refused,
////   except where the body is empty, or ends in a whole frame that the frame's
////   own reader checks (a row says which).
//// - The routing table (`genesis_prime/game/routing`) is the second source of
////   the rows: the link's ids in it are exactly the rows here.

import dropped_support
import genesis_prime/game/dropped
import genesis_prime/game/intent/link
import genesis_prime/game/routing.{InsideWorldMessage, OnItsOwn}
import genesis_prime/message/create_character.{CreateCharacter}
import genesis_prime/message/delete_character.{DeleteCharacter}
import genesis_prime/message/game_hello_reply.{GameHelloReply}
import genesis_prime/message/play_character.{PlayCharacter}
import genesis_prime/message/rename_character.{RenameCharacter}
import genesis_prime/message/world_message.{WorldMessage}
import gleam/bit_array
import gleam/int
import gleam/list
import message_support
import owned_test

/// What the body cut one byte short gives.
type Cut {
  /// The client's reader refuses it, under the row's own id.
  Refused
  /// The body is empty, so there is no byte to cut.
  NothingToCut
  /// The body ends in a whole frame, which the reader takes to the end of the
  /// body: a shorter frame still decodes, and the frame's own reader refuses it
  /// when the connection reads it (0x038C).
  FrameLeftToItsReader
  /// The carrier's frame is cut, so it holds no whole frame (0x025C).
  CarrierFrameCut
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
      FrameLeftToItsReader,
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
      CarrierFrameCut,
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
    recorded(0x023C, fn(report) {
      case report {
        dropped.Watchdog(..) -> True
        _ -> False
      }
    }),
    recorded(0x0240, fn(report) {
      case report {
        dropped.FrameTime(..) -> True
        _ -> False
      }
    }),
    recorded(0x023F, fn(report) {
      case report {
        dropped.Network(..) -> True
        _ -> False
      }
    }),
    recorded(0x023E, fn(report) {
      case report {
        dropped.Graphics(..) -> True
        _ -> False
      }
    }),
    recorded(0x023D, fn(report) {
      case report {
        dropped.Statistic(..) -> True
        _ -> False
      }
    }),
    recorded(0x0241, fn(report) {
      case report {
        dropped.PreGame(..) -> True
        _ -> False
      }
    }),
    recorded(0x012B, fn(report) {
      case report {
        dropped.Setting(..) -> True
        _ -> False
      }
    }),
    recorded(0x0180, fn(report) {
      case report {
        dropped.Scanbot(..) -> True
        _ -> False
      }
    }),
    recorded(0x03ED, fn(report) {
      case report {
        dropped.OwnAuctions(..) -> True
        _ -> False
      }
    }),
    recorded(0x03EC, fn(report) {
      case report {
        dropped.OwnCommodityOrders(..) -> True
        _ -> False
      }
    }),
    recorded(0x0269, fn(report) {
      case report {
        dropped.CreddExchange(..) -> True
        _ -> False
      }
    }),
    recorded(0x018F, fn(report) {
      case report {
        dropped.Trade(..) -> True
        _ -> False
      }
    }),
    recorded(0x0570, fn(report) {
      case report {
        dropped.InputKeySet(..) -> True
        _ -> False
      }
    }),
  ]
}

fn cut_short(body: BitArray) -> BitArray {
  let assert Ok(shorter) =
    bit_array.slice(body, 0, bit_array.byte_size(body) - 1)
    as "a body with a byte to cut"
  shorter
}

fn cut_decode(row: Row) -> Result(link.Intent, link.Refusal) {
  link.decode(message_id: row.message_id, body: cut_short(row.body))
}

pub fn every_row_of_the_routing_table_the_link_owns_decodes_to_its_intent_or_is_refused_by_its_own_id_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(rows(), fn(row) {
    let named = "0x" <> int.to_base16(row.message_id) <> ": " <> row.why
    let assert Ok(intent) =
      link.decode(message_id: row.message_id, body: row.body)
      as { named <> " decodes" }
    assert row.expected(intent) as { named <> " is the row's intent" }
    case row.cut {
      NothingToCut -> Nil
      Refused -> {
        assert refused_as_undecoded(cut_decode(row), row.message_id)
          as { named <> " cut short is refused under its own id" }
      }
      FrameLeftToItsReader -> {
        assert cut_decode(row)
          == Ok(
            link.WorldCarried(WorldMessage(
              send_kind: 3,
              inner_frame: cut_short(inner_frame_of_0x7e0()),
            )),
          )
          as { named <> " cut short still decodes, its frame being the rest" }
      }
      CarrierFrameCut -> {
        assert holds_no_frame(cut_decode(row))
          as { named <> " cut short holds no whole frame" }
      }
    }
  })
  // The rows are the table's rows of the link, no more and no fewer.
  let owned =
    [OnItsOwn, InsideWorldMessage]
    |> list.flat_map(fn(arrival) {
      list.filter(routing.message_ids(arrival:), fn(message_id) {
        routing.placed(arrival:, message_id:)
        |> result_owner
        == Ok(routing.Link)
      })
    })
    |> list.sort(int.compare)
  assert owned
    == list.map(rows(), fn(row) { row.message_id }) |> list.sort(int.compare)
    as "the link's rows of the routing table are the rows of this test"
  assert link.decode(message_id: 0x0637, body: <<>>)
    == Error(link.NotTheLinks(message_id: 0x0637))
    as "0x0637, the player's movement, is the unit's and not the link's"
}

fn refused_as_undecoded(
  outcome: Result(link.Intent, link.Refusal),
  message_id: Int,
) -> Bool {
  case outcome {
    Error(link.NotDecoded(undecoded)) -> undecoded.message_id == message_id
    _ -> False
  }
}

fn holds_no_frame(outcome: Result(link.Intent, link.Refusal)) -> Bool {
  case outcome {
    Error(link.CarrierHoldsNoFrame(..)) -> True
    _ -> False
  }
}

fn result_owner(
  placed: Result(routing.Routed, Nil),
) -> Result(routing.Owner, Nil) {
  case placed {
    Ok(routed) -> Ok(routed.owner)
    Error(Nil) -> Error(Nil)
  }
}
