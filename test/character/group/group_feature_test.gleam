//// A character's side of its group (`genesis_prime/character/group/group`), and the two cases
//// that need the character's own rule: a map change and a camp. Frames are read back with the
//// client's layouts (`opcode.0x41d`, `opcode.0x42d`, `opcode.0x456`); the result and reason
//// numbers are the client's (`GroupLib.Result`, `GroupLib.RemoveReason`).

import bots/bot_frames
import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_out
import genesis_prime/character/group/finder
import genesis_prime/character/group/group.{
  type Effect, type Player, type ShellEffect, type State, AnswersRequest,
  AsksToJoin, Invites, Player, Send, Shell, TellConnection, TellGroups, TellPeer,
  Unwatch, Watch,
}
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/residence_map
import genesis_prime/data/message/group_invite.{GroupInvite}
import genesis_prime/data/message/group_invite_result
import genesis_prime/data/message/group_left
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/group_request_answer.{GroupRequestAnswer}
import genesis_prime/data/message/group_request_join.{GroupRequestJoin}
import genesis_prime/data/message/group_request_result
import genesis_prime/data/message/group_result
import genesis_prime/platform/address/map_id
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/groups/groups_rule.{
  type Identity, Absent, Addressed, Identity, InviteId, MemberValues, Message,
  Present,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{ConnectionId, WatchId}
import genesis_prime/platform/store/store
import genesis_prime/shared/group/group_tell
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/copy
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/player/copies
import gleam/list
import gleam/option.{Some}
import map/map_support
import support/character_rule_driver_support as driver
import support/finder_scene_support as finder_scene
import support/fixture_tables
import support/friendship_support
import support/group_feature_support as feature_support
import support/groups_rule_support as groups
import tools/owned_test

/// How long a connection waits to watch the groups service again, a guess the server makes.
const retry_ms = 5000

/// The player `number` on the connection `number`, ignoring the characters `ignored`.
fn player(number number: Int, ignored ignored: List(Int)) -> Player {
  Player(
    connection: ConnectionId(number),
    card: groups.card(number),
    realm_name: friendship_support.realm_name(),
    ignored:,
  )
}

fn shell(effects: List(Effect)) -> List(ShellEffect) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Shell(effect:) -> Ok(effect)
      group.Log(..)
      | Send(..)
      | group.Chats(..)
      | group.CopiesToUnit(..)
      | group.MovesOut
      | group.Enters(..) -> Error(Nil)
    }
  })
}

