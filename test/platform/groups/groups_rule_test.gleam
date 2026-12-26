//// The groups service's rule, pure. The client gives the results and reasons their texts: an
//// invite's result by `ktInviteResultStrings` (0x41d), a join request's by
//// `ktJoinRequestResultStrings` (0x456), a departure's by `ktGroupLeftResultStrings` (0x42d), a
//// refused request by `GroupLib.ActionResult` (0x443). A group holds at most 5 (`knGroupMax`).
//// Guesses of the server's: an invite and a join request wait 30 000 ms (the client counts 30 s
//// for display, GroupDisplay.lua:223-226), the group is made at the accept, the leader holds
//// the flags bCanInvite and bCanKick and a member none, only the leader invites, kicks and
//// promotes, the first to have joined leads when the leader goes, a group of one disbands.

import genesis_prime/data/message/group_action_result
import genesis_prime/data/message/group_character.{GroupCharacter}
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/group_result
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/groups/groups_rule.{
  type Delivery, type GroupId, type State, ActionResult, Added, Card,
  FlagsChanged, GroupId, InviteResult, Invited, JoinRequested, Joined, Member,
  MemberValues, Promoted, Removed, RequestResult, Roster, Token,
}
import genesis_prime/platform/step/step.{
  CancelServiceTimer, Connection, ConnectionId, LogWarning, OwnEffect, Watch,
}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import qcheck
import support/connection_rule_support as support
import support/groups_rule_support as groups
import tools/owned_test

fn invite_result(number: Int, result: group_result.GroupResult) -> Delivery {
  InviteResult(name: groups.name(number), result:)
}

fn request_result(number: Int, result: group_result.GroupResult) -> Delivery {
  RequestResult(name: groups.name(number), result:)
}

fn left(
  group: GroupId,
  reason: group_remove_reason.GroupRemoveReason,
) -> Delivery {
  groups_rule.Left(group:, reason:)
}

/// The bit 3 flag change of the member `number` at `index`.
fn flags(
  group: GroupId,
  number: Int,
  index: Int,
  word: Int,
  from_promotion: Bool,
) -> Delivery {
  FlagsChanged(
    group:,
    member: groups.id(number),
    member_index: index,
    flags: word,
    from_promotion:,
  )
}

/// The step does nothing but log.
fn does_nothing(done: groups.Step, what: String) -> Nil {
  assert support.effects_but_logs(done) == [] as what
}

fn warned(done: groups.Step) -> Bool {
  list.any(support.logs(done), fn(line) { line.level == LogWarning })
}

/// Each case: a name, the state it starts from, the player who is answered, the step it takes and
/// what that player is sent. No one else is sent anything and no timer is started.
fn refusals(
  rows: List(
    #(String, State, Int, fn(State) -> #(State, groups.Step), Delivery),
  ),
) -> Nil {
  list.each(rows, fn(row) {
    let #(what, state, answered, step, expected) = row
    let #(_, done) = step(state)
    assert groups.to(done:, number: answered) == [expected] as what
    assert groups.sent_count(done) == 1 as what
    assert support.service_timers_started(done) == [] as what
  })
}

pub fn groups_rule_offer_to_free_target_is_stored_and_sent_test() -> Nil {
  use <- owned_test.run(5000)
  let state = groups.world([1, 2])
  let #(state, offered) = groups.offer(state:, inviter: 1, target: 2)
  let assert [#(_, after_ms)] = support.service_timers_started(offered)
    as "one timer for the invite"
  assert after_ms == 30_000
  let invite = groups.invite_in(done: offered, number: 2)
  assert groups.to(done: offered, number: 2)
    == [
      Invited(invite:, leader_index: 0, inviter_index: 0, members: [
        groups.card(1),
      ]),
    ]
  assert groups.to(done: offered, number: 1)
    == [invite_result(2, group_result.Sent)]
  // Stored: the same inviter's second invite is pending, and no group was made.
  let #(_, again) = groups.offer(state:, inviter: 1, target: 2)
  assert groups.to(done: again, number: 1)
    == [invite_result(2, group_result.Pending)]
}

pub fn groups_rule_offer_failures_give_the_client_result_test() -> Nil {
  use <- owned_test.run(5000)
  let everyone = groups.world([1, 2, 3, 4])
  let #(grouped, _) = groups.group_of(state: everyone, leader: 3, members: [2])
  let #(invited, _) = groups.offer(state: everyone, inviter: 1, target: 2)
  let #(invited_back, _) = groups.offer(state: everyone, inviter: 2, target: 1)
  refusals([
    #(
      "the target is grouped",
      grouped,
      1,
      fn(state) { groups.offer(state:, inviter: 1, target: 2) },
      invite_result(2, group_result.Grouped),
    ),
    #(
      "an invite from this inviter is held",
      invited,
      1,
      fn(state) { groups.offer(state:, inviter: 1, target: 2) },
      invite_result(2, group_result.Pending),
    ),
    #(
      "an invite from another is held",
      invited,
      3,
      fn(state) { groups.offer(state:, inviter: 3, target: 2) },
      invite_result(2, group_result.IsInvited),
    ),
    #(
      "the target has invited the inviter",
      invited_back,
      1,
      fn(state) { groups.offer(state:, inviter: 1, target: 2) },
      invite_result(2, group_result.InvitedYou),
    ),
  ])
}

pub fn groups_rule_offer_to_full_group_gives_full_test() -> Nil {
  use <- owned_test.run(5000)
  let everyone = groups.world([1, 2, 3, 4, 5, 6])
  let #(four, _) =
    groups.group_of(state: everyone, leader: 1, members: [2, 3, 4])
  let #(_, sent) = groups.offer(state: four, inviter: 1, target: 6)
  assert groups.to(done: sent, number: 1)
    == [invite_result(6, group_result.Sent)]
    as "a group of four has room"
  let #(five, _) = groups.join(state: four, inviter: 1, target: 5)
  refusals([
    #(
      "a group of five is full",
      five,
      1,
      fn(state) { groups.offer(state:, inviter: 1, target: 6) },
      invite_result(6, group_result.Full),
    ),
  ])
}

pub fn groups_rule_offer_without_can_invite_gives_no_permissions_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    groups.group_of(state: groups.world([1, 2, 3]), leader: 1, members: [2])
  refusals([
    #(
      "a member without bCanInvite",
      state,
      2,
      fn(state) { groups.offer(state:, inviter: 2, target: 3) },
      invite_result(3, group_result.NoPermissions),
    ),
  ])
  let #(_, sent) = groups.offer(state:, inviter: 1, target: 3)
  assert groups.to(done: sent, number: 1)
    == [invite_result(3, group_result.Sent)]
    as "the leader holds bCanInvite"
}

pub fn groups_rule_cross_faction_offer_is_sent_test() -> Nil {
  use <- owned_test.run(5000)
  let exile =
    groups_rule.Card(
      identity: groups.id(1),
      details: groups.details(name: groups.name(1), faction_id: 167),
    )
  let dominion = groups.card(2)
  let state = groups.world([1, 2])
  let #(state, offered) =
    groups.told(
      state:,
      connection: 2,
      command: groups_rule.Offer(from: exile, to: dominion),
    )
  assert groups.to(done: offered, number: 1)
    == [invite_result(2, group_result.Sent)]
  let invite = groups.invite_in(done: offered, number: 2)
  let #(_, accepted) = groups.answer(state:, number: 2, invite:, accept: True)
  let group = groups.group_in(done: accepted, number: 2)
  assert groups.to(done: accepted, number: 2)
    == [
      Joined(
        roster: Roster(group:, leader: groups.id(1), max_size: 5, members: [
          groups_rule.Member(card: exile, flags: groups.leader_flags),
          groups_rule.Member(card: dominion, flags: 0),
        ]),
      ),
    ]
}

