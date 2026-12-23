//// The quest walker on quests a bare bot lost or stopped at, walked over the client's tables,
//// the real ground and the world database's own spawn rows around those quests (the folder's
//// NOTICE).

import bots/quest_walk
import bots/quest_walk/expect
import data/world/terrain_support
import gleam/list
import gleam/string
import support/client_tables
import support/quest_walk_support
import tools/owned_test
import unitest

const folder = "test/fixture/world_data_walker_fights"

/// The quests a creature killed the bare bot in, and complete in its level's gear.
const completes = [5363, 9162]

/// The quests whose first press on a new target failed the bot's own check: the target walked
/// home (3302), was on its patrol (7156), or the go struck its full count of others (8156).
const pressed = [3302, 7156, 8156]

// Whole server: each line is the walk of a real quest against the server's creatures, their routes and the real ground
pub fn the_walker_gets_past_the_creatures_that_stopped_it_test() -> Nil {
  use <- owned_test.run(585_000)
  use <- unitest.tag("quest_walk")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(terrain_support.real_folder_present())
  let world = quest_walk_support.start_whole(folder:)
  let seat = quest_walk_support.seat(world:)
  let lines =
    quest_walk_support.expectations(world:)
    |> list.filter(fn(expectation) {
      let quest_id = case expectation {
        expect.Walkable(plan:) -> plan.quest_id
        expect.Unwalkable(quest_id:, ..) -> quest_id
      }
      list.contains(completes, quest_id) || list.contains(pressed, quest_id)
    })
    |> list.map(quest_walk.line_of(
      seat:,
      expectation: _,
      prepare: quest_walk.by_chat,
    ))
  quest_walk_support.stop(world:)
  assert list.length(lines) == list.length(completes) + list.length(pressed)
    as "each quest has its line"
  list.each(lines, fn(line) {
    case list.contains(completes, line.quest_id) {
      True -> {
        assert #(line.quest_id, line.word, line.detail)
          == #(line.quest_id, "completed", "-")
      }
      False -> {
        assert !string.contains(line.detail, "the bot's own check failed")
          as { "the walk of a pressed quest: " <> line.detail }
      }
    }
  })
}
