//// The group finder on the whole server: two players in no party queue for the Ruins of Kel
//// Voreth over real sockets, accept the match, are put in one party and one copy, and one
//// leaves it. A party of two queues too, plays with a stranger and votes the stranger out.
//// Expected values come from these places.
//// - `opcode.0x5ef`, `0x5df`, `0x5ca`, `0x5c8`, `0x5c6`, `0x5bf`, `0x5da`, `0x5dc`.
//// - `opcode.0x5f3`, `0x5f1`, `0x5b2`, `0x600`: a party's queue and its role check.
//// - `opcode.0xad`: the map change. `World 1336` is the Ruins of Kel Voreth.
//// - `opcode.0x262`: the unit of another player, created for a client that sees it.
//// - `opcode.0x689`: the removal window of a player in a copy that is not its group's.
//// - `opcode.0x5d1`, `0x617`, `0x614`, `0x61a`: a vote to kick. `0x5c0`, `0x5dc`, `0x5be`:
////   the target is out. `0x5e1`: result 14, unable to queue. `0x5d9`: its wait.
//// - The wait of 45,000 ms for a full team is a guess (`finder_rule.Settings`).
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client.{type Game}
import bots/group_bot
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/finder_kick_vote
import genesis_prime/data/message/finder_kick_vote_passed
import genesis_prime/data/message/finder_kick_vote_start
import genesis_prime/data/message/finder_kick_vote_started
import genesis_prime/data/message/finder_leave_match
import genesis_prime/data/message/finder_match_entered
import genesis_prime/data/message/finder_match_exited
import genesis_prime/data/message/finder_match_left
import genesis_prime/data/message/finder_match_ready
import genesis_prime/data/message/finder_member_roles
import genesis_prime/data/message/finder_penalties
import genesis_prime/data/message/finder_queue
import genesis_prime/data/message/finder_queue_as_group
import genesis_prime/data/message/finder_queue_joined
import genesis_prime/data/message/finder_ready_answer
import genesis_prime/data/message/finder_result
import genesis_prime/data/message/finder_role_answer
import genesis_prime/data/message/finder_role_check
import genesis_prime/data/message/group_invited
import genesis_prime/data/message/group_join
import genesis_prime/data/message/group_left
import genesis_prime/data/message/match_queue_result
import genesis_prime/data/message/match_type
import genesis_prime/data/message/pending_removal_start
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/driven_time
import support/finder_scene_support as scenes
import support/game_wire_support.{read_settled}
import support/login_support
import tools/owned_test

fn queues(game: Game) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: finder_queue.message_id,
    encoded: finder_queue.encode(scenes.kel_voreth_queue(4)),
  )
}

fn accepts(game: Game) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: finder_ready_answer.message_id,
    encoded: finder_ready_answer.encode(finder_ready_answer.FinderReadyAnswer(
      accepted: 1,
    )),
  )
}

fn ids(frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
}

/// The worlds the frames change the client into, in order.
fn worlds(frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(frames, enter_world.message_id, enter_world.decode)
  |> list.map(fn(change) { change.world_id })
}

/// What both clients are written until the server is quiet, twice, with the clock moved on
/// between: a map change's leave and join.
fn read_both(
  time: driven_time.Time,
  first first: Game,
  first_have first_have: BitArray,
  second second: Game,
  second_have second_have: BitArray,
) -> #(#(List(Frame), BitArray), #(List(Frame), BitArray)) {
  let #(a, first_have) = read_settled(time:, game: first, have: first_have)
  let #(b, second_have) = read_settled(time:, game: second, have: second_have)
  driven_time.advance(time:, ms: 1)
  let #(c, first_have) = read_settled(time:, game: first, have: first_have)
  let #(d, second_have) = read_settled(time:, game: second, have: second_have)
  #(#(list.append(a, c), first_have), #(list.append(b, d), second_have))
}

/// `read_both` of the two, with the third client read on each side of its clock move.
fn read_three(
  time: driven_time.Time,
  entered entered: game_wire_support.TwoEntered,
  third third: Game,
  haves haves: #(BitArray, BitArray, BitArray),
) -> #(
  #(List(Frame), BitArray),
  #(List(Frame), BitArray),
  #(List(Frame), BitArray),
) {
  let #(before, third_have) = read_settled(time:, game: third, have: haves.2)
  let #(a, b) =
    read_both(
      time,
      first: entered.first,
      first_have: haves.0,
      second: entered.second,
      second_have: haves.1,
    )
  let #(after, third_have) = read_settled(time:, game: third, have: third_have)
  #(a, b, #(list.append(before, after), third_have))
}