/// The name and result of each 0x41d, and no other frame.
fn invite_results(
  effects: List(Effect),
) -> List(#(String, group_result.GroupResult)) {
  let written = feature_support.frames(effects)
  let results =
    bot_frames.decoded(
      written,
      group_invite_result.message_id,
      group_invite_result.decode,
    )
  assert list.length(results) == list.length(written) as "0x41d only"
  list.map(results, fn(message) { #(message.name, message.result) })
}

/// The name, result and join bit of each 0x456, and no other frame.
fn request_results(
  effects: List(Effect),
) -> List(#(String, group_result.GroupResult, Int)) {
  let written = feature_support.frames(effects)
  let results =
    bot_frames.decoded(
      written,
      group_request_result.message_id,
      group_request_result.decode,
    )
  assert list.length(results) == list.length(written) as "0x456 only"
  list.map(results, fn(message) {
    #(message.name, message.result, message.is_join)
  })
}

fn invite(name: String, realm: String) -> group.Asked {
  Invites(GroupInvite(name:, realm_name: realm))
}

fn join(name: String) -> group.Asked {
  AsksToJoin(GroupRequestJoin(name:, realm_name: ""))
}

pub fn group_feature_invite_goes_to_the_named_target_through_a_watch_test() -> Nil {
  use <- owned_test.run(5000)
  let state = feature_support.up(1)
  let ask = fn(asked) {
    group.asked(group: state, player: player(1, []), asked:)
  }
  let #(sent, effects) = ask(invite("BO", ""))
  let assert [
    Watch(watch: WatchId(number), target:),
    TellPeer(watch: told, tell:),
  ] = shell(effects)
    as "a watch on the name, then the tell through it"
  assert target == step.CharacterNamed("bo") && told == WatchId(number)
  assert tell
    == group_tell.Invite(
      from: ConnectionId(1),
      watch: number,
      invitee: "bo",
      inviter: groups.card(1),
    )
  assert feature_support.frames(effects) == []

  let #(_, own) = ask(invite("ann", ""))
  assert invite_results(own) == [#("ann", group_result.NoInvitingSelf)]
    && shell(own) == []
    as "a player does not invite itself"
  let #(_, elsewhere) = ask(invite("Bo", "Elsewhere"))
  assert invite_results(elsewhere) == [#("Bo", group_result.RealmNotFound)]
    && shell(elsewhere) == []
    as "the server holds one realm"

  let assert Ok(#(_, ended)) =
    group.watch_ended(group: sent, watch: WatchId(number), end: step.Crashed)
    as "the watch is the group feature's"
  assert invite_results(ended) == [#("BO", group_result.PlayerNotFound)]
    as "no player holds the name"
}

pub fn group_feature_ignored_inviter_holds_no_slot_test() -> Nil {
  use <- owned_test.run(5000)
  let tell =
    group_tell.Invite(
      from: ConnectionId(1),
      watch: 500_000_007,
      invitee: "bo",
      inviter: groups.card(1),
    )
  let #(_, ignored) =
    group.told(group: feature_support.up(2), player: player(2, [1]), tell:)
  assert shell(ignored)
    == [
      TellConnection(
        to: ConnectionId(1),
        tell: group_tell.NotDelivered(watch: 500_000_007, sender: groups.id(1)),
      ),
    ]
    && feature_support.frames(ignored) == []
    as "nothing reaches the service or the client"

  let #(_, taken) =
    group.told(group: feature_support.up(2), player: player(2, [3]), tell:)
  let assert [TellGroups(message:, ..)] = shell(taken)
    as "an inviter that is not ignored is offered"
  assert message
    == Message(
      connection: ConnectionId(2),
      command: groups_rule.Offer(from: groups.card(1), to: groups.card(2)),
    )

  // The sender's side: it sent the invite, and is told it was not delivered.
  let #(sent, effects) =
    group.asked(
      group: feature_support.up(1),
      player: player(1, []),
      asked: invite("Bo", ""),
    )
  let assert [Watch(watch: WatchId(number), ..), ..] = shell(effects)
    as "the invite goes through a watch"
  let not_delivered = fn(sender) {
    group.told(
      group: sent,
      player: player(1, []),
      tell: group_tell.NotDelivered(watch: number, sender:),
    )
  }
  let #(_, answered) = not_delivered(groups.id(1))
  assert invite_results(answered) == [#("Bo", group_result.PlayerNotFound)]
    && shell(answered) == [Unwatch(watch: WatchId(number))]
    as "the sender cannot tell an ignore from an absent player, a guess"
  let #(_, other) = not_delivered(groups.id(4))
  assert other == [] as "a reply for a character it no longer plays"
}

pub fn group_feature_groups_down_answers_busy_test() -> Nil {
  use <- owned_test.run(5000)
  let down = group.State(..group.new(), service: group.Down(me: groups.id(1)))
  let ask = fn(asked) {
    group.asked(group: down, player: player(1, []), asked:)
  }
  let #(_, invited) = ask(invite("Bo", ""))
  assert invite_results(invited) == [#("Bo", group_result.Busy)]
    && shell(invited) == []
  let #(_, joining) = ask(join("Bo"))
  assert request_results(joining) == [#("Bo", group_result.Busy, 1)]
    && shell(joining) == []
}

/// The service watch of a state in the world, open under `number`.
fn watched(number: Int) -> State {
  group.State(
    ..group.new(),
    service: group.Up(watch: WatchId(number), me: groups.id(1)),
  )
}

/// `watched` by watch 77, the leader of a group with player 2.
fn in_group() -> State {
  feature_support.in_group(
    state: watched(77),
    number: 3,
    leader: groups.id(1),
    others: [groups.id(2)],
  )
}

pub fn group_feature_groups_watch_ended_clears_the_view_test() -> Nil {
  use <- owned_test.run(5000)
  let watch = WatchId(77)
  let grouped = in_group()
  let assert Ok(#(after, effects)) =
    group.watch_ended(group: grouped, watch:, end: step.Crashed)
    as "the service's watch is the feature's"
  assert bot_frames.decoded(
      feature_support.frames(effects),
      group_left.message_id,
      group_left.decode,
    )
    == [
      group_left.GroupLeft(
        group_id: 3,
        reason: group_remove_reason.RemovedByServer,
      ),
    ]
    as "the client is out of the group the service held"
  assert list.length(feature_support.frames(effects)) == 1
  assert shell(effects) == [group.StartsRetry(after_ms: retry_ms)]
  assert after.membership == option.None

  let invited =
    group.State(
      ..watched(77),
      invite: Some(group.OpenInvite(invite: InviteId(4), inviter: "Cy")),
    )
  let assert Ok(#(_, closed)) =
    group.watch_ended(group: invited, watch:, end: step.Crashed)
    as "the service's watch is the feature's"
  assert invite_results(closed) == [#("Cy", group_result.ExpiredInvitee)]
    as "the open invite's dialog closes"

  let #(_, again) =
    group.retry_due(group: after, connection: ConnectionId(1), card: fn(_) {
      groups.card(1)
    })
  let assert [Watch(watch: fresh, target:), TellGroups(watch: told, message:)] =
    shell(again)
    as "the retry watches the service again, then says it is here"
  assert target == step.Groups && told == fresh && fresh != watch
  assert message
    == Message(
      connection: ConnectionId(1),
      command: Present(card: groups.card(1), awaits_answer: False),
    )
}

/// What the effects tell the groups service.
fn told_groups(effects: List(Effect)) -> List(groups_rule.Command) {
  list.filter_map(shell(effects), fn(effect) {
    case effect {
      TellGroups(message:, ..) -> Ok(message.command)
      _ -> Error(Nil)
    }
  })
}

pub fn group_feature_only_an_entry_in_a_groups_copy_awaits_no_group_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #("outside", map_id.MapId(world_id: 870, instance: 0), False),
      #("the own copy", map_id.MapId(world_id: 1336, instance: 42), False),
      #("a group's copy", map_id.MapId(world_id: 1336, instance: -3), True),
    ],
    fn(row) {
      let #(why, map, awaits_answer) = row
      let #(state, entry) =
        group.entered(
          group: group.new(),
          connection: ConnectionId(1),
          card: groups.card(1),
          map:,
          stand: residence_map.stand(tables: fixture_tables.shared(), map:),
        )
      assert #(why, told_groups(entry))
        == #(why, [Present(card: groups.card(1), awaits_answer:)])
      // The watch after the service was lost judges nobody, so it asks for no answer.
      let #(lost, _) = feature_support.crashed(state)
      let #(_, again) =
        group.retry_due(group: lost, connection: ConnectionId(1), card: fn(_) {
          groups.card(1)
        })
      assert #(why, told_groups(again))
        == #(why, [Present(card: groups.card(1), awaits_answer: False)])
    },
  )
}

pub fn group_feature_groups_watch_stopped_writes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let grouped = in_group()
  let assert Ok(#(_, effects)) =
    group.watch_ended(group: grouped, watch: WatchId(77), end: step.Stopped)
    as "the service's watch is the feature's"
  assert feature_support.frames(effects) == [] && shell(effects) == []
    as "the server is stopping"
}

pub fn group_feature_join_request_goes_through_the_members_name_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, effects) =
    group.asked(
      group: feature_support.up(1),
      player: player(1, []),
      asked: join("Bo"),
    )
  let assert [
    Watch(watch: WatchId(number), target:),
    TellPeer(watch: told, tell:),
  ] = shell(effects)
    as "a watch on the name, then the tell through it"
  assert target == step.CharacterNamed("bo") && told == WatchId(number)
  assert tell
    == group_tell.JoinRequest(
      from: ConnectionId(1),
      watch: number,
      member: "bo",
      requester: groups.card(1),
    )

  let #(_, taken) =
    group.told(group: feature_support.up(2), player: player(2, []), tell:)
  let assert [TellGroups(message:, ..)] = shell(taken)
    as "the named member's connection asks the service"
  assert message
    == Message(
      connection: ConnectionId(2),
      command: groups_rule.Request(
        requester: groups.card(1),
        member: groups.card(2),
      ),
    )
}

/// What the groups service is told by the outs of a character's step.
fn told_service(outs: List(character_out.Out)) -> List(groups_rule.Command) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.Grouped(TellGroups(message:, ..)) -> Ok(message.command)
      _ -> Error(Nil)
    }
  })
}

/// The character of `entry` as the groups service knows it.
fn identity_of(entry: driver.Player) -> Identity {
  Identity(
    realm_id: friendship_support.realm(),
    character_id: store.character_id_number(
      id: entry.character.loaded.character_id,
    ),
  )
}

pub fn group_feature_map_change_and_map_crash_keep_membership_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(entry, rules) = driver.a_medic_at(level: 3)
  let me = identity_of(entry)
  let entered =
    character_message.GroupEntered(
      own_realm: me.realm_id,
      map: map_id.MapId(world_id: 870, instance: 0),
    )
  let #(state, first) =
    driver.steps(state: entry.character, rules:, messages: [entered])
  let assert [Present(card:, awaits_answer: False)] = told_service(first)
    as "once on entering the world"
  assert card.identity == me && card.details.level == 3
    as "the card is the character's as it is"

  // A map change and a map crash both end in the rejoin, then the entry to the map.
  let #(rejoined, _, _) =
    world_entry_support.rejoined(character: state, entered: entry.unit)
  assert rejoined.group == state.group
  let #(rejoined, again) =
    driver.steps(state: rejoined, rules:, messages: [entered])
  assert told_service(again) == [] as "the service is told nothing"

  let #(_, camp) =
    driver.steps(state: rejoined, rules:, messages: [
      character_message.Save(then: after_save.Camped),
    ])
  assert told_service(camp) == [Absent(me)] as "once on leaving the world"

  let #(_, next) =
    driver.steps(state: entry.character, rules:, messages: [entered])
  assert told_service(next) == [Present(card:, awaits_answer: False)]
    as "once on the next entry"
}

pub fn group_feature_drops_what_is_for_another_character_test() -> Nil {
  use <- owned_test.run(5000)
  // The connection 1 played the character 1, camped, and entered as the character 2.
  let connection = ConnectionId(1)
  let #(state, _) = group.left(group: feature_support.up(1), connection:)
  let #(state, _) =
    group.entered(
      group: state,
      connection:,
      card: groups.card(2),
      map: map_id.MapId(world_id: 870, instance: 0),
      stand: residence_map.NoDungeonCopy,
    )
  let holder =
    Player(..player(2, []), connection:, card: groups.card(2), ignored: [])
  let tells = fn(named: String) {
    [
      group_tell.Invite(
        from: ConnectionId(3),
        watch: 500_000_001,
        invitee: named,
        inviter: groups.card(3),
      ),
      group_tell.JoinRequest(
        from: ConnectionId(3),
        watch: 500_000_002,
        member: named,
        requester: groups.card(3),
      ),
    ]
  }
  list.each(tells("ann"), fn(tell) {
    let #(_, effects) = group.told(group: state, player: holder, tell:)
    let assert [
      Shell(TellConnection(
        to: ConnectionId(3),
        tell: group_tell.NotDelivered(sender:, ..),
      )),
    ] = effects
      as "a tell for the character it played before is answered, and does nothing else"
    assert sender == groups.id(3)
  })
  list.each(tells("bo"), fn(tell) {
    let #(_, effects) = group.told(group: state, player: holder, tell:)
    let assert [TellGroups(..)] = shell(effects)
      as "a tell for the character it plays"
  })

  let deliveries = [
    groups_rule.Invited(
      invite: InviteId(1),
      leader_index: 0,
      inviter_index: 0,
      members: [groups.card(3)],
    ),
    groups_rule.InviteResult(name: "Cy", result: group_result.Sent),
    groups_rule.JoinRequested(
      token: groups_rule.Token(1),
      requester: groups.card(3),
    ),
    groups_rule.RequestResult(name: "Cy", result: group_result.SentToLeader),
  ]
  list.each(deliveries, fn(delivery) {
    let taken = fn(to) {
      group.delivered(
        group: state,
        connection: ConnectionId(1),
        card: fn(_) { groups.card(1) },
        addressed: Addressed(to:, delivery:),
        may_play: fn(_) { False },
        world_of: finder.world_of(fixture_tables.shared(), _),
      ).1
    }
    assert taken(groups.id(1)) == [] as "for the character it played before"
    assert list.length(feature_support.frames(taken(groups.id(2)))) == 1
      as "for the character it plays"
  })
}

/// The tells of an invite and of a join request from the player 1 for the player 2.
fn tells_for_the_player_2() -> List(#(Int, group_tell.Tell)) {
  [
    #(
      500_000_007,
      group_tell.Invite(
        from: ConnectionId(1),
        watch: 500_000_007,
        invitee: "bo",
        inviter: groups.card(1),
      ),
    ),
    #(
      500_000_008,
      group_tell.JoinRequest(
        from: ConnectionId(1),
        watch: 500_000_008,
        member: "bo",
        requester: groups.card(1),
      ),
    ),
  ]
}

