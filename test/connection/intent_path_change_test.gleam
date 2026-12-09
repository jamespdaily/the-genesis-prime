//// The client's 0x06B2, the request to change the active path in the path window
//// (`opcode.0x6b2`): the body is the 3 bits of the path and the 1 bit of the pay flag
//// (`path_change_request`), one padded byte. The client's own sender sends only a path below 4,
//// but the layout holds all 8 values, so each decodes to the character's intent with each flag
//// and the rule decides the value. A body with no byte is bytes the client's own reader would
//// refuse, and the connection ends (CLAUDE.md, "Decode client bytes"). The message is one padded
//// byte, so no other cut exists.

import connection/intent_support
import genesis_prime/character/intent/character
import genesis_prime/connection/intent
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/path_change_request.{PathChangeRequest}
import gleam/int
import gleam/list
import tools/owned_test

pub fn a_path_change_message_with_an_empty_body_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  assert intent_support.refused_as_undecoded(
    outcome: intent.for_character(
      message_id: path_change_request.message_id,
      body: <<>>,
    ),
    message_id: path_change_request.message_id,
  )
    as "an empty body is refused under 0x06B2"
  list.each([0, 1, 2, 3, 4, 5, 6, 7], fn(path) {
    list.each([0, 1], fn(pays_to_skip_cooldown) {
      let request = PathChangeRequest(path:, pays_to_skip_cooldown:)
      assert intent.for_character(
          message_id: path_change_request.message_id,
          body: bit_stream.must(request, path_change_request.encode),
        )
        == Ok(character.PathChange(request:))
        as {
          "path "
          <> int.to_string(path)
          <> " with the flag "
          <> int.to_string(pays_to_skip_cooldown)
          <> " decodes to the character's intent"
        }
    })
  })
}
