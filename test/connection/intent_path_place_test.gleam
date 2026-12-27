//// The client's 0x00F3, the claim of a place of a path mission (`opcode.0xf3`): the PathMission
//// id in 15 bits, then the node's number in its area in 32. The bytes are the client's own
//// writer's (`vector.opcode.0xf3.body`, writer `0x14007b050`).

import connection/intent_support
import genesis_prime/character/intent/character
import genesis_prime/connection/intent
import genesis_prime/data/message/path_place_request.{PathPlaceRequest}
import gleam/list
import tools/owned_test

pub fn the_place_message_reads_as_the_client_writes_it_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #(<<0x23, 0, 0, 0, 0, 0>>, PathPlaceRequest(path_mission_id: 35, node: 0)),
      #(
        <<0x24, 0x80, 0, 0, 0, 0>>,
        PathPlaceRequest(path_mission_id: 36, node: 1),
      ),
      #(
        <<0x45, 0x08, 0x82, 0x01, 0x81, 0x00>>,
        PathPlaceRequest(path_mission_id: 2117, node: 0x01020304),
      ),
      #(
        <<0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x7F>>,
        PathPlaceRequest(path_mission_id: 0x7FFF, node: 0xFFFFFFFF),
      ),
    ],
    fn(row) {
      let #(body, request) = row
      assert intent.for_character(
          message_id: path_place_request.message_id,
          body:,
        )
        == Ok(character.PathPlace(request:))
        as "the writer's bytes"
    },
  )
  assert intent_support.refused_as_undecoded(
    outcome: intent.for_character(
      message_id: path_place_request.message_id,
      body: <<>>,
    ),
    message_id: path_place_request.message_id,
  )
    as "an empty body is refused"
}