pub fn group_feature_tell_with_no_service_is_not_delivered_test() -> Nil {
  use <- owned_test.run(5000)
  let #(down, _) = feature_support.crashed(feature_support.up(2))
  list.each([group.new(), down], fn(state) {
    list.each(tells_for_the_player_2(), fn(row) {
      let #(watch, tell) = row
      let #(_, effects) = group.told(group: state, player: player(2, []), tell:)
      assert shell(effects)
        == [
          TellConnection(
            to: ConnectionId(1),
            tell: group_tell.NotDelivered(watch:, sender: groups.id(1)),
          ),
        ]
        as "the asker is answered"
      assert feature_support.frames(effects) == []
      assert list.any(effects, fn(effect) {
        case effect {
          group.Log(..) -> True
          Send(..)
          | Shell(..)
          | group.Chats(..)
          | group.CopiesToUnit(..)
          | group.MovesOut
          | group.Enters(..) -> False
        }
      })
        as "and the request that was dropped is logged"
    })
  })
}

/// The feature after the service's delivery to the player 1.
fn given(state: State, delivery: groups_rule.Delivery) -> State {
  feature_support.delivered(state, delivery).0
}

/// The join request results the crash of the service writes.
fn lost_with(state: State) -> List(#(String, group_result.GroupResult, Int)) {
  request_results(feature_support.crashed(state).1)
}