pub fn groups_rule_accept_creates_the_group_and_tells_everyone_test() -> Nil {
  use <- owned_test.run(5000)
  let state = groups.world([1, 2])
  let #(state, offered) = groups.offer(state:, inviter: 1, target: 2)
  let timer = groups.timer_in(offered)
  let invite = groups.invite_in(done: offered, number: 2)
  let #(_, accepted) = groups.answer(state:, number: 2, invite:, accept: True)
  let group = groups.group_in(done: accepted, number: 2)
  let roster =
    Roster(group:, leader: groups.id(1), max_size: 5, members: [
      groups.leader(1),
      groups.member(2),
    ])
  assert groups.to(done: accepted, number: 2) == [Joined(roster:)]
  assert groups.to(done: accepted, number: 1)
    == [Joined(roster:), invite_result(2, group_result.Accepted)]
  assert support.service_timers(accepted) == [#(timer, None)]
    as "the invite's timer is cancelled"
}

pub fn groups_rule_accept_adds_a_member_to_a_group_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) =
    groups.group_of(state: groups.world([1, 2, 3]), leader: 1, members: [2])
  let #(state, offered) = groups.offer(state:, inviter: 1, target: 3)
  let invite = groups.invite_in(done: offered, number: 3)
  assert groups.to(done: offered, number: 3)
    == [
      Invited(invite:, leader_index: 0, inviter_index: 0, members: [
        groups.card(1),
        groups.card(2),
      ]),
    ]
    as "the invitee is shown the group's members"
  let #(_, accepted) = groups.answer(state:, number: 3, invite:, accept: True)
  assert groups.to(done: accepted, number: 3)
    == [
      Joined(
        roster: Roster(group:, leader: groups.id(1), max_size: 5, members: [
          groups.leader(1),
          groups.member(2),
          groups.member(3),
        ]),
      ),
    ]
  assert groups.to(done: accepted, number: 2)
    == [Added(group:, member: groups.member(3), order: 2)]
  assert groups.to(done: accepted, number: 1)
    == [
      Added(group:, member: groups.member(3), order: 2),
      invite_result(3, group_result.Accepted),
    ]
}

pub fn groups_rule_accept_rechecks_grouped_and_full_test() -> Nil {
  use <- owned_test.run(5000)
  // The invitee joins another group while its invite waits: it invites a third who accepts.
  let state = groups.world([1, 2, 3])
  let #(state, offered) = groups.offer(state:, inviter: 1, target: 2)
  let invite = groups.invite_in(done: offered, number: 2)
  let #(state, _) = groups.join(state:, inviter: 2, target: 3)
  let #(state, late) = groups.answer(state:, number: 2, invite:, accept: True)
  assert groups.to(done: late, number: 1)
    == [invite_result(2, group_result.Grouped)]
  assert groups.sent_count(late) == 1 as "no one joins"
  let #(_, again) = groups.answer(state:, number: 2, invite:, accept: True)
  does_nothing(again, "the invite was consumed")
  // The group fills while an invite waits.
  let #(state, _) =
    groups.group_of(
      state: groups.world([1, 2, 3, 4, 5, 6]),
      leader: 1,
      members: [2, 3, 4],
    )
  let #(state, first) = groups.offer(state:, inviter: 1, target: 5)
  let #(state, second) = groups.offer(state:, inviter: 1, target: 6)
  let #(state, _) =
    groups.answer(
      state:,
      number: 5,
      invite: groups.invite_in(done: first, number: 5),
      accept: True,
    )
  let invite = groups.invite_in(done: second, number: 6)
  let #(state, late) = groups.answer(state:, number: 6, invite:, accept: True)
  assert groups.to(done: late, number: 1)
    == [invite_result(6, group_result.Full)]
  assert groups.sent_count(late) == 1 as "no one joins"
  let #(_, again) = groups.answer(state:, number: 6, invite:, accept: True)
  does_nothing(again, "the invite was consumed")
}

pub fn groups_rule_decline_tells_the_inviter_test() -> Nil {
  use <- owned_test.run(5000)
  let state = groups.world([1, 2])
  let #(state, offered) = groups.offer(state:, inviter: 1, target: 2)
  let timer = groups.timer_in(offered)
  let invite = groups.invite_in(done: offered, number: 2)
  let #(state, declined) =
    groups.answer(state:, number: 2, invite:, accept: False)
  assert groups.to(done: declined, number: 1)
    == [invite_result(2, group_result.Declined)]
  assert groups.sent_count(declined) == 1
  assert support.service_timers(declined) == [#(timer, None)]
  let #(_, again) = groups.offer(state:, inviter: 1, target: 2)
  let assert [Invited(members:, ..)] = groups.to(done: again, number: 2)
    as "the invite is gone, so a new one is sent"
  assert members == [groups.card(1)] as "no group was made"
}

pub fn groups_rule_invite_expiry_tells_both_sides_test() -> Nil {
  use <- owned_test.run(5000)
  let state = groups.world([1, 2])
  let #(state, offered) = groups.offer(state:, inviter: 1, target: 2)
  let invite = groups.invite_in(done: offered, number: 2)
  let #(state, expired) = groups.fired(state:, timer: groups.timer_in(offered))
  assert groups.to(done: expired, number: 1)
    == [invite_result(2, group_result.ExpiredInviter)]
  assert groups.to(done: expired, number: 2)
    == [invite_result(1, group_result.ExpiredInvitee)]
  let #(_, late) = groups.answer(state:, number: 2, invite:, accept: True)
  does_nothing(late, "the invite is gone")
}

pub fn groups_rule_stale_timer_is_a_no_op_test() -> Nil {
  use <- owned_test.run(5000)
  let state = groups.world([1, 2])
  let #(state, offered) = groups.offer(state:, inviter: 1, target: 2)
  let #(state, accepted) =
    groups.answer(
      state:,
      number: 2,
      invite: groups.invite_in(done: offered, number: 2),
      accept: True,
    )
  let _joined = groups.group_in(done: accepted, number: 2)
  let #(_, stale) = groups.fired(state:, timer: groups.timer_in(offered))
  does_nothing(stale, "an answered invite's timer sends nothing")
}

pub fn groups_rule_leave_tells_the_group_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) = groups.group(size: 3)
  let #(_, done) =
    groups.told(
      state:,
      connection: 2,
      command: groups_rule.Leave(from: groups.id(2), group:),
    )
  assert groups.to(done:, number: 2) == [left(group, group_remove_reason.Left)]
  let removed =
    Removed(group:, member: groups.id(2), reason: group_remove_reason.Left)
  assert groups.to(done:, number: 1) == [removed]
  assert groups.to(done:, number: 3) == [removed]
}

pub fn groups_rule_leave_of_two_disbands_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) = groups.group(size: 2)
  let #(state, done) =
    groups.told(
      state:,
      connection: 2,
      command: groups_rule.Leave(from: groups.id(2), group:),
    )
  assert groups.to(done:, number: 2) == [left(group, group_remove_reason.Left)]
  assert groups.to(done:, number: 1)
    == [left(group, group_remove_reason.Disband)]
  let #(_, again) = groups.offer(state:, inviter: 1, target: 2)
  let assert [Invited(members:, ..)] = groups.to(done: again, number: 2)
    as "neither is grouped"
  assert members == [groups.card(1)]
}

pub fn groups_rule_leader_leaves_passes_the_lead_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) = groups.group(size: 3)
  let #(_, done) =
    groups.told(
      state:,
      connection: 1,
      command: groups_rule.Leave(from: groups.id(1), group:),
    )
  assert groups.to(done:, number: 1) == [left(group, group_remove_reason.Left)]
  let expected = [
    Removed(group:, member: groups.id(1), reason: group_remove_reason.Left),
    Promoted(group:, leader: groups.id(2)),
    flags(group, 2, 0, groups.leader_flags, True),
  ]
  assert groups.to(done:, number: 2) == expected
  assert groups.to(done:, number: 3) == expected
}

