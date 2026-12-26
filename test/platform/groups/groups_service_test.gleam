//// The groups service as it runs: `server.groups` with the connection registry beside it, told
//// and watched as the server's connections tell and watch it, on a driven clock. What the
//// rule decides is `groups_rule_test`'s; these tests claim what only the processes decide.
//// Expected values come from these places.
//// - `server.groups` and `service_shell`: a supervisor that restarts the service three times in
////   a minute and then ends, a temporary child of the server's; a watched connection's end
////   reaches the rule; a tell goes to the process the watch found. [repo]
//// - `lua.GroupLib.Result`, `GroupLib.RemoveReason`: the results 0 Sent, 7 Pending, 8
////   ExpiredInviter, 9 IsInvited, 10 ExpiredInvitee and 19 Busy, and the reason 5
////   RemovedByServer. [client]
//// - `opcode.0x437`, the table at 0x140c39100: bit 3 of a member's flags word is
////   bDisconnected. [client]

import genesis_prime/data/message/finder_queue
import genesis_prime/data/message/finder_queue_joined
import genesis_prime/data/message/finder_state
import genesis_prime/data/message/group_invite_result
import genesis_prime/data/message/group_join
import genesis_prime/data/message/group_left
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/group_result
import genesis_prime/data/message/pending_removal_start
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/groups/groups_rule.{
  type GroupId, Absent, Addressed, Answer, FlagsChanged, InviteId, InviteResult,
  Invited, Joined, Message, Offer,
}
import genesis_prime/platform/socket/exchange.{AskGame} as _
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/root/server
import genesis_prime/unit/exchange
import gleam/erlang/process
import gleam/list
import root/ask_support
import support/driven_time
import support/groups_desk_support as desk_support
import support/groups_rule_support as rule
import support/groups_service_support.{type Groups} as service
import support/supervisor_children
import tools/dashboard/dashboard_coverage_support
import tools/owned_test

/// The invite wait the service ships, a guess the server makes.
const invite_ms = 30_000

/// The player 2's connection is shown the invite of the next delivery among those taken.
fn invite_shown(
  taken: List(#(Int, groups_rule.Addressed)),
  number: Int,
) -> groups_rule.InviteId {
  let assert [invite] =
    list.filter_map(service.of(taken:, connection: number), fn(delivery) {
      case delivery {
        Invited(invite:, ..) -> Ok(invite)
        _ -> Error(Nil)
      }
    })
    as "the player is shown one invite"
  invite
}

fn accept(
  groups groups: Groups,
  number number: Int,
  invite invite: groups_rule.InviteId,
) -> Nil {
  service.tell(
    groups:,
    connection: number,
    command: Answer(invite:, accept: True, card: rule.card(number)),
  )
}

/// The players 1 and 2 in a group 1 leads, and the group's number.
fn grouped(groups: Groups) -> GroupId {
  service.offer(groups:, inviter: 1, target: 2)
  let offered = service.take(groups:, count: 2, what: "the invite")
  accept(groups:, number: 2, invite: invite_shown(offered, 2))
  let joined = service.take(groups:, count: 3, what: "the group")
  let assert [Joined(roster:)] = service.of(taken: joined, connection: 2)
    as "the invitee is told it joined"
  roster.group
}

pub fn groups_service_member_connection_death_sets_offline_test() -> Nil {
  use <- owned_test.run(15_000)
  let groups = service.started()
  let _first = service.present(groups:, number: 1)
  let second = service.present(groups:, number: 2)
  let group = grouped(groups)

  process.kill(second)

  assert service.next(groups:, what: "the member's flags")
    == #(
      1,
      Addressed(
        to: rule.id(1),
        delivery: FlagsChanged(
          group:,
          member: rule.id(2),
          member_index: 1,
          flags: groups_rule.disconnected,
          from_promotion: False,
        ),
      ),
    )
}

