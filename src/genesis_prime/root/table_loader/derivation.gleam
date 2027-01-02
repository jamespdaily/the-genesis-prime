//// The values the server builds once when its tables load, each from the
//// tables a rule reads, and stores under the tables' key.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/achievement_earn
import genesis_prime/character/experience
import genesis_prime/character/generic_unlock
import genesis_prime/character/guild/guild_perk_bonus
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/loot_bag
import genesis_prime/character/loot_take
import genesis_prime/character/path_place
import genesis_prime/character/quest/collect_source
import genesis_prime/character/quest/communicator
import genesis_prime/character/quest/communicator_call
import genesis_prime/character/quest/quest_start_item
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/quest/tool_objective
import genesis_prime/character/quest/work_order
import genesis_prime/character/residence/house_design
import genesis_prime/character/residence/skyplot_plots
import genesis_prime/character/residence/skyplot_property
import genesis_prime/character/reward/contract_track
import genesis_prime/character/reward/good_contract
import genesis_prime/character/reward/reward_rotation
import genesis_prime/character/stylist/stylist
import genesis_prime/data/client_folder
import genesis_prime/data/language_file
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/checklist_index
import genesis_prime/data/world/pane_checklist
import genesis_prime/shared/combat/focus
import genesis_prime/shared/combat/rating
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/item/appearance
import genesis_prime/shared/item/loadout
import genesis_prime/shared/item/salvage_yield
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/objective_action
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/periodic_offers
import genesis_prime/shared/quest/tool_link
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/amp_spec
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/spell_tier
import genesis_prime/shared/spell/telegraph_entries
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/pinata_look
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/movement/dash
import genesis_prime/unit/spell/class_attack
import genesis_prime/unit/spell/level_up
import genesis_prime/unit/spell/passed_in_value
import genesis_prime/unit/spell/shortcut_spell
import genesis_prime/unit/spell/spell_surge
import genesis_prime/unit/spell/sprint_spell
import gleam/bool
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// Each derived value. A feature whose rule reads a value of the tables that
/// is costly to build adds it here.
/// - The telegraph links: the Spell4Telegraph rows of each spell, which the telegraph draws,
///   the spell areas and a creature's attack read for one spell
///   (genesis_prime/shared/spell/telegraph_entries). It comes before every derivation that
///   reads an area.
/// - The appearance index: the factions of the labels and the rows the
///   character list's bodies are taken from (genesis_prime/shared/item/appearance).
/// - The loadouts: each class and faction's Novice weapon, abilities and gear
///   properties, whose missing rows fail the load (genesis_prime/shared/item/loadout).
/// - The spell plans: the tree of casts each class's level-1 ability starts, whose
///   missing rows, unread costs and cycles fail the load, that of each later ability
///   of a class that the server can plan, and that of each equip spell a worn item puts on
///   its wearer (genesis_prime/shared/spell/spell_plan).
/// - The tier plans: the plan of each tier 2 to 9 spell of the planned abilities, built after the
///   plans and the ability tiers, whose missing rows fail the load and whose unbuilt tiers
///   (a cycle among them) are left out and listed (genesis_prime/shared/spell/spell_plan `tier_derivation`).
/// - What each guild perk's spell does, whose missing or unread effect row fails the load
///   (genesis_prime/character/guild/guild_perk_bonus).
/// - Spell Surge's spell, GameFormula 913's dataint0, whose missing row fails the load
///   (genesis_prime/unit/spell/spell_surge).
/// - The range of a vacuum, GameFormula 326's datafloat0, whose missing row fails the load
///   (genesis_prime/character/loot_take).
/// - The places of the Explorer's and Settler's path missions, each area's nodes under the
///   numbers the client gives them (genesis_prime/character/path_place).
/// - The activations: the spell each creature's right-click casts and the plans of those
///   spells, built after the ability trees' sources, whose missing GameFormula 414 row or
///   unreadable Prerequisite row fails the load (genesis_prime/shared/spell/activate).
/// - The linked objectives: the quest objectives some creature's row links, built after
///   the activations whose prerequisites its links read (genesis_prime/shared/quest/objective_link).
/// - The pane checklists: the creatures of each use-each checklist objective's reward pane
///   that it counts beside its own TargetGroup's, those whose priority or animation state
///   prerequisite names it (genesis_prime/data/world/pane_checklist).
/// - The named objectives: the quest objectives a spell effect advances and an item needs
///   open (genesis_prime/shared/quest/objective_action).
/// - The quest items: each item of Item2Family 24 that a type 4 objective names, which a drop gives
///   only to a player whose open objective needs it, whose missing Item2Family 24 row fails the load
///   (genesis_prime/character/quest/collect_source).
/// - The quest-start items: each item that sets Item2 `quest2IdActivation` with the row of its quest,
///   which a drop reads for the quest's faction rule, whose missing Quest2 row fails the load
///   (genesis_prime/character/quest/quest_start_item).
/// - The satchel materials: the TradeskillMaterial row each item is the satchel's item of
///   (genesis_prime/character/item/supply_satchel).
/// - The salvage results: the items of each kind a salvage gives, by tier, whose missing
///   TradeskillMaterial row or item fails the load (genesis_prime/shared/item/salvage_yield).
/// - The pickup looks: the creature and display the client's chooser gives each loot, whose missing
///   Creature2DisplayGroupEntry or Creature2DisplayInfo row fails the load
///   (genesis_prime/shared/unit/pinata_look).
/// - The passed-in value: the family-33 budget curve at each level 0 to 150, whose missing
///   GameFormula rows fail the load (genesis_prime/unit/spell/passed_in_value).
/// - The naming spells: the Spell4 ids whose description names each quest, the spells of cast
///   objectives left out, built before the shortcut spells, which plan the spells a "use a tool"
///   objective is linked to (genesis_prime/shared/quest/tool_link).
/// - The shortcut spells: the plan of each spell a cast-a-spell objective names, each spell a
///   type 5 objective the client's tables leave a tool row for is linked to
///   (genesis_prime/character/quest/tool_objective `candidate_spells`), and each spell an item
///   casts on its user, built after the ability trees' sources
///   (genesis_prime/unit/spell/shortcut_spell).
/// - The spell areas: what each spell of the ability trees, the tier plans and the item spells
///   that are played strikes (genesis_prime/shared/spell/spell_area), built after the trees,
///   which it reads from the built value, and after the shortcut spells, which say which items
///   are played: the list is in build order, and an edit rebuilds the derivations it is given
///   in that order.
/// - The dashes: the Spell4 of each of the four directions GameFormula 477 to 480 name and its
///   innate costs, whose missing rows fail the load (genesis_prime/unit/movement/dash).
/// - The level-up fanfares: the plan of each tier of the Level Up spell, the cast a 0x07A5 is
///   answered with, built after the ability trees' sources (genesis_prime/unit/spell/level_up).
/// - The sprints: the plan of Spell4 80529, the cast the server starts for a player out of
///   combat, and of Spell4 1316, the cast the client's key makes in combat, built after the
///   ability trees' sources (genesis_prime/unit/spell/sprint_spell).
/// - The class attacks: the plan of the primary and the unarmed attack of each playable class, the
///   casts the client's auto-attack press makes, built after the ability trees' sources
///   (genesis_prime/unit/spell/class_attack).
/// - The faction levels: each faction's parent and the level of each pair of factions
///   that has a relationship (genesis_prime/shared/unit/faction_level).
/// - The communicator's index: the CommunicatorMessages rows of each quest they
///   deliver and the creatures that receive each quest (genesis_prime/character/quest/communicator).
/// - The communicator calls the server starts: each row with flags bit 1 that delivers a
///   quest, with the zone it rings in or why it never does (genesis_prime/character/quest/communicator_call).
/// - The action bar's slot unlocks: the level each of the twelve slots opens at, whose
///   missing rows fail the load (genesis_prime/character/ability/limited_action_set).
/// - The ability tiers: each base the book can hold with the cost, Spell4 row and level of
///   its tiers, whose repeated tier, missing level row and missing Spell4 row fail the load
///   (genesis_prime/shared/spell/spell_tier).
/// - The AMP specs: the EldanAugmentation rows with their categories and GameFormula 942's
///   power, whose missing or unread rows fail the load (genesis_prime/shared/spell/amp_spec).
/// - The achievement slots: the slots of the type 5 and type 6 achievements that name each
///   creature (a Creature2 row) or quest and the bits of each achievement's slots, which an event
///   naming them ticks (genesis_prime/character/achievement_earn).
/// - The quest rewards: each quest's Quest2Reward rows, which a turn-in reads
///   (genesis_prime/character/quest/quest_turn_in).
/// - The rating formulas: the hit rule's GameFormula rows (genesis_prime/shared/combat/rating).
/// - The Focus formulas: GameFormula 88, 1237, 1243 and 1267, which a healer's Focus
///   reads, whose missing rows fail the load (genesis_prime/shared/combat/focus).
/// - The top zones: each WorldZone's top zone, which a cycle in the parent chain
///   fails (genesis_prime/shared/player/top_zone).
/// - The unit property defaults: each UnitProperty2 row's defaultValue, the base of
///   a player's property no 0x262 lists, whose missing rows the rules read fail the
///   load (genesis_prime/shared/unit/unit_properties).
/// - The creature damage effects: each spell's damage effects in the order they take effect,
///   which the content load asks for once for every spell of every creature
///   (genesis_prime/shared/creature/creature_attack).
/// - The contract tracks: the costs and each class and faction's reward candidates of the two
///   Contracts tracks, whose missing rows fail the load (genesis_prime/character/reward/contract_track).
/// - The Good contract pools: the Quest2 rows of PeriodicQuestGroups 49 and 52, which must each
///   hold one (genesis_prime/character/reward/good_contract).
/// - The periodic offer tree: the categories, sets, groups and quests of the client's draw of
///   periodic quests, whose group without a set row or set without a category row fails the load
///   (genesis_prime/shared/quest/periodic_offers).
/// - The rotation contents: the ids of the RewardRotationContent rows of contentTypeEnum 2, which the
///   rotation lists an entry under, whose absence fails the load (genesis_prime/character/reward/reward_rotation).
/// - The stylist's prices, the cost of each label's value (genesis_prime/character/stylist/stylist).
/// - The rested pool: GameFormula row 341's share of a kill's experience and the experience each
///   level takes to pass, whose missing rows fail the load (genesis_prime/character/experience).
/// - The Skyplot property: HousingPropertyInfo 35 with its map and world, which a character's
///   residence stands on, whose missing or disagreeing rows fail the load
///   (genesis_prime/character/residence/skyplot_property).
/// - The Skyplot plots: the seven HousingPlotInfo rows of that property, each with the plug and
///   build the house plot is sent with, whose missing rows fail the load
///   (genesis_prime/character/residence/skyplot_plots).
/// - The house designs: each plug a house plot can be sold, with its World, price, parts and
///   frame, whose missing or double rows fail the load
///   (genesis_prime/character/residence/house_design).
/// - The entries of each GenericUnlockSet row, whose scope other than 0, entry count other than one
///   or entry without a row fails the load (genesis_prime/character/generic_unlock).
/// - The work-order rows: the type 38 row each Work Order quest's crafting slot takes, which the
///   client's tables and texts join, and the quests that have none, whose texts are read from the
///   client's text file only when a quest has a candidate row (genesis_prime/character/quest/work_order).
/// - The loot bag index: the SalvageException flags of each Item2 and the Item2 types that have a
///   Salvage row, which a salvage request is judged by (genesis_prime/character/loot_bag).
pub fn all() -> List(store.Derivation) {
  all_reading(texts: texts_of(file: client_folder.language_path()))
}

