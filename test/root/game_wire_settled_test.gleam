//// The settled read of `game_wire_support`, on the whole server with two players on a driven
//// clock: a read to a pong holds only what the connection wrote itself, and the settled read
//// waits until every process that reads the clock has taken all it was sent, so it holds news
//// that takes another hop through them. Each scene is the same walk: the first player walks out
//// of the second's sight (the client removes a unit it no longer sees with one 0x355,
//// `opcode.0x355`) and the second player's connection is read.

import bots/game_client
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/erlang/process
import gleam/list
import gleam/option.{None}
import gleam/string
import root/ask_support
import root/server_tree
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  TwoEntered, await_settled, read_settled, started_with_a_slow_map,
  started_with_late_maps, two_players_enter, walk_to, world_with_a_dagun_on,
}
import support/late_sends_support
import support/login_support
import tools/owned_test

/// The real time the sends of the map are held in these scenes.
const held_ms = 400

/// The walker is the first unit of the map: the first player.
const walker = 1

/// The scene: two players in one map on `started` enter with the `gate` open, which is then
/// shut; the first walks 1040 along z, past the
/// 1024 of the second's sight, and its connection has taken the move and told the map
/// (its own pong). The second's connection and its bytes read so far.
fn walker_leaves(
  started started: login_support.Started,
  gate gate: late_sends_support.Gate,
) -> #(game_client.Game, game_client.Game, BitArray) {
  let TwoEntered(first:, second:, first_have:, second_have:, ..) =
    two_players_enter(started:, first_class: 4, level: 1)
  late_sends_support.shut(gate:)
  walk_to(game: first, z: 1040.0, clock: 1)
  let #(_, _) =
    game_client.read_until_pong(game: first, have: first_have, number: 1)
  #(first, second, second_have)
}

fn walker_removed(frames frames: List(Frame)) -> Bool {
  list.contains(game_client.removals_in(frames:), walker)
}

// Whole server: a settled read waits for a map's send held inside the started tree, which a read to a pong misses
pub fn a_settled_read_holds_news_a_map_sends_slowly_that_a_read_to_a_pong_misses_test() -> Nil {
  use <- owned_test.run(10_000)
  // The map holds its send until the test opens the gate, so the pong read's absence is not
  // a race against a sleep.
  let gate = late_sends_support.new_gate()
  let time = driven_time.new()
  let started =
    started_with_a_slow_map(time:, hold: fn() {
      late_sends_support.wait_at(gate:)
    })
  let #(first, second, have) = walker_leaves(started:, gate:)
  let #(pong, have) =
    game_client.read_until_pong(game: second, have:, number: 1)
  assert !walker_removed(frames: pong)
    as "a read to a pong holds no 0x355 of the walker: the map is still held inside its send, so the absence is vacuous"
  late_sends_support.open(gate:)
  let #(settled, _) = read_settled(time:, game: second, have:)
  assert walker_removed(frames: settled)
    as "a settled read holds the 0x355 once the map is let go: the map is a participant, so the read waited for it to finish its send"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
  // The map's send sleeps in real time: the settled read waits for it, whichever way.
  list.each(
    [
      #(
        "a settled read",
        fn(time, game, have) { read_settled(time:, game:, have:) },
        "holds the 0x355: the map is a participant, so the read waited for it to finish its send",
      ),
      #(
        "a settled wait for the 0x355",
        fn(time, game, have) {
          await_settled(
            time:,
            game:,
            have:,
            what: "the walker's 0x355",
            found: walker_removed,
          )
        },
        "returns the 0x355 it names",
      ),
    ],
    fn(row) {
      let #(reader, read, reason) = row
      let time = driven_time.new()
      let started =
        started_with_a_slow_map(time:, hold: fn() { process.sleep(held_ms) })
      let #(first, second, have) =
        walker_leaves(started:, gate: late_sends_support.new_gate())
      let #(frames, _) = read(time, second, have)
      assert walker_removed(frames:) as { reader <> " " <> reason }
      game_client.close(game: first)
      game_client.close(game: second)
      login_support.stop(started)
    },
  )
}

