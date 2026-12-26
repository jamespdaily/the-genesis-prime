//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `instance`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/group_instance_goto.{type GroupInstanceGoto}
import genesis_prime/data/message/pending_removal_leave.{
  type PendingRemovalLeave,
}
import genesis_prime/data/message/saved_instances_request.{
  type SavedInstancesRequest,
}
import genesis_prime/data/message/saved_instances_reset_request.{
  type SavedInstancesResetRequest,
}

/// A message the feature takes, with what it says.
pub type InstanceAsked {
  /// 0x0411: the group frame's Sync to Group button and /pgoto: take me to my
  /// group's instance.
  GroupInstanceGoto(message: GroupInstanceGoto)
  /// 0x057C: the removal window's leave button: remove me now; an empty body.
  PendingRemovalLeave(message: PendingRemovalLeave)
  /// 0x0719: the slash command /raidinfo: list my saved instances; an empty
  /// body.
  SavedInstancesRequest(message: SavedInstancesRequest)
  /// 0x07B4: the slash command /resetinstances: reset all my saved instances;
  /// an empty body.
  SavedInstancesResetRequest(message: SavedInstancesResetRequest)
}