pub fn groups_service_restart_removes_members_and_they_can_be_invited_again_test() -> Nil {
  use <- owned_test.run(30_000)
  let groups = service.started()
  let desk = desk_support.grouped(groups)
  assert desk_support.group_ids(desk:, number: 1) == [0x041D, 0x0427, 0x041D]
  assert desk_support.group_ids(desk:, number: 2) == [0x041F, 0x0427]
  let first = joined_group(desk)
  let desk = desk_support.forget(desk)

  let old = dashboard_coverage_support.holder(groups.settings.groups)
  process.kill(old)
  let desk =
    desk_support.until(
      desk:,
      what: "both connections to see the service end",
      done: fn(desk) {
        desk_support.group_ids(desk:, number: 1) == [0x042D]
        && desk_support.group_ids(desk:, number: 2) == [0x042D]
      },
    )
  let reasons = fn(number) {
    desk_support.frames(
      desk:,
      number:,
      id: group_left.message_id,
      decode: group_left.decode,
    )
    |> list.map(fn(left) { left.reason })
  }
  assert reasons(1) == [group_remove_reason.RemovedByServer]
  assert reasons(2) == [group_remove_reason.RemovedByServer]

  let _new = ask_support.await_new_pid(name: groups.settings.groups, not: old)
  let desk =
    desk
    |> desk_support.forget
    |> desk_support.retry(number: 1)
    |> desk_support.retry(number: 2)
    |> desk_support.group_up
  assert desk_support.frames(
      desk:,
      number: 1,
      id: group_invite_result.message_id,
      decode: group_invite_result.decode,
    )
    |> list.map(fn(sent) { sent.result })
    == [group_result.Sent, group_result.Accepted]
  assert joined_group(desk) > first
    as "the new service's groups are past the old one's"

  // A player queued in the group finder before the service ends may queue after it.
  queued_before_the_end_may_queue_after_it()
}

fn queued_before_the_end_may_queue_after_it() -> Nil {
  let groups = service.started()
  // A Medic of level 30 queues for Kel Voreth with the damage role.
  let assert Ok(queue) =
    finder_queue.encode(finder_queue.FinderQueue(
      match_type: 1,
      matching_game_map_ids: [11],
      matching_game_type_id: 0,
      queue_flags: 0,
      roles: 4,
      prime_level: 0,
    ))
  let press = fn(desk) {
    desk_support.send(
      desk:,
      number: 1,
      message_id: finder_queue.message_id,
      body: queue,
    )
  }
  let written = fn(desk, id) {
    desk_support.written_among(desk:, number: 1, ids: [id]) != []
  }
  let desk =
    desk_support.open(groups)
    |> desk_support.enter_at_level(number: 1, level: 30)
    |> press
    |> desk_support.until(what: "the queue to be taken", done: written(
      _,
      finder_queue_joined.message_id,
    ))
    |> desk_support.forget
  let old = dashboard_coverage_support.holder(groups.settings.groups)
  process.kill(old)
  let desk =
    desk_support.until(desk:, what: "the queue to be dropped", done: written(
      _,
      finder_state.message_id,
    ))
  let _new = ask_support.await_new_pid(name: groups.settings.groups, not: old)
  let _queued =
    desk
    |> desk_support.forget
    |> desk_support.retry(number: 1)
    |> press
    |> desk_support.until(what: "the queue to be taken again", done: written(
      _,
      finder_queue_joined.message_id,
    ))
  Nil
}

/// The id of the group player 1 joined since the last `forget`.
fn joined_group(desk: desk_support.Desk) -> Int {
  let assert [joined] =
    desk_support.frames(
      desk:,
      number: 1,
      id: group_join.message_id,
      decode: group_join.decode,
    )
    as "player 1 joined one group"
  joined.group.group_id
}

pub fn groups_service_accept_races_expiry_test() -> Nil {
  use <- owned_test.run(30_000)
  let groups = service.started()
  list.each(rule.numbers(8), fn(number) { service.present(groups:, number:) })

  // The expiry comes first: both sides are told, and the accept after it does nothing, so the
  // next invite is taken as the first one.
  service.offer(groups:, inviter: 1, target: 2)
  let offered = service.take(groups:, count: 2, what: "the invite")
  driven_time.advance(time: groups.time, ms: invite_ms)
  let expired = service.take(groups:, count: 2, what: "the expiry")
  assert service.of(taken: expired, connection: 1)
    == [InviteResult(name: rule.name(2), result: group_result.ExpiredInviter)]
  assert service.of(taken: expired, connection: 2)
    == [InviteResult(name: rule.name(1), result: group_result.ExpiredInvitee)]
  accept(groups:, number: 2, invite: invite_shown(offered, 2))
  service.offer(groups:, inviter: 1, target: 2)
  let again = service.take(groups:, count: 2, what: "the invite after expiry")
  let assert [InviteResult(result: group_result.Sent, ..)] =
    service.of(taken: again, connection: 1)
    as "the late accept made no group"
  let assert [Invited(..)] = service.of(taken: again, connection: 2)
    as "the late accept made no group"

  // The accept comes first: the group is made, and the timer says nothing.
  service.offer(groups:, inviter: 3, target: 4)
  let offered = service.take(groups:, count: 2, what: "the second invite")
  accept(groups:, number: 4, invite: invite_shown(offered, 4))
  let _joined = service.take(groups:, count: 3, what: "the group")
  driven_time.advance(time: groups.time, ms: invite_ms)
  // The first pair's second invite ran out in the same advance.
  let _expired = service.take(groups:, count: 2, what: "the other expiry")
  service.offer(groups:, inviter: 3, target: 5)
  service.offer(groups:, inviter: 4, target: 6)
  let after = service.take(groups:, count: 3, what: "the answers after")
  let assert [InviteResult(result: group_result.Sent, ..)] =
    service.of(taken: after, connection: 3)
    as "the leader was told of no expiry"
  let assert [InviteResult(result: group_result.NoPermissions, ..)] =
    service.of(taken: after, connection: 4)
    as "the member was told of no expiry"
  Nil
}