// Whole server: the queue, the match, the party and the move cross the connection, the groups service, the character, the unit and the maps, which no rule test joins
pub fn two_strangers_queue_and_play_one_copy_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let entered =
    game_wire_support.two_players_enter(
      started: login_support.start(time:),
      first_class: 4,
      level: 30,
    )

  queues(entered.first)
  queues(entered.second)
  let #(#(a, first_have), #(b, second_have)) =
    read_both(
      time,
      first: entered.first,
      first_have: entered.first_have,
      second: entered.second,
      second_have: entered.second_have,
    )
  assert list.contains(ids(a), finder_queue_joined.message_id)
    && list.contains(ids(b), finder_queue_joined.message_id)
    as "both are queued"

  driven_time.advance(time:, ms: 45_000)
  let #(#(a, first_have), #(b, second_have)) =
    read_both(
      time,
      first: entered.first,
      first_have: first_have,
      second: entered.second,
      second_have: second_have,
    )
  assert list.contains(ids(a), finder_match_ready.message_id)
    && list.contains(ids(b), finder_match_ready.message_id)
    as "the two are a match after the wait"

  accepts(entered.first)
  accepts(entered.second)
  let #(#(a, first_have), #(b, second_have)) =
    read_both(
      time,
      first: entered.first,
      first_have: first_have,
      second: entered.second,
      second_have: second_have,
    )
  list.each([a, b], fn(frames) {
    assert list.contains(ids(frames), group_join.message_id) as "one party"
    assert worlds(frames) == [1336] as "taken into the Ruins of Kel Voreth"
    assert list.contains(ids(frames), finder_match_entered.message_id)
      as "told it is inside"
  })
  assert list.contains(game_wire_support.players_in(b), entered.first_character)
    || list.contains(game_wire_support.players_in(a), entered.second_character)
    as "the two see each other: one copy"

  game_client.send_encoded(
    game: entered.first,
    message_id: finder_leave_match.message_id,
    encoded: finder_leave_match.encode(finder_leave_match.FinderLeaveMatch),
  )
  let #(#(a, _), #(b, _)) =
    read_both(
      time,
      first: entered.first,
      first_have: first_have,
      second: entered.second,
      second_have: second_have,
    )
  assert list.contains(ids(a), finder_match_left.message_id)
  assert worlds(a) != [] && !list.contains(worlds(a), 1336)
    as "the one who left is out at once"
  assert list.contains(ids(b), finder_match_left.message_id)
  assert list.contains(ids(b), pending_removal_start.message_id)
    && worlds(b) == []
    as "the other gets the 30 seconds"
}

