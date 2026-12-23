//// Groups on the real tree, over real sockets, between bots that are all in the world: the
//// cipher, the 0x038C wrapper, each connection and character, the groups service and the
//// routes between them. Expected values come from these places.
//// - `Group_Invited` (0x41F), `Group_Join` (0x427, 0x140602320) and `Group_Left` (0x42D) with
////   `ktGroupLeftResultStrings`: the invite shows the inviter, the join carries the roster, and
////   the leaver of two gets Left while the other gets Disband.
//// - `opcode.0x424`, `opcode.0x453`: a join request reaches the leader with a token, which the
////   answer carries back.
//// - 0x42B with the disband bit 0 leaves and 1 disbands (`LeaveGroup` 0x140743070).

import bots/game_client.{type Game}
import bots/group_bot
import genesis_prime/data/message/create_result
import genesis_prime/data/message/group_info.{type GroupInfo}
import genesis_prime/data/message/group_invited
import genesis_prime/data/message/group_join
import genesis_prime/data/message/group_join_request
import genesis_prime/data/message/group_left
import genesis_prime/data/message/group_remove_reason.{Disband, Left}
import gleam/list
import support/driven_time
import support/game_wire_support.{
  create_request, created_result, in_select, new_player, plays, start,
}
import support/login_support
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