pub fn groups_service_two_offers_one_target_test() -> Nil {
  use <- owned_test.run(15_000)
  let groups = service.started()
  list.each(rule.numbers(3), fn(number) { service.present(groups:, number:) })

  service.offer(groups:, inviter: 1, target: 2)
  service.offer(groups:, inviter: 3, target: 2)
  service.offer(groups:, inviter: 1, target: 2)
  let taken = service.take(groups:, count: 4, what: "the three offers")

  assert list.map(service.of(taken:, connection: 1), result_of)
    == [Ok(group_result.Sent), Ok(group_result.Pending)]
  assert list.map(service.of(taken:, connection: 3), result_of)
    == [Ok(group_result.IsInvited)]
  let assert [Invited(..)] = service.of(taken:, connection: 2)
    as "the target is shown one invite"
  Nil
}

fn result_of(
  delivery: groups_rule.Delivery,
) -> Result(group_result.GroupResult, Nil) {
  case delivery {
    InviteResult(result:, ..) -> Ok(result)
    _ -> Error(Nil)
  }
}

pub fn groups_service_inviter_leaves_cancels_the_invite_test() -> Nil {
  use <- owned_test.run(15_000)
  let groups = service.started()
  list.each(rule.numbers(3), fn(number) { service.present(groups:, number:) })
  service.offer(groups:, inviter: 1, target: 2)
  let offered = service.take(groups:, count: 2, what: "the invite")

  service.tell(groups:, connection: 1, command: Absent(rule.id(1)))

  assert service.next(groups:, what: "the invitee's window to close")
    == #(
      2,
      Addressed(
        to: rule.id(2),
        delivery: InviteResult(
          name: rule.name(1),
          result: group_result.ExpiredInvitee,
        ),
      ),
    )
  accept(groups:, number: 2, invite: invite_shown(offered, 2))
  service.offer(groups:, inviter: 3, target: 2)
  let taken = service.take(groups:, count: 2, what: "the next invite")
  let assert [Invited(..)] = service.of(taken:, connection: 2)
    as "the invite is dropped, so the accept made no group"
  Nil
}

pub fn groups_service_answer_without_invite_is_ignored_test() -> Nil {
  use <- owned_test.run(15_000)
  let groups = service.started()
  list.each(rule.numbers(2), fn(number) { service.present(groups:, number:) })

  list.each([True, False], fn(accept) {
    service.tell(
      groups:,
      connection: 2,
      command: Answer(invite: InviteId(999), accept:, card: rule.card(2)),
    )
  })
  service.offer(groups:, inviter: 1, target: 2)

  let taken = service.take(groups:, count: 2, what: "the invite after")
  let assert [Invited(..)] = service.of(taken:, connection: 2)
    as "the answers sent the player nothing"
  assert list.map(service.of(taken:, connection: 1), result_of)
    == [Ok(group_result.Sent)]
}

pub fn groups_service_supervisor_gives_up_without_stopping_the_server_test() -> Nil {
  use <- owned_test.run(30_000)
  let groups = service.started()
  let name = groups.settings.groups
  let ended = process.monitor(service.supervisor_pid(groups))
  let assert [registry_child, _] =
    supervisor_children.in_start_order(groups.tree)
    as "the registry and the groups supervisor run"
  // Three restarts in a minute are allowed (`server.groups`); the fourth end is over the
  // limit.
  list.each(list.repeat(Nil, times: 3), fn(_) {
    let old = dashboard_coverage_support.holder(name)
    process.kill(old)
    let _new = ask_support.await_new_pid(name:, not: old)
    Nil
  })
  process.kill(dashboard_coverage_support.holder(name))
  let _reason =
    ask_support.ended(
      watched: ended,
      what: "the groups supervisor to end over its limit",
    )
  assert process.is_alive(registry_child)
    as "the sibling is not the groups supervisor's to end"
  assert process.is_alive(groups.tree)
    as "the tree above it is not ended by a temporary child"
  assert server.locate(groups.settings)(step.Groups) == Error(Nil)

  let desk =
    desk_support.open(groups)
    |> desk_support.enter(number: 1)
    |> desk_support.enter(number: 2)
    |> desk_support.invite(from: 1, to: 2)
  assert desk_support.frames(
      desk:,
      number: 1,
      id: group_invite_result.message_id,
      decode: group_invite_result.decode,
    )
    |> list.map(fn(sent) { sent.result })
    == [group_result.Busy]
}

