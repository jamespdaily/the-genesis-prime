//// The messages of a dungeon's copy against bytes written from the client's readers and
//// writers: each row names its opcode fact, and its bytes are the widths of that reader or
//// writer in its order (`message_support.packed`), so they owe nothing to the codec.
//// - `opcode.0x153`, `0x154`, `0x155`, `0x158`: the instance dialog's reset and its answers, and
////   the restricted form of the dialog.
//// - `opcode.0x411`, `0x467`: Sync to Group and a member's place.
//// - `opcode.0x57c`, `0x688`, `0x689`: the removal window.
//// - `opcode.0x719`, `0x71a`, `0x7b4`: the saved instances.

import genesis_prime/data/message/client_message
import genesis_prime/data/message/float32
import genesis_prime/data/message/group_instance_goto.{GroupInstanceGoto}
import genesis_prime/data/message/group_member_place.{GroupMemberPlace}
import genesis_prime/data/message/group_place.{GroupPlace}
import genesis_prime/data/message/instance_reset_failed.{InstanceResetFailed}
import genesis_prime/data/message/instance_reset_request.{InstanceResetRequest}
import genesis_prime/data/message/instance_reset_result.{InstanceResetResult}
import genesis_prime/data/message/instance_restricted_show.{
  InstanceRestrictedShow,
}
import genesis_prime/data/message/pending_removal_cancel.{PendingRemovalCancel}
import genesis_prime/data/message/pending_removal_leave.{PendingRemovalLeave}
import genesis_prime/data/message/pending_removal_start.{PendingRemovalStart}
import genesis_prime/data/message/saved_instance.{SavedInstance}
import genesis_prime/data/message/saved_instances.{SavedInstances}
import genesis_prime/data/message/saved_instances_request.{SavedInstancesRequest}
import genesis_prime/data/message/saved_instances_reset_request.{
  SavedInstancesResetRequest,
}
import genesis_prime/link/routing.{AtWorld, InsideWorldMessage}
import gleam/list
import support/message_support
import tools/owned_test

pub fn the_new_instance_messages_round_trip_and_match_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // What the client writes: the number, its bytes, and what the server reads them as.
  list.each(
    [
      #(
        0x0153,
        message_support.packed([#(32, 0x0102_0304)]),
        client_message.InstanceResetRequest(InstanceResetRequest(
          unit_id: 0x0102_0304,
        )),
      ),
      #(
        0x0411,
        message_support.packed([#(64, 0x0102_0304_0506_0708)]),
        client_message.GroupInstanceGoto(GroupInstanceGoto(
          group_id: 0x0102_0304_0506_0708,
        )),
      ),
      #(0x057C, <<>>, client_message.PendingRemovalLeave(PendingRemovalLeave)),
      #(
        0x0719,
        <<>>,
        client_message.SavedInstancesRequest(SavedInstancesRequest),
      ),
      #(
        0x07B4,
        <<>>,
        client_message.SavedInstancesResetRequest(SavedInstancesResetRequest),
      ),
    ],
    fn(row) {
      let #(message_id, body, message) = row
      assert client_message.decode(message_id:, body:) == Ok(message)
      assert client_message.encode(message) == Ok(body)
      // Each has a route from the player in the world.
      let assert Ok(_) = routing.route(AtWorld, InsideWorldMessage, message_id:)
        as "the server takes it"
    },
  )
  // What the client reads: the server's message and its bytes.
  list.each(
    [
      #(
        instance_reset_failed.encode(InstanceResetFailed(unread_1: 7)),
        message_support.packed([#(32, 7)]),
      ),
      #(
        instance_reset_result.encode(InstanceResetResult(
          world_id: 1336,
          success: 1,
        )),
        message_support.packed([#(15, 1336), #(1, 1)]),
      ),
      #(
        instance_restricted_show.encode(InstanceRestrictedShow(unread_1: 9)),
        message_support.packed([#(32, 9)]),
      ),
      #(
        group_member_place.encode(GroupMemberPlace(
          group_id: 0x0102_0304_0506,
          realm_id: 3,
          character_id: 42,
          place: GroupPlace(realm_id: 3, world_id: 1336, map_id: 5, phase_id: 6),
          in_instance: 1,
        )),
        message_support.packed([
          #(64, 0x0102_0304_0506),
          #(14, 3),
          #(64, 42),
          #(14, 3),
          #(15, 1336),
          #(32, 5),
          #(32, 6),
          #(1, 1),
        ]),
      ),
      #(pending_removal_cancel.encode(PendingRemovalCancel), <<>>),
      #(
        pending_removal_start.encode(PendingRemovalStart(reason: 5)),
        message_support.packed([#(3, 5)]),
      ),
      #(
        saved_instances.encode(SavedInstances(instances: [])),
        message_support.packed([#(32, 0)]),
      ),
      #(
        saved_instances.encode(
          SavedInstances(instances: [
            SavedInstance(
              saved_instance_id: 11,
              world_id: 1336,
              expires_file_time: 12,
              days_from_now: float32.to_bits(1.5),
              prime_level: 13,
            ),
          ]),
        ),
        message_support.packed([
          #(32, 1),
          #(64, 11),
          #(15, 1336),
          #(64, 12),
          #(32, float32.to_bits(1.5)),
          #(32, 13),
        ]),
      ),
    ],
    fn(row) {
      assert row.0 == Ok(row.1)
    },
  )
}
