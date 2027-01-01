//// What the tutorial bot does when a read of the server runs out: the run crashes in its wait
//// and returns neither a stop nor a played route. The peer writes nothing and the game's reads
//// give up after 20 ms (`socket_read.Within`), the one bound these tests plant, so this file is
//// the real-time rule's exception (`real_time_rule.genuine_real_time`).
////
//// - A wait the server never answers is the run's failure (`open_wait`), never a stop: a stop
////   names a frame or a row of the script's limit.
//// - The failure is a `socket_failure.Silent` that names what the client waited for and the
////   bound, which a tool reads by its shape.

import bots/game_client.{type Game}
import bots/login_client
import bots/quest_plan
import bots/route_bot/stops
import bots/socket_failure.{Silent}
import bots/socket_read
import bots/tutorial_bot
import gleam/erlang/process
import gleam/option.{Some}
import gleam/set
import mug
import root/ask_support
import support/frame_peer
import support/quest_plan_support
import support/tutorial_bot_support
import tools/owned_test

/// A connection to a peer that writes nothing, whose reads give up after 20 ms.
fn silent_game() -> Game {
  tutorial_bot_support.peer_game(limit: socket_read.Within(wait_ms: 20))
}

pub fn a_wait_that_runs_out_is_an_execution_failure_and_never_a_stop_test() -> Nil {
  use <- owned_test.run(20_000)
  // The run crashes in `entered`'s `settle`, the first read after the answer to the entry's
  // 0x636 and before any visit of the script.
  let entry =
    tutorial_bot_support.entry_with(
      quest_id: 10_513,
      bag: tutorial_bot_support.medic_bag,
    )
  let ended =
    ask_support.ended_running(fn() {
      let _played =
        tutorial_bot.play(
          game: silent_game(),
          have: <<>>,
          entry:,
          env: tutorial_bot_support.env_with(
            spawns: option.None,
            sources: quest_plan_support.sources(),
            advance: fn(_) { Nil },
            reading: fn(game, have) {
              game_client.read_until(game:, have:, found: fn(_) { False })
            },
          ),
          route_start: tutorial_bot_support.route_start,
          start_zone: tutorial_bot_support.start_zone(),
          until: tutorial_bot_support.never,
        )
      Nil
    })
  case ended {
    process.Abnormal(reason) -> {
      assert socket_failure.decode(ask_support.raised(process.Abnormal(reason)))
        == Ok(Silent(waiting_for: "a message from the game server", wait_ms: 20))
        as "the run crashed in its wait, and returned neither a stop nor a played route"
      Nil
    }
    process.Normal | process.Killed ->
      panic as "a wait that ran out returned instead of failing"
  }
}

pub fn a_search_for_a_spawned_creature_that_runs_out_crashes_and_never_stops_test() -> Nil {
  use <- owned_test.run(20_000)
  let entry =
    tutorial_bot_support.entry_with(
      quest_id: 10_513,
      bag: tutorial_bot_support.medic_bag,
    )
  let search = fn(spawns) {
    tutorial_bot.play_search(
      game: silent_game(),
      have: <<>>,
      entry:,
      env: tutorial_bot_support.env(spawns:),
      start_zone: tutorial_bot_support.start_zone(),
      creatures: [73_419],
    )
  }
  assert search(Some(set.from_list([73_735])))
    == Ok(tutorial_bot.Played(
      frames: entry,
      stopped: Some(stops.MissingSpawn(creature_id: 73_419)),
      aside: [],
      refusals: Ok(quest_plan.no_refusals),
    ))
    as "positive control: a creature with no loaded spawn row is a stop at the search"
  let ended =
    ask_support.ended_running(fn() {
      let _played = search(Some(set.from_list([73_419])))
      Nil
    })
  case ended {
    process.Abnormal(reason) -> {
      assert socket_failure.decode(ask_support.raised(process.Abnormal(reason)))
        == Ok(Silent(waiting_for: "a message from the game server", wait_ms: 20))
        as "the crash is the wait's own"
      Nil
    }
    process.Normal | process.Killed ->
      panic as "a search for a spawned creature that found nothing returned"
  }
}

/// What `work` raised, read as a failure of the socket: the failure, or nothing when it
/// returned or raised anything else.
fn silence_of(work: fn() -> a) -> Result(socket_failure.Failure, Nil) {
  case socket_failure.rescued(work) {
    Error(Ok(failure)) -> Ok(failure)
    Ok(_) | Error(Error(_)) -> Error(Nil)
  }
}

pub fn a_wait_bounded_by_within_that_runs_out_raises_silent_with_what_it_waited_for_and_the_bound_test() -> Nil {
  use <- owned_test.run(20_000)
  let within = socket_read.Within(wait_ms: 20)
  let game = silent_game()
  assert silence_of(fn() {
      game_client.read_until(game:, have: <<>>, found: fn(_) { False })
    })
    == Ok(Silent(waiting_for: "a message from the game server", wait_ms: 20))
    as "read_until"
  assert silence_of(fn() { game_client.read(game:, count: 2) })
    == Ok(Silent(
      waiting_for: "the game server to write 2 message(s)",
      wait_ms: 20,
    ))
    as "read, the waiting for the messages"
  assert silence_of(fn() { game_client.read_pong(game:) })
    == Ok(Silent(waiting_for: "the game server's pong", wait_ms: 20))
    as "read_pong"
  let #(listener, port) = frame_peer.listen()
  let client = login_client.connect(port)
  let _peer = frame_peer.accept(listener)
  assert silence_of(fn() {
      login_client.read_frames(client:, have: <<>>, count: 1, limit: within)
    })
    == Ok(Silent(
      waiting_for: "the auth server to write 1 frame(s)",
      wait_ms: 20,
    ))
    as "login_client.read_frames"
  assert mug.shutdown(client) == Ok(Nil) as "the client closes its end"
  Nil
}
