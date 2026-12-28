//// A character's group feature (`genesis_prime/character/group/group`) and the dungeon copy
//// the player stands in: who is counted out of a copy, how the countdown ends, and the record
//// of the player's own place. Expected values come from these places.
//// - `opcode.0x689`: the removal window counts 30 seconds down; its reason 0 is the player left
////   the group, sent for every count-out (a marked guess). `GameFormula 1123` holds the
////   30,000 ms. `opcode.0x688`: the window closes.
//// - `opcode.0x467`: a member's place, and whether it is in the group's instance, which the
////   client's Sync to Group button shows by.
//// - The issue's decisions: a player in another group's copy, or in a group's copy with no
////   group, is moved out after 30 seconds; a restart of the groups service counts nobody out
////   (a marked guess).

import genesis_prime/character/group/group.{type Effect, type State, Send, Shell}
import genesis_prime/character/residence/residence_map
import genesis_prime/data/message/group_member_place
import genesis_prime/data/message/group_place.{GroupPlace}
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/pending_removal_cancel
import genesis_prime/data/message/pending_removal_start.{PendingRemovalStart}
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/groups/groups_rule.{type Delivery, GroupId}
import genesis_prime/platform/step/step.{ConnectionId}
import gleam/list
import support/fixture_tables
import support/group_feature_support as feature_support
import support/groups_rule_support as groups
import tools/owned_test

/// The copy of the dungeon of the group `number`.
fn copy_of(number: Int) -> MapId {
  MapId(world_id: 1336, instance: -number)
}

const own_copy = MapId(world_id: 1336, instance: 42)

const open_world = MapId(world_id: 870, instance: 0)

/// The player 1 on its connection arrives in `map`.
fn arrives(state: State, map: MapId) -> #(State, List(Effect)) {
  group.entered(
    group: state,
    connection: ConnectionId(1),
    card: groups.card(1),
    map:,
    stand: residence_map.stand(tables: fixture_tables.shared(), map:),
  )
}

/// The feature of the player 1 that entered the world in `map`.
fn entered(map: MapId) -> State {
  arrives(group.new(), map).0
}

fn delivered(state: State, delivery: Delivery) -> #(State, List(Effect)) {
  feature_support.delivered(state, delivery)
}

/// The service's word that the player is in the group `number`, which it leads.
fn joined(number: Int) -> Delivery {
  groups.joined(number:, leader: groups.id(1), members: [
    groups.leader(1),
    groups.member(2),
    groups.member(3),
  ])
}

fn left(
  number: Int,
  reason: group_remove_reason.GroupRemoveReason,
) -> Delivery {
  groups_rule.Left(group: GroupId(number), reason:)
}

/// What a step does about a countdown: its frames and its timer's effects, in order.
type Countdown {
  Opened(reason: Int)
  Closed
  Timed(number: Int, after_ms: Int)
  Stopped(number: Int)
}

fn countdown(effects: List(Effect)) -> List(Countdown) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Send(frame:) ->
        case frame.message_id {
          id if id == pending_removal_start.message_id -> {
            let assert Ok(PendingRemovalStart(reason:)) =
              pending_removal_start.decode(frame.body)
              as "the start decodes"
            Ok(Opened(reason:))
          }
          id if id == pending_removal_cancel.message_id -> Ok(Closed)
          _ -> Error(Nil)
        }
      Shell(group.StartsRemoval(number:, after_ms:)) ->
        Ok(Timed(number:, after_ms:))
      Shell(group.CancelsRemoval(number:)) -> Ok(Stopped(number:))
      _ -> Error(Nil)
    }
  })
}

/// The countdown number `number` begins.
fn begins(number: Int) -> List(Countdown) {
  [Opened(reason: 0), Timed(number:, after_ms: 30_000)]
}

/// The state after these deliveries, in order, and what the last of them did.
fn after(state: State, deliveries: List(Delivery)) -> #(State, List(Effect)) {
  list.fold(deliveries, #(state, []), fn(so_far, delivery) {
    delivered(so_far.0, delivery)
  })
}