// Whole server: the role check crosses three connections and the groups service, and the party's two and a stranger are moved into one copy, which no rule test joins
pub fn a_party_queues_and_plays_one_dungeon_with_a_stranger_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let entered =
    game_wire_support.two_players_enter(started:, first_class: 4, level: 40)
  let #(third, third_character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 3,
      character_name: "Cy Qu",
      class_id: 4,
      level: 40,
    )
  game_wire_support.send_play(game: third, character_id: third_character)
  let #(_, third_have) = game_client.read_entry_kept(game: third, have: <<>>)

  group_bot.invite(game: entered.first, name: "ann qu", realm_name: "")
  let #(invite, second_have) =
    group_bot.await(
      game: entered.second,
      have: entered.second_have,
      message_id: group_invited.message_id,
      decode: group_invited.decode,
    )
  group_bot.accept(game: entered.second, invite_id: invite.invite_id)
  let #(a, b, c) =
    read_three(time, entered:, third:, haves: #(
      entered.first_have,
      second_have,
      third_have,
    ))

  game_client.send_encoded(
    game: entered.first,
    message_id: finder_queue_as_group.message_id,
    encoded: finder_queue_as_group.encode(
      finder_queue_as_group.FinderQueueAsGroup(
        match_type: match_type.Dungeon,
        matching_game_map_ids: [scenes.kel_voreth_map],
        matching_game_type_id: 0,
        queue_flags: 0,
        roles: 4,
        prime_level: 0,
      ),
    ),
  )
  let #(a, b, c) = read_three(time, entered:, third:, haves: #(a.1, b.1, c.1))
  assert list.contains(ids(a.0), finder_role_check.message_id)
    && list.contains(ids(b.0), finder_role_check.message_id)
    as "both members are asked for their roles"

  takes_damage(entered.first)
  takes_damage(entered.second)
  queues(third)
  let #(a, b, c) = read_three(time, entered:, third:, haves: #(a.1, b.1, c.1))
  list.each([a.0, b.0], fn(frames) {
    assert list.contains(ids(frames), finder_member_roles.message_id)
      && list.contains(ids(frames), finder_queue_joined.message_id)
      as "told the other's roles, and queued"
  })

  driven_time.advance(time:, ms: 45_000)
  let #(a, b, c) = read_three(time, entered:, third:, haves: #(a.1, b.1, c.1))
  list.each([a.0, b.0, c.0], fn(frames) {
    assert list.contains(ids(frames), finder_match_ready.message_id)
      as "the three are a match after the wait"
  })

  accepts(entered.first)
  accepts(entered.second)
  accepts(third)
  let #(a, b, c) = read_three(time, entered:, third:, haves: #(a.1, b.1, c.1))
  list.each([a.0, b.0, c.0], fn(frames) {
    assert worlds(frames) == [1336] as "taken into the Ruins of Kel Voreth"
    assert list.contains(ids(frames), finder_match_entered.message_id)
      as "told it is inside"
  })
  assert list.contains(ids(c.0), group_join.message_id)
    && !list.contains(ids(a.0), group_left.message_id)
    && !list.contains(ids(b.0), group_left.message_id)
    as "the stranger joins the party, which stays"
  let seen =
    list.flat_map([a.0, b.0, c.0], game_wire_support.players_in) |> list.unique
  assert list.contains(seen, third_character)
    && list.contains(seen, entered.first_character)
    && list.contains(seen, entered.second_character)
    as "the three see each other: one copy"

  let assert [own, ..] =
    bot_frames.decoded(c.0, group_join.message_id, group_join.decode)
  game_client.send_encoded(
    game: entered.first,
    message_id: finder_kick_vote_start.message_id,
    encoded: finder_kick_vote_start.encode(
      finder_kick_vote_start.FinderKickVoteStart(
        realm_id: own.realm_id,
        character_id: third_character,
      ),
    ),
  )
  let #(a, b, c) = read_three(time, entered:, third:, haves: #(a.1, b.1, c.1))
  assert list.contains(ids(b.0), finder_kick_vote_started.message_id)
    && !list.contains(ids(c.0), finder_kick_vote_started.message_id)
    as "the second is asked to vote, and the target is not"
  game_client.send_encoded(
    game: entered.second,
    message_id: finder_kick_vote.message_id,
    encoded: finder_kick_vote.encode(finder_kick_vote.FinderKickVote(
      realm_id: own.realm_id,
      character_id: third_character,
      vote: 1,
    )),
  )
  let #(a, b, c) = read_three(time, entered:, third:, haves: #(a.1, b.1, c.1))
  list.each([a.0, b.0], fn(frames) {
    assert list.contains(ids(frames), finder_kick_vote_passed.message_id)
      as "the vote passed"
  })
  assert list.contains(ids(c.0), finder_match_exited.message_id)
    && list.contains(ids(c.0), finder_match_left.message_id)
    && list.contains(ids(c.0), group_left.message_id)
    && worlds(c.0) != []
    && !list.contains(worlds(c.0), 1336)
    as "the stranger is out of the match, the party and the dungeon"

  queues(third)
  let #(_, _, c) = read_three(time, entered:, third:, haves: #(a.1, b.1, c.1))
  assert bot_frames.decoded(c.0, finder_result.message_id, finder_result.decode)
    |> list.map(fn(told) { told.result })
    == [match_queue_result.UnableToQueue]
    as "its next queue is refused"
  let assert [wait] =
    bot_frames.decoded(
      c.0,
      finder_penalties.message_id,
      finder_penalties.decode,
    )
  assert wait.dungeon_ms > 0
    && !list.contains(ids(c.0), finder_queue_joined.message_id)
}

fn takes_damage(game: Game) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: finder_role_answer.message_id,
    encoded: finder_role_answer.encode(finder_role_answer.FinderRoleAnswer(
      match_type: match_type.Dungeon,
      roles: 4,
      accepted: 1,
    )),
  )
}
