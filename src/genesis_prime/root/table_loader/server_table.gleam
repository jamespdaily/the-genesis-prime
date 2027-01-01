//// The tables the server loads at its start: the ones its rules read, not all
//// the client's. Each entry is a table that a module outside
//// `genesis_prime/data/table/` reads, and a test fails when a module reads a table
//// that is missing here (a new engine that reads a table adds it) or when an
//// entry is read by none. The coverage tool and the tests of the client's
//// tables load every table (`genesis_prime/root/table_loader/table.load`).

import genesis_prime/data/table/account_currency_type
import genesis_prime/data/table/account_item
import genesis_prime/data/table/achievement
import genesis_prime/data/table/achievement_category
import genesis_prime/data/table/achievement_checklist
import genesis_prime/data/table/action_bar_shortcut_set
import genesis_prime/data/table/action_slot_prereq
import genesis_prime/data/table/bind_point
import genesis_prime/data/table/bug_subcategory
import genesis_prime/data/table/cc_state_additional_data
import genesis_prime/data/table/cc_states
import genesis_prime/data/table/challenge
import genesis_prime/data/table/challenge_tier
import genesis_prime/data/table/character_creation
import genesis_prime/data/table/character_customization
import genesis_prime/data/table/character_customization_label
import genesis_prime/data/table/character_customization_selection
import genesis_prime/data/table/character_title
import genesis_prime/data/table/chat_channel
import genesis_prime/data/table/class
import genesis_prime/data/table/client_side_interaction
import genesis_prime/data/table/color_shift
import genesis_prime/data/table/communicator_messages
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_arche_type
import genesis_prime/data/table/creature2_difficulty
import genesis_prime/data/table/creature2_display_group_entry
import genesis_prime/data/table/creature2_display_info
import genesis_prime/data/table/creature2_outfit_group_entry
import genesis_prime/data/table/creature2_outfit_info
import genesis_prime/data/table/creature2_override_properties
import genesis_prime/data/table/creature2_resist
import genesis_prime/data/table/creature2_tier
import genesis_prime/data/table/creature_level
import genesis_prime/data/table/currency_type
import genesis_prime/data/table/customization_parameter
import genesis_prime/data/table/customization_parameter_map
import genesis_prime/data/table/daily_login_reward
import genesis_prime/data/table/dye_color_ramp
import genesis_prime/data/table/eldan_augmentation
import genesis_prime/data/table/eldan_augmentation_category
import genesis_prime/data/table/entitlement
import genesis_prime/data/table/episode
import genesis_prime/data/table/episode_quest
import genesis_prime/data/table/faction2
import genesis_prime/data/table/faction2_relationship
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/generic_unlock_entry
import genesis_prime/data/table/generic_unlock_set
import genesis_prime/data/table/guild_perk
import genesis_prime/data/table/guild_standard_part
import genesis_prime/data/table/hook_asset
import genesis_prime/data/table/housing_build
import genesis_prime/data/table/housing_contribution_info
import genesis_prime/data/table/housing_decor_info
import genesis_prime/data/table/housing_decor_limit_category
import genesis_prime/data/table/housing_map_info
import genesis_prime/data/table/housing_neighborhood_info
import genesis_prime/data/table/housing_plot_info
import genesis_prime/data/table/housing_plug_item
import genesis_prime/data/table/housing_property_info
import genesis_prime/data/table/housing_residence_info
import genesis_prime/data/table/input_action
import genesis_prime/data/table/instance_portal
import genesis_prime/data/table/item2
import genesis_prime/data/table/item2_category
import genesis_prime/data/table/item2_family
import genesis_prime/data/table/item2_type
import genesis_prime/data/table/item_budget
import genesis_prime/data/table/item_color_set
import genesis_prime/data/table/item_display
import genesis_prime/data/table/item_display_source_entry
import genesis_prime/data/table/item_proficiency
import genesis_prime/data/table/item_quality
import genesis_prime/data/table/item_random_stat
import genesis_prime/data/table/item_rune_instance
import genesis_prime/data/table/item_set
import genesis_prime/data/table/item_set_bonus
import genesis_prime/data/table/item_slot
import genesis_prime/data/table/item_special
import genesis_prime/data/table/item_stat
import genesis_prime/data/table/level_differential_attribute
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/loot_pinata_info
import genesis_prime/data/table/matching_game_map
import genesis_prime/data/table/matching_game_type
import genesis_prime/data/table/path_episode
import genesis_prime/data/table/path_explorer_activate
import genesis_prime/data/table/path_explorer_area
import genesis_prime/data/table/path_explorer_node
import genesis_prime/data/table/path_level
import genesis_prime/data/table/path_mission
import genesis_prime/data/table/path_reward
import genesis_prime/data/table/path_settler_sheriff
import genesis_prime/data/table/path_soldier_activate
import genesis_prime/data/table/path_soldier_assassinate
import genesis_prime/data/table/path_soldier_event
import genesis_prime/data/table/path_soldier_event_wave
import genesis_prime/data/table/path_soldier_swat
import genesis_prime/data/table/periodic_quest_group
import genesis_prime/data/table/periodic_quest_set
import genesis_prime/data/table/periodic_quest_set_category
import genesis_prime/data/table/positional_requirement
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/public_event
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_difficulty
import genesis_prime/data/table/quest2_reward
import genesis_prime/data/table/quest_direction
import genesis_prime/data/table/quest_direction_entry
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/race
import genesis_prime/data/table/resource_conversion
import genesis_prime/data/table/resource_conversion_group
import genesis_prime/data/table/reward_property
import genesis_prime/data/table/reward_property_premium_modifier
import genesis_prime/data/table/reward_rotation_content
import genesis_prime/data/table/reward_rotation_essence
import genesis_prime/data/table/reward_track
import genesis_prime/data/table/reward_track_rewards
import genesis_prime/data/table/salvage
import genesis_prime/data/table/salvage_exception
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_aoe_target_constraints
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_cc_conditions
import genesis_prime/data/table/spell4_conditions
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/spell4_group_list
import genesis_prime/data/table/spell4_stack_group
import genesis_prime/data/table/spell4_target_angle
import genesis_prime/data/table/spell4_target_mechanics
import genesis_prime/data/table/spell4_telegraph
import genesis_prime/data/table/spell4_thresholds
import genesis_prime/data/table/spell4_tier_requirements
import genesis_prime/data/table/spell4_valid_targets
import genesis_prime/data/table/spell_cool_down
import genesis_prime/data/table/spell_level
import genesis_prime/data/table/spell_phase
import genesis_prime/data/table/spline2
import genesis_prime/data/table/spline2_node
import genesis_prime/data/table/store_display_info
import genesis_prime/data/table/target_group
import genesis_prime/data/table/taxi_node
import genesis_prime/data/table/taxi_route
import genesis_prime/data/table/telegraph_damage
import genesis_prime/data/table/tradeskill
import genesis_prime/data/table/tradeskill_achievement_reward
import genesis_prime/data/table/tradeskill_additive
import genesis_prime/data/table/tradeskill_bonus
import genesis_prime/data/table/tradeskill_harvesting_info
import genesis_prime/data/table/tradeskill_material
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/data/table/tradeskill_talent_tier
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/data/table/tutorial
import genesis_prime/data/table/unit_property2
import genesis_prime/data/table/unit_vehicle
import genesis_prime/data/table/world
import genesis_prime/data/table/world_location2
import genesis_prime/data/table/world_socket
import genesis_prime/data/table/world_zone
import genesis_prime/data/table/xp_per_level
import genesis_prime/root/table_loader/derivation
import genesis_prime/root/table_loader/requirement

