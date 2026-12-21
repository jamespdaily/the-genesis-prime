//// The quest walker on a quest whose accept the server refuses: its line is `refused` and
//// names the client's checks the plan answers, so a refusal is told from a walk that stopped.

import bots/quest_walk
import bots/quest_walk/expect
import gleam/list
import gleam/string
import support/client_tables
import support/quest_walk_support
import tools/owned_test
import unitest

// Whole server: the refusal is the real accept path's silence (no quest state frame reaches the walker), which only a connection on a started server shows
/// Quest 3797 asks quest 3486 completed. Walked with nothing done beforehand, the server
/// refuses its accept, and the line is `refused` with the client's check 8 (the completed
/// quest) among the checks it names. The same quest prepared as its plan says is walked by the
/// part test and completes.
pub fn walk_accept_refusal_reported_with_client_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let world =
    quest_walk_support.start(folder: quest_walk_support.fixture_folder)
  let assert Ok(plan) =
    list.find_map(quest_walk_support.expectations(world:), fn(expectation) {
      case expectation {
        expect.Walkable(plan:) if plan.quest_id == 3797 -> Ok(plan)
        _ -> Error(Nil)
      }
    })
    as "quest 3797 is walkable on the fixture world"
  let line =
    quest_walk.walk(
      seat: quest_walk_support.seat(world:),
      plan:,
      prepare: fn(_, _) { Nil },
    )
  quest_walk_support.stop(world:)
  assert line.word == "refused"
  assert string.contains(line.detail, "check 8: ")
  assert plan.completed == [3486]
}