pub fn groups_rule_disband_by_the_leader_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) =
    groups.group_of(state: groups.world([1, 2, 3, 4]), leader: 1, members: [2])
  let #(state, offered) = groups.offer(state:, inviter: 1, target: 3)
  let #(state, asked) = groups.request(state:, requester: 4, member: 2)
  let #(_, done) =
    groups.told(
      state:,
      connection: 1,
      command: groups_rule.Disband(from: groups.id(1), group:),
    )
  let disbanded = left(group, group_remove_reason.Disband)
  let leader = groups.to(done:, number: 1)
  assert list.length(leader) == 3
    && list.contains(leader, disbanded)
    && list.contains(leader, invite_result(3, group_result.ExpiredInviter))
    && list.contains(leader, request_result(4, group_result.ExpiredInvitee))
    as string.inspect(leader)
  assert groups.to(done:, number: 2) == [disbanded]
  assert groups.to(done:, number: 3)
    == [invite_result(1, group_result.ExpiredInvitee)]
  assert groups.to(done:, number: 4)
    == [request_result(2, group_result.ExpiredInviter)]
  let cancelled =
    list.filter(support.effects_but_logs(done), fn(effect) {
      case effect {
        OwnEffect(CancelServiceTimer(..)) -> True
        _ -> False
      }
    })
  assert list.length(cancelled) == 2
  assert list.contains(
    cancelled,
    OwnEffect(CancelServiceTimer(groups.timer_in(offered))),
  )
  assert list.contains(
    cancelled,
    OwnEffect(CancelServiceTimer(groups.timer_in(asked))),
  )
}

pub fn groups_rule_disband_by_a_member_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) = groups.group(size: 2)
  refusals([
    #(
      "a member does not disband",
      state,
      2,
      fn(state) {
        groups.told(
          state:,
          connection: 2,
          command: groups_rule.Disband(from: groups.id(2), group:),
        )
      },
      ActionResult(
        group:,
        member: groups.id(2),
        result: group_action_result.DisbandFailed,
      ),
    ),
    #(
      "a group the service does not hold",
      state,
      1,
      fn(state) {
        groups.told(
          state:,
          connection: 1,
          command: groups_rule.Disband(from: groups.id(1), group: GroupId(999)),
        )
      },
      ActionResult(
        group: GroupId(999),
        member: groups.id(1),
        result: group_action_result.InvalidGroup,
      ),
    ),
  ])
}

pub fn groups_rule_join_request_goes_to_the_leader_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    groups.group_of(state: groups.world([1, 2, 4]), leader: 1, members: [2])
  let #(_, asked) = groups.request(state:, requester: 4, member: 2)
  assert groups.to(done: asked, number: 4)
    == [request_result(2, group_result.SentToLeader)]
  let token = groups.token_in(done: asked, number: 1)
  assert groups.to(done: asked, number: 1)
    == [JoinRequested(token:, requester: groups.card(4))]
  assert groups.sent_count(asked) == 2
  let assert [#(_, after_ms)] = support.service_timers_started(asked)
    as "one timer for the request"
  assert after_ms == 30_000
}

pub fn groups_rule_join_request_failures_give_the_client_result_test() -> Nil {
  use <- owned_test.run(5000)
  let everyone = groups.world([1, 2, 3, 4, 5, 6])
  let #(pair, _) = groups.group_of(state: everyone, leader: 1, members: [2])
  let #(two_pairs, _) = groups.group_of(state: pair, leader: 5, members: [6])
  let #(five, _) =
    groups.group_of(state: everyone, leader: 1, members: [2, 3, 4, 5])
  let #(state, leader_watch) = groups.present(state: groups.empty(), number: 1)
  let state =
    list.fold([2, 4], state, fn(state, number) {
      groups.present(state:, number:).0
    })
  let #(state, _) = groups.join(state:, inviter: 1, target: 2)
  let #(leaderless, _) =
    groups.ended(state:, watch: leader_watch, end: step.Crashed)
  let #(asked, _) = groups.request(state: pair, requester: 4, member: 2)
  let #(invited, _) = groups.offer(state: pair, inviter: 1, target: 4)
  let ask = fn(requester, member) {
    fn(state) { groups.request(state:, requester:, member:) }
  }
  refusals([
    #(
      "asking to join oneself",
      pair,
      1,
      ask(1, 1),
      request_result(1, group_result.NoInvitingSelf),
    ),
    #(
      "the target has no group",
      pair,
      4,
      ask(4, 3),
      request_result(3, group_result.GroupNotFound),
    ),
    #(
      "the requester is grouped",
      two_pairs,
      5,
      ask(5, 2),
      request_result(2, group_result.Grouped),
    ),
    #(
      "the group is full",
      five,
      6,
      ask(6, 2),
      request_result(2, group_result.Full),
    ),
    #(
      "the leader is offline",
      leaderless,
      4,
      ask(4, 2),
      request_result(2, group_result.LeaderOffline),
    ),
    #(
      "a second request while one waits",
      asked,
      4,
      ask(4, 2),
      request_result(2, group_result.Pending),
    ),
    #(
      "the group has invited the requester",
      invited,
      4,
      ask(4, 2),
      request_result(2, group_result.InvitedYou),
    ),
  ])
}

pub fn groups_rule_leader_answers_a_join_request_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) =
    groups.group_of(state: groups.world([1, 2, 4]), leader: 1, members: [2])
  let #(state, asked) = groups.request(state:, requester: 4, member: 2)
  let token = groups.token_in(done: asked, number: 1)
  let #(accepted_state, accepted) = reply(1, token, True)(state)
  assert groups.to(done: accepted, number: 4)
    == [
      Joined(
        roster: Roster(group:, leader: groups.id(1), max_size: 5, members: [
          groups.leader(1),
          groups.member(2),
          groups.member(4),
        ]),
      ),
      request_result(2, group_result.Accepted),
    ]
  let added = Added(group:, member: groups.member(4), order: 2)
  assert groups.to(done: accepted, number: 1) == [added]
  assert groups.to(done: accepted, number: 2) == [added]
  assert support.service_timers(accepted) == [#(groups.timer_in(asked), None)]
  let #(_, declined) = reply(1, token, False)(state)
  assert groups.to(done: declined, number: 4)
    == [request_result(2, group_result.Declined)]
  assert groups.sent_count(declined) == 1
  let #(_, again) = reply(1, token, True)(accepted_state)
  does_nothing(again, "the request was answered")
  let #(_, unknown) = reply(1, Token(999), True)(state)
  does_nothing(unknown, "no request has this token")
  assert warned(unknown)
}

pub fn groups_rule_join_request_expiry_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    groups.group_of(state: groups.world([1, 2, 4]), leader: 1, members: [2])
  let #(state, asked) = groups.request(state:, requester: 4, member: 2)
  let token = groups.token_in(done: asked, number: 1)
  let #(state, expired) = groups.fired(state:, timer: groups.timer_in(asked))
  assert groups.to(done: expired, number: 1)
    == [request_result(4, group_result.ExpiredInvitee)]
  assert groups.to(done: expired, number: 4)
    == [request_result(2, group_result.ExpiredInviter)]
  let #(_, late) =
    groups.told(
      state:,
      connection: 1,
      command: groups_rule.Reply(from: groups.id(1), token:, accept: True),
    )
  does_nothing(late, "the request is gone")
}

pub fn groups_rule_kick_removes_a_member_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) = groups.group(size: 3)
  let #(_, done) =
    groups.told(
      state:,
      connection: 1,
      command: groups_rule.Kick(
        from: groups.id(1),
        group:,
        member: groups.id(2),
      ),
    )
  assert groups.to(done:, number: 2)
    == [left(group, group_remove_reason.Kicked)]
  let removed =
    Removed(group:, member: groups.id(2), reason: group_remove_reason.Kicked)
  assert groups.to(done:, number: 1) == [removed]
  assert groups.to(done:, number: 3) == [removed]
}