/// The entry of each table the server loads, in file-name order.
/// - ActionSlotPrereq, with Prerequisite: the level each action bar slot opens at
///   (genesis_prime/character/ability/limited_action_set).
/// - BindPoint: the faction each bind point serves (genesis_prime/shared/unit/bind_faction), and
///   the rows a bind creature and a saved bind point must have (genesis_prime/shared/creature/bind_creature).
/// - CharacterCreation: the row a create request names
///   (genesis_prime/shared/player/character_creation).
/// - ChatChannel: the flags of each chat channel (genesis_prime/character/chat/chat).
/// - CharacterCustomization and CharacterCustomizationLabel: the rows and
///   labels of a character's look (genesis_prime/shared/item/appearance).
/// - CharacterCustomizationSelection: the price of each label's value at a stylist
///   (genesis_prime/character/stylist/stylist).
/// - CharacterTitle: which titles exist and which have a lifetime, for a grant and for the owned
///   titles a play sends (genesis_prime/character/title_grant).
/// - Creature2 with its ArcheType, Difficulty, DisplayGroupEntry, DisplayInfo,
///   OutfitGroupEntry, OverrideProperties, Resist and Tier, InstancePortal and
///   PathMission, and CreatureLevel: the creatures that stand and their values
///   (genesis_prime/shared/creature/spawn).
/// - CommunicatorMessages, with Creature2 and Quest2: the calls that deliver a quest, which
///   decide whether a communicator turn-in is one the client could send
///   (genesis_prime/character/quest/communicator).
/// - Faction2 and Faction2Relationship: which creatures a player can attack
///   (genesis_prime/shared/creature/spawn) and which receivers of a quest are Hostile to a
///   player's faction (genesis_prime/shared/unit/faction_level, genesis_prime/character/quest/communicator).
/// - CurrencyType: the cap of each currency (genesis_prime/character/item/currency).
/// - AccountCurrencyType: the account currencies a quest reward of type 7 may add to
///   (genesis_prime/character/quest/quest_account_currency_reward).
/// - Achievement: the achievement ids a character's saved rows may name, which the 0xAE list at world
///   entry sends (genesis_prime/shared/player/achievement_book).
/// - AchievementCategory: the tradeskill whose talent points a completed achievement's category,
///   or a parent of it, belongs to (genesis_prime/character/achievement_earn).
/// - AchievementChecklist: the quests each type 6 achievement lists and the creatures (Creature2
///   rows) each type 5 achievement lists, which an event naming them ticks
///   (genesis_prime/character/achievement_earn).
/// - CustomizationParameter and CustomizationParameterMap: the bone values a
///   create request carries (genesis_prime/shared/item/appearance).
/// - GameFormula and XpPerLevel: the starting level (genesis_prime/shared/player/level).
/// - EldanAugmentation, EldanAugmentationCategory and Class, with GameFormula: the AMPs a
///   player may pick, their categories and the power a level gives (genesis_prime/shared/spell/amp_spec).
/// - CreatureLevel: a player's Base Health by level (genesis_prime/shared/item/loadout).
/// - Item2, Item2Category, Item2Family, Item2Type and ItemSlot, with GameFormula:
///   the Novice gear's properties (genesis_prime/shared/item/item_property).
/// - ItemBudget and ItemStat, with Item2, ItemSlot, UnitProperty2 and GameFormula: the
///   properties a worn item's budget gives (genesis_prime/shared/item/item_property).
/// - ItemRandomStat, with ItemStat: the properties a random-stat entry of an item may
///   pick, by group id (genesis_prime/character/item/random_stat and genesis_prime/shared/item/item_property).
/// - ItemProficiency and ItemSpecial, with Item2 and Item2Category: whether a
///   character may wear an item (genesis_prime/shared/item/item_property and
///   genesis_prime/character/item/equip_requirement).
/// - ItemQuality and ItemRuneInstance, with Item2 and GameFormula: the rune slots a held armor
///   or weapon is sent with (genesis_prime/shared/item/sent_words).
/// - ItemSet and ItemSetBonus, with ItemRuneInstance: the bonuses of a rune set and the power
///   each needs (genesis_prime/shared/item/rune_effects).
/// - ItemDisplay and ItemDisplaySourceEntry: what a worn item is drawn with
///   (genesis_prime/shared/item/worn_visual).
/// - LootPinataInfo, with Creature2: the creature each loot chooses for its pickup unit
///   (genesis_prime/shared/unit/pinata_look).
/// - Salvage and SalvageException, with Item2: which items the client sends a salvage request
///   for, and what each needs (genesis_prime/character/loot_bag).
/// - Spell4 and SpellLevel: a class's level-1 abilities (genesis_prime/shared/item/loadout).
/// - Spline2 and Spline2Node: the routes creatures walk, with each spawn's route
///   (genesis_prime/shared/creature/creature_route_book).
/// - Spell4, Spell4Base, Spell4Conditions, Spell4Effects, Spell4Thresholds,
///   SpellPhase, SpellCoolDown and Class: the tree of casts each of those abilities
///   starts, the stages of a RapidTap or ChargeRelease one, and whether its caster
///   may be dead (genesis_prime/shared/spell/spell_plan).
/// - Spell4CCConditions: the crowd-control states that refuse a press of a spell
///   (genesis_prime/shared/spell/spell_plan).
/// - Spell4TargetAngle: how far off the caster's facing a press at a player may stand
///   (genesis_prime/shared/spell/spell_plan).
/// - CCStates: the states whose flags stop a creature moving
///   (genesis_prime/shared/spell/crowd_control `stopping_mask`).
/// - CCStateAdditionalData, with Spell4 and Spell4Effects: the helper spell whose move
///   a Knockback, Pushback or Pull state throws its creature by
///   (genesis_prime/shared/spell/spell_plan).
/// - Spell4GroupList and Spell4StackGroup: the spell groups a Spell4Effects type 80 row
///   removes by and the stack group and cap of a spell that lasts on a unit
///   (genesis_prime/shared/spell/spell_plan).
/// - Spell4, Spell4AoeTargetConstraints, Spell4Telegraph, TelegraphDamage,
///   Spell4ValidTargets and Spell4Effects: what each spell strikes, its area, hit
///   shapes and damage effects (genesis_prime/shared/spell/spell_area).
/// - GameFormula and UnitProperty2: the hit rule's rating formulas and a player's
///   bases (genesis_prime/shared/combat/rating); with CreatureLevel and the creature tables, a
///   creature's defence (genesis_prime/shared/creature/spawn).
/// - Prerequisite: the gate of a spell's resource gains and Proxies
///   (genesis_prime/shared/spell/spell_plan) and the caster prerequisite of a creature attack's
///   damage effects, which the content load reads (genesis_prime/shared/creature/creature_attack).
/// - PositionalRequirement: the arc a type 108 prerequisite condition names
///   (genesis_prime/shared/quest/prerequisite).
/// - Quest2 and QuestObjective: the quests a saved quest log may name, each with its
///   objectives and period (genesis_prime/character/quest/quest_log), and the quests a
///   prerequisite's quest conditions name (genesis_prime/shared/quest/prerequisite).
/// - Quest2Reward: the rewards of a quest and the choices it offers
///   (genesis_prime/character/item/equip_requirement, genesis_prime/character/quest/quest_turn_in).
/// - Quest2Difficulty and LevelDifferentialAttribute, with Quest2 and XpPerLevel: the
///   experience and credits a quest gives (genesis_prime/character/quest/quest_turn_in).
/// - TargetGroup: the units a kill objective counts (genesis_prime/data/world/target_group).
/// - Tradeskill: the tradeskills a learn may name and which of them a trainer teaches, by the flags (genesis_prime/character/tradeskill/tradeskill_book).
/// - TradeskillAchievementReward: the recipes a completed achievement rewards
///   (genesis_prime/character/achievement_earn).
/// - TradeskillAdditive: the vector an additive moves a grid craft's marker by (genesis_prime/character/tradeskill/grid_craft).
/// - TradeskillBonus: the kinds, filters and values of a talent's bonus (genesis_prime/shared/tradeskill/talent_bonus).
/// - TradeskillHarvestingInfo: the tier and prerequisite of each harvest node
///   (genesis_prime/shared/creature/harvest_node).
/// - TradeskillMaterial: the item each supply satchel slot counts (genesis_prime/character/item/supply_satchel).
/// - TradeskillSchematic2: the item a type 33 objective counts (genesis_prime/character/quest/objective).
/// - TradeskillTalentTier: the talent tiers of each tradeskill, the points each needs, its
///   five bonuses and the price of a reset (genesis_prime/character/tradeskill/talents).
/// - TradeskillTier: the tradeskill and tier a type 19 prerequisite compares (genesis_prime/shared/quest/prerequisite).
/// - Episode, EpisodeQuest and PeriodicQuestGroup, with Quest2 and GameFormula: whether
///   a player may accept a quest (genesis_prime/character/quest/quest).
/// - PeriodicQuestSet and PeriodicQuestSetCategory, with PeriodicQuestGroup and Quest2: the
///   sets, groups and quests the client's draw offers at a reset time
///   (genesis_prime/shared/quest/periodic_offers).
/// - PathEpisode, with PathMission and WorldZone: the path episode of a zone and the missions
///   the path log lists (genesis_prime/shared/player/path_log).
/// - PathExplorerActivate, PathSoldierAssassinate and PathSoldierSWAT, with PathSoldierActivate:
///   what a path mission's kills and uses count
///   (genesis_prime/data/world/path_mission_target).
/// - PathSoldierEvent and PathSoldierEventWave: the times and the waves of a Soldier event
///   (genesis_prime/data/world/soldier_event).
/// - PathLevel: the path level a total experience reaches (genesis_prime/character/path_gain).
/// - PathExplorerArea and PathExplorerNode, with WorldLocation2: the places of the Explorer's and
///   Settler's missions and their numbers (genesis_prime/character/path_place).
/// - PathReward and PathSettlerSheriff: what a path level, mission or episode gives, and the quests
///   and title of a bounty (genesis_prime/character/path_reward).
/// - PublicEvent and PublicEventObjective, with TargetGroup and WorldLocation2: the public
///   events of a map's world (genesis_prime/data/world/public_event).
/// - PathSoldierActivate: whether a type 28 objective is a checklist, which a
///   prerequisite's progress condition reads (genesis_prime/shared/quest/prerequisite), and
///   what a mission of types 5 and 6 counts
///   (genesis_prime/data/world/path_mission_target).
/// - Race: a player's hit radius (genesis_prime/shared/combat/hit_radius).
/// - RewardPropertyPremiumModifier and RewardProperty: the allowances a premium
///   tier gives and which of them are integers (genesis_prime/shared/item/reward_property).
/// - DailyLoginReward and AccountItem: the item each login day gives and whether the account keeps
///   it (genesis_prime/character/daily_login).
/// - GenericUnlockSet and GenericUnlockEntry, with Item2: the entries an item's set gives the
///   account when the item is used (genesis_prime/character/generic_unlock).
/// - DyeColorRamp, with GenericUnlockEntry and Prerequisite: the unlock entry of each dye and the
///   prerequisite a ramp names, which a type 245 prerequisite condition reads
///   (genesis_prime/shared/quest/prerequisite).
/// - RewardRotationContent: the contents of type 2 the rotation lists an essence under
///   (genesis_prime/character/reward/reward_rotation).
/// - RewardRotationEssence: the account currencies a quest reward of rotation essence may give and
///   the level each needs (genesis_prime/character/quest/rotation_essence_reward).
/// - Challenge and ChallengeTier, with TargetGroup and RewardTrack: the challenges the Challenge log
///   lists for a zone and how a kill counts for one (genesis_prime/character/challenge/challenge).
/// - RewardTrack and RewardTrackRewards, with Prerequisite, PeriodicQuestGroup and Quest2: the
///   Contracts window's two reward tracks, each milestone's reward for a class and faction, and
///   the day's Good contract (genesis_prime/character/reward/contract_track,
///   genesis_prime/character/reward/good_contract).
/// - HousingMapInfo, HousingNeighborhoodInfo and HousingPropertyInfo, with World: the housing
///   property a character's residence stands on (genesis_prime/character/residence/skyplot_property).
/// - HousingPlotInfo, HousingPlugItem and HousingBuild: the plots of that property and the build
///   its house plot's plug gives (genesis_prime/character/residence/skyplot_plots).
/// - HousingResidenceInfo and HousingContributionInfo, with WorldLocation2: the parts and the
///   price of each house design (genesis_prime/character/residence/house_design).
/// - WorldSocket, with World: where the house plot lies, which a house's two places are moved
///   to (genesis_prime/character/residence/house_design).
/// - HousingDecorInfo, ColorShift and HousingDecorLimitCategory: the decor the client's catalogue
///   lists, its price, the colours a decor may be given and how many of a kind may be placed
///   (genesis_prime/character/residence/decor).
/// - HookAsset: the model a decor's hook draws, which says whether its prop's unit claims it
///   (genesis_prime/character/residence/decor_prop).
/// - ResourceConversion and ResourceConversionGroup: the conversions a creature's window offers
///   and those that need none (genesis_prime/character/item/conversion).
/// - World: the worlds a map can run in, each of which gets a term of its spawns
///   (genesis_prime/shared/creature/spawn), and the worlds a `!go` may name
///   (genesis_prime/character/chat/dev_command).
/// - TaxiNode: which flight path node a creature opens, whether the node is open to a player
///   and whether its faction fits (genesis_prime/character/taxi_unlock).
/// - TaxiRoute: the route each id of a flight purchase names (genesis_prime/character/flight_purchase).
/// - WorldLocation2: the start places (genesis_prime/data/world/start_place).
/// - InputAction: the actions a key set may bind (genesis_prime/character/keys/keys).
/// - WorldZone: the top zone of each zone (genesis_prime/shared/player/top_zone).
/// - GuildStandardPart: the parts a new guild's standard may name (genesis_prime/character/guild/founding).
/// - MatchingGameMap and MatchingGameType: the dungeon, match type and level range of each map
///   the group finder's queue names (genesis_prime/character/group/finder).
/// - ActionBarShortcutSet: the slots of the pet bars (genesis_prime/unit/summon/summoned_unit).
pub fn entries() -> List(store.Entry) {
  [
    account_currency_type.entry(),
    account_item.entry(),
    achievement.entry(),
    achievement_category.entry(),
    achievement_checklist.entry(),
    action_bar_shortcut_set.entry(),
    action_slot_prereq.entry(),
    bind_point.entry(),
    bug_subcategory.entry(),
    cc_state_additional_data.entry(),
    cc_states.entry(),
    challenge.entry(),
    challenge_tier.entry(),
    character_creation.entry(),
    chat_channel.entry(),
    class.entry(),
    client_side_interaction.entry(),
    character_customization.entry(),
    character_customization_label.entry(),
    character_customization_selection.entry(),
    character_title.entry(),
    communicator_messages.entry(),
    creature2.entry(),
    creature2_arche_type.entry(),
    creature2_difficulty.entry(),
    creature2_display_group_entry.entry(),
    creature2_display_info.entry(),
    creature2_outfit_group_entry.entry(),
    creature2_override_properties.entry(),
    creature2_resist.entry(),
    creature2_tier.entry(),
    creature_level.entry(),
    currency_type.entry(),
    customization_parameter.entry(),
    customization_parameter_map.entry(),
    daily_login_reward.entry(),
    dye_color_ramp.entry(),
    eldan_augmentation.entry(),
    eldan_augmentation_category.entry(),
    entitlement.entry(),
    episode.entry(),
    episode_quest.entry(),
    faction2.entry(),
    faction2_relationship.entry(),
    game_formula.entry(),
    generic_unlock_entry.entry(),
    generic_unlock_set.entry(),
    guild_perk.entry(),
    guild_standard_part.entry(),
    color_shift.entry(),
    hook_asset.entry(),
    housing_build.entry(),
    housing_contribution_info.entry(),
    housing_decor_info.entry(),
    housing_decor_limit_category.entry(),
    housing_map_info.entry(),
    housing_neighborhood_info.entry(),
    housing_plot_info.entry(),
    housing_plug_item.entry(),
    housing_property_info.entry(),
    housing_residence_info.entry(),
    input_action.entry(),
    instance_portal.entry(),
    item2.entry(),
    item2_category.entry(),
    item2_family.entry(),
    item2_type.entry(),
    item_budget.entry(),
    item_color_set.entry(),
    item_display.entry(),
    item_display_source_entry.entry(),
    item_proficiency.entry(),
    item_quality.entry(),
    item_random_stat.entry(),
    item_rune_instance.entry(),
    item_set.entry(),
    item_set_bonus.entry(),
    item_slot.entry(),
    item_special.entry(),
    item_stat.entry(),
    level_differential_attribute.entry(),
    loot_pinata_info.entry(),
    matching_game_map.entry(),
    matching_game_type.entry(),
    path_episode.entry(),
    path_explorer_activate.entry(),
    path_explorer_area.entry(),
    path_explorer_node.entry(),
    path_level.entry(),
    path_mission.entry(),
    path_reward.entry(),
    path_settler_sheriff.entry(),
    path_soldier_activate.entry(),
    path_soldier_assassinate.entry(),
    path_soldier_event.entry(),
    path_soldier_event_wave.entry(),
    path_soldier_swat.entry(),
    periodic_quest_group.entry(),
    periodic_quest_set.entry(),
    periodic_quest_set_category.entry(),
    positional_requirement.entry(),
    prerequisite.entry(),
    public_event.entry(),
    public_event_objective.entry(),
    quest2.entry(),
    quest2_difficulty.entry(),
    quest2_reward.entry(),
    quest_direction.entry(),
    quest_direction_entry.entry(),
    quest_objective.entry(),
    race.entry(),
    resource_conversion.entry(),
    resource_conversion_group.entry(),
    reward_property.entry(),
    reward_property_premium_modifier.entry(),
    reward_rotation_content.entry(),
    reward_rotation_essence.entry(),
    reward_track.entry(),
    reward_track_rewards.entry(),
    salvage.entry(),
    salvage_exception.entry(),
    spell4.entry(),
    spell4_aoe_target_constraints.entry(),
    spell4_base.entry(),
    spell4_cc_conditions.entry(),
    spell4_conditions.entry(),
    spell4_effects.entry(),
    spell4_group_list.entry(),
    spell4_stack_group.entry(),
    spell4_target_angle.entry(),
    spell4_target_mechanics.entry(),
    spell4_telegraph.entry(),
    spell4_thresholds.entry(),
    spell4_tier_requirements.entry(),
    spell4_valid_targets.entry(),
    spell_cool_down.entry(),
    spell_level.entry(),
    spell_phase.entry(),
    target_group.entry(),
    taxi_node.entry(),
    taxi_route.entry(),
    telegraph_damage.entry(),
    tradeskill.entry(),
    tradeskill_achievement_reward.entry(),
    tradeskill_additive.entry(),
    tradeskill_bonus.entry(),
    tradeskill_harvesting_info.entry(),
    tradeskill_material.entry(),
    tradeskill_schematic2.entry(),
    tradeskill_talent_tier.entry(),
    tradeskill_tier.entry(),
    unit_property2.entry(),
    unit_vehicle.entry(),
    world.entry(),
    world_location2.entry(),
    world_socket.entry(),
    world_zone.entry(),
    xp_per_level.entry(),
  ]
}

