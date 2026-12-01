//// The hello every server sends the client first on a new connection: the
//// auth server bare, the game server in its wrapper under the base key. It
//// carries build 16042 and the message table checksum 0x097998A0, which the
//// client checks (CheckAuthServerVersion 0x140037b70), the realm's id, and 0
//// in every field the client never reads (opcode.0x3). Any other message
//// before it ends the client's login (0x1400370d0).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/server_hello.{ServerHello}
import genesis_prime/platform/client_archive
import genesis_prime/platform/socket/frame.{type Frame, Frame}

/// The message table checksum the client checks in the hello
/// (CheckAuthServerVersion 0x140037b70).
const message_table_checksum = 0x097998A0

/// The hello's frame for the realm with this id, for the caller to write bare
/// or in a wrapper.
pub fn frame(realm_id realm_id: Int) -> Frame {
  let body =
    bit_stream.must(
      ServerHello(
        build: client_archive.target_build,
        realm_id:,
        unread_3: 0,
        unread_4: 0,
        unread_5: 0,
        unread_6: 0,
        unread_7: 0,
        message_table_checksum:,
        unread_9: 0,
        unread_10: 0,
        unread_11: 0,
      ),
      server_hello.encode,
    )
  Frame(message_id: server_hello.message_id, body:)
}
