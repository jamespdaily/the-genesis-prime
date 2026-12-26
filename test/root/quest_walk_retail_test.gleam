//// The quest walker on a quest whose giver stands only because of the retail record: the server
//// over the world database's spawn rows and the rows the retail giver import writes over them, on
//// the client's tables and the real ground. The quest's world (1421) holds no row of the world
//// database, so its giver's circle places a unit only once the import's rows are there.

import bots/quest_walk
import data/world/terrain_support
import envoy
import support/client_tables
import support/quest_walk_support
import support/retail_giver_support
import support/world_content_support
import tools/owned_test
import unitest

// Whole server: the walk of a real quest of Farside, which the world database leaves empty
pub fn the_walker_completes_a_quest_given_by_a_retail_stand_test() -> Nil {
  use <- owned_test.run(585_000)
  use <- unitest.tag("quest_walk")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(terrain_support.real_folder_present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(retail_giver_support.jabbithole_present())
  let assert Ok(folder) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw GENESIS_WORLD_DATA"
  let world =
    quest_walk_support.start_whole_with(
      folder:,
      add: retail_giver_support.write_the_real_record_on,
    )
  let seat = quest_walk_support.seat(world:)
  // Quest2 6149 "Meet the Team", in Farside
  let assert Ok([expectation]) =
    quest_walk.chosen(
      request: quest_walk.Request(quests: quest_walk.Only(ids: [6149])),
      from: quest_walk_support.expectations(world:),
    )
    as "the quest has its expectation"
  let line =
    quest_walk.line_of(seat:, expectation:, prepare: quest_walk.by_chat)
  quest_walk_support.stop(world:)
  assert #(line.word, line.detail) == #("completed", "-")
}
