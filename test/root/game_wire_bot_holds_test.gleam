//// Two quests of Auroria played by the quest walker on a whole server, each of which stops a
//// bot that moves while it is held or leaves what its kill dropped. The server runs on the
//// client's tables and the stands of `test/fixture/world_data_bot_holds` (see its NOTICE).
//// - Quest2 6207: its cast goal's spell, Spell4 32620, knocks the caster down for 2000 ms
////   (Spell4Effects 65587), and the quest is handed in to Creature2 27482.
//// - Quest2 6571: its goal counts item 16136, which the kill of Creature2 50994 drops.

import bots/quest_walk
import gleam/list
import pog
import support/client_tables
import support/quest_walk_support.{type World}
import tools/owned_test
import unitest

const stands = "test/fixture/world_data_bot_holds"

// Whole server: the knockdown, the moves it drops and the turn-in meet only on a started server
pub fn a_quest_is_handed_in_after_its_cast_knocks_the_player_down_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let world = quest_walk_support.start(folder: stands)
  assert walked(world:, quest_id: 6207) == #("completed", "-")
}

// Whole server: the drop, its loot and the item's count meet only on a started server
pub fn a_goal_for_a_dropped_item_is_achieved_after_the_kill_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let world = quest_walk_support.start_adding(folder: stands, add: stand_giver)
  assert walked(world:, quest_id: 6571) == #("completed", "-")
}

/// Stands the giver and receiver of quest 6571 (Creature2 29830), which the world data does
/// not hold, where the retail record's stand has it, as the play server's import does.
fn stand_giver(db: pog.Connection) -> Nil {
  let sql =
    "insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) values ('server_choice', 0, 29830, 22, 43, -1845.41, -924.466, -1129.431, -1.403, 0, 0, 25804, 0, 170, 170, 0, 0)"
  let assert Ok(_) = pog.query(sql) |> pog.execute(db) as sql
  Nil
}

/// What the walker made of the quest, its word and detail, on the world, which it stops.
fn walked(world world: World, quest_id quest_id: Int) -> #(String, String) {
  let assert Ok([expectation]) =
    quest_walk.chosen(
      request: quest_walk.Request(quests: quest_walk.Only(ids: [quest_id])),
      from: quest_walk_support.expectations(world:),
    )
    as "the quest has its expectation"
  let line =
    quest_walk.line_of(
      seat: quest_walk_support.seat(world:),
      expectation:,
      prepare: quest_walk.by_chat,
    )
  quest_walk_support.stop(world:)
  #(line.word, line.detail)
}