fn kick(
  from: Int,
  group: GroupId,
  target: Int,
) -> fn(State) -> #(State, groups.Step) {
  fn(state) {
    groups.told(
      state:,
      connection: from,
      command: groups_rule.Kick(
        from: groups.id(from),
        group:,
        member: groups.id(target),
      ),
    )
  }
}

fn refused_action(
  group: GroupId,
  target: Int,
  result: group_action_result.GroupActionResult,
) -> Delivery {
  ActionResult(group:, member: groups.id(target), result:)
}

pub fn groups_rule_kick_failures_give_kickfailed_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) =
    groups.group_of(state: groups.world([1, 2, 3, 4]), leader: 1, members: [
      2,
      3,
    ])
  refusals([
    #(
      "only the leader kicks",
      state,
      2,
      kick(2, group, 3),
      refused_action(group, 3, group_action_result.KickFailed),
    ),
    #(
      "the target is no member",
      state,
      1,
      kick(1, group, 4),
      refused_action(group, 4, group_action_result.KickFailed),
    ),
  ])
}

pub fn groups_rule_kick_of_self_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) = groups.group(size: 3)
  let #(_, done) = kick(1, group, 1)(state)
  assert groups.to(done:, number: 1)
    == [refused_action(group, 1, group_action_result.KickFailed)]
  assert groups.sent_count(done) == 1
  assert warned(done) as "the client does not send it, so it is logged"
}

fn promote(
  from: Int,
  group: GroupId,
  target: Int,
) -> fn(State) -> #(State, groups.Step) {
  fn(state) {
    groups.told(
      state:,
      connection: from,
      command: groups_rule.Promote(
        from: groups.id(from),
        group:,
        member: groups.id(target),
      ),
    )
  }
}

pub fn groups_rule_promote_changes_the_leader_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) = groups.group(size: 3)
  let #(_, done) = promote(1, group, 2)(state)
  list.each([1, 2, 3], fn(number) {
    let sent = groups.to(done:, number:)
    let assert [promoted, ..changed] = sent as "the group is told"
    assert promoted == Promoted(group:, leader: groups.id(2))
    assert list.length(changed) == 2
      && list.contains(changed, flags(group, 1, 0, 0, True))
      && list.contains(changed, flags(group, 2, 1, groups.leader_flags, True))
      as string.inspect(changed)
  })
}

pub fn groups_rule_promote_failures_give_promotefailed_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) =
    groups.group_of(state: groups.world([1, 2, 3, 4]), leader: 1, members: [
      2,
      3,
    ])
  let failed = fn(target) {
    refused_action(group, target, group_action_result.PromoteFailed)
  }
  refusals([
    #("only the leader promotes", state, 2, promote(2, group, 3), failed(3)),
    #("the target is no member", state, 1, promote(1, group, 4), failed(4)),
    #("the leader leads already", state, 1, promote(1, group, 1), failed(1)),
  ])
}

/// The players 1, 2 and 3 in the world, and the watch on each.
fn watched_world() -> #(State, List(#(Int, step.WatchId))) {
  list.fold([1, 2, 3], #(groups.empty(), []), fn(world, number) {
    let #(state, watches) = world
    let #(state, watch) = groups.present(state:, number:)
    #(state, [#(number, watch), ..watches])
  })
}

/// The players 1, 2 and 3 in one group led by 1, and the watch on each.
fn watched_group() -> #(State, GroupId, List(#(Int, step.WatchId))) {
  let #(state, watches) = watched_world()
  let #(state, group) = groups.group_of(state:, leader: 1, members: [2, 3])
  #(state, group, watches)
}

fn watch_of(watches: List(#(Int, step.WatchId)), number: Int) -> step.WatchId {
  let assert Ok(watch) = list.key_find(watches, number)
    as "each player is watched"
  watch
}

pub fn groups_rule_disconnect_toggles_only_bit_3_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group, watches) = watched_group()
  // A member holds no flag, so its word is bit 3 alone; the leader keeps bits 1 and 2.
  list.each([#(2, 1, 8), #(1, 0, 14)], fn(row) {
    let #(gone, index, word) = row
    let #(_, done) =
      groups.ended(state:, watch: watch_of(watches, gone), end: step.Crashed)
    list.each([1, 2, 3], fn(number) {
      let expected = case number == gone {
        True -> []
        False -> [flags(group, gone, index, word, False)]
      }
      assert groups.to(done:, number:) == expected
    })
  })
}

pub fn groups_rule_member_connection_stopped_sends_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group, watches) = watched_group()
  let #(state, done) =
    groups.ended(state:, watch: watch_of(watches, 2), end: step.Stopped)
  does_nothing(done, "a stopping server sends nothing")
  // The presence is forgotten: what the group is told next does not go to it.
  let #(_, after) =
    groups.told(
      state:,
      connection: 3,
      command: groups_rule.Leave(from: groups.id(3), group:),
    )
  assert groups.to(done: after, number: 1)
    == [
      Removed(group:, member: groups.id(3), reason: group_remove_reason.Left),
    ]
  assert groups.to(done: after, number: 2) == []
}

pub fn groups_rule_reconnect_clears_the_offline_bit_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group, watches) = watched_group()
  let #(state, _) =
    groups.ended(state:, watch: watch_of(watches, 2), end: step.Crashed)
  let #(state, back) =
    groups.told(
      state:,
      connection: 22,
      command: groups_rule.Present(groups.card(2)),
    )
  assert groups.reaching(done: back, connection: 22)
    == [
      #(
        groups.id(2),
        Joined(
          roster: Roster(group:, leader: groups.id(1), max_size: 5, members: [
            groups.leader(1),
            groups.member(2),
            groups.member(3),
          ]),
        ),
      ),
    ]
  assert groups.to(done: back, number: 1) == [flags(group, 2, 1, 0, False)]
  assert groups.to(done: back, number: 3) == [flags(group, 2, 1, 0, False)]

  // The player 2 is back at level 5, leaves at that level and returns at level 6.
  let at = fn(level) {
    let card = groups.card(2)
    Card(
      ..card,
      details: GroupCharacter(..card.details, level:, effective_level: level),
    )
  }
  let #(state, _) =
    groups.told(state:, connection: 32, command: groups_rule.Present(at(5)))
  let #(state, _) =
    groups.told(
      state:,
      connection: 32,
      command: groups_rule.Absent(groups.id(2)),
    )
  let #(_, six) =
    groups.told(state:, connection: 42, command: groups_rule.Present(at(6)))
  assert groups.reaching(done: six, connection: 42)
    == [
      #(
        groups.id(2),
        Joined(
          roster: Roster(group:, leader: groups.id(1), max_size: 5, members: [
            groups.leader(1),
            Member(card: at(6), flags: 0),
            groups.member(3),
          ]),
        ),
      ),
    ]
    as "the returner is shown at the level it returns with"
}

pub fn groups_rule_present_twice_sends_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = groups.group(size: 2)
  let #(_, done) =
    groups.told(
      state:,
      connection: 2,
      command: groups_rule.Present(groups.card(2)),
    )
  does_nothing(done, "the player is in the world already")
}

pub fn groups_rule_group_of_offline_members_is_dropped_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, watches) = watched_world()
  let #(state, _) = groups.group_of(state:, leader: 1, members: [2])
  let #(state, _) =
    groups.ended(state:, watch: watch_of(watches, 1), end: step.Crashed)
  let #(state, _) =
    groups.ended(state:, watch: watch_of(watches, 2), end: step.Crashed)
  let #(state, _) = groups.present(state:, number: 1)
  let #(state, back) =
    groups.told(
      state:,
      connection: 2,
      command: groups_rule.Present(groups.card(2)),
    )
  assert groups.to(done: back, number: 2) == [groups_rule.NoGroup]
    as "there is no group to rejoin"
  let #(_, offered) = groups.offer(state:, inviter: 3, target: 1)
  assert groups.to(done: offered, number: 3)
    == [invite_result(1, group_result.Sent)]
    as "the former leader is not grouped"
}