pub fn group_feature_service_crash_expires_what_the_player_asked_to_join_test() -> Nil {
  use <- owned_test.run(5000)
  let result = fn(name, result) { groups_rule.RequestResult(name:, result:) }
  let #(asked, _) =
    group.asked(
      group: feature_support.up(1),
      player: player(1, []),
      asked: join("Bo"),
    )
  let waiting = given(asked, result("Bo", group_result.SentToLeader))
  assert lost_with(waiting) == [#("Bo", group_result.ExpiredInviter, 1)]
  let other = given(waiting, result("Cy", group_result.GroupNotFound))
  assert lost_with(other) == [#("Bo", group_result.ExpiredInviter, 1)]
    as "another name's result ends nothing"
  let again = given(waiting, result("Bo", group_result.Pending))
  assert lost_with(again) == [#("Bo", group_result.ExpiredInviter, 1)]
    as "a second request is refused and the first waits on"
  let declined = given(waiting, result("Bo", group_result.Declined))
  assert lost_with(declined) == [] as "the request was answered"
}

pub fn group_feature_service_crash_closes_the_join_request_shown_test() -> Nil {
  use <- owned_test.run(5000)
  let shown =
    given(
      feature_support.up(1),
      groups_rule.JoinRequested(
        token: groups_rule.Token(1),
        requester: groups.card(3),
      ),
    )
  assert lost_with(shown) == [#("Cy", group_result.ExpiredInvitee, 1)]
  let #(answered, _) =
    group.asked(
      group: shown,
      player: player(1, []),
      asked: AnswersRequest(GroupRequestAnswer(
        request_token: 1,
        accepted: 1,
        requester_name: "Cy",
        answers_request: 1,
      )),
    )
  assert lost_with(answered) == [] as "the leader answered it"
  let expired =
    given(
      shown,
      groups_rule.RequestResult(name: "Cy", result: group_result.ExpiredInvitee),
    )
  assert lost_with(expired) == [] as "it ran out"
}

/// The group ids the feature copies to the unit.
fn copied(effects: List(Effect)) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      group.CopiesToUnit(group_id:) -> Ok(group_id)
      group.Log(..)
      | Send(..)
      | Shell(..)
      | group.Chats(..)
      | group.MovesOut
      | group.Enters(..) -> Error(Nil)
    }
  })
}

