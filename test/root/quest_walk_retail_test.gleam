//// The quest walker on quests whose giver stands only because of the retail record: the server
//// over the world database's spawn rows and the rows the retail giver import writes over them, on
//// the client's tables and the real ground. The quests' world (1421) holds no row of the world
//// database, so a circle places a unit there only once the import's rows are there. Quest2 6149's
//// giver stands at its circle; 6432's giver, Creature2 28875 (questIdGiven), stands by a row the
//// import writes.

import bots/quest_walk
import data/world/terrain_support
import envoy
import gleam/int
import gleam/list
import support/client_tables
import support/quest_walk_support
import support/retail_giver_support
import support/world_content_support
import tools/owned_test
import tools/retail_giver_import/sql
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
    quest_walk_support.start_whole_with(folder:, add: fn(db) {
      retail_giver_support.write_the_real_record_on(db)
      let assert Ok(written) = sql.active_rows(db)
        as "the import's rows are read"
      assert list.any(written.rows, fn(row) { row.creature_id == 28_875 })
        as "the giver of quest 6432 is one of the rows the import wrote"
    })
  let seat = quest_walk_support.seat(world:)
  // Quest2 6149 "Meet the Team" and 6432, in Farside
  let assert Ok(expectations) =
    quest_walk.chosen(
      request: quest_walk.Request(quests: quest_walk.Only(ids: [6149, 6432])),
      from: quest_walk_support.expectations(world:),
    )
    as "the quests have their expectations"
  let lines =
    list.map(expectations, fn(expectation) {
      quest_walk.line_of(seat:, expectation:, prepare: quest_walk.by_chat)
    })
  quest_walk_support.stop(world:)
  assert list.map(lines, fn(line) { #(line.quest_id, line.word, line.detail) })
    |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
    == [#(6149, "completed", "-"), #(6432, "completed", "-")]
}
