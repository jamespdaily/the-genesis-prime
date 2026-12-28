//// What the character's rule reads besides its state: the client's tables, the game numbers and
//// what the content load gives the quest rules.

import genesis_prime/character/item_store/store_catalog
import genesis_prime/character/quest/objective.{type ScriptRows}
import genesis_prime/character/quest/tutorial.{type Chain}
import genesis_prime/character/vendor/vendor.{type Vendors}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/game_number.{type GameNumbers}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{type ConnectionId}
import genesis_prime/platform/store/store.{type AccountId}
import genesis_prime/shared/creature/creature_drop.{type DropLists}
import genesis_prime/shared/creature/creature_set.{type Sets}
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/item/loot_bag_content.{type BagContents}
import genesis_prime/shared/tradeskill/harvest_yield.{type Harvest}
import gleam/dict.{type Dict}
import gleam/option.{type Option}
import gleam/set.{type Set}

/// What the rule reads besides the state: the client's tables and the game numbers, and the
/// loadout the character entered with (the bag slots the abilities of a level go into),
/// none of which a step changes.
pub type Rules {
  Rules(
    tables: table_store.Tables,
    numbers: GameNumbers,
    /// What each creature's death can drop (genesis_prime/shared/creature/creature_drop).
    drops: DropLists,
    /// What each loot bag with a retail record gives (genesis_prime/shared/item/loot_bag_content).
    bag_contents: BagContents,
    /// What the item store sells (genesis_prime/character/item_store/store_catalog).
    store_catalog: store_catalog.Catalog,
    /// What the harvest nodes give and the tools the quests hand out
    /// (genesis_prime/shared/tradeskill/harvest_yield).
    harvest: Harvest,
    loadout: Loadout,
    account_id: AccountId,
    /// The realm's name, the one a whisper's realm name must equal.
    realm_name: String,
    /// The realm's id, which the client's residence records and decor name.
    realm_id: Int,
    /// The connection a whisper's replies are told to.
    connection: ConnectionId,
    /// Whether a `!` line is a development command.
    dev_commands: Bool,
    /// The entitlement counts the server gives every account
    /// (genesis_prime/shared/player/account_entitlement `given`).
    given_entitlements: Dict(Int, Int),
    /// Where a recall lands a player, by BindPoint id: the place beside the Transmat Terminal
    /// of that bind point (genesis_prime/shared/creature/bind_creature `landings`).
    bind_places: Dict(Int, Place),
    /// The path missions whose beacon a spawn of the load is
    /// (genesis_prime/shared/player/path_target `beaconed`).
    beaconed_missions: Set(Int),
    quests: QuestRules,
    /// The time, on the monotonic clock, by which the end in progress gives up its save
    /// (genesis_prime/connection/state `end_with`); none while no end is in progress. What an
    /// end's retry may wait is what is left of it.
    ending_by_ms: Option(Int),
  )
}

/// What the quest rules read of the content load (genesis_prime/connection/state
/// `Settings`): the objectives that count a unit again, the scripted ones a settle leaves open
/// or completes at a marker, the script rows, the tutorial chain, the creatures that sell and the
/// creature-set value of each creature that has one.
pub type QuestRules {
  QuestRules(
    reused_unit_objectives: Set(Int),
    held_objectives: Set(Int),
    arrival_objectives: Set(Int),
    script_rows: ScriptRows,
    tutorial_chain: Chain,
    vendors: Vendors,
    creature_sets: Sets,
  )
}
