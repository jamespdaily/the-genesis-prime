//// Groups on the real tree, over real sockets, between bots that are all in the world: the
//// cipher, the 0x038C wrapper, each connection and character, the groups service and the
//// routes between them. Expected values come from these places.
//// - `Group_Invited` (0x41F), `Group_Join` (0x427, 0x140602320) and `Group_Left` (0x42D) with
////   `ktGroupLeftResultStrings`: the invite shows the inviter, the join carries the roster, and
////   the leaver of two gets Left while the other gets Disband.
//// - `opcode.0x424`, `opcode.0x453`: a join request reaches the leader with a token, which the
////   answer carries back.
//// - 0x42B with the disband bit 0 leaves and 1 disbands (`LeaveGroup` 0x140743070).

import bots/bot_frames
import bots/game_client.{type Game}
import bots/group_bot
import genesis_prime/data/message/create_result
import genesis_prime/data/message/group_info.{type GroupInfo}
import genesis_prime/data/message/group_invited
import genesis_prime/data/message/group_join
import genesis_prime/data/message/group_join_request
import genesis_prime/data/message/group_left
import genesis_prime/data/message/group_member_positions
import genesis_prime/data/message/group_remove_reason.{Disband, Left}
import genesis_prime/data/message/unit_group_changed
import genesis_prime/map/registry as world_map_registry
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/erlang/process
import gleam/int
import gleam/list
import root/ask_support
import support/driven_time
import support/game_wire_support.{
  TwoEntered, create_request, created_result, in_select, new_player, plays,
  read_settled, start, two_players_enter,
}
import support/login_support
import tools/open_wait
import tools/owned_test

fn invited(
  game game: Game,
  have have: BitArray,
) -> #(group_invited.GroupInvited, BitArray) {
  group_bot.await(
    game:,
    have:,
    message_id: group_invited.message_id,
    decode: group_invited.decode,
  )
}

fn joined(game game: Game, have have: BitArray) -> #(GroupInfo, BitArray) {
  let #(join, have) =
    group_bot.await(
      game:,
      have:,
      message_id: group_join.message_id,
      decode: group_join.decode,
    )
  #(join.group, have)
}

fn left(
  game game: Game,
  have have: BitArray,
) -> #(group_left.GroupLeft, BitArray) {
  group_bot.await(
    game:,
    have:,
    message_id: group_left.message_id,
    decode: group_left.decode,
  )
}

fn names(group group: GroupInfo) -> List(String) {
  list.map(group.members, fn(member) { member.details.name })
}