pub fn groups_service_tell_from_before_a_restart_is_not_taken_test() -> Nil {
  use <- owned_test.run(15_000)
  let groups = service.started()
  let name = groups.settings.groups
  let assert [_, _, _] =
    list.map(rule.numbers(3), fn(number) {
      service.connect(groups:, connection: number)
    })
  let old = dashboard_coverage_support.holder(name)
  process.kill(old)
  let _new = ask_support.await_new_pid(name:, not: old)
  list.each(rule.numbers(3), fn(number) {
    service.tell(
      groups:,
      connection: number,
      command: rule.here(rule.card(number)),
    )
  })

  // Through the sender a watch found before the restart, then an offer by the name.
  server.tell_groups(
    holder: old,
    name:,
    request: AskGame(
      exchange.TellGroups(Message(
        connection: ConnectionId(2),
        command: Offer(from: rule.card(1), to: rule.card(2)),
      )),
    ),
  )
  service.offer(groups:, inviter: 3, target: 2)

  let taken = service.take(groups:, count: 2, what: "the offer by name")
  assert list.map(service.of(taken:, connection: 3), result_of)
    == [Ok(group_result.Sent)]
    as "the player was not invited already"
  let assert [Invited(members: [card], ..)] = service.of(taken:, connection: 2)
    as "one invite reached the player"
  assert card == rule.card(3)
}

pub fn a_groups_restart_leaves_players_in_their_copy_test() -> Nil {
  use <- owned_test.run(30_000)
  let groups = service.started()
  let name = groups.settings.groups
  let desk = desk_support.grouped(groups)
  let assert [joined, ..] =
    desk_support.frames(
      desk:,
      number: 2,
      id: group_join.message_id,
      decode: group_join.decode,
    )
    as "player 2 has joined"
  // Kel Voreth's copy of the group.
  let copy = MapId(world_id: 1336, instance: -joined.group.group_id)
  // One at a time: a group with no member in the world is dropped.
  let desk =
    desk
    |> desk_support.camp(number: 1)
    |> desk_support.reenter_copy(number: 1, map: copy)
    |> desk_support.camp(number: 2)
    |> desk_support.reenter_copy(number: 2, map: copy)
    |> desk_support.forget

  let old = dashboard_coverage_support.holder(name)
  process.kill(old)
  let desk =
    desk_support.until(desk:, what: "both watches to end", done: fn(desk) {
      desk_support.retries(desk:, number: 1) != []
      && desk_support.retries(desk:, number: 2) != []
    })
  let _new = ask_support.await_new_pid(name:, not: old)
  // The new service knows no group. The invite is answered after it, so by the time it shows
  // each player has heard that it is in none.
  let desk =
    desk
    |> desk_support.retry(number: 1)
    |> desk_support.retry(number: 2)
    |> desk_support.invite(from: 1, to: 2)
    |> desk_support.until(what: "the invite to player 2", done: fn(desk) {
      list.contains(desk_support.group_ids(desk:, number: 2), 0x041F)
      && desk_support.written_among(desk:, number: 1, ids: [
        group_invite_result.message_id,
      ])
      != []
    })
  assert desk_support.written_among(desk:, number: 1, ids: [
      pending_removal_start.message_id,
    ])
    == []
  assert desk_support.written_among(desk:, number: 2, ids: [
      pending_removal_start.message_id,
    ])
    == []

  // A login after the crash finds no group, and its player is counted out. A second invite
  // is answered after it has heard so.
  let desk =
    desk
    |> desk_support.camp(number: 1)
    |> desk_support.forget
    |> desk_support.reenter_copy(number: 1, map: copy)
    |> desk_support.invite(from: 1, to: 2)
    |> desk_support.until(what: "the second invite answered", done: fn(desk) {
      desk_support.written_among(desk:, number: 1, ids: [
        group_invite_result.message_id,
      ])
      != []
    })
  assert desk_support.written_among(desk:, number: 1, ids: [
      pending_removal_start.message_id,
    ])
    == [pending_removal_start.message_id]
    as "the removal window"
}