pub fn groups_rule_a_gone_connection_cancels_its_invites_test() -> Nil {
  use <- owned_test.run(5000)
  // The inviter goes: each invitee's window closes.
  let #(state, inviter) = groups.present(state: groups.empty(), number: 1)
  let #(state, _) = groups.present(state:, number: 2)
  let #(state, _) = groups.present(state:, number: 3)
  let #(state, first) = groups.offer(state:, inviter: 1, target: 2)
  let #(state, second) = groups.offer(state:, inviter: 1, target: 3)
  let #(_, done) = groups.ended(state:, watch: inviter, end: step.Crashed)
  assert groups.to(done:, number: 2)
    == [invite_result(1, group_result.ExpiredInvitee)]
  assert groups.to(done:, number: 3)
    == [invite_result(1, group_result.ExpiredInvitee)]
  let effects = support.effects_but_logs(done)
  assert list.contains(
    effects,
    OwnEffect(CancelServiceTimer(groups.timer_in(first))),
  )
  assert list.contains(
    effects,
    OwnEffect(CancelServiceTimer(groups.timer_in(second))),
  )
  // The invitee goes: the inviter is told.
  let #(state, _) = groups.present(state: groups.empty(), number: 4)
  let #(state, invitee) = groups.present(state:, number: 5)
  let #(state, _) = groups.offer(state:, inviter: 4, target: 5)
  let #(_, done) = groups.ended(state:, watch: invitee, end: step.Crashed)
  assert groups.to(done:, number: 4)
    == [invite_result(5, group_result.ExpiredInviter)]
  assert groups.sent_count(done) == 1
}

fn absent(state: State, number: Int) -> #(State, groups.Step) {
  groups.told(
    state:,
    connection: number,
    command: groups_rule.Absent(groups.id(number)),
  )
}

pub fn groups_rule_absent_member_is_offline_and_invites_cancelled_test() -> Nil {
  use <- owned_test.run(5000)
  // A member leaves for character select.
  let #(state, group) = groups.group(size: 3)
  let #(state, gone) = absent(state, 2)
  assert groups.to(done: gone, number: 1) == [flags(group, 2, 1, 8, False)]
  assert groups.to(done: gone, number: 3) == [flags(group, 2, 1, 8, False)]
  assert groups.to(done: gone, number: 2) == []
  let #(_, back) =
    groups.told(
      state:,
      connection: 2,
      command: groups_rule.Present(groups.card(2)),
    )
  let _joined = groups.group_in(done: back, number: 2)
  assert groups.to(done: back, number: 1) == [flags(group, 2, 1, 0, False)]
  // The inviter goes with an invite out, and an invitee with one in.
  let #(state, _) =
    groups.group_of(state: groups.world([1, 2, 3]), leader: 1, members: [2])
  let #(state, _) = groups.offer(state:, inviter: 1, target: 3)
  let #(_, done) = absent(state, 1)
  assert groups.to(done:, number: 3)
    == [invite_result(1, group_result.ExpiredInvitee)]
  assert groups.to(done:, number: 1) == []
  let #(state, _) =
    groups.offer(state: groups.world([4, 5]), inviter: 4, target: 5)
  let #(_, done) = absent(state, 5)
  assert groups.to(done:, number: 4)
    == [invite_result(5, group_result.ExpiredInviter)]
  assert groups.sent_count(done) == 1
}

pub fn groups_rule_other_character_on_same_connection_gets_no_old_frames_test() -> Nil {
  use <- owned_test.run(5000)
  // The connection 1 plays the character 1, camps, and plays the character 2.
  let #(state, group) =
    groups.group_of(state: groups.world([1, 4, 5]), leader: 1, members: [4])
  let #(state, _) = absent(state, 1)
  let #(state, _) =
    groups.told(
      state:,
      connection: 1,
      command: groups_rule.Present(groups.card(2)),
    )
  let #(state, done) =
    groups.told(
      state:,
      connection: 4,
      command: groups_rule.Leave(from: groups.id(4), group:),
    )
  assert groups.to(done:, number: 4) == [left(group, group_remove_reason.Left)]
  assert groups.reaching(done:, connection: 1) == []
  let #(_, offered) =
    groups.told(
      state:,
      connection: 1,
      command: groups_rule.Offer(from: groups.card(5), to: groups.card(2)),
    )
  let assert [#(to, Invited(members:, ..))] =
    groups.reaching(done: offered, connection: 1)
    as "the invite reaches the connection"
  assert to == groups.id(2) && members == [groups.card(5)]
}

pub fn groups_rule_message_from_a_replaced_connection_is_dropped_test() -> Nil {
  use <- owned_test.run(5000)
  // The player 1 is on the connection 1, then on the connection 12.
  let #(state, old_watch) = groups.present(state: groups.empty(), number: 1)
  let #(state, _) = groups.present(state:, number: 2)
  let #(state, group) = groups.group_of(state:, leader: 1, members: [2])
  let #(state, replaced) =
    groups.told(
      state:,
      connection: 12,
      command: groups_rule.Present(groups.card(1)),
    )
  let assert [#(_, Connection(ConnectionId(12)))] = support.watches(replaced)
    as "the new connection is watched"
  assert groups.reaching(done: replaced, connection: 12)
    == [
      #(
        groups.id(1),
        Joined(
          roster: Roster(group:, leader: groups.id(1), max_size: 5, members: [
            groups.leader(1),
            groups.member(2),
          ]),
        ),
      ),
    ]
    as "the new client is shown the group"
  assert groups.to(done: replaced, number: 2) == []
    as "a member never marked offline is not news to the others"
  let late = [
    #("a late Absent", fn(state) { absent(state, 1) }),
    #("a late Leave", fn(state) {
      groups.told(
        state:,
        connection: 1,
        command: groups_rule.Leave(from: groups.id(1), group:),
      )
    }),
    #("the end of the old watch", fn(state) {
      groups.ended(state:, watch: old_watch, end: step.Crashed)
    }),
    #("a second Present", fn(state) {
      groups.told(
        state:,
        connection: 12,
        command: groups_rule.Present(groups.card(1)),
      )
    }),
  ]
  let state =
    list.fold(late, state, fn(state, row) {
      let #(what, step) = row
      let #(state, done) = step(state)
      does_nothing(done, what)
      state
    })
  // The player is still online and in the group: the group's end reaches it.
  let #(_, done) =
    groups.told(
      state:,
      connection: 2,
      command: groups_rule.Leave(from: groups.id(2), group:),
    )
  assert groups.reaching(done:, connection: 12)
    == [#(groups.id(1), left(group, group_remove_reason.Disband))]
  let #(_, third) =
    groups.told(
      state:,
      connection: 13,
      command: groups_rule.Present(groups.card(1)),
    )
  let assert [Watch(target: Connection(ConnectionId(13)), ..), ..] =
    support.effects_but_logs(third)
    as "a third connection takes a new watch"
  Nil
}

/// The player `number` answers the join request.
fn reply(
  number: Int,
  token: groups_rule.Token,
  accept: Bool,
) -> fn(State) -> #(State, groups.Step) {
  fn(state) {
    groups.told(
      state:,
      connection: number,
      command: groups_rule.Reply(from: groups.id(number), token:, accept:),
    )
  }
}

pub fn groups_rule_join_request_of_a_gone_requester_is_dropped_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    groups.group_of(state: groups.world([1, 2, 4]), leader: 1, members: [2])
  // The request arrives after the requester left the world.
  let #(gone, _) = absent(state, 4)
  let #(after, asked) = groups.request(state: gone, requester: 4, member: 2)
  does_nothing(asked, "the requester is gone")
  assert after == gone as "nothing is stored"
  // The requester leaves while its request waits.
  let #(state, asked) = groups.request(state:, requester: 4, member: 2)
  let token = groups.token_in(done: asked, number: 1)
  let #(state, _) = absent(state, 4)
  let #(_, accepted) = reply(1, token, True)(state)
  does_nothing(accepted, "no member is added for a gone requester")
}