/// The revision and group id of each group copy the outs send the unit.
fn group_copies(outs: List(character_out.Out)) -> List(#(Int, Int)) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.ToUnit(unit_message.Copy(
        revision:,
        change: copy.GroupChanged(group_id:),
        ..,
      )) -> Ok(#(revision, group_id))
      _ -> Error(Nil)
    }
  })
}

pub fn each_group_change_copies_the_group_to_the_unit_test() -> Nil {
  use <- owned_test.run(5000)
  let #(joined, effects) =
    feature_support.delivered(
      feature_support.up(1),
      groups_rule.Joined(roster: groups.roster_of_group_3()),
    )
  assert copied(effects) == [3] as "Joined copies the group id"
  list.each(
    [
      group_remove_reason.Left,
      group_remove_reason.Disband,
      group_remove_reason.Kicked,
      group_remove_reason.RemovedByServer,
    ],
    fn(reason) {
      let #(_, effects) =
        feature_support.delivered(
          joined,
          groups_rule.Left(group: groups_rule.GroupId(3), reason:),
        )
      assert #(reason, copied(effects)) == #(reason, [0])
    },
  )
  let grouped = in_group()
  assert copied(feature_support.crashed(grouped).1) == [0]
    as "a lost service takes the player out too"
}

pub fn a_group_copy_older_than_the_unit_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(entry, rules) = driver.a_medic_at(level: 3)
  let me = identity_of(entry)
  let delivered = fn(delivery) {
    character_message.GroupDelivered(Addressed(to: me, delivery:))
  }
  let #(state, joined) =
    driver.steps(state: entry.character, rules:, messages: [
      character_message.GroupEntered(
        own_realm: me.realm_id,
        map: map_id.MapId(world_id: 870, instance: 0),
      ),
      delivered(groups_rule.Joined(roster: groups.roster_of_group_3())),
    ])
  assert group_copies(joined) == [#(1, 3)] as "the unit is copied the group"

  // A map change: the next unit starts with the group and the revision of its copy, so a
  // copy made before it is older than the unit and one made after it is newer.
  let #(moved, unit, _) =
    world_entry_support.rejoined(character: state, entered: entry.unit)
  assert unit.unit.group_id == 3 && unit.copies.revisions.group == 1
    as "the start carries the group and its revision"
  assert copies.take(
      copies: unit.copies,
      revision: 1,
      change: copy.GroupChanged(group_id: 0),
    )
    == copies.Stale(held: 1)
  let #(_, left) =
    driver.steps(state: moved, rules:, messages: [
      delivered(groups_rule.Left(
        group: groups_rule.GroupId(3),
        reason: group_remove_reason.Left,
      )),
    ])
  assert group_copies(left) == [#(2, 0)]
    as "the next change is above what the new unit holds"
}

/// The finder's frames among `effects`, in order.
fn finder_told(effects: List(Effect)) -> List(Frame) {
  list.filter(feature_support.frames(effects), fn(frame) {
    list.contains(finder_scene.finder_ids, frame.message_id)
  })
}

pub fn a_lost_groups_service_frees_the_clients_queue_test() -> Nil {
  use <- owned_test.run(5000)
  let notice = fn(state, notice) {
    feature_support.delivered(state, groups_rule.Finder(notice:)).0
  }
  let up = feature_support.up(1)
  let queued =
    notice(
      up,
      finder_rule.Queued(
        maps: [11],
        roles: 4,
        random: False,
        as_party: False,
        average_wait_ms: 45_000,
      ),
    )
  let checked = notice(queued, finder_rule.MatchFound(players: 1))
  let grouped =
    feature_support.delivered(
      up,
      groups_rule.Joined(roster: groups.roster_of_group_3()),
    ).0
  let role_checked =
    notice(
      grouped,
      finder_rule.AsksRoles(number: 1, maps: [11], random: False, leads: True),
    )
  let party_queued =
    notice(
      grouped,
      finder_rule.Queued(
        maps: [11],
        roles: 4,
        random: False,
        as_party: True,
        average_wait_ms: 45_000,
      ),
    )
  let matched = notice(grouped, finder_rule.MatchShown(11))
  let idle = finder_scene.idle_state()
  let removed = finder_scene.result_frame(result: 15, status: 0)
  // The state frame's status 0 also ends the vote the client holds (`0x1405c0760`).
  let kicking =
    notice(
      matched,
      finder_rule.Voting(finder_rule.KickStarted(
        starter: groups.id(2),
        target: groups.id(3),
      )),
    )
  list.each(
    [
      #("queued", queued, [removed, idle]),
      #("in a role check", role_checked, [removed, idle]),
      #("with its party queued", party_queued, [removed, idle]),
      #("in a ready check", checked, [
        finder_scene.result_frame(result: 23, status: 0),
        removed,
        idle,
      ]),
      #("in a match", matched, finder_scene.left_frames()),
      #("in a match with a vote running", kicking, finder_scene.left_frames()),
    ],
    fn(row) {
      let #(why, state, told) = row
      let #(after, effects) = feature_support.crashed(state)
      assert #(why, finder_told(effects)) == #(why, told)
      assert !list.contains(effects, group.MovesOut)
        as "the player stays where it stands"
      // Nothing is left to tell at a second loss.
      let #(_, again) =
        feature_support.crashed(group.State(..after, service: state.service))
      assert #(why, finder_told(again)) == #(why, [])
    },
  )
}

