//// The route bot's fights on a whole server: the client's tables, the real ground and two
//// spawn rows of the world database (the folder's NOTICE).

import bots/tutorial_bot
import data/world/terrain_support
import gleam/dict
import gleam/list
import gleam/option.{None}
import gleam/set
import gleam/string
import support/client_tables
import support/quest_walk_support
import support/route_bot_support
import tools/owned_test
import unitest

const folder = "test/fixture/world_data_bot_fights"

// Whole server: the heal, the class resource and the creature's swing meet only there
pub fn the_route_bot_wins_each_fight_at_its_quests_level_test() -> Nil {
  use <- owned_test.run(585_000)
  use <- unitest.tag("quest_walk")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(terrain_support.real_folder_present())
  let world = quest_walk_support.start_whole(folder:)
  // Each row: what it is, and the fight. 12526 is quest 3487's third kill (quest of level 5);
  // 24145 is the weakest of quest 3509's kills.
  let rows = [
    #(
      "an Exile Medic of level 6 and a Ruinator of level 6",
      route_bot_support.Fight(
        number: 1,
        name: "Fight Exile",
        creation_id: 477,
        level: 6,
        world_id: 426,
        world_zone_id: 602,
        position: #(4399.587, -699.1951, -5131.237),
        creature: 12_526,
      ),
    ),
    #(
      "a Dominion Medic of level 10 and an Aurin caster of level 11",
      route_bot_support.Fight(
        number: 2,
        name: "Fight Dominion",
        creation_id: 489,
        level: 10,
        world_id: 22,
        world_zone_id: 588,
        position: #(-4565.11, -937.5377, -1049.614),
        creature: 24_145,
      ),
    ),
  ]
  let fought =
    list.map(rows, fn(row) {
      #(row, route_bot_support.fight(world:, fight: row.1))
    })
  quest_walk_support.stop(world:)
  list.each(fought, fn(entry) {
    let #(#(name, fight), fought) = entry
    let assert Ok(played) = fought.played
      as { name <> ": " <> string.inspect(fought.played) }
    assert played.stopped == None as { name <> ": no stop" }
    let units =
      tutorial_bot.hear(
        units: tutorial_bot.Units(
          creatures: dict.new(),
          others: dict.new(),
          spent: set.new(),
          dead: set.new(),
          deaths: dict.new(),
          fighting: set.new(),
          factions: dict.new(),
        ),
        frames: fought.frames,
      )
    assert !dict.has_key(units.deaths, fought.own)
      as { name <> ": the bot lives" }
    assert tutorial_bot.kills_since(
        units:,
        creatures: [fight.creature],
        before: dict.new(),
      )
      >= 1
      as { name <> ": the creature is dead" }
  })
}
