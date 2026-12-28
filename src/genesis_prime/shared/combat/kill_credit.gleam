//// The credit for a kill, which the map sends to the connection of each player the kill is
//// owed to (genesis_prime/shared/combat/kill_share picks them;
//// genesis_prime/character/experience turns a full credit into experience and
//// genesis_prime/shared/creature/kill_money into money).

import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_difficulty
import genesis_prime/data/table/id.{type Creature2Id, type Faction2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import gleam/result

/// What a player is owed of a kill.
pub type Share {
  /// Quests, collect items, loot, experience, achievements, path and challenge. `sharers` is how
  /// many players of the player's party are paid in full for the kill, itself included: the
  /// kill's money is split between them.
  Full(sharers: Int)
  /// Quest objectives, quest collect items and path missions only: a player in a dungeon copy
  /// who did not hit the creature and is dead or far from the kill (a guess of this server for the path missions; Jim for
  /// the quest credit). It earns no achievement and counts for no challenge (a guess).
  QuestOnly
}

/// The credit for a kill the map tells the connection of a player it is owed to: the
/// creature's unit, its Creature2 row, its Faction2 (the one its 0x262 sends), its level, the
/// level its 0x262 sends as stat 10, the place its corpse lies at, how many milliseconds the
/// corpse lasts, which the player's drops last too (a server guess), what the player is owed
/// and the bit a checklist objective sets for this creature (its spawn's checklist index),
/// which a player that does not see the creature cannot read for itself.
pub type Credit {
  Credit(
    unit_id: Int,
    creature_id: Creature2Id,
    faction_id: Faction2Id,
    level: Int,
    place: Place,
    corpse_for_ms: Int,
    share: Share,
    checklist_index: Int,
  )
}

/// The weight of the killed creature's rank and group size, the `clusterContributionValueDifficulty`
/// of its Creature2Difficulty row, and 0.0 for a creature with no row (difficulty 0).
pub fn weight(
  credit credit: Credit,
  tables tables: table_store.Tables,
) -> Float {
  let assert Ok(creature) = creature2.get(tables:, id: credit.creature_id)
    as "a creature is spawned from a Creature2 row"
  creature2_difficulty.get(
    tables:,
    id: creature2.creature2_difficulty_id(creature),
  )
  |> result.map(fn(row) { row.cluster_contribution_value_difficulty })
  |> result.unwrap(or: 0.0)
}
