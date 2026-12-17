//// The tables the server loads at its start (`genesis_prime/data/table/loader/
//// server_table`). Expected values are these.
//// - The list: the tables the server's rules read, each with a committed fixture file. Of the client's 384,
////   the BindPoint table (the bind points a character may hold and a terminal names,
////   `genesis_prime/character/bind_point_held` and `genesis_prime/shared/creature/bind_creature`),
////   the Creature2 table with its ArcheType, Difficulty, DisplayGroupEntry,
////   DisplayInfo, OutfitGroupEntry, OverrideProperties, Resist and Tier, with
////   InstancePortal and PathMission
////   (`genesis_prime/shared/creature/spawn`),
////   CharacterCreation (the create request's row, the Novice set), CharacterCustomization,
////   CharacterCustomizationLabel (the look's rows and labels),
////   CustomizationParameter and CustomizationParameterMap (the bone counts),
////   WorldLocation2 (the start places), GameFormula and XpPerLevel (the
////   starting level and the item formulas), ChatChannel and WorldZone (chat),
////   and Item2, Item2Category, Item2Family, Item2Type, ItemSlot, Spell4,
////   SpellLevel and CreatureLevel (the Novice loadout,
////   `genesis_prime/shared/item/loadout`), with ItemDisplay and ItemDisplaySourceEntry
////   (what a worn item is drawn with, `genesis_prime/shared/item/worn_visual`), and
////   Quest2 and QuestObjective (the quests a saved log names and their
////   objective slots, `genesis_prime/character/quest/quest_log`), and
////   RewardPropertyPremiumModifier (the bag and bank slots of a signature
////   tier, `genesis_prime/shared/item/reward_property`), CurrencyType (the cap of a
////   currency, `genesis_prime/character/item/currency`), AccountCurrencyType (the account
////   currencies a quest reward may add to,
////   `genesis_prime/character/quest/quest_account_currency_reward`), RewardRotationEssence (the
////   account currencies a rotation essence reward may give and the level each needs,
////   `genesis_prime/character/quest/rotation_essence_reward`), RewardRotationContent (the
////   contents of type 2 a rotation lists, `genesis_prime/character/reward/reward_rotation`), and TargetGroup (the groups of
////   units a kill objective counts, `genesis_prime/data/world/target_group`), and
////   Quest2Reward (the rewards of a quest a turn-in gives,
////   `genesis_prime/character/quest/quest_turn_in`), and Quest2Difficulty and
////   LevelDifferentialAttribute (the multipliers of a quest's experience and credits,
////   `genesis_prime/character/quest/quest_turn_in`), and CommunicatorMessages (the rows that deliver a
////   quest over the communicator), Faction2 and Faction2Relationship (the levels of one faction
////   toward another, `genesis_prime/shared/unit/faction_level`), and TradeskillTier (the tradeskill
////   and tier a type 19 prerequisite compares, `genesis_prime/shared/quest/prerequisite`), and
////   Tradeskill (the tradeskills a trainer may teach, `genesis_prime/character/tradeskill/tradeskill_book`),
////   and DailyLoginReward and AccountItem (the item each login day gives and whether the account
////   keeps it, `genesis_prime/character/daily_login`),
////   and PathLevel (the path level a total experience reaches, `genesis_prime/character/path_gain`),
////   and HousingPlotInfo, HousingPlugItem and HousingBuild (the plots of the Skyplot property
////   and the build its house plot's plug gives, `genesis_prime/character/residence/skyplot_plots`)
////   and Salvage and SalvageException (the items the client sends a salvage request for,
////   `genesis_prime/character/loot_bag`), and CharacterTitle (the titles a grant may give, those with no lifetime, and the ones
////   an entry list leaves out, `genesis_prime/character/title_grant`)
////   and Challenge and ChallengeTier (the challenges the Challenge log lists for a zone and the
////   tiers each names, `genesis_prime/character/challenge/challenge`)
////   are the ones a rule reads today.
//// - The load: one file for each table of the list and no other is read, the
////   rows the rules follow are required, and a missing row fails the load. The
////   load runs in a fresh node, since it is under the server's own key, which
////   a load in the test node would take from the tests that hold it.