pub fn groups_rule_one_join_request_waits_for_a_group_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    groups.group_of(state: groups.world([1, 2, 4, 5]), leader: 1, members: [2])
  let #(state, asked) = groups.request(state:, requester: 4, member: 2)
  let token = groups.token_in(done: asked, number: 1)
  let #(_, second) = groups.request(state:, requester: 5, member: 2)
  assert groups.to(done: second, number: 5)
    == [request_result(2, group_result.Busy)]
  assert groups.sent_count(second) == 1 as "the leader is shown one request"
  let #(state, _) = reply(1, token, False)(state)
  let #(_, later) = groups.request(state:, requester: 5, member: 2)
  assert groups.to(done: later, number: 5)
    == [request_result(2, group_result.SentToLeader)]
}

/// The request of the player 4 ended because the lead passed from the player 1: both are told,
/// its timer is cancelled and no answer to it does anything.
fn request_ended_by_the_lead_passing(
  asked asked: groups.Step,
  passed passed: #(State, groups.Step),
  leader leader: Int,
) -> Nil {
  let #(state, done) = passed
  assert list.contains(
    groups.to(done:, number: 1),
    request_result(4, group_result.ExpiredInvitee),
  )
    as "the former leader's window closes"
  assert groups.to(done:, number: 4)
    == [request_result(2, group_result.ExpiredInviter)]
  assert support.service_timers(done) == [#(groups.timer_in(asked), None)]
  let token = groups.token_in(done: asked, number: 1)
  let #(_, late) = reply(leader, token, True)(state)
  does_nothing(late, "the request is gone")
}

pub fn groups_rule_lead_passing_ends_the_waiting_join_request_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) =
    groups.group_of(state: groups.world([1, 2, 3, 4]), leader: 1, members: [
      2,
      3,
    ])
  let #(state, asked) = groups.request(state:, requester: 4, member: 2)
  // The leader promotes another, and the leader leaves.
  request_ended_by_the_lead_passing(
    asked:,
    passed: promote(1, group, 2)(state),
    leader: 2,
  )
  request_ended_by_the_lead_passing(
    asked:,
    passed: groups.told(
      state:,
      connection: 1,
      command: groups_rule.Leave(from: groups.id(1), group:),
    ),
    leader: 2,
  )
  // A plain member is kicked: the request waits on.
  let #(state, kicked) = kick(1, group, 3)(state)
  assert groups.to(done: kicked, number: 4) == []
  let token = groups.token_in(done: asked, number: 1)
  let #(_, accepted) = reply(1, token, True)(state)
  assert list.contains(
    groups.to(done: accepted, number: 4),
    request_result(2, group_result.Accepted),
  )
}

/// The player `number` enters the world again on the connection `connection` while its earlier
/// one still stands.
fn replaced(
  state state: State,
  number number: Int,
  connection connection: Int,
) -> #(State, groups.Step) {
  groups.told(
    state:,
    connection:,
    command: groups_rule.Present(groups.card(number)),
  )
}

