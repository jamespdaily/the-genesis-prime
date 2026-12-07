//// What the tutorial bot does when a read of the server runs out: the run crashes in its wait
//// and returns neither a stop nor a played route. The peer writes nothing and the game's reads
//// give up after 20 ms (`socket_read.Within`), the one bound these tests plant, so this file is
//// the real-time rule's exception (`real_time_rule.genuine_real_time`).
////
//// - A wait the server never answers is the run's failure (`open_wait`), never a stop: a stop
////   names a frame or a row of the script's limit.

import bots/game_client.{type Game}
import bots/quest_plan
import bots/socket_read
import bots/tutorial_bot
import gleam/erlang/process
import gleam/option.{Some}
import gleam/set
import gleam/string
import root/ask_support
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
      assert string.contains(
        ask_support.panic_message(ask_support.raised(process.Abnormal(reason))),
        "the server wrote nothing while a client waited for a message",
      )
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
      stopped: Some(tutorial_bot.MissingSpawn(creature_id: 73_419)),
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
      let message =
        ask_support.panic_message(ask_support.raised(process.Abnormal(reason)))
      assert string.contains(message, "the server wrote nothing")
        as { "the crash is the wait's own: " <> message }
      Nil
    }
    process.Normal | process.Killed ->
      panic as "a search for a spawned creature that found nothing returned"
  }
}