// Whole server: three bots in the world form, leave, join by request and disband a group over real sockets, which holds the connections, the characters and the groups service together as no layer below does
pub fn whole_server_group_bots_invite_accept_leave_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, port, account) = start(time:)
  let ab = in_select(started:, port:, account:)
  game_client.send_create(game: ab, body: create_request("Ab Cd"))
  let created = created_result(ab)
  assert created.result == create_result.CreateOk
    as "opcode.0xdc: a valid request is created"
  let #(zed, zed_id) = new_player(started:, number: 2, character_name: "Zed Qu")
  let #(cy, cy_id) = new_player(started:, number: 3, character_name: "Cy Lo")
  let ab_have = plays(game: ab, character_id: created.character_id)
  let zed_have = plays(game: zed, character_id: zed_id)
  let cy_have = plays(game: cy, character_id: cy_id)

  group_bot.invite(game: ab, name: "zed qu", realm_name: "")
  let #(invite, zed_have) = invited(game: zed, have: zed_have)
  assert list.map(invite.members, fn(member) { member.name }) == ["Ab Cd"]
  group_bot.accept(game: zed, invite_id: invite.invite_id)
  let #(a_group, ab_have) = joined(game: ab, have: ab_have)
  let #(b_group, zed_have) = joined(game: zed, have: zed_have)
  assert names(a_group) == ["Ab Cd", "Zed Qu"]
  assert b_group.members == a_group.members
    && b_group.group_id == a_group.group_id
    as "both see the two-member roster of one group"

  group_bot.leave(game: ab, group_id: a_group.group_id, disband: 0)
  let #(a_left, ab_have) = left(game: ab, have: ab_have)
  let #(b_left, zed_have) = left(game: zed, have: zed_have)
  assert a_left.reason == Left && b_left.reason == Disband
    as "the one who stays alone sees the group disband"

  group_bot.invite(game: ab, name: "zed qu", realm_name: "")
  let #(invite, zed_have) = invited(game: zed, have: zed_have)
  group_bot.accept(game: zed, invite_id: invite.invite_id)
  let #(a_group, ab_have) = joined(game: ab, have: ab_have)
  let #(_, zed_have) = joined(game: zed, have: zed_have)
  group_bot.ask_to_join(game: cy, name: "ab cd")
  let #(request, ab_have) =
    group_bot.await(
      game: ab,
      have: ab_have,
      message_id: group_join_request.message_id,
      decode: group_join_request.decode,
    )
  assert request.member.details.name == "Cy Lo"
  group_bot.accept_request(
    game: ab,
    token: request.request_token,
    name: request.member.details.name,
  )
  let #(c_group, cy_have) = joined(game: cy, have: cy_have)
  assert c_group.group_id == a_group.group_id
    && names(c_group) == ["Ab Cd", "Zed Qu", "Cy Lo"]

  group_bot.leave(game: ab, group_id: a_group.group_id, disband: 1)
  let #(a_left, _) = left(game: ab, have: ab_have)
  let #(b_left, _) = left(game: zed, have: zed_have)
  let #(c_left, _) = left(game: cy, have: cy_have)
  assert [a_left.reason, b_left.reason, c_left.reason]
    == [Disband, Disband, Disband]
  game_client.close(game: cy)
  game_client.close(game: zed)
  game_client.close(game: ab)
  login_support.stop(started)
}

/// The unit id and group id of each 0x936 among the frames.
fn groups_told(frames: List(Frame)) -> List(#(Int, Int)) {
  bot_frames.decoded(
    frames,
    unit_group_changed.message_id,
    unit_group_changed.decode,
  )
  |> list.map(fn(message) { #(message.unit_id, message.group_id) })
}

/// The group ids told of each unit, in the order read, the units in unit id order.
fn by_unit(told: List(#(Int, Int))) -> List(List(Int)) {
  list.map(told, fn(one) { one.0 })
  |> list.unique
  |> list.sort(int.compare)
  |> list.map(list.key_filter(told, _))
}

/// Two players in sight form a group, the first inviting: the group's id, each client's
/// connection with the bytes it has read, and the units each was told the group of.
fn two_in_a_group(time time: driven_time.Time) {
  two_in_a_group_on(time:, started: login_support.start(time:))
}

/// `two_in_a_group` on the server `started`.
fn two_in_a_group_on(
  time time: driven_time.Time,
  started started: login_support.Started,
) {
  let TwoEntered(started:, first:, second:, first_have:, second_have:, ..) =
    two_players_enter(started:, first_class: 4, level: 1)
  group_bot.invite(game: first, name: "ann qu", realm_name: "")
  let #(invite, second_have) = invited(game: second, have: second_have)
  group_bot.accept(game: second, invite_id: invite.invite_id)
  let #(first_frames, first_have) =
    read_settled(time:, game: first, have: first_have)
  let #(second_frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  let assert [joined] =
    bot_frames.decoded(first_frames, group_join.message_id, group_join.decode)
    as "the inviter is told it is in a group"
  #(
    started,
    joined.group.group_id,
    #(first, first_have, groups_told(first_frames)),
    #(second, second_have, groups_told(second_frames)),
  )
}

// Whole server: the groups service dying reaches both connections, both units and the map's relay between them, which no layer below holds together
pub fn a_dead_groups_service_leaves_both_units_with_no_group_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, group_id, #(first, first_have, _), #(second, second_have, _)) =
    two_in_a_group(time:)
  let assert Ok(service) = process.named(started.settings.groups)
    as "the groups service runs"
  process.kill(service)
  let #(first_frames, _) = read_settled(time:, game: first, have: first_have)
  let #(second_frames, _) = read_settled(time:, game: second, have: second_have)
  assert group_id != 0
  assert by_unit(groups_told(first_frames)) == [[0], [0]]
    as "its own unit and the other's, to the first client"
  assert by_unit(groups_told(second_frames)) == [[0], [0]]
    as "its own unit and the other's, to the second client"
  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}

// Whole server: each player's connection, unit and the map's relay must agree with the groups service on the order of the two changes, over two real connections
pub fn two_players_form_a_group_in_sight_and_one_leaves_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(
    started,
    group_id,
    #(first, first_have, first_told),
    #(second, second_have, second_told),
  ) = two_in_a_group(time:)
  group_bot.leave(game: first, group_id:, disband: 0)
  let #(first_frames, _) = read_settled(time:, game: first, have: first_have)
  let #(second_frames, _) = read_settled(time:, game: second, have: second_have)
  let in_order = [[group_id, 0], [group_id, 0]]
  assert by_unit(list.append(first_told, groups_told(first_frames))) == in_order
    as "the first client is told both units' group, then that neither has one"
  assert by_unit(list.append(second_told, groups_told(second_frames)))
    == in_order
    as "and so is the second"
  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}

