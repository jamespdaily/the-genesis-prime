//// Random bytes at the game connection's rule: whatever a client sends, the connection goes on or
//// ends deliberately, and a crash is a failure. Each property runs `bad_bytes_support.cases`
//// cases at the three stages that take frames (`bad_bytes_support.placed`). Expected values come
//// from these places.
//// - What a connection may do: go on, ask, or end with one error line and nothing written
////   (CLAUDE.md: bytes the client's own reader would refuse end the connection; a whole frame the
////   server does not know yet is logged as unhandled and the connection goes on).
//// - The unhandled line: a warning the first time an id is seen and a debug line after
////   (`genesis_prime/platform/client_connection.unhandled`).
//// - The first message: 0x058F alone is taken before the hello reply (opcode.0x58f).
//// - The frame: a length under 6 or over 131,070 is refused as soon as its 4 bytes have arrived
////   (ParseWrappedMessage 0x140331620, MessageSizeLimit 0x140335ec0).
//// - 0x038C's kind: the client writes 3, 11 and 19 (opcode.0x38c.send_kind, 0x14007e180).

import bots/game_client
import genesis_prime/data/message/client_message
import genesis_prime/data/message/world_message.{WorldMessage}
import genesis_prime/link/routing.{InsideWorldMessage, OnItsOwn}
import genesis_prime/platform/socket/frame
import genesis_prime/platform/step/step
import gleam/bit_array
import gleam/int
import gleam/list
import qcheck
import support/bad_bytes_support as bytes
import support/connection_rule_support as rule
import support/game_connection_support as connection_support
import tools/owned_test

fn config() -> qcheck.Config {
  qcheck.default_config() |> qcheck.with_test_count(bytes.cases)
}

/// An empty body, a body of 64 zero bytes and one of 64 bytes of 0xFF: with the random bodies,
/// each row of the table is read at each stage in these shapes too.
fn fixed_bodies() -> List(BitArray) {
  [
    <<>>,
    bit_array.concat(list.repeat(<<0>>, 64)),
    bit_array.concat(list.repeat(<<0xFF>>, 64)),
  ]
}

pub fn any_body_for_a_routed_id_is_read_or_refused_never_crashes_test() -> Nil {
  use <- owned_test.run(60_000)
  let stages = bytes.placed()
  let check = fn(arrival, id, body) {
    list.each(stages, fn(placed) {
      let sent =
        bytes.arriving(arrival:, message_id: id, body:, cipher: placed.cipher)
      let #(_, step) = connection_support.read(state: placed.state, bytes: sent)
      let what =
        "0x"
        <> int.to_base16(id)
        <> case arrival {
          OnItsOwn -> ""
          InsideWorldMessage -> " inside 0x038C"
        }
        <> " "
        <> bytes.name(placed.stage)
        <> " with a body of "
        <> int.to_string(bit_array.byte_size(body))
        <> " bytes"
      assert bytes.problem(step) == Ok(Nil) as what
    })
  }
  list.each(bytes.rows(), fn(row) {
    list.each(fixed_bodies(), fn(body) { check(row.0, row.1, body) })
  })
  qcheck.run(config(), qcheck.tuple2(bytes.a_row(), bytes.bodies()), fn(drawn) {
    let #(#(arrival, id), body) = drawn
    check(arrival, id, body)
  })
}

pub fn any_bytes_at_every_stage_give_continue_or_a_deliberate_end_test() -> Nil {
  use <- owned_test.run(60_000)
  let stages = bytes.placed()
  qcheck.run(
    config(),
    qcheck.tuple2(bytes.shapes(), qcheck.bounded_int(from: 0, to: 1000)),
    fn(drawn) {
      let #(shape, cut) = drawn
      list.each(stages, fn(placed) {
        let sent = bytes.bytes_of(shape:, cipher: placed.cipher)
        list.each(bytes.read_in_two(placed:, bytes: sent, cut:), fn(step) {
          assert bytes.problem(step) == Ok(Nil)
            as { bytes.name(placed.stage) <> ": " <> string_of(shape) }
        })
      })
    },
  )
}

fn string_of(shape: bytes.Shape) -> String {
  case shape {
    bytes.Raw(bytes) -> "raw " <> int.to_string(bit_array.byte_size(bytes))
    bytes.Lying(length:, message_id:, ..) ->
      "a frame of 0x"
      <> int.to_base16(message_id)
      <> " claiming "
      <> int.to_string(length)
    bytes.Plain(message_id:, ..) ->
      "a plain frame of 0x" <> int.to_base16(message_id)
    bytes.Wrapped(message_id:, ..) -> "0x" <> int.to_base16(message_id)
    bytes.WrappedInside(message_id:, ..) ->
      "0x" <> int.to_base16(message_id) <> " inside 0x038C"
    bytes.WrapperOfBytes(..) -> "a wrapper of bytes"
  }
}