/// The texts of the client's text file at `file`, read when the work-order rows ask, or the
/// sentence for why they cannot be read.
pub fn texts_of(file file: String) -> work_order.Texts {
  fn(ids) {
    use language <- result.try(
      language_file.read_file(file:)
      |> result.map_error(language_file.describe_failure(failure: _)),
    )
    language_file.texts(file: language, ids:)
    |> result.map_error(language_file.describe(refusal: _))
  }
}

/// The same as `all` with the texts the work-order rows are joined by read from `texts`, for a
/// test whose tables have no client text file.
pub fn all_reading(texts texts: work_order.Texts) -> List(store.Derivation) {
  [
    telegraph_entries.links_derivation(),
    generic_unlock.derivation(),
    guild_perk_bonus.derivation(),
    loot_bag.derivation(),
    spell_tier.derivation(),
    appearance.derivation(),
    loadout.derivation(left_out: abilities_left_out),
    spell_plan.derivation(area_checked: spell_area.checker),
    spell_plan.tier_derivation(area_checked: spell_area.checker),
    spell_plan.amp_derivation(area_checked: spell_area.checker),
    spell_surge.derivation(),
    loot_take.derivation(),
    path_place.derivation(),
    activate.derivation(),
    objective_link.derivation(),
    pane_checklist.derivation(objective_ids: checklist_index.objective_ids),
    objective_action.derivation(),
    collect_source.derivation(),
    quest_start_item.derivation(),
    supply_satchel.derivation(),
    salvage_yield.derivation(),
    pinata_look.derivation(),
    passed_in_value.derivation(),
    tool_link.derivation(),
    shortcut_spell.derivation(tool_spells: tool_objective.candidate_spells),
    spell_area.derivation(item_spells: shortcut_spell.played_item_spells),
    level_up.derivation(),
    sprint_spell.derivation(),
    sprint_spell.combat_derivation(),
    class_attack.derivation(),
    dash.derivation(),
    limited_action_set.derivation(),
    amp_spec.derivation(),
    faction_level.derivation(),
    communicator.derivation(),
    communicator_call.derivation(),
    quest_turn_in.derivation(),
    achievement_earn.derivation(),
    rating.derivation(),
    focus.derivation(),
    top_zone.derivation(),
    unit_properties.derivation(),
    creature_attack.derivation(),
    contract_track.derivation(),
    good_contract.derivation(),
    periodic_offers.derivation(),
    reward_rotation.derivation(),
    stylist.price_derivation(),
    experience.derivation(),
    skyplot_property.derivation(),
    skyplot_plots.derivation(),
    skyplot_plots.house_socket_derivation(),
    house_design.derivation(),
    work_order.derivation(texts:),
  ]
}

/// Whether a loadout holds the abilities above level 1 that the spell plans leave out
/// (`spell_plan.unplanned`): the book then lists them and a press of one is refused
/// unknown. `False` leaves them out of every loadout, so no character holds them. The
/// switch stays `True`.
const give_unplanned_abilities = True

/// The Spell4 ids of the later abilities no loadout holds, or `Error(Nil)` when the plans
/// cannot be built (the plans' own derivation then fails the load with the reason).
fn abilities_left_out(tables: store.Tables) -> Result(Set(Int), Nil) {
  use <- bool.guard(when: give_unplanned_abilities, return: Ok(set.new()))
  spell_plan.unplanned(tables:, area_checked: spell_area.checker)
  |> result.replace_error(Nil)
  |> result.map(fn(unplanned) {
    list.map(unplanned, fn(one) { one.spell4_id }) |> set.from_list
  })
}