/// The World and WorldZone of each 0x469 among the frames.
fn places_told(frames: List(Frame)) -> List(#(Int, List(Int))) {
  bot_frames.decoded(
    frames,
    group_member_positions.message_id,
    group_member_positions.decode,
  )
  |> list.map(fn(message) { #(message.world_id, message.world_zone_ids) })
}

/// The frames of the news of a second: the clock runs past the report's and the service's wait.
fn next_news(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
) -> #(List(Frame), BitArray) {
  driven_time.wait_until_quiet(time)
  driven_time.advance(time:, ms: 1000)
  read_settled(time:, game:, have:)
}

// Whole server: a unit of one map and then another, both connections and the groups service must agree on the order of the reports and the news, over two real connections
pub fn a_member_who_changes_map_shows_the_new_place_to_the_others_test() -> Nil {
  use <- owned_test.run(120_000)
  let time = driven_time.new()
  let #(started, _, #(first, first_have, _), #(second, second_have, _)) =
    two_in_a_group_on(
      time:,
      started: login_support.start_with(
        time:,
        change: login_support.with_dev_commands,
      ),
    )
  let #(joined, first_have) = next_news(time:, game: first, have: first_have)
  assert list.map(places_told(joined), fn(place) { place.0 }) == [1387]
    as "the first client is told where the other stands"

  game_client.say(
    game: second,
    text: "!go 870 1227 -7700 -941 -659",
    chat_message_id: 1,
  )
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  let #(moved, first_have) = next_news(time:, game: first, have: first_have)
  assert list.last(places_told(moved)) == Ok(#(870, [1227]))
    as "the new world and zone"

  // The map crashes: the unit that stood on it sends nothing more, and the next stay reports.
  let assert Ok(found) =
    open_wait.named("Maps to answer the find", fn() {
      world_map_registry.find_or_start(
        started.settings.world.maps,
        MapId(world_id: 870, instance: 0),
        deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
      )
    })
  process.kill(found.pid)
  let #(_, _second_have) =
    game_client.read_entry_kept(game: second, have: second_have)
  let #(before, first_have) = read_settled(time:, game: first, have: first_have)
  assert places_told(before) == []
    as "nothing until the next stay's report has waited its second"
  let #(anew, _) = next_news(time:, game: first, have: first_have)
  assert places_told(anew) == [#(870, [1227])] as "the next stay reports"
  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}