pub fn a_player_in_a_copy_of_a_group_it_is_not_in_is_counted_out_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #("it left", [joined(9), left(9, group_remove_reason.Left)]),
      #("it was kicked", [joined(9), left(9, group_remove_reason.Kicked)]),
      #("the group broke up", [joined(9), left(9, group_remove_reason.Disband)]),
      #("the service knows no group at its entry", [groups_rule.NoGroup]),
      #("the service knows another group at its entry", [joined(3)]),
    ],
    fn(row) {
      let #(why, deliveries) = row
      let #(_, effects) = after(entered(copy_of(9)), deliveries)
      assert #(why, countdown(effects)) == #(why, begins(1))
    },
  )
  list.each(
    [
      #("its own group's copy", copy_of(9), [joined(9)]),
      #("the open world", open_world, [
        joined(9),
        left(9, group_remove_reason.Left),
      ]),
      #("its own copy", own_copy, [joined(9), left(9, group_remove_reason.Left)]),
      #("another member of three left", copy_of(9), [
        joined(9),
        groups_rule.Removed(
          group: GroupId(9),
          member: groups.id(3),
          reason: group_remove_reason.Left,
        ),
      ]),
    ],
    fn(row) {
      let #(why, map, deliveries) = row
      let #(_, effects) = after(entered(map), deliveries)
      assert #(why, countdown(effects)) == #(why, [])
    },
  )
  // The service crashes with the player in its group's copy, and is watched again: neither the
  // crash nor its answer that it knows no group counts anybody out.
  let #(state, _) = after(entered(copy_of(9)), [joined(9)])
  let #(state, crashed) = feature_support.crashed(state)
  let #(state, _) =
    group.retry_due(group: state, connection: ConnectionId(1), card: fn(_) {
      groups.card(1)
    })
  let #(state, answered) = delivered(state, groups_rule.NoGroup)
  assert #(countdown(crashed), countdown(answered)) == #([], [])
    as "a restart of the service"
  // The service's word that it has a group is heard as ever.
  let #(_, effects) = delivered(state, joined(3))
  assert countdown(effects) == begins(1)
    as "a group joined after the restart is another group"
}

pub fn back_in_the_same_group_stops_the_countdown_and_another_group_does_not_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, effects) =
    after(entered(copy_of(9)), [joined(9), left(9, group_remove_reason.Left)])
  assert countdown(effects) == begins(1)
  let #(state, effects) = delivered(state, joined(3))
  assert countdown(effects) == []
    as "another group: the same countdown goes on, and no second one"
  let #(state, effects) = delivered(state, left(3, group_remove_reason.Left))
  assert countdown(effects) == [] as "and it goes on with no group again"
  let #(state, effects) = delivered(state, joined(9))
  assert countdown(effects) == [Closed, Stopped(number: 1)]
    as "back in the copy's group"

  let #(state, effects) = delivered(state, left(9, group_remove_reason.Left))
  assert countdown(effects) == begins(2) as "a second countdown, of 30 s anew"
  let #(state, effects) = group.removal_due(group: state, number: 1)
  assert effects == [] as "the first countdown's timer fires late: nothing"
  let #(_, effects) = group.removal_due(group: state, number: 2)
  assert effects == [group.MovesOut]
}

/// The records of the player's own place among the frames, each with the number of frames
/// before it.
fn places(
  effects: List(Effect),
) -> List(#(Int, group_member_place.GroupMemberPlace)) {
  feature_support.frames(effects)
  |> list.index_map(fn(frame, index) { #(index, frame) })
  |> list.filter_map(fn(row) {
    case row.1.message_id == group_member_place.message_id {
      False -> Error(Nil)
      True -> {
        let assert Ok(place) = group_member_place.decode(row.1.body)
          as "the record decodes"
        Ok(#(row.0, place))
      }
    }
  })
}

/// The record of the player 1 in `map` of the group `number`.
fn record(
  number: Int,
  map: MapId,
  in_instance: Int,
) -> group_member_place.GroupMemberPlace {
  let me = groups.id(1)
  group_member_place.GroupMemberPlace(
    group_id: number,
    realm_id: me.realm_id,
    character_id: me.character_id,
    place: GroupPlace(
      realm_id: me.realm_id,
      world_id: map.world_id,
      map_id: 0,
      phase_id: 0,
    ),
    in_instance:,
  )
}

pub fn the_sync_button_shows_only_in_a_copy_that_is_not_the_groups_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [#(own_copy, 0), #(copy_of(3), 1), #(open_world, 1), #(copy_of(9), 0)],
    fn(row) {
      let #(map, in_instance) = row
      let #(state, entry) = arrives(group.new(), map)
      assert places(entry) == [] as "nothing with no group"
      let #(_, effects) = delivered(state, joined(3))
      let assert [#(before, place)] = places(effects)
        as "one record when the group is heard of"
      assert place == record(3, map, in_instance)
      assert before > 0 as "after the frame that names the player"
    },
  )
  // Each arrival while in a group, and a new group.
  let #(state, _) = after(entered(own_copy), [joined(3)])
  let #(state, effects) = arrives(state, copy_of(3))
  assert list.map(places(effects), fn(row) { row.1 })
    == [record(3, copy_of(3), 1)]
  let #(state, effects) = delivered(state, left(3, group_remove_reason.Left))
  assert places(effects) == []
  let #(_, effects) = delivered(state, joined(4))
  assert list.map(places(effects), fn(row) { row.1 })
    == [record(4, copy_of(3), 0)]
  let #(_, effects) = arrives(entered(open_world), copy_of(3))
  assert places(effects) == [] as "an arrival with no group"
}