// Whole server: a forwarder that holds the map's sends is no participant of the started tree's clock, so a settled read misses what it holds back
pub fn a_settled_read_misses_news_a_process_outside_the_clock_holds_back_test() -> Nil {
  use <- owned_test.run(10_000)
  // The forwarder holds the map's sends until the test opens the gate.
  let gate = late_sends_support.new_gate()
  let time = driven_time.new()
  let started =
    started_with_late_maps(
      tables: character_tables.shared(),
      time:,
      maps_reach: late_sends_support.delaying_until(
        owner: process.self(),
        gate:,
      ),
    )
  let #(first, second, have) = walker_leaves(started:, gate:)
  let #(settled, have) = read_settled(time:, game: second, have:)
  assert !walker_removed(frames: settled)
    as "the settled read holds no 0x355: the forwarder that holds the map's sends is no participant, so the barrier cannot wait for it"
  late_sends_support.open(gate:)
  let #(waited, _) =
    game_client.read_until(game: second, have:, found: walker_removed)
  assert walker_removed(frames: waited)
    as "a wait for the named frame gets it once the forwarder lets it go"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}

// Whole server: a settled wait on the started tree for a frame that never comes fails naming the frame and why the participants are quiet
pub fn a_settled_wait_for_a_frame_that_never_comes_fails_naming_the_frame_test() -> Nil {
  use <- owned_test.run(10_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let before = driven_time.now(time:)
  // The wait runs in a process that made the connections: only that process reads them.
  let ended =
    ask_support.ended_running(fn() {
      let TwoEntered(second:, second_have:, ..) =
        two_players_enter(started:, first_class: 4, level: 1)
      let _read =
        await_settled(
          time:,
          game: second,
          have: second_have,
          what: "the walker's 0x355",
          found: walker_removed,
        )
      Nil
    })
  let message = ask_support.panic_message(ask_support.raised(ended))
  assert string.contains(message, "the walker's 0x355")
    as "the panic names the frame"
  assert string.contains(message, "quiet")
    as "the panic says why the wait cannot end: the participants are quiet"
  assert driven_time.now(time:) == before
    as "a wait never moves the clock, so it has no deadline of its own"
  login_support.stop(started)
}

// Whole server: every process the started server tree holds is a participant of the clock or named as outside it, which only the started tree shows
pub fn every_process_the_server_tree_starts_is_a_participant_or_named_as_outside_the_clock_test() -> Nil {
  use <- owned_test.run(10_000)
  let time = driven_time.new()
  let started =
    world_with_a_dagun_on(tables: character_tables.shared(), blow: None, time:)
  let _entered = two_players_enter(started:, first_class: 4, level: 1)
  driven_time.wait_until_quiet(time)
  let members = server_tree.members(root: started.tree)
  let assert Ok(creatures) =
    process.named(started.settings.world.creature_supervisor)
    as "the creature supervisor runs under its name"
  assert list.any(members, fn(member) { member.supervisor == creatures })
    as "the Dagun's creature runs in the tree the walk reads: a player saw its spawn"
  let participants = driven_time.participants(time:)
  let outside = server_tree.outside_the_clock(started:)
  let strays =
    list.filter(members, fn(member) {
      !list.contains(participants, member.pid)
      && !list.any(outside, fn(named) { named.matches(member) })
    })
  assert list.map(strays, fn(stray) { server_tree.describe(member: stray) })
    == []
    as "every process under the server's supervisor is a participant of the clock or named as outside it, with its reason"
  assert list.all(participants, fn(pid) {
    list.any(members, fn(member) { member.pid == pid })
  })
    as "every participant is found by the walk, so the walk misses no process the barrier waits for"
  assert list.all(outside, fn(named) {
    list.any(members, fn(member) { named.matches(member) })
  })
    as "every named process is found in the tree, so no row of the list is stale"
  login_support.stop(started)
}