/// The entries only the content load reads (genesis_prime/root/content/content), listed apart
/// from `entries` so that they are read beside the server's tables on the caller's
/// heap and the server's tables hold only what its rules read:
/// - Creature2OutfitInfo: the outfit of a spawn (genesis_prime/shared/creature/spawn).
/// - Tutorial: the category of each row a zone's welcome names
///   (genesis_prime/shared/player/zone_welcome).
/// - Spline2 and Spline2Node: the splines the route book is built from, read once at the load
///   (genesis_prime/shared/creature/creature_route_book) and the flight book
///   (genesis_prime/shared/flight/flight_book); the books are what play reads, so the
///   380,576 node rows are not held for the life of the VM.
/// - StoreDisplayInfo: the display an item store tile names, which the load checks
///   (genesis_prime/character/item_store/store_catalog). Kept apart so that a recording's
///   table digest does not change.
pub fn content_entries() -> List(store.Entry) {
  [
    creature2_outfit_info.entry(),
    spline2.entry(),
    spline2_node.entry(),
    tutorial.entry(),
    store_display_info.entry(),
  ]
}

/// The content-only tables, read beside the server's own `tables` on the
/// caller's heap, so the content load reads the creature tables already loaded
/// and loads nothing twice. Nothing is stored, so there is nothing to unload.
pub fn load_content_tables(
  over tables: store.Tables,
  from folder: String,
) -> Result(store.Tables, store.LoadError) {
  store.read_more(over: tables, from: folder, entries: content_entries())
}

/// Loads the server's tables under the server's own key, the same in every
/// run, from the folder that holds the client's extracted `.tbl` files: each
/// table of `entries`, the rows the server requires, and the values built once
/// from them. The load of the server's start and of a test that replays a
/// recording.
pub fn load(from folder: String) -> Result(store.Tables, store.LoadError) {
  store.load_for_server(
    from: folder,
    entries: entries(),
    requirements: requirement.all(),
    derivations: derivation.all(),
  )
}

/// The server's tables read from `folder` on the caller's heap, stored under
/// no key, for a test that reads the server's tables from planted files.
pub fn read(from folder: String) -> Result(store.Tables, store.LoadError) {
  store.read(
    from: folder,
    entries: entries(),
    requirements: requirement.all(),
    derivations: derivation.all(),
  )
}
