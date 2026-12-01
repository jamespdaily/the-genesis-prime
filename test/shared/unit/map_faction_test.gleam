//// The map's check of a player's faction (`genesis_prime/map/map`
//// `hostile_to_player_faction`) answers as `player_faction.faction_of` did for every Faction2
//// row of the client's tables: Dominion is 166 and Exile 167 (`faction_level.dominion_faction`,
//// `faction_level.exile_faction`, `world_data.creature_disposition`), and a faction of neither
//// is no player faction, so no creature is hostile to it.

import genesis_prime/data/table/faction2
import genesis_prime/map/map
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/player_faction
import gleam/int
import gleam/list
import gleam/string
import support/client_tables
import tools/owned_test
import unitest

pub fn the_map_checks_a_faction_as_shown_did_for_every_faction_id_of_the_tables_test() -> Nil {
  // deadline: 4 s measured: the client's tables are read once for the run
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let row_ids =
    faction2.all(client_tables.shared())
    |> list.map(fn(row) { row.id })
  let past_every_row = list.fold(row_ids, 0, int.max) + 1
  let ids =
    list.flatten([
      row_ids,
      [
        faction_level.exile_faction,
        faction_level.dominion_faction,
        past_every_row,
      ],
    ])
  let hostilities = [
    Hostile(exile: False, dominion: False),
    Hostile(exile: True, dominion: False),
    Hostile(exile: False, dominion: True),
    Hostile(exile: True, dominion: True),
  ]
  list.each(ids, fn(faction_id) {
    list.each(hostilities, fn(hostile_to) {
      let expected = case player_faction.faction_of(faction_id:) {
        Ok(player_faction.Exile) -> hostile_to.exile
        Ok(player_faction.Dominion) -> hostile_to.dominion
        Error(Nil) -> False
      }
      assert map.hostile_to_player_faction(hostile_to:, faction_id:) == expected
        as {
          "faction "
          <> int.to_string(faction_id)
          <> " with "
          <> string.inspect(hostile_to)
        }
    })
  })
  assert list.contains(row_ids, faction_level.exile_faction)
    && list.contains(row_ids, faction_level.dominion_faction)
    as "the two player factions are rows of the table"
}
