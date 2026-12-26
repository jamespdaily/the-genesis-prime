//// The group finder on the whole server: two players in no party queue for the Ruins of Kel
//// Voreth over real sockets, accept the match, are put in one party and one copy, and one
//// leaves it. Expected values come from these places.
//// - `opcode.0x5ef`, `0x5df`, `0x5ca`, `0x5c8`, `0x5c6`, `0x5bf`, `0x5da`, `0x5dc`.
//// - `opcode.0xad`: the map change. `World 1336` is the Ruins of Kel Voreth.
//// - `opcode.0x262`: the unit of another player, created for a client that sees it.
//// - `opcode.0x689`: the removal window of a player in a copy that is not its group's.
//// - The wait of 45,000 ms for a full team is a guess (`finder_rule.Settings`).
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client.{type Game}
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/finder_leave_match
import genesis_prime/data/message/finder_match_entered
import genesis_prime/data/message/finder_match_left
import genesis_prime/data/message/finder_match_ready
import genesis_prime/data/message/finder_queue
import genesis_prime/data/message/finder_queue_joined
import genesis_prime/data/message/finder_ready_answer
import genesis_prime/data/message/group_join
import genesis_prime/data/message/pending_removal_start
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/driven_time
import support/game_wire_support.{read_settled}
import support/login_support
import tools/owned_test

fn queues(game: Game) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: finder_queue.message_id,
    encoded: finder_queue.encode(finder_queue.FinderQueue(
      match_type: 1,
      matching_game_map_ids: [11],
      matching_game_type_id: 0,
      queue_flags: 0,
      roles: 4,
      prime_level: 0,
    )),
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

/// The character ids of the players the frames create.
fn players_in(frames: List(Frame)) -> List(Int) {
  // Creatures are created by the same message, so each frame is read alone.
  list.filter_map(frames, fn(frame) {
    game_client.player_created_in(frames: [frame])
  })
  |> list.map(fn(player) { player.character_id })
}

/// What both clients are written until the server is quiet, twice, with the clock moved on
/// between: a map change's leave and join.
fn read_both(
  time: driven_time.Time,
  first: #(Game, BitArray),
  second: #(Game, BitArray),
) -> #(#(List(Frame), BitArray), #(List(Frame), BitArray)) {
  let #(a, first_have) = read_settled(time:, game: first.0, have: first.1)
  let #(b, second_have) = read_settled(time:, game: second.0, have: second.1)
  driven_time.advance(time:, ms: 1)
  let #(c, first_have) = read_settled(time:, game: first.0, have: first_have)
  let #(d, second_have) = read_settled(time:, game: second.0, have: second_have)
  #(#(list.append(a, c), first_have), #(list.append(b, d), second_have))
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
  let first = #(entered.first, entered.first_have)
  let second = #(entered.second, entered.second_have)

  queues(entered.first)
  queues(entered.second)
  let #(#(a, first_have), #(b, second_have)) = read_both(time, first, second)
  assert list.contains(ids(a), finder_queue_joined.message_id)
    && list.contains(ids(b), finder_queue_joined.message_id)
    as "both are queued"

  driven_time.advance(time:, ms: 45_000)
  let first = #(entered.first, first_have)
  let second = #(entered.second, second_have)
  let #(#(a, first_have), #(b, second_have)) = read_both(time, first, second)
  assert list.contains(ids(a), finder_match_ready.message_id)
    && list.contains(ids(b), finder_match_ready.message_id)
    as "the two are a match after the wait"

  accepts(entered.first)
  accepts(entered.second)
  let first = #(entered.first, first_have)
  let second = #(entered.second, second_have)
  let #(#(a, first_have), #(b, second_have)) = read_both(time, first, second)
  list.each([a, b], fn(frames) {
    assert list.contains(ids(frames), group_join.message_id) as "one party"
    assert worlds(frames) == [1336] as "taken into the Ruins of Kel Voreth"
    assert list.contains(ids(frames), finder_match_entered.message_id)
      as "told it is inside"
  })
  assert list.contains(players_in(b), entered.first_character)
    || list.contains(players_in(a), entered.second_character)
    as "the two see each other: one copy"

  game_client.send_encoded(
    game: entered.first,
    message_id: finder_leave_match.message_id,
    encoded: finder_leave_match.encode(finder_leave_match.FinderLeaveMatch),
  )
  let first = #(entered.first, first_have)
  let second = #(entered.second, second_have)
  let #(#(a, _), #(b, _)) = read_both(time, first, second)
  assert list.contains(ids(a), finder_match_left.message_id)
  assert worlds(a) != [] && !list.contains(worlds(a), 1336)
    as "the one who left is out at once"
  assert list.contains(ids(b), finder_match_left.message_id)
  assert list.contains(ids(b), pending_removal_start.message_id)
    && worlds(b) == []
    as "the other gets the 30 seconds"
}
