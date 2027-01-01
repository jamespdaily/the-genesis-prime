//// Which Creature2 rows are harvest nodes the server serves, and what a node is in a fight.
//// A node is a unit of type 5 (`opcode.0x262.harvest`). Its `tradeskillHarvestingInfoId`
//// (`Creature2.tradeskillHarvestingInfoId`) names the TradeskillHarvestingInfo row with the
//// node's tier and the prerequisite a player must pass to harvest it (`0x140466b90`,
//// `TradeskillHarvestingInfo`). A node that row gives no tier and no prerequisite is a plant:
//// no tradeskill gathers it and the client bars no cast at it (`0x140466b90`), so the server
//// strikes it as a destructible, and it stays away as long as a node does. A broken plant lies
//// dead for that time, a guess: no source says whether retail took it from view at once. A
//// plant the client tags for its first hitter is theirs and their party's (`first_hit`).

import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id.{type Creature2Id, TradeskillTierId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_harvesting_info
import genesis_prime/data/table/tradeskill_tier.{type TradeskillTier}
import genesis_prime/shared/combat/hit
import genesis_prime/shared/creature/creature_combat.{type Combat, Combat}
import genesis_prime/shared/creature/creature_kind.{type Kind, Kind}
import genesis_prime/shared/creature/creature_unit_type.{
  type CreatureUnitType, Destructible, Harvest, NonPlayer, Plant, Turret,
}
import gleam/result

/// The tradeskills whose nodes the server serves.
pub type Gathering {
  Mining
  Survivalist
  RelicHunter
}

/// Why a harvest node does not start.
pub type Unserved {
  /// No health is recorded for the spawn, or it is 0: the client creates the node dead and
  /// offers no gather (`opcode.0x262.harvest`).
  NoHealth
  /// The creature names no TradeskillHarvestingInfo row.
  NoHarvestingInfo
  /// The row's tradeskill tier is in no TradeskillTier row.
  NoTradeskillTier
  /// A Farmer node.
  Farming
  /// A Fishing node.
  Fishing
  /// A tier of a tradeskill that has no gathering.
  OtherTradeskill
}

/// What the player who broke a node is told: the node's Creature2 row, its level and its
/// maximum health, which its yield follows.
pub type Gathered {
  Gathered(creature_id: Creature2Id, level: Int, max_health: Int)
}

/// A served node: its tradeskill, its TradeskillTier row and the Prerequisite a player passes
/// to harvest it (0 for none).
pub type Node {
  Node(gathering: Gathering, tier: TradeskillTier, prerequisite_id: Int)
}

const mining_tradeskill = 13

const survivalist_tradeskill = 15

const relic_hunter_tradeskill = 18

const fishing_tradeskill = 19

const farmer_tradeskill = 20

/// Whether the creature's row makes a plant: a harvest node (creation type 5) whose
/// TradeskillHarvestingInfo row names no tradeskill tier and no prerequisite.
pub fn is_plant(
  tables tables: table_store.Tables,
  creature creature: Creature2,
) -> Bool {
  creature_unit_type.of_creation_type(creature.creation_type_enum) == Harvest
  && case
    tradeskill_harvesting_info.get(
      tables:,
      id: creature2.tradeskill_harvesting_info_id(creature),
    )
  {
    Ok(info) -> info.trade_skill_tier_id == 0 && info.prerequisite_id == 0
    Error(Nil) -> False
  }
}

/// The node the creature's row makes, or why the server serves none.
pub fn of_creature(
  tables tables: table_store.Tables,
  creature creature: Creature2,
) -> Result(Node, Unserved) {
  use info <- result.try(
    tradeskill_harvesting_info.get(
      tables:,
      id: creature2.tradeskill_harvesting_info_id(creature),
    )
    |> result.replace_error(NoHarvestingInfo),
  )
  use tier <- result.try(
    tradeskill_tier.get(tables:, id: TradeskillTierId(info.trade_skill_tier_id))
    |> result.replace_error(NoTradeskillTier),
  )
  use gathering <- result.try(gathering_of(tier.trade_skill_id))
  Ok(Node(gathering:, tier:, prerequisite_id: info.prerequisite_id))
}

fn gathering_of(tradeskill_id: Int) -> Result(Gathering, Unserved) {
  case tradeskill_id {
    id if id == mining_tradeskill -> Ok(Mining)
    id if id == survivalist_tradeskill -> Ok(Survivalist)
    id if id == relic_hunter_tradeskill -> Ok(RelicHunter)
    id if id == fishing_tradeskill -> Error(Fishing)
    id if id == farmer_tradeskill -> Error(Farming)
    _ -> Error(OtherTradeskill)
  }
}

/// A node's part in a fight: it takes health only. It picks no fight, no area picks it, it rolls
/// no defence (a marked guess: the client holds no rule for what a node rolls) and it wears no
/// Interrupt Armor.
pub fn combat(combat combat: Combat) -> Combat {
  Combat(
    ..creature_combat.without_fight(combat),
    area_pickable: False,
    defence: hit.unprotected,
    interrupt_armor: creature_combat.NoArmor,
  )
}

/// The most of a node's return time above its least, in milliseconds.
pub const return_spread_ms = 120_000

const return_least_ms = 180_000

/// The time a node stays away after it breaks, from 3 to 5 minutes (a marked guess), for a
/// draw from 0 to `return_spread_ms`.
pub fn return_ms(draw draw: Int) -> Int {
  return_least_ms + draw
}

/// The kind a creature's life runs by: a harvest node's or a plant's respawn time is the time it stays away,
/// drawn for this life from a draw of 0 to `return_spread_ms`; any other creature keeps its kind.
pub fn kind_of_life(
  unit_type unit_type: CreatureUnitType,
  kind kind: Kind,
  draw draw: Int,
) -> Kind {
  case unit_type {
    Harvest | Plant -> Kind(..kind, respawn_ms: return_ms(draw:))
    NonPlayer | Turret | Destructible -> kind
  }
}