import genesis_prime/data/message/item_visual.{ItemVisual}
import genesis_prime/data/table/customization_parameter
import genesis_prime/data/table/customization_parameter_map
import genesis_prime/data/table/id.{CharacterCustomizationLabelId, RaceId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{LookEntry}
import genesis_prime/root/table_loader/server_table
import genesis_prime/shared/item/appearance
import gleam/list
import gleam/result
import gleam/string
import simplifile
import support/fixture_tables
import support/fresh_node
import support/planted_table
import tools/owned_test
import unitest

pub fn the_servers_tables_are_those_its_rules_read_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("registry")
  assert list.map(server_table.entries(), fn(entry) {
      table_store.schema(entry).table
    })
    |> list.sort(string.compare)
    == [
      "AccountCurrencyType",
      "AccountItem",
      "Achievement",
      "AchievementChecklist",
      "ActionSlotPrereq",
      "BindPoint",
      "CCStateAdditionalData",
      "CCStates",
      "Challenge",
      "ChallengeTier",
      "CharacterCreation",
      "CharacterCustomization",
      "CharacterCustomizationLabel",
      "CharacterTitle",
      "ChatChannel",
      "Class",
      "CommunicatorMessages",
      "Creature2",
      "Creature2ArcheType",
      "Creature2Difficulty",
      "Creature2DisplayGroupEntry",
      "Creature2DisplayInfo",
      "Creature2OutfitGroupEntry",
      "Creature2OverrideProperties",
      "Creature2Resist",
      "Creature2Tier",
      "CreatureLevel",
      "CurrencyType",
      "CustomizationParameter",
      "CustomizationParameterMap",
      "DailyLoginReward",
      "EldanAugmentation",
      "EldanAugmentationCategory",
      "Episode",
      "EpisodeQuest",
      "Faction2",
      "Faction2Relationship",
      "GameFormula",
      "GenericUnlockEntry",
      "GenericUnlockSet",
      "HousingBuild",
      "HousingMapInfo",
      "HousingNeighborhoodInfo",
      "HousingPlotInfo",
      "HousingPlugItem",
      "HousingPropertyInfo",
      "InstancePortal",
      "Item2",
      "Item2Category",
      "Item2Family",
      "Item2Type",
      "ItemBudget",
      "ItemDisplay",
      "ItemDisplaySourceEntry",
      "ItemProficiency",
      "ItemRandomStat",
      "ItemSlot",
      "ItemSpecial",
      "ItemStat",
      "LevelDifferentialAttribute",
      "LootPinataInfo",
      "PathEpisode",
      "PathLevel",
      "PathMission",
      "PathSoldierActivate",
      "PeriodicQuestGroup",
      "PositionalRequirement",
      "Prerequisite",
      "Quest2",
      "Quest2Difficulty",
      "Quest2Reward",
      "QuestDirection",
      "QuestDirectionEntry",
      "QuestObjective",
      "Race",
      "RewardProperty",
      "RewardPropertyPremiumModifier",
      "RewardRotationContent",
      "RewardRotationEssence",
      "RewardTrack",
      "RewardTrackRewards",
      "Salvage",
      "SalvageException",
      "Spell4",
      "Spell4AoeTargetConstraints",
      "Spell4Base",
      "Spell4CCConditions",
      "Spell4Conditions",
      "Spell4Effects",
      "Spell4GroupList",
      "Spell4StackGroup",
      "Spell4TargetAngle",
      "Spell4TargetMechanics",
      "Spell4Telegraph",
      "Spell4Thresholds",
      "Spell4TierRequirements",
      "Spell4ValidTargets",
      "SpellCoolDown",
      "SpellLevel",
      "SpellPhase",
      "TargetGroup",
      "TelegraphDamage",
      "Tradeskill",
      "TradeskillMaterial",
      "TradeskillSchematic2",
      "TradeskillTier",
      "UnitProperty2",
      "World",
      "WorldLocation2",
      "WorldZone",
      "XpPerLevel",
    ]
    as "the tables the server's rules read: the level each action bar slot opens at (ActionSlotPrereq, read by `limited_action_set`), the create request's row, the look, the bone counts, the start places, the zones' top zones, the starting level, the Novice loadout's gear, what it is drawn with, abilities and health, the stages of an ability's taps and charge levels, the spell groups and stack groups of the spells that last on a unit, whether an ability's caster may be dead (Spell4.spell4ConditionsIdCaster), how far off the caster's facing a press at a player may stand (Spell4TargetAngle, read by `spell_plan`), the training creatures' rows, what each spell strikes, the hit rule's formulas and bases, the prerequisites that gate a spell's resource gains, a Proxy's child and a creature attack's effects, the arcs a position condition names, the episodes, the quests of each and the periodic groups whose rules the accept check reads (Episode, EpisodeQuest, PeriodicQuestGroup, read by `quest`), the quests and their objectives a saved quest log is checked against (Quest2 and QuestObjective, read by the quest log at a load and a login, and by a prerequisite's quest conditions at a load), whether a type 28 objective is a checklist (PathSoldierActivate), the hit radius of each playable race (Race.hitRadius), the cap of each currency other than credits and Renown (CurrencyType.capAmount, read by `currency`), the account currencies a quest reward may add to (AccountCurrencyType, read by `quest_account_currency_reward`), and the tables an equip check reads (ItemProficiency for an item category's proficiency mask and ItemSpecial for the prerequisite a special gives), the premium rows that give a signature tier its bag and bank slots (RewardPropertyPremiumModifier, read by `reward_property`), the groups of units a kill objective counts (TargetGroup, read by `target_group`), the rewards of a quest and the multipliers of its experience and credits (Quest2Reward, Quest2Difficulty and LevelDifferentialAttribute, read by `quest_turn_in`), the chest creature of each loot's pickup unit (LootPinataInfo, read by `pinata_look`), and the budget and stat rows an item's properties come from (ItemBudget and ItemStat, read by `item_property`), the rows a random-stat entry may pick by group (ItemRandomStat, read by `random_stat` and `item_property`), and the schematic whose output item a made-item objective counts (TradeskillSchematic2, read by `objective`),, the places a checklist objective counts the unit under (QuestDirection and QuestDirectionEntry, read by `place_objective`), and the aim of the spell a cast-a-spell objective gives as a button (Spell4TargetMechanics.targetType, read by `shortcut_spell`), and the states whose flags stop a creature moving (CCStates, read by `crowd_control.stopping_mask`), and the worlds a `!go` may name (World, read by `dev_command`), and the level each ability tier needs (Spell4TierRequirements, read by `spell_tier`), and the reward tracks and their milestone rewards that the Contracts window shows (RewardTrack and RewardTrackRewards), and the tradeskill and tier a type 19 prerequisite compares (TradeskillTier, read by `prerequisite`), and the tradeskills a trainer may teach (Tradeskill, read by `tradeskill_book`), and the essences a rotation essence quest reward may give (RewardRotationEssence, read by `rotation_essence_reward`), the contents the rotation lists them under (RewardRotationContent, read by `reward_rotation`), and the path episode a zone gives a character of a path (PathEpisode, read by `path_log`), and the quests each type 6 achievement lists (AchievementChecklist, read by `achievement_earn`), and the housing property a character's residence stands on (HousingMapInfo, HousingNeighborhoodInfo and HousingPropertyInfo, read by `skyplot_property`), and the path level a total experience reaches (PathLevel, read by `path_gain`), and the item each login day gives and whether the account keeps it (DailyLoginReward and AccountItem, read by `daily_login`)"
  // The second source: the committed fixture holds a file for each table the server loads.
  let assert Ok(present) = simplifile.read_directory(fixture_tables.folder)
    as "the fixture's folder is readable"
  list.each(server_table.entries(), fn(entry) {
    let file = table_store.schema(entry).file
    assert list.contains(present, file <> ".tsv")
      as {
        file
        <> ": the committed fixture holds a file for each table the server loads"
      }
  })
}