pub fn an_id_the_server_does_not_know_is_logged_unhandled_and_the_connection_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let stages = bytes.after_the_hello()
  qcheck.run(
    config(),
    qcheck.tuple2(
      qcheck.from_generators(bytes.an_unknown_id(arrival: OnItsOwn), [
        bytes.an_unknown_id(arrival: InsideWorldMessage),
      ]),
      bytes.bodies(),
    ),
    fn(drawn) {
      let #(id, body) = drawn
      list.each([OnItsOwn, InsideWorldMessage], fn(arrival) {
        case routing.placed(arrival:, message_id: id) {
          Ok(_) -> Nil
          Error(Nil) ->
            list.each(stages, fn(placed) {
              let label =
                "0x" <> int.to_base16(id) <> " " <> bytes.name(placed.stage)
              let sent =
                bytes.arriving(
                  arrival:,
                  message_id: id,
                  body:,
                  cipher: placed.cipher,
                )
              let #(state, first) =
                connection_support.read(state: placed.state, bytes: sent)
              assert rule.logs_of(step: first, level: step.LogError) == []
                && !bytes.ended_or_asked(first)
                && rule.writes(first) == []
                as {
                  label <> ": the first sight is no error and writes nothing"
                }
              assert list.length(rule.logs_of(
                  step: first,
                  level: step.LogWarning,
                ))
                == 1
                as { label <> ": the first sight is one warning" }
              let #(state, again) = connection_support.read(state:, bytes: sent)
              assert rule.logs_of(step: again, level: step.LogWarning) == []
                && !bytes.ended_or_asked(again)
                as { label <> ": the second sight is no warning and goes on" }
              let #(_, pinged) =
                connection_support.read(state:, bytes: rule.ping(3))
              assert rule.writes(pinged) == [rule.pong(3)]
                as { label <> ": the connection still answers a ping" }
            })
        }
      })
    },
  )
}

pub fn a_message_before_the_hello_ends_the_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert [before, ..] = bytes.placed()
  qcheck.run(
    config(),
    qcheck.tuple2(qcheck.bounded_int(from: 0, to: 0xFFFF), bytes.bodies()),
    fn(drawn) {
      let #(id, body) = drawn
      case id {
        0x058F -> Nil
        _ -> {
          let sent =
            bytes.arriving(
              arrival: OnItsOwn,
              message_id: id,
              body:,
              cipher: before.cipher,
            )
          let #(_, step) =
            connection_support.read(state: before.state, bytes: sent)
          assert bytes.ends_with_an_error(step)
            as {
              "0x"
              <> int.to_base16(id)
              <> " before the hello reply ends the login with one error line"
            }
          assert bytes.error_text(step)
            == "the first message of a game connection is 0x058F, not "
            <> frame.message_text(id)
            as "opcode.0x58f: the first message names the id that came instead"
        }
      }
    },
  )
}

pub fn a_frame_over_131070_bytes_is_refused_before_its_body_arrives_test() -> Nil {
  use <- owned_test.run(60_000)
  let stages = bytes.after_the_hello()
  qcheck.run(
    config(),
    qcheck.from_generators(qcheck.bounded_int(from: 131_071, to: 0xFFFFFFFF), [
      qcheck.constant(131_071),
      qcheck.constant(0xFFFFFFFF),
    ]),
    fn(length) {
      assert frame.take(<<length:size(32)-little>>)
        == Error(frame.LengthOverLimit(length))
        as "MessageSizeLimit 0x140335ec0: 131070 is the most, refused with only the length read"
      assert frame.take(<<length:size(32)-little, 0x0244:size(16)-little>>)
        == Error(frame.LengthOverLimit(length))
        as "and with the header read, though no body has arrived"
      list.each(stages, fn(placed) {
        let #(_, step) =
          connection_support.read(state: placed.state, bytes: <<
            length:size(32)-little,
            0x0244:size(16)-little,
          >>)
        assert bytes.ends_with_an_error(step)
          as {
            "length "
            <> int.to_string(length)
            <> " "
            <> bytes.name(placed.stage)
            <> ": "
            <> bytes.error_text(step)
          }
      })
    },
  )
}

pub fn a_send_kind_other_than_3_11_or_19_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(inner) = frame.encode(0x0000, <<1>>) as "a ping frames"
  let kinds =
    list.filter(
      int.range(from: 0, to: 32, with: [], run: fn(kinds, kind) {
        [kind, ..kinds]
      }),
      fn(kind) { !list.contains([3, 11, 19], kind) },
    )
  assert list.length(kinds) == 29 as "the 5-bit field's other values"
  list.each(kinds, fn(kind) {
    let assert Ok(carried) =
      world_message.encode(WorldMessage(send_kind: kind, inner_frame: inner))
      as "0x38C encodes"
    list.each(bytes.after_the_hello(), fn(placed) {
      let sent =
        game_client.client_bytes(
          message_id: 0x038C,
          body: carried,
          cipher: placed.cipher,
        )
      let #(_, step) = connection_support.read(state: placed.state, bytes: sent)
      assert bytes.problem(step) == Ok(Nil)
        && list.length(rule.logs_of(step:, level: step.LogError)) == 1
        && bytes.ended_or_asked(step)
        as {
          "0x38C with kind "
          <> int.to_string(kind)
          <> " "
          <> bytes.name(placed.stage)
          <> " ends the connection: the client's senders write 3, 11 and 19 only"
        }
    })
  })
}

pub fn a_field_outside_the_clients_range_is_refused_not_clamped_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.run(config(), qcheck.tuple2(bytes.ids(), bytes.bodies()), fn(drawn) {
    let #(id, body) = drawn
    case client_message.decode(message_id: id, body:) {
      Ok(message) -> {
        assert client_message.message_id(message) == id
          as "a message is the one its id names"
        let assert Ok(again) = client_message.encode(message)
          as "a message read from the client's bytes writes again"
        assert bit_array.byte_size(again) == bit_array.byte_size(body)
          as {
            client_message.name(message)
            <> " read from "
            <> int.to_string(bit_array.byte_size(body))
            <> " bytes writes again as another length: a value it read was changed, not refused"
          }
      }
      Error(client_message.UnknownMessage(message_id:)) -> {
        assert message_id == id as "a refusal names the id it was given"
      }
      Error(client_message.Malformed(message_id:, ..)) -> {
        assert message_id == id as "a refusal names the id it was given"
      }
    }
  })
}
