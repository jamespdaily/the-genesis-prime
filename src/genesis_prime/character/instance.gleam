//// The messages of the feature `instance` the client sends in the world: Sync to Group, the
//// removal window's leave button, the list of saved instances and the reset of all of them.
//// What each one does is decided here; the character's rule carries it out.
////
//// - A dungeon has no lockout, so the list of saved instances (0x071a) is empty.
//// - Sync to Group moves only a living player who stands in a built dungeon, the one place the
////   client's button shows (`opcode.0x411`). Refusing the dead is a marked guess.

import genesis_prime/character/residence/residence_map
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/group_action_result.{
  type GroupActionResult, AlreadyInGroupInstance, NotInGroup,
}
import genesis_prime/data/message/instance_asked.{type InstanceAsked}
import genesis_prime/data/message/saved_instances.{SavedInstances}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/unit/unit_facts.{type OwnLife}
import gleam/option.{type Option, None, Some}

/// What the character does about one of the feature's messages.
pub type Decision {
  /// The message is answered with these frames.
  Answers(frames: List(Frame))
  /// The player asks to be removed from the copy now.
  RemovesNow
  /// The player moves to the start of its group's copy `copy`.
  SyncsTo(copy: MapId)
  /// The player is told the result `result` of its Sync to Group for the group `group_id`.
  Tells(group_id: Int, result: GroupActionResult)
  /// The player's copy of each built dungeon is reset.
  ResetsAll
  /// The player is in a group it does not lead, which resets nothing.
  NotTheLeader
  /// Nothing is done, and `why` is logged.
  Refuses(why: String)
}

/// Reads the message for a player who stands in `stands`, is in the group `group_id` (0 for
/// none) and may reset its copies when `leads`.
pub fn take(
  tables tables: table_store.Tables,
  asked asked: InstanceAsked,
  life life: OwnLife,
  stands stands: Option(MapId),
  group_id group_id: Int,
  leads leads: Bool,
) -> Decision {
  case asked {
    instance_asked.PendingRemovalLeave(..) -> RemovesNow
    instance_asked.SavedInstancesRequest(..) -> Answers([no_saved_instances()])
    instance_asked.SavedInstancesResetRequest(..) ->
      case leads {
        True -> ResetsAll
        False -> NotTheLeader
      }
    instance_asked.GroupInstanceGoto(message:) ->
      synced(
        tables:,
        asked: message.group_id,
        dead: life.dead,
        stands:,
        group_id:,
      )
  }
}

fn synced(
  tables tables: table_store.Tables,
  asked asked: Int,
  dead dead: Bool,
  stands stands: Option(MapId),
  group_id group_id: Int,
) -> Decision {
  case asked == group_id && group_id != 0, stands {
    False, _ -> Tells(group_id: asked, result: NotInGroup)
    True, None ->
      Refuses("a sync to the group with the player between two maps")
    True, Some(map) ->
      case residence_map.stand(tables:, map:) {
        residence_map.GroupCopy(group_id: held) if held == group_id ->
          Tells(group_id:, result: AlreadyInGroupInstance)
        residence_map.NoDungeonCopy ->
          Refuses("a sync to the group from outside a dungeon")
        residence_map.OwnCopy | residence_map.GroupCopy(..) ->
          case dead {
            True -> Refuses("a sync to the group by a dead player")
            False ->
              SyncsTo(MapId(
                world_id: map.world_id,
                instance: residence_map.group_instance(group_id:),
              ))
          }
      }
  }
}

fn no_saved_instances() -> Frame {
  Frame(
    message_id: saved_instances.message_id,
    body: bit_stream.must(SavedInstances(instances: []), saved_instances.encode),
  )
}