pub fn group_character_holds_the_characters_of_its_group_test() -> Nil {
  use <- owned_test.run(10_000)
  let group = groups_rule.GroupId(3)
  let after = fn(state, delivery) {
    feature_support.delivered(state, delivery).0
  }
  let joined =
    after(
      feature_support.up(1),
      groups_rule.Joined(
        roster: groups_rule.Roster(
          group:,
          leader: groups.id(1),
          max_size: 5,
          members: [groups.leader(1), groups.leader(2)],
        ),
      ),
    )
  assert group.members(group: joined) == [groups.id(1), groups.id(2)]
  let added =
    after(joined, groups_rule.Added(group:, member: groups.leader(3), order: 3))
  assert group.members(group: added)
    == [groups.id(1), groups.id(2), groups.id(3)]
  let removed =
    after(
      added,
      groups_rule.Removed(
        group:,
        member: groups.id(2),
        reason: group_remove_reason.Kicked,
      ),
    )
  assert group.members(group: removed) == [groups.id(1), groups.id(3)]
  let left =
    after(removed, groups_rule.Left(group:, reason: group_remove_reason.Left))
  assert group.members(group: left) == []
  let #(lost, _) = feature_support.crashed(removed)
  assert group.members(group: lost) == []
    as "the service is lost, and its groups with it"
}