/// Runs a function of this module in a fresh node, which must return.
fn in_a_fresh_node(function: String) -> Nil {
  fresh_node.must_return(
    module: "root@table_loader@server_table_test",
    function:,
  )
}

/// Loads a folder of the committed fixture files of the server's tables, with
/// the server's own load, and reads the appearance index the load built.
pub fn fixture_load() -> Nil {
  use folder <- planted_table.in_folder(fixture_tables.server_files())
  let assert Ok(tables) = server_table.load(from: folder)
    as "a folder with a file for each of the server's tables and no other loads"
  let visuals =
    appearance.body_visuals(
      index: appearance.index(tables:),
      race_id: RaceId(1),
      sex: 0,
      faction_id: 167,
      look: [
        LookEntry(label: CharacterCustomizationLabelId(2), value: 1),
        LookEntry(label: CharacterCustomizationLabelId(22), value: 1),
      ],
    )
  assert visuals
    == [ItemVisual(slot: 25, display_id: 135, item_color_set_id: 0, dye: 0)]
    as "CharacterCustomization row 2 (race 1, gender 0, slot 25, display 135, labels 22 = 1 and 2 = 1; label 22 is faction 167's): an Exile human male shows display 135 in slot 25, from the index the load built"
}

pub fn the_server_load_reads_the_committed_fixture_files_test() -> Nil {
  use <- owned_test.run(60_000)
  in_a_fresh_node("fixture_load")
}

