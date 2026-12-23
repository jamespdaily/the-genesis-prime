//// How the game connection takes guild frames it cannot take. A 0x0481 or 0x04B1 body cut short
//// is one the client's writer does not make, so the connection ends. The client sends 0x04B2
//// and 0x04B3 for guild actions the first guild steps do not use (`sent_message.all()` holds
//// them: the client's own senders). A whole frame the server does not know is logged as
//// unhandled and the connection goes on, answering a ping as before.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/client_message
import genesis_prime/data/message/guild_operation.{Leave}
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
import genesis_prime/data/message/guild_register.{GuildRegister}
import genesis_prime/data/message/guild_standard.{GuildStandard}
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}
import genesis_prime/platform/step/step.{LogError}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/message_support
import tools/coverage/sent_message
import tools/owned_test

pub fn guild_codec_unknown_guild_frame_is_unhandled_test() -> Nil {
  use <- owned_test.run(60_000)
  // 0x04B2 is a guild opcode the client sends and the schema has no entry for.
  let unknown = 0x04B2
  assert list.contains(sent_message.all(), unknown)
    && !list.contains(game_connection.taken_message_ids(), unknown)
    as "0x04B2 is a message the client sends and the server takes no row of"
  assert client_message.decode(message_id: unknown, body: <<>>)
    == Error(client_message.UnknownMessage(message_id: unknown))
    as "the schema has no entry for 0x04B2"
  // The control: 0x04B1 has an entry, so the same decoder reads its whole body (the widths of the
  // client's writer: the identity, a 32-bit and a 64-bit value, an empty name, the operation in 6
  // bits) as a message and not as an unknown one.
  assert client_message.decode(
      message_id: 0x04B1,
      body: message_support.packed([
        #(14, 1),
        #(64, 7),
        #(32, 0),
        #(64, 0),
        #(1, 0),
        #(7, 0),
        #(6, 10),
      ]),
    )
    == Ok(
      client_message.GuildOperationRequest(GuildOperationRequest(
        realm_id: 1,
        guild_id: 7,
        rank: 0,
        data: 0,
        name: "",
        operation: Leave,
      )),
    )
    as "0x04B1 is a guild frame the schema reads, unlike 0x04B2"
  let frames = [
    #(
      "sent on its own",
      support.keyed_message(message_id: unknown, body: <<1, 2, 3>>),
    ),
    #(
      "sent inside 0x038C",
      support.keyed_world_message(message_id: unknown, body: <<1, 2, 3>>),
    ),
  ]
  list.each(frames, fn(row) {
    let #(how, frame) = row
    let #(state, ignored) =
      support.read(state: support.in_world(), bytes: frame)
    assert rule_support.unhandled_ids(ignored)
      == [Some(#("unhandled", unknown))]
      as { how <> ": the frame is logged as unhandled" }
    assert rule_support.asked(ignored) == None
      && rule_support.writes(ignored) == []
      && !rule_support.stops(ignored)
      as { how <> ": nothing is asked or written, and the connection goes on" }
    let #(_, pinged) = support.read(state:, bytes: rule_support.ping(0))
    assert rule_support.writes(pinged) == [rule_support.pong(0)]
      as { how <> ": the connection still answers a ping" }
  })
}

pub fn game_connection_guild_bad_bytes_test() -> Nil {
  use <- owned_test.run(60_000)
  let none = GuildStandardPart(part_id: 0, color_1: 0, color_2: 0, color_3: 0)
  let assert Ok(register) =
    guild_register.encode(GuildRegister(
      unit_id: 40,
      guild_type: 1,
      name: "Moon",
      master_rank_name: "Boss",
      council_rank_name: "Mid",
      member_rank_name: "Low",
      standard: GuildStandard(
        background_icon: none,
        foreground_icon: none,
        scan_lines: none,
      ),
      alternate_cost: 0,
    ))
    as "0x0481 encodes"
  let assert Ok(operation) =
    guild_operation_request.encode(GuildOperationRequest(
      realm_id: 1,
      guild_id: 7,
      rank: 0,
      data: 0,
      name: "Jo",
      operation: Leave,
    ))
    as "0x04B1 encodes"
  list.each([#(0x0481, register), #(0x04B1, operation)], fn(row) {
    let #(message_id, body) = row
    let how = "message " <> int.to_string(message_id)
    let read = fn(body) {
      support.read(
        state: support.in_world(),
        bytes: support.keyed_world_message(message_id:, body:),
      )
    }
    let assert Ok(cut) = bit_array.slice(body, 0, bit_array.byte_size(body) - 1)
      as "the body is more than a byte"
    let #(state, taken) = read(cut)
    assert support.ask_request(taken)
      == support.save_asked(sequence: 1, place: support.entry_place())
      as { how <> ": the connection ends, the player's place saved first" }
    assert rule_support.writes(taken) == []
    assert list.length(rule_support.logs_of(step: taken, level: LogError)) == 1
      as { how <> ": one error line says what the client did" }
    let #(_, ended) =
      support.answer(state:, taken:, outcome: support.place_saved())
    assert rule_support.effects_of(ended) == [step.Stop]
    let #(_, whole) = read(body)
    assert rule_support.logs_of(step: whole, level: LogError) == []
      && rule_support.logs_of(step: whole, level: step.LogWarning) == []
      && !rule_support.stops(whole)
      as { how <> ": the whole body is taken" }
    // With no registrar window open and no service heard from, both are answered by a refusal.
    assert rule_support.writes(whole) != []
      as { how <> ": the character's rule answers it" }
  })
}
