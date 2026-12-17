//// How the game connection takes a guild frame the schema has no entry for. The client sends 0x04B2
//// and 0x04B3 for guild actions the first guild steps do not use (`sent_message.all()` holds
//// them: the client's own senders). A whole frame the server does not know is logged as
//// unhandled and the connection goes on, answering a ping as before.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/client_message
import genesis_prime/data/message/guild_operation.{Leave}
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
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
        field_3: 0,
        field_4: 0,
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
