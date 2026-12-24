//// Which client messages the recording tool reads inside. Expected values come
//// from these places.
//// - The schema's `whole_frame` fields: 0x0244 (client_wrapper), 0x038C
////   (world_message) and 0x025C (create_character_carrier).
//// - The server's wrapper rule (`encrypted_frame`): the bytes of 0x0244's
////   frame after its length are ciphered, so the tool unwraps it and does not
////   read the field as a frame in the clear.
//// - The committed recorded session
////   (`wire_replay_support.committed_session`): the real client's world
////   messages travel inside 0x038C, under the session key of its 0x058F.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/client_message
import genesis_prime/data/message/client_wrapper.{ClientWrapper}
import genesis_prime/data/message/create_character_carrier.{
  CreateCharacterCarrier,
}
import genesis_prime/data/message/world_message.{WorldMessage}
import genesis_prime/platform/socket/frame
import gleam/list
import gleam/option.{None}
import tools/owned_test
import tools/recorded_message.{ClientToServer, Inside}
import tools/wire_replay_support as support

pub fn the_wrapper_stays_plain_and_the_two_carriers_are_read_inside_test() -> Nil {
  use <- owned_test.run(30_000)
  let frame = frame.must_encode(message_id: 0x00F2, body: <<>>)
  assert !recorded_message.carries_a_frame(
    client_message.ClientWrapper(ClientWrapper(inner_frame: frame)),
  )
    as "the wrapper's frame is ciphered, so it is not read as a carrier"
  assert recorded_message.carries_a_frame(
    client_message.WorldMessage(WorldMessage(send_kind: 3, inner_frame: frame)),
  )
    as "0x038C is read inside"
  assert recorded_message.carries_a_frame(
    client_message.CreateCharacterCarrier(CreateCharacterCarrier(
      inner_frame: frame,
    )),
  )
    as "0x025C is read inside"
  let exchange = support.committed_exchange(game_connection.rule_name)
  assert exchange.stopped == None
    as "the frames after the hello reply read under the session key it carries"
  let sent =
    list.filter(exchange.opened, fn(opened) {
      opened.direction == ClientToServer
    })
  let carriers = list.filter(sent, fn(opened) { opened.message_id == 0x038C })
  let carried =
    list.filter(sent, fn(opened) { opened.carried == Inside(carrier: 0x038C) })
  assert carriers != [] as "the recorded client sent world messages"
  assert list.length(carried) == list.length(carriers)
    as "each 0x038C of the recording is read inside, one message for each"
}