pub fn groups_rule_replaced_connection_ends_what_waits_on_it_test() -> Nil {
  use <- owned_test.run(5000)
  // The inviter's connection is replaced, then the invitee's.
  let #(state, offered) =
    groups.offer(state: groups.world([1, 3]), inviter: 1, target: 3)
  let #(_, done) = replaced(state:, number: 1, connection: 11)
  assert groups.to(done:, number: 3)
    == [invite_result(1, group_result.ExpiredInvitee)]
  assert groups.reaching(done:, connection: 11)
    == [#(groups.id(1), groups_rule.NoGroup)]
  assert support.service_timers(done) == [#(groups.timer_in(offered), None)]
  let #(_, done) = replaced(state:, number: 3, connection: 13)
  assert groups.to(done:, number: 1)
    == [invite_result(3, group_result.ExpiredInviter)]
  // That and the new connection's `NoGroup`.
  assert groups.sent_count(done) == 2
  // A second Present from the same connection ends nothing.
  let #(_, again) = replaced(state:, number: 3, connection: 3)
  does_nothing(again, "the player is in the world already")
  // The requester's connection is replaced, then the leader's.
  let #(state, _) =
    groups.group_of(state: groups.world([1, 2, 4]), leader: 1, members: [2])
  let #(state, asked) = groups.request(state:, requester: 4, member: 2)
  let token = groups.token_in(done: asked, number: 1)
  let #(after, done) = replaced(state:, number: 4, connection: 14)
  assert groups.to(done:, number: 1)
    == [request_result(4, group_result.ExpiredInvitee)]
  assert groups.reaching(done:, connection: 14)
    == [#(groups.id(4), groups_rule.NoGroup)]
  let #(_, late) = reply(1, token, True)(after)
  does_nothing(late, "the request is gone")
  let #(_, done) = replaced(state:, number: 1, connection: 11)
  assert groups.to(done:, number: 4)
    == [request_result(2, group_result.ExpiredInviter)]
  assert groups.to(done:, number: 2) == []
    as "the member is not flagged disconnected"
  let assert [#(_, Joined(roster:))] = groups.reaching(done:, connection: 11)
    as "the new client is shown the group, and nothing of the request"
  assert roster.members == [groups.leader(1), groups.member(2)]
}

// ---- properties over random events ----

/// One random event: which of the twelve kinds, and the two players it takes.
type Event =
  #(Int, Int, Int)

/// What the test's clients hold, as the deliveries told them.
type Clients {
  Clients(
    state: State,
    invites: dict.Dict(Int, groups_rule.InviteId),
    groups: dict.Dict(Int, GroupId),
    watches: dict.Dict(Int, step.WatchId),
    tokens: List(#(Int, groups_rule.Token)),
    timers: List(step.TimerId),
    reasons: List(group_remove_reason.GroupRemoveReason),
  )
}

fn events() -> qcheck.Generator(List(#(Int, Int, Int))) {
  qcheck.list_from(qcheck.tuple3(
    qcheck.bounded_int(from: 0, to: 11),
    qcheck.bounded_int(from: 1, to: 4),
    qcheck.bounded_int(from: 1, to: 4),
  ))
}

/// The players 1 to 4 in the world, 1 and 2 in a group: every run starts with a group.
fn started() -> Clients {
  let empty =
    Clients(
      state: groups.empty(),
      invites: dict.new(),
      groups: dict.new(),
      watches: dict.new(),
      tokens: [],
      timers: [],
      reasons: [],
    )
  list.fold(
    [#(7, 1, 1), #(7, 2, 2), #(7, 3, 3), #(7, 4, 4), #(0, 1, 2), #(1, 2, 2)],
    empty,
    taken,
  )
}

/// The command or other input the event is, taken by the rule when the clients hold what it
/// needs, and what its deliveries tell them.
fn taken(clients: Clients, event: Event) -> Clients {
  let #(kind, a, b) = event
  let state = clients.state
  let told = fn(command) { Some(groups.told(state:, connection: a, command:)) }
  let group = dict.get(clients.groups, a)
  let outcome: Option(#(State, groups.Step)) = case kind, group {
    0, _ -> Some(groups.offer(state:, inviter: a, target: b))
    1, _ ->
      case dict.get(clients.invites, a) {
        Ok(invite) ->
          Some(groups.answer(state:, number: a, invite:, accept: True))
        Error(Nil) -> None
      }
    2, Ok(group) -> told(groups_rule.Leave(from: groups.id(a), group:))
    3, Ok(group) -> told(groups_rule.Disband(from: groups.id(a), group:))
    4, Ok(group) ->
      told(groups_rule.Kick(from: groups.id(a), group:, member: groups.id(b)))
    5, Ok(group) ->
      told(groups_rule.Promote(from: groups.id(a), group:, member: groups.id(b)))
    6, _ ->
      case dict.get(clients.watches, a) {
        Ok(watch) -> Some(groups.ended(state:, watch:, end: step.Crashed))
        Error(Nil) -> None
      }
    7, _ -> told(groups_rule.Present(groups.card(a)))
    8, _ -> told(groups_rule.Absent(groups.id(a)))
    9, _ ->
      case clients.timers {
        [timer, ..] -> Some(groups.fired(state:, timer:))
        [] -> None
      }
    10, _ -> Some(groups.request(state:, requester: a, member: b))
    11, _ ->
      case list.key_find(clients.tokens, a) {
        Ok(token) ->
          told(groups_rule.Reply(from: groups.id(a), token:, accept: True))
        Error(Nil) -> None
      }
    _, _ -> None
  }
  case outcome {
    None -> clients
    Some(#(state, done)) -> heard(Clients(..clients, state:), done)
  }
}

fn heard(clients: Clients, done: groups.Step) -> Clients {
  let clients =
    Clients(
      ..clients,
      timers: list.append(
        list.map(support.service_timers_started(done), fn(timer) { timer.0 }),
        clients.timers,
      ),
      watches: list.fold(
        support.watches(done),
        clients.watches,
        fn(watches, watch) {
          let assert #(watch, Connection(ConnectionId(number))) = watch
            as "the service watches connections only"
          dict.insert(watches, number, watch)
        },
      ),
    )
  list.fold(support.sends(done), clients, fn(clients, send) {
    let #(number, addressed) = send
    case addressed.delivery {
      Invited(invite:, ..) ->
        Clients(
          ..clients,
          invites: dict.insert(clients.invites, number, invite),
        )
      Joined(roster:) ->
        Clients(
          ..clients,
          groups: dict.insert(clients.groups, number, roster.group),
        )
      groups_rule.Left(reason:, ..) ->
        Clients(
          ..clients,
          groups: dict.delete(clients.groups, number),
          reasons: [reason, ..clients.reasons],
        )
      JoinRequested(token:, ..) ->
        Clients(..clients, tokens: [#(number, token), ..clients.tokens])
      _ -> clients
    }
  })
}

/// `member_of` and the rosters say the same, and no player is in two groups.
fn agree(state: State) -> Nil {
  let #(member_of, rosters) = groups_rule.membership(state)
  let listed =
    list.flat_map(rosters, fn(roster) {
      list.map(roster.members, fn(member) {
        #(member.card.identity, roster.group)
      })
    })
  assert list.length(listed) == dict.size(dict.from_list(listed))
    as "no player is in two groups or twice in one"
  assert dict.from_list(listed) == member_of
    as "the rosters and member_of name the same members"
}

pub fn groups_rule_one_group_per_character_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(member_of, _) = groups_rule.membership(started().state)
  assert dict.size(member_of) == 2 as "every run starts with a group"
  qcheck.given(events(), fn(drawn) {
    let _last =
      list.fold(drawn, started(), fn(clients, event) {
        let clients = taken(clients, event)
        agree(clients.state)
        clients
      })
    Nil
  })
}

pub fn groups_rule_every_group_left_reason_is_one_the_client_indexes_test() -> Nil {
  use <- owned_test.run(10_000)
  // The reasons GroupDisplay.lua:1136 has a text for (the enum at 0x140744d60): Kicked 1, Left
  // 3, Disband 4, RemovedByServer 5, VoteKicked 6 and RemovedByServerForPvPFlag 9.
  let indexed = [1, 3, 4, 5, 6, 9]
  assert taken(started(), #(2, 2, 2)).reasons != [] as "a leave is told"
  qcheck.given(events(), fn(drawn) {
    let clients = list.fold(drawn, started(), taken)
    assert list.all(clients.reasons, fn(reason) {
      list.contains(indexed, group_remove_reason.to_value(reason))
    })
  })
}

/// A party line as its speaker's connection gives it.
fn spoken(number: Int) -> groups_rule.Spoken {
  groups_rule.Spoken(
    name: groups.name(number),
    faction_id: 166,
    unit_id: number,
    map: MapId(world_id: 3460, instance: 0),
    incarnation: 77,
    text: [0x68, 0x69],
    formats: [],
  )
}

/// The player `number` says a party line for `group` on the connection `connection`, as the
/// request 5.
fn say(
  state state: State,
  connection connection: Int,
  number number: Int,
  group group: GroupId,
) -> #(State, groups.Step) {
  groups.told(
    state:,
    connection:,
    command: groups_rule.Said(
      from: groups.id(number),
      group:,
      request: 5,
      spoken: spoken(number),
    ),
  )
}

pub fn a_party_line_reaches_each_other_online_member_once_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) =
    groups.group_of(
      state: groups.world([1, 2, 3, 4, 5, 6, 7]),
      leader: 1,
      members: [2, 3, 4],
    )
  let #(state, _) = groups.group_of(state:, leader: 5, members: [6])
  let #(state, _) =
    groups.told(
      state:,
      connection: 4,
      command: groups_rule.Absent(groups.id(4)),
    )
  let #(_, said) = say(state:, connection: 1, number: 1, group:)
  assert groups.to(done: said, number: 1)
    == [groups_rule.SayAnswered(request: 5, accepted: True)]
    as "the speaker is answered and not sent its own line"
  list.each([2, 3], fn(number) {
    assert groups.to(done: said, number:)
      == [groups_rule.Heard(group:, from: groups.id(1), spoken: spoken(1))]
  })
  assert groups.sent_count(said) == 3
    as "nothing for the member out of the world, another group or a player in none"
}

pub fn a_party_line_for_a_group_the_character_has_left_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) =
    groups.group_of(state: groups.world([1, 2, 3, 4]), leader: 1, members: [
      2,
      3,
    ])
  let told = fn(state, connection, command) {
    groups.told(state:, connection:, command:).0
  }
  let left = told(state, 2, groups_rule.Leave(from: groups.id(2), group:))
  let kicked =
    told(
      state,
      1,
      groups_rule.Kick(from: groups.id(1), group:, member: groups.id(2)),
    )
  let #(elsewhere, _) = groups.group_of(state: kicked, leader: 4, members: [2])
  let rows = [
    #("left", left),
    #("kicked", kicked),
    #("now in another group", elsewhere),
  ]
  list.each(rows, fn(row) {
    let #(what, state) = row
    let #(_, said) = say(state:, connection: 2, number: 2, group:)
    assert groups.to(done: said, number: 2)
      == [groups_rule.SayAnswered(request: 5, accepted: False)]
      as what
    assert groups.sent_count(said) == 1 as what
  })
  // The character is on connection 9 now: its old connection's line is for no one.
  let replaced = told(state, 9, groups_rule.Present(groups.card(2)))
  let #(_, stale) = say(state: replaced, connection: 2, number: 2, group:)
  assert support.sends(stale) == [] as "an old connection"
}

/// The ids of the `count` groups the service makes for players 1 and 2, one after the other,
/// in the start numbered `start`.
fn groups_made(start start: Int, count count: Int) -> List(GroupId) {
  let state =
    list.fold(
      [1, 2],
      groups_rule.new(groups_rule.rule(start:).settings),
      fn(state, number) { groups.present(state:, number:).0 },
    )
  let #(_, made) =
    list.fold(groups.numbers(count), #(state, []), fn(so_far, _) {
      let #(state, group) =
        groups.group_of(state: so_far.0, leader: 1, members: [2])
      let #(state, _) =
        groups.told(
          state:,
          connection: 1,
          command: groups_rule.Disband(from: groups.id(1), group:),
        )
      #(state, [group, ..so_far.1])
    })
  made
}

pub fn a_group_id_is_not_used_again_after_the_service_restarts_test() -> Nil {
  use <- owned_test.run(5000)
  // The nearest two starts: `runtime.unique_id` gives a later one a higher number.
  let before = groups_made(start: 7, count: 60)
  let after = groups_made(start: 8, count: 60)
  let number = fn(group) {
    let GroupId(number) = group
    number
  }
  let assert Ok(last) = list.max(list.map(before, number), with: int.compare)
    as "groups were made before the restart"
  assert list.length(list.unique(before)) == 60
  assert list.all(after, fn(group) { number(group) > last })
    as "every id after the restart is past every one before it, so no other count of groups meets one"
}

/// The news timers the step starts, which wait 1,000 ms.
fn news_timers(done: groups.Step) -> List(step.TimerId) {
  list.filter_map(support.service_timers_started(done), fn(started) {
    case started {
      #(timer, 1000) -> Ok(timer)
      _ -> Error(Nil)
    }
  })
}

pub fn the_service_sends_each_online_member_one_message_a_second_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = groups.group(size: 3)

  // Two members change inside the second: one timer, and each report is taken at once.
  let #(state, first) = groups.report(state:, number: 1, health: 900)
  assert groups.to(done: first, number: 1) == [groups_rule.ReportTaken(1)]
  let assert [timer] = news_timers(first) as "a change starts one timer"
  let #(state, second) = groups.report(state:, number: 2, health: 800)
  let #(state, again) = groups.report(state:, number: 2, health: 700)
  assert news_timers(second) == [] && news_timers(again) == []
    as "a timer is out"

  let #(state, sent) = groups.fired(state:, timer:)
  assert groups.news(done: sent, number: 1) == [[#(2, 700)]]
    as "no news of itself"
  assert groups.news(done: sent, number: 2) == [[#(1, 900)]]
  assert groups.news(done: sent, number: 3) == [[#(1, 900), #(2, 700)]]
    as "one message with all that changed, in the group's order"
  assert groups.sent_count(sent) == 3
  let #(state, nothing) = groups.fired(state:, timer:)
  assert groups.sent_count(nothing) == 0 as "nothing is left to send"

  // A member offline gets none.
  let #(state, _) =
    groups.told(
      state:,
      connection: 3,
      command: groups_rule.Absent(groups.id(3)),
    )
  let #(state, changed) = groups.report(state:, number: 1, health: 600)
  let assert [timer] = news_timers(changed) as "a new change starts a new timer"
  let #(_, sent) = groups.fired(state:, timer:)
  assert groups.news(done: sent, number: 2) == [[#(1, 600)]]
  assert groups.sent_count(sent) == 1
    as "neither the reporter nor the offline member"
}

/// Fires the one news timer `done` started.
fn flushed(
  state state: State,
  done done: groups.Step,
) -> #(State, groups.Step) {
  let assert [timer] = news_timers(done) as "the change starts one news timer"
  groups.fired(state:, timer:)
}

pub fn a_membership_change_sends_every_members_values_and_places_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) =
    groups.group_of(state: groups.world([1, 2, 3]), leader: 1, members: [2])
  let #(state, first) = groups.report(state:, number: 1, health: 100)
  let #(state, _) = groups.report(state:, number: 2, health: 200)
  let #(state, _) = flushed(state:, done: first)

  // Joined and added: the new member is sent every value the others hold.
  let #(state, joined) = groups.join(state:, inviter: 1, target: 3)
  let #(state, sent) = flushed(state:, done: joined)
  assert groups.news(done: sent, number: 3) == [[#(1, 100), #(2, 200)]]
    as "the one who joined"
  assert groups.news(done: sent, number: 1) == [[#(2, 200)]]
  assert groups.news(done: sent, number: 2) == [[#(1, 100)]]
    as "and the others again, whose places are by index"
  let #(state, third) = groups.report(state:, number: 3, health: 300)
  let #(state, _) = flushed(state:, done: third)

  // A member who returns from character select is sent every value, its client being new.
  let #(state, _) =
    groups.told(
      state:,
      connection: 2,
      command: groups_rule.Absent(groups.id(2)),
    )
  let #(state, back) =
    groups.told(
      state:,
      connection: 2,
      command: groups_rule.Present(groups.card(2)),
    )
  let #(state, sent) = flushed(state:, done: back)
  assert groups.news(done: sent, number: 2) == [[#(1, 100), #(3, 300)]]
    as "the member that joined again"

  // Removed: the indices shift, so every place is sent again.
  let #(state, kicked) =
    groups.told(
      state:,
      connection: 1,
      command: groups_rule.Kick(
        from: groups.id(1),
        group:,
        member: groups.id(2),
      ),
    )
  let #(_, sent) = flushed(state:, done: kicked)
  assert groups.news(done: sent, number: 1) == [[#(3, 300)]]
  assert groups.news(done: sent, number: 3) == [[#(1, 100)]]
  assert groups.news(done: sent, number: 2) == [] as "the one removed gets none"
}

pub fn a_member_in_a_new_place_is_sent_the_others_again_test() -> Nil {
  use <- owned_test.run(5000)
  // The client gives a marker its place only as a 0x469 arrives, and only when its own zone is of
  // the member's zone family then (0x140426bc0), so one who arrives needs the others' again.
  let at_first = groups.values(number: 1, health: 100)
  let reported = fn(state, values) {
    groups.told(
      state:,
      connection: 1,
      command: groups_rule.Report(from: groups.id(1), request: 9, values:),
    )
  }
  let #(state, _) = groups.group(size: 3)
  let #(state, first) = groups.report(state:, number: 2, health: 200)
  let #(state, _) = flushed(state:, done: first)

  let #(state, entered) = reported(state, at_first)
  let #(state, sent) = flushed(state:, done: entered)
  assert groups.news(done: sent, number: 1) == [[#(2, 200)]]
    as "the first values of a stay"

  let told_the_others = fn(values) {
    let #(state, changed) = reported(state, values)
    let #(_, sent) = flushed(state:, done: changed)
    let assert [[#(1, 100), ..]] = groups.news(done: sent, number: 3)
      as "the others are sent the one that changed"
    groups.news(done: sent, number: 1)
  }
  assert told_the_others(MemberValues(..at_first, x: 50.0)) == []
    as "a step inside the zone brings no news of the others"
  assert told_the_others(MemberValues(..at_first, world_zone_id: 35))
    == [[#(2, 200)]]
    as "another zone"
  assert told_the_others(MemberValues(..at_first, world_id: 1387))
    == [[#(2, 200)]]
    as "another world"
  assert told_the_others(MemberValues(..at_first, terrain_loaded: False))
    == [[#(2, 200)]]
    as "a new stay in the same place, whose client loads"
}

pub fn a_report_that_comes_too_late_sends_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, group) = groups.group(size: 3)
  // The control: a report in time does send.
  let #(_, early) = groups.report(state:, number: 3, health: 1)
  let assert [_] = news_timers(early) as "a report of a member starts the timer"

  // After leaving.
  let #(left, _) =
    groups.told(
      state:,
      connection: 3,
      command: groups_rule.Leave(from: groups.id(3), group:),
    )
  let #(_, late) = groups.report(state: left, number: 3, health: 1)
  assert groups.to(done: late, number: 3) == [groups_rule.ReportTaken(3)]
    as "taken, so the connection does not wait"
  assert news_timers(late) == [] && groups.sent_count(late) == 1
    as "after leaving, nothing is told the others"

  // From an old connection, after the character logged in again on another.
  let #(again, _) =
    groups.told(
      state:,
      connection: 23,
      command: groups_rule.Present(groups.card(3)),
    )
  let #(_, old) = groups.report(state: again, number: 3, health: 1)
  assert groups.sent_count(old) == 0 && news_timers(old) == []
    as "from an old connection"

  // A timer for a group that is gone.
  let #(state, reported) = groups.report(state:, number: 2, health: 1)
  let assert [timer] = news_timers(reported)
  let #(state, _) =
    groups.told(
      state:,
      connection: 1,
      command: groups_rule.Disband(from: groups.id(1), group:),
    )
  let #(_, gone) = groups.fired(state:, timer:)
  assert groups.sent_count(gone) == 0 as "the group is gone"
}