pub fn a_member_report_reaches_the_group_only_from_the_attached_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(entry, rules) = driver.a_medic_at(level: 3)
  let state = character.State(..entry.character, group: in_group())
  let values =
    MemberValues(
      level: 3,
      path: 0,
      health: 90,
      max_health: 100,
      shield: 0,
      max_shield: 0,
      interrupt_armor: 0,
      max_interrupt_armor: 0,
      absorption: 0,
      max_absorption: 0,
      mana: 0.0,
      max_mana: 0.0,
      world_id: 870,
      world_zone_id: 0,
      x: 0.0,
      y: 0.0,
      z: 0.0,
      in_combat: False,
      terrain_loaded: True,
    )
  let report = fn(from) {
    driver.steps(state:, rules:, messages: [
      character_message.MemberReport(from:, values:),
    ])
  }

  let #(_, outs) = report(entry.unit.address)
  let assert [groups_rule.Report(from:, request: _, values: told)] =
    told_service(outs)
    as "the groups service is told"
  assert from == groups.id(1) && told == values as "with the unit's values"

  let #(after, outs) = report(map_support.address(number: 99))
  assert outs
    == [
      character_out.Log(
        level: step.LogDebug,
        text: "a member report was dropped: it is not from the unit the character is attached to",
      ),
    ]
    as "another address: one log line and no tell"
  assert after == state as "and nothing changes"
}

