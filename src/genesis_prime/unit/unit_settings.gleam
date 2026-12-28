//// What the unit's rule reads of the game's content and settings: the tables and the content
//// loads the unit's rules (genesis_prime/connection/connection `resource`, `look`, `movement`,
//// `properties`, `life_effect`, `absorption`, `healing`, `landing`, `copy`, `projector`,
//// `casting`, `item_spend`, `visibility_check`, `level_up`, `dash`) read beside the unit's own
//// state. The ability trees, the activate spells, the cast-a-spell objectives' spells and the
//// level-up fanfares are worked out from the tables where they are read (`plans`,
//// `held_plans`, `activations`, `shortcut_spells`, `level_ups`). The host makes it from the connection's
//// settings (genesis_prime/connection/state `unit_settings`); nothing here changes in a stay.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/cave_pads
import genesis_prime/data/world/game_number.{type GameNumbers}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/shared/player/zone_welcome.{type ZoneWelcomes}
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/prerequisite.{type Prerequisite}
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/held_tier
import genesis_prime/shared/spell/recall_spells
import genesis_prime/shared/spell/server_proxy.{type ServerProxies}
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/spell_tier
import genesis_prime/unit/movement/projector
import genesis_prime/unit/spell/level_up
import genesis_prime/unit/spell/shortcut_spell
import genesis_prime/unit/state as unit_state
import gleam/dict.{type Dict}
import gleam/list

/// The settings the unit reads.
pub type UnitSettings {
  UnitSettings(
    /// The client's game tables: a race's hit radius, the gear's bases, the level's properties.
    tables: table_store.Tables,
    /// The Tutorial row each WorldZone shows when the player lands in it or walks into it
    /// (genesis_prime/shared/player/zone_welcome).
    zone_welcomes: ZoneWelcomes,
    /// Where each of the training simulation's projectors puts a player
    /// (genesis_prime/unit/movement/projector).
    projector_landings: projector.Landings,
    /// Where each pad of a hidden cave leads (genesis_prime/unit/movement/pad).
    cave_pads: cave_pads.Pads,
    /// Where a player arrives on a plot of the Skyplot, and where Escape House puts them back:
    /// the property's own arrival place (genesis_prime/character/residence/skyplot_property).
    plot_arrival: Place,
    /// The Proxies the server plants into the client's ability trees
    /// (genesis_prime/shared/spell/server_proxy).
    server_proxies: ServerProxies,
    /// The visibility prerequisites of each world, which the unit's end-of-step check reads
    /// (genesis_prime/unit/sight/visibility_check).
    visibility: Dict(Int, List(Prerequisite)),
    /// How long the unit holds a cast its caster finished, as the longest an ask of the
    /// connection is held (genesis_prime/unit/spell/client_casts).
    ask_deadline_ms: Int,
    /// The numbers the server chose, which the unit's life reads for its regeneration
    /// (`player_life.regeneration`) when it starts.
    numbers: GameNumbers,
    /// The resource each playable class has, which the unit's start reads
    /// (genesis_prime/shared/spell/class_resource).
    class_resources: class_resource.Classes,
    /// The countdown 0x92 answers a camp request with, in milliseconds
    /// (genesis_prime/platform/game_settings `camp_countdown_ms`).
    camp_countdown_ms: Int,
    /// What the objectives of the player's quest log offer a use of a unit for: given the view of
    /// the log, whether a use of the unit (its creature group, the checklist index, the spawn)
    /// counts for an open objective, which the client's use prompt reads
    /// (genesis_prime/character/quest/objective `use_targets`, built with the script tables).
    use_targets: fn(QuestView) ->
      fn(target_group.Unit, Int, objective_event.SpawnedUnit) -> Bool,
  )
}

/// The ability trees the cast rule reads for the standing spells, every ability at tier 1: the
/// client's, with the server's Proxies planted into them. A press reads `held_plans`.
pub fn plans(unit_settings unit_settings: UnitSettings) -> spell_plan.Plans {
  server_proxy.planted_into(
    plans: spell_plan.plans_with_later(unit_settings.tables),
    proxies: unit_settings.server_proxies,
  )
}

/// The ability trees a press reads for the unit: `plans`' with the plan of the tier the player
/// holds in the active set put under each ability they hold above tier 1
/// (genesis_prime/shared/spell/held_tier), then the server's Proxies planted into those plans.
pub fn held_plans(
  unit_settings unit_settings: UnitSettings,
  entered entered: unit_state.State,
) -> spell_plan.Plans {
  let tables = unit_settings.tables
  server_proxy.planted_into(
    plans: with_item_spells(
      plans: held_tier.plans_of(
        plans: spell_plan.plans_with_later(tables),
        tier_plans: spell_plan.tier_plans(tables),
        tiers: spell_tier.tiers(tables),
        held: entered.copies.bars.held_tiers,
      ),
      activations: activations(unit_settings:),
    )
      |> with_mounts(
        mounts: spell_plan.mount_plans(tables:),
        collected: entered.copies.collected,
      ),
    proxies: unit_settings.server_proxies,
  )
}

/// The plans with the plan of each mount the player holds under its Spell4Base.
fn with_mounts(
  plans plans: spell_plan.Plans,
  mounts mounts: spell_plan.Plans,
  collected collected: List(ability_book.Collected),
) -> spell_plan.Plans {
  list.fold(collected, plans, fn(plans, held) {
    case spell_plan.in_plans(plans: mounts, base: held.base) {
      Ok(spell) -> dict.insert(plans, held.base.value, spell)
      Error(Nil) -> plans
    }
  })
}

/// The plans with the spells of the Recall Ability, House and Escape House items under their
/// Spell4Bases: every bag holds the three (genesis_prime/shared/spell/ability_book), and their
/// Spell4s are planned among the activate spells, not the ability trees.
fn with_item_spells(
  plans plans: spell_plan.Plans,
  activations activations: activate.Activations,
) -> spell_plan.Plans {
  let with = fn(plans, base, spell) {
    case spell {
      Ok(spell) -> dict.insert(plans, base, spell)
      Error(Nil) -> plans
    }
  }
  plans
  |> with(
    recall_spells.recall_item_base,
    activate.recall_item_spell(activations:),
  )
  |> with(
    recall_spells.house_item_base,
    activate.house_item_spell(activations:),
  )
  |> with(
    recall_spells.escape_item_base,
    activate.escape_item_spell(activations:),
  )
}

/// The activate spells' plans and prerequisites the cast rule reads
/// (genesis_prime/shared/spell/activate).
pub fn activations(
  unit_settings unit_settings: UnitSettings,
) -> activate.Activations {
  activate.activations(tables: unit_settings.tables)
}

/// The plans of the spells the cast-a-spell objectives name
/// (genesis_prime/unit/spell/shortcut_spell).
pub fn shortcut_spells(
  unit_settings unit_settings: UnitSettings,
) -> shortcut_spell.Shortcuts {
  shortcut_spell.shortcuts(tables: unit_settings.tables)
}

/// The plans of the level-up fanfares (genesis_prime/unit/spell/level_up).
pub fn level_ups(
  unit_settings unit_settings: UnitSettings,
) -> level_up.Fanfares {
  level_up.fanfares(tables: unit_settings.tables)
}