/// Loads the committed fixture files of the server's tables but for
/// CustomizationParameter's.
pub fn load_without_the_parameter_file() -> Nil {
  let files =
    list.filter(fixture_tables.server_files(), fn(file) {
      file.0 != customization_parameter.schema.file
    })
  use folder <- planted_table.in_folder(files)
  assert server_table.load(from: folder)
    == Error(table_store.TableFileUnreadable(
      file: "CustomizationParameter",
      reason: simplifile.Enoent,
    ))
    as "the server's load fails on a folder without a file of its list, naming the file"
}

pub fn a_folder_without_the_customization_parameter_file_is_refused_naming_it_test() -> Nil {
  use <- owned_test.run(60_000)
  in_a_fresh_node("load_without_the_parameter_file")
}

pub fn the_servers_load_refuses_a_map_naming_a_missing_parameter_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok([_, _, _, _, planted_table.Integer(parameter_id), ..]) =
    list.first(fixture_tables.committed_rows(customization_parameter_map.schema))
    as "a committed CustomizationParameterMap row holds customizationParameterId fifth"
  let files =
    list.key_set(
      fixture_tables.server_files(),
      customization_parameter.schema.file,
      planted_table.file(
        customization_parameter.schema,
        planted_table.without(
          rows: fixture_tables.committed_rows(customization_parameter.schema),
          ids: [parameter_id],
        ),
      ).1,
    )
  use folder <- planted_table.in_folder(files)
  assert server_table.read(from: folder)
    == Error(table_store.RowMissing(
      from_table: "CustomizationParameterMap",
      column: "customizationParameterId",
      to_table: "CustomizationParameter",
      id: parameter_id,
    ))
    as "the server's load fails on a CustomizationParameterMap row that names a CustomizationParameter row the table lacks, naming it"
}

pub fn a_load_without_a_type_2_rotation_content_row_fails_the_load_naming_the_table_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's RewardRotationContent rows 41 to 44 are `contentTypeEnum` 2, the type the
  // quest reward window asks for (`opcode.0x7cc`), and no other row is. Without them the server
  // has no content to list a rotation under.
  let assert Ok(without) =
    list.try_fold([41, 42, 43, 44], fixture_tables.rows(), fn(rows, id) {
      fixture_tables.remove(rows:, table: "RewardRotationContent", id:)
    })
    |> result.map_error(fixture_tables.describe)
    as "the fixture holds the RewardRotationContent rows 41 to 44"
  let assert Error(table_store.DerivationFailed(name:, reason:)) =
    fixture_tables.load(rows: without)
    as "a load with no type 2 rotation content fails in the derivation that reads it"
  assert name == "RotationContents"
    as "the failed derivation is the one that reads the rotation contents"
  assert string.contains(reason, "RewardRotationContent")
    as { "the reason names the table, it is: " <> reason }
  assert string.contains(reason, "contentTypeEnum 2")
    as { "the reason names the type, it is: " <> reason }
}