pub fn a_group_crosses_factions_while_it_holds_members_of_both_test() -> Nil {
  use <- owned_test.run(5000)
  let after = fn(state, delivery) {
    let #(state, _) = feature_support.delivered(state, delivery)
    state
  }
  // The support's cards are Dominion (faction 166); this one is an Exile's (167).
  let exile =
    groups_rule.Member(
      card: groups_rule.Card(
        identity: groups.id(3),
        details: groups.details(name: "Exile", faction_id: 167),
      ),
      flags: 0,
    )
  let group = groups_rule.GroupId(3)
  let alone = feature_support.up(1)
  assert !group.crosses_factions(group: alone) as "a player in no group"
  let of_one =
    after(alone, groups_rule.Joined(roster: groups.roster_of_group_3()))
  assert !group.crosses_factions(group: of_one) as "a group of one faction"
  let mixed = after(of_one, groups_rule.Added(group:, member: exile, order: 2))
  assert group.crosses_factions(group: mixed) as "an Exile was added"
  let again =
    after(
      mixed,
      groups_rule.Removed(
        group:,
        member: groups.id(3),
        reason: group_remove_reason.Left,
      ),
    )
  assert !group.crosses_factions(group: again) as "the Exile left"
  let joined_mixed =
    after(
      alone,
      groups.joined(number: 3, leader: groups.id(1), members: [
        groups.leader(1),
        exile,
      ]),
    )
  assert group.crosses_factions(group: joined_mixed)
    as "the group held both when the player joined"
}
