//// What events earn of a character's achievements: the entries they tick, count and complete
//// (`earned_by`), the titles and recipes a completed one names (`titles_of`, `rewards_of`), and
//// the index of the client's rows both read, built once when the tables load (`derivation`).
////
//// ```
//// events ─▶ the slots and counted rows that name them (the index)
////    per achievement, in ascending id, once for the whole batch:
////       skip a guild row, a complete entry, a slot already set
////       gate: Achievement.prerequisiteId, prerequisiteIdServer, the slot's own
////       tick the bits or count in word A; all met ─▶ the entry is complete, with the time
////    each achievement completed is an event of the next round (a meta)
//// ```
////
//// For every type: the client replaces an entry whole (`opcode.0xae`, `opcode.0xaf`) and adds the
//// points of each entry whose time is not 0, so a change holds every bit set so far, a batch gives
//// one change per achievement and a complete entry is never changed again. A guild row (flags bit
//// 4) is refused, as the server holds no guild's list; a hidden row (flags bit 2) ticks like any
//// other. The client holds no rule for what raises an achievement's progress, so which event
//// raises each type is a guess of this server.
////
//// The types, each with its evidence on the constant or the `Meaning` named:
//// - 1: kills of the creature `objectId` (`kill_counter_type`).
//// - 2: kills of a creature the TargetGroup `objectId` holds (`group_counter_type`).
//// - 3: distinct completed quests that cannot be taken again (`QuestsDone`).
//// - 5: a checklist of creatures, ticked by a kill (`creature_checklist_type`).
//// - 6: a checklist of quests, ticked by completing one (`quest_checklist_type`).
//// - 7: a checklist of achievements, ticked by one completing (`meta_checklist_type`).
//// - 8: a checklist of zones, ticked by a report of one or of a zone inside it (`zone_checklist_type`).
//// - 9: a checklist of items, ticked by gaining one (`item_gain_checklist_type`).
//// - 12: two rows only, each earned by the kill of a start zone's last boss (`last_bosses`).
//// - 15 and 82: uses of the creature `objectId` (`UsesObject`).
//// - 16: a checklist of creatures, ticked by the player's use of one (`use_checklist_type`).
//// - 35: crafts that made the item `objectId` (`MakesObject`).
//// - 37: the TradeskillTier `objectId`, held by an active tradeskill (`HoldsTier`).
//// - 40: a checklist of items, ticked by crafting one (`item_craft_checklist_type`).
//// - 42: the reputation level `objectIdAlt` with the faction `objectId` (`standing_type`).
//// - 44: a checklist of recipes, ticked by learning one (`schematic_checklist_type`).
//// - 45: distinct completed quests of the checklist (`QuestsListed`).
//// - 54: the character's level at `value` (`level_type`).
//// - 57: a public event won, a dungeon's with the row's medal or a better one (`WinsEvent`).
//// - 62 and 63: the completed path missions of the character's path, all of them or those of one
////   mission type (`PathTotal`, `KindTotal`).
//// - 72: challenges completed (`CompletesChallenges`).
//// - 76: crafts that made an item of the checklist (`MakesListed`).
//// - 80: a checklist of items, ticked by consuming one (`item_use_checklist_type`).
//// - 101: a checklist of taxi nodes, ticked by one the client shows open (`taxi_checklist_type`).
//// - 104: a checklist of emotes used at creatures (`emote_checklist_type`).
//// - 106, 107, 108 and 109: a guild or circle joined, a group joined, a friend added and a neighbour
////   gained (`JoinsGuild`, `JoinsGroup`, `AddsFriend`, `GainsNeighbour`).
//// - 113: decor bought (`BuysDecor`).
//// - 130, 131 and 133: contracts turned in, of a level, of a side or any (`ContractsOfQuality`,
////   `ContractsOfSide`, `Contracts`).

import genesis_prime/character/quest/quest
import genesis_prime/character/quest/quest_log
import genesis_prime/character/title_grant
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/table/achievement
import genesis_prime/data/table/achievement_category
import genesis_prime/data/table/achievement_checklist.{type AchievementChecklist}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/faction2
import genesis_prime/data/table/id.{
  AchievementId, Creature2Id, Faction2Id, Item2Id, PublicEventId, Quest2Id,
  TaxiNodeId, TradeskillSchematic2Id, TradeskillTierId, WorldZoneId,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event
import genesis_prime/data/table/quest2
import genesis_prime/data/table/taxi_node
import genesis_prime/data/table/tradeskill
import genesis_prime/data/table/tradeskill_achievement_reward
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/data/table/world_zone
import genesis_prime/data/world/event_medal
import genesis_prime/data/world/target_group
import genesis_prime/platform/store/store
import genesis_prime/shared/player/achievement_book
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/set

/// The type of the achievements that count kills of a creature: class 0 for the client
/// (`ClassifyAchievementType` `0x1406428d0`), so they have no checklist row; the needed count is
/// `Achievement.value` (`0x14048c320`) and the progress word A (`0x14048c3d0`). The index holds a
/// row of value 0 or 1 as one slot at bit 0, which one kill completes with word A 1, and a row of
/// a value over 1 as a counted row. That a kill ticks it, and that a value of 0 counts as one
/// kill (bezgelor reads it so), are guesses of this server: the achievement's text ("You killed
/// ...", the creature token equal to the objectId) is the lead.
const kill_counter_type = 1

/// The type of the achievements that count creatures killed that a TargetGroup holds: class 0
/// like type 1, the need `value`, the progress word A. A creature killed that the group of
/// `objectId` holds (`target_group.holds`, which reads the creature as a unit) is one event; the
/// rows with objectId 0 name no group and are not held. That a kill counts, as one event, is a
/// guess of this server: all 90 retail texts of type 2 rows read Kill, Defeat or Destroy, and
/// bezgelor maps type 2 to kills only, so a creature used counts no type 2 row.
const group_counter_type = 2

/// The type of the achievements that a level completes (class 8 for the client: it reads the
/// character's own level against `value`, and not word A, `GetNumCompleted` `0x14048c3d0`). The
/// server completes the row, with word A 1, when the level reaches the need; that this event is
/// the character's own is a guess of this server.
const level_type = 54

/// The type of the achievements that a reputation level with a faction completes (class 4): the
/// client reads the character's reputation with the Faction2 `objectId` against the threshold of
/// the level `objectIdAlt`, the row's need and not `value` (`GetNumNeeded` `0x14048c320` calls
/// `0x1407a2950`), and not word A. The server compares levels, the standing's (`ReputationToLevel`
/// `0x1407a2a00`, `faction_level.of_reputation`) against objectIdAlt. That equals the client's
/// comparison only for objectIdAlt 6 to 10: `0x1407a2950` returns the constants at `0x140b7a2d0`
/// to `0x140b7a2e0` for 0 to 4, and 0 for 5 and any other level. All 26 real rows have objectIdAlt
/// 10 (threshold 32000, level 10), and a test holds them to it.
const standing_type = 42

/// The type of the achievements that are checklists of quests.
const quest_checklist_type = 6

/// The type of the achievements that are checklists of creatures killed. That a kill ticks a slot
/// is a guess of this server (bezgelor's `kill_creature` in `achievement_types.ex` is the lead).
const creature_checklist_type = 5

/// The type of the achievements that are checklists of zones entered. That entering a zone ticks
/// a slot is a guess of this server (bezgelor's `enter_zone` is the lead).
const zone_checklist_type = 8

/// The type of the achievements that are checklists of creatures used. That using a creature
/// ticks a slot is a guess of this server (bezgelor's `use_creature` is the lead).
const use_checklist_type = 16

/// The type of the achievements that are checklists of recipes learned: class 5 for the client,
/// so a row of objectId 0 is kept, and the row's name text plays no part
/// (`Achievement.type44.checklist` in `client-facts.toml`). That learning a recipe ticks a slot
/// is a guess of this server.
const schematic_checklist_type = 44

/// The type of the achievements that are checklists of achievements (a meta): class 1 for the
/// client, so a row of objectId 0 is dropped. An achievement that completes ticks the slot of
/// each meta that lists it, in the same batch (`cascade`), under the meta's own gate; one
/// completed before the server counted the meta ticks it at the next judging. That a completed
/// achievement ticks its meta, in the batch that completes it, are guesses of this server.
const meta_checklist_type = 7

/// The type of a checklist of items gained: class 1, so a row whose objectId is 0 is dropped
/// (`BuildAchievementRecords` `0x1406431b0`). A slot is taken to name an Item2 row, which is
/// open: the client first looks the item up in its item cache (`FUN_140444550` on
/// `DAT_140c658f0`, filled by the loader `0x1404422f0`) and counts the slot only when the cache
/// holds it, and which Item2 rows the loader leaves out is not read. A gain is a step that raises
/// the stacks of an Item2 held, a craft's made item among them and none of its materials, and an
/// item held at a judging counts as one. That a gain ticks a slot is a guess of this server.
const item_gain_checklist_type = 9

/// The type of a checklist of items used up, built and named as type 9 is. A use is a spend or a
/// generic unlock that takes the item. That a use ticks a slot is a guess of this server.
const item_use_checklist_type = 80

/// The type of the achievements that are checklists of items crafted: class 5 for the client, so
/// a row of objectId 0 is kept, and its slot is named through the item cache as a type 9 slot is
/// (`NameAchievementChecklistSlot` `0x14048c100`).
const item_craft_checklist_type = 40

/// The type of a checklist of taxi nodes: each slot's objectId is a TaxiNode
/// (`Achievement.type101.slots`).
const taxi_checklist_type = 101

/// The type of a checklist of emotes used at creatures: a slot's objectId is the creature and its
/// objectIdAlt the emote (`AchievementChecklist.type104.objectIdAlt`). The client tests no range
/// for an aimed emote (`opcode.0x37e.target`), and the server tests none, a marked guess.
const emote_checklist_type = 104

/// The achievements of type 12 that the kill of a start zone's last boss earns, each with the
/// Creature2 id of the boss: 1296 with the Dominion Ultrabot and 1730 with the Megatech Warbot.
/// Their rows name no object, and the pairs are marked guesses of the server after their texts
/// (localized texts 218834 and 249236).
const last_bosses = [#(1296, 12_526), #(1730, 31_792)]

/// The publicEventTypeEnum of a dungeon (`0x140687d40`).
const dungeon_event_type = 1

/// What the object of a checklist slot names.
type SlotObject {
  NamesKilledCreature
  NamesUsedCreature
  NamesZone
  NamesSchematic
  NamesQuest
  NamesAchievement
  NamesGainedItem
  NamesUsedItem
  NamesCraftedItem
  NamesTaxiNode
  NamesEmote
}

/// The achievement types that a slot ticks, each with what its slot names.
const slot_types = [
  #(creature_checklist_type, NamesKilledCreature),
  #(use_checklist_type, NamesUsedCreature),
  #(zone_checklist_type, NamesZone),
  #(schematic_checklist_type, NamesSchematic),
  #(quest_checklist_type, NamesQuest),
  #(meta_checklist_type, NamesAchievement),
  #(item_gain_checklist_type, NamesGainedItem),
  #(item_use_checklist_type, NamesUsedItem),
  #(item_craft_checklist_type, NamesCraftedItem),
  #(taxi_checklist_type, NamesTaxiNode),
  #(emote_checklist_type, NamesEmote),
]

/// What word A of a row counts or holds, for the types the client names no event for: the types,
/// their objects and their checklists are the tables'; which event raises each is the server's
/// guess from the achievements' own text.
type Meaning {
  /// The crafts that made the item `objectId`.
  MakesObject
  /// The crafts that made an item the achievement's checklist lists.
  MakesListed
  /// The uses of the creature `objectId`.
  UsesObject
  /// The TradeskillTier `objectId`, held by an active tradeskill: 1 once it is.
  HoldsTier
  /// The distinct completed quests the achievement's checklist lists.
  QuestsListed
  /// The distinct completed quests that cannot be taken again.
  QuestsDone
  /// The PublicEvent `objectId` won (`Achievement.type57.objectId`). A dungeon's row needs a
  /// medal of at least its objectIdAlt, so a better medal earns the lower ones too, a guess.
  /// Every other event's row of objectIdAlt 0 or 1 is met by any win, a marked guess
  /// (bezgelor's reading), and its rows of 2 or 3 are not counted.
  WinsEvent
  /// The completed path missions of the character's path (`Achievement.type62.path`): the path is
  /// the row's prerequisite's.
  PathTotal
  /// The completed path missions of the mission type `objectId` (`Achievement.type63.objectId`).
  /// The text of 4552 to 4554 also names Specimen Survey, another type: counting their objectId
  /// alone is a guess (`Achievement.type63.objectId.specimen_survey`).
  KindTotal
  /// Challenges completed, each time one completes (`Achievement.type72.repeats`).
  CompletesChallenges
  /// A guild or circle joined: `objectId` is its guild type, 1 a guild and 2 a circle
  /// (`Achievement.type106.objectId`).
  JoinsGuild
  /// A group joined (`Achievement.plain_counts`).
  JoinsGroup
  /// A friend added (`Achievement.plain_counts`).
  AddsFriend
  /// A neighbour gained (`Achievement.type109`).
  GainsNeighbour
  /// Decor bought (`Achievement.plain_counts`).
  BuysDecor
  /// Contracts turned in of the quality `objectId` (`Achievement.type130.objectId`).
  ContractsOfQuality
  /// Contracts turned in of the contract type `objectId` (`Achievement.type131.objectId`).
  ContractsOfSide
  /// Contracts turned in (`Achievement.type133.objectId`).
  Contracts
}

/// The rule of each such type.
const meanings = [
  #(3, QuestsDone),
  #(15, UsesObject),
  #(35, MakesObject),
  #(37, HoldsTier),
  #(45, QuestsListed),
  #(57, WinsEvent),
  #(62, PathTotal),
  #(63, KindTotal),
  #(72, CompletesChallenges),
  #(76, MakesListed),
  #(82, UsesObject),
  #(106, JoinsGuild),
  #(107, JoinsGroup),
  #(108, AddsFriend),
  #(109, GainsNeighbour),
  #(113, BuysDecor),
  #(130, ContractsOfQuality),
  #(131, ContractsOfSide),
  #(133, Contracts),
]

/// The first bit of a checklist's word A that no slot has: the word holds 32 slots.
const slot_bit_limit = 32

/// One slot of a checklist that a subject fills: the achievement, its bit in word A and the
/// prerequisite of the checklist row. A slot is an AchievementChecklist row with a bit below 32,
/// the first row of its bit, as the client builds them (`BuildAchievementRecords` `0x1406431b0`):
/// types 5, 6, 7, 8, 9, 16 and 80 are class 1 (`ClassifyAchievementType` `0x1406428d0`) and drop a
/// row whose objectId is 0; types 40 and 44 are class 5 and keep it.
pub type Slot {
  Slot(achievement_id: Int, bit: Int, prerequisite_id: Int)
}

/// A row the gate could not read, so it ticked nothing: a prerequisite whose row is missing or
/// whose condition the server cannot read, which is not the same as a prerequisite not met.
pub type Unread {
  Unread(
    achievement_id: Int,
    achievement_type_id: Int,
    prerequisite_id: Int,
    failure: quest.PrerequisiteFailure,
  )
}

/// What a batch of subjects earns: the entries to save with their whole new words, in ascending
/// achievement id, and the rows the gate could not read.
pub type Earned {
  Earned(changes: List(store.HeldAchievement), unread: List(Unread))
}

/// An event or a state that a slot or a counted row waits for. The kinds are numbered apart in the
/// tables, so a bare id would name a slot of another kind.
pub type Subject {
  Quest(quest_id: Int)
  Creature(creature_id: Int)
  Zone(world_zone_id: Int)
  UsedCreature(creature_id: Int)
  Schematic(tradeskill_schematic2_id: Int)
  /// A creature killed, as a TargetGroup reads a unit: a type 2 row counts it when its group holds
  /// the unit.
  KilledUnit(unit: target_group.Unit)
  /// The level the character has reached: a type 54 row of this level or below is met.
  LevelReached(level: Int)
  /// The reputation level the character holds with a Faction2 after a gain: a type 42 row of this
  /// faction and a level at or below it is met.
  ReputationLevel(faction2_id: Int, level: Int)
  /// An achievement completed: a type 7 slot that names it is ticked.
  Achievement(achievement_id: Int)
  /// An item gained, by its Item2 row: a type 9 slot that names it is ticked.
  ItemGained(item2_id: Int)
  /// An item consumed, by its Item2 row: a type 80 slot that names it is ticked.
  ItemUsed(item2_id: Int)
  /// One craft that made an item, by the Item2 of its output. Two guesses of this server: a craft
  /// counts once, however many items it makes, and a row counts whether or not its parent tier
  /// (`achievementIdParentTier`, which the client links into the tree it draws,
  /// `BuildAchievementRecords` `0x1406431b0`) is complete.
  ItemCrafted(item2_id: Int)
  /// A tier an active tradeskill holds: a type 37 row of this tradeskill at this tier or below is
  /// met.
  TierReached(trade_skill_id: Int, tier: Int)
  /// A contract turned in, by its PeriodicQuestGroup's contractQualityEnum and contractTypeEnum:
  /// types 133, 130 and 131.
  ContractCompleted(quality: Int, contract_type: Int)
  /// A challenge completed: type 72. A repeat counts again, a guess
  /// (`Achievement.type72.repeats`).
  ChallengeCompleted
  /// A public event won with a medal: a type 57 row of this PublicEvent.
  EventWon(public_event_id: Int, medal: event_medal.Tier)
  /// A decor bought: type 113.
  DecorBought
  /// The character came to be in a guild or circle of this guild type: type 106.
  GuildJoined(guild_type: Int)
  /// The character came to be in a group: type 107.
  GroupJoined
  /// The character came to hold a friend: type 108.
  FriendAdded
  /// The character came to hold a neighbour: type 109.
  NeighbourGained
  /// The completed path missions of the character's path, all of them: a type 62 row's word A is
  /// this number.
  PathMissionsCompleted(completed: Int)
  /// The completed path missions of one pathMissionTypeEnum: a type 63 row's word A is this
  /// number.
  MissionKindCompleted(mission_type: Int, completed: Int)
  /// A TaxiNode the client shows as open: a type 101 slot.
  TaxiNodeOpen(taxi_node_id: Int)
  /// An emote used at a creature: a type 104 slot.
  EmotedAt(emote_id: Int, creature_id: Int)
}

/// What a counted row waits for: a creature a TargetGroup holds, killed; a kill of one
/// creature (a type 1 row of a value over 1); a level; a reputation level with a faction; a craft
/// that made one of some items; a use of a creature; a tier of a tradeskill; or completed
/// quests, of a list or any that cannot be taken again.
type Need {
  KillOf(creature_id: Int)
  InGroup(tree: target_group.Tree)
  LevelAtLeast(level: Int)
  StandingAtLeast(faction2_id: Int, level: Int)
  CraftOf(item2_ids: set.Set(Int))
  UseOf(creature_id: Int)
  /// A win of the PublicEvent with a medal of at least this number (`0x140687d40`).
  MedalAtLeast(public_event_id: Int, medal: Int)
  TierAtLeast(trade_skill_id: Int, tier: Int)
  QuestsAmong(quest_ids: set.Set(Int))
  LastingQuests
  /// One subject that names nothing but itself, counted each time.
  Occurs(subject: Subject)
  /// A contract of the quality and the side named; `None` asks nothing of it.
  ContractOf(quality: option.Option(Int), contract_type: option.Option(Int))
  MissionsDone
  MissionsDoneOfKind(mission_type: Int)
}

/// An achievement counted by events, not by a slot: it completes when its word A reaches
/// `count`. Word A counts one for each event that meets the need, except for the needs of
/// completed quests and path missions, where it is how many the state holds (`measured`).
type Counted {
  Counted(achievement_id: Int, count: Int, need: Need)
}

/// What the index holds counted rows under: the subject of the events that can meet them or,
/// for a level, a reputation level and a tier, which are read against each row's own, the event
/// without that number.
type Key {
  Named(subject: Subject)
  AnyLevel
  AnyStanding(faction2_id: Int)
  AnyTier(trade_skill_id: Int)
  AnyMedal(public_event_id: Int)
  AnyContract
  AnyMissionTotal
  AnyKindTotal(mission_type: Int)
}

/// The slots that name each subject, the counters of one kill that name each (each as a slot at bit
/// 0), the bits of the slots of each achievement, the counted rows in ascending achievement id and
/// under the key of the events that can meet them (`key_of`), apart from the TargetGroup rows,
/// which a unit is matched against, and the all-quest rows, which every quest meets; the subjects
/// that hold slots or counted rows; and what each achievement rewards: recipes, and talent points
/// of a tradeskill.
type Index {
  Index(
    by_subject: Dict(Subject, List(Slot)),
    counters: Dict(Subject, List(Slot)),
    slot_bits: Dict(Int, Int),
    counted: List(Counted),
    keyed: Dict(Key, List(Counted)),
    groups: List(Counted),
    every_quest: List(Counted),
    subjects: List(Subject),
    emotes: set.Set(Int),
    rewards: Dict(Int, List(Int)),
    /// By achievement id, the tradeskill and the talent points its completion gives it.
    talent_points: Dict(Int, #(Int, Int)),
  )
}

/// The key of the index in the tables' store.
const index_key: table_store.DerivedKey(Index) =
  table_store.DerivedKey("AchievementSlots")

/// The index as a value the tables' load builds once, under the tables' key, so a subject
/// reads its slots without a pass over the checklist.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: index_key, build: fn(tables) {
    Ok(build(tables:))
  })
}

fn build(tables tables: table_store.Tables) -> Index {
  let types =
    achievement.all(tables)
    |> list.map(fn(row) { #(row.id, row.achievement_type_id) })
    |> dict.from_list
  let #(kept, _) =
    achievement_checklist.all(tables)
    |> list.filter_map(fn(row) {
      use type_id <- result.try(dict.get(types, row.achievement_id))
      case
        {
          row.object_id != 0
          || type_id == schematic_checklist_type
          || type_id == item_craft_checklist_type
        }
        && row.bit >= 0
        && row.bit < slot_bit_limit
      {
        True -> Ok(#(row, type_id))
        False -> Error(Nil)
      }
    })
    |> list.fold(#([], set.new()), fn(held, found) {
      let #(slots, seen) = held
      let place = #(found.0.achievement_id, found.0.bit)
      case set.contains(seen, place) {
        True -> held
        False -> #([found, ..slots], set.insert(seen, place))
      }
    })
  let in_order =
    list.filter_map(kept, fn(found) {
      let #(row, type_id) = found
      result.map(named_subject(tables:, type_id:, slot: row), fn(subject) {
        #(row, subject)
      })
    })
    |> list.sort(fn(a, b) {
      int.compare(
        place_of(achievement_id: a.0.achievement_id, bit: a.0.bit),
        place_of(achievement_id: b.0.achievement_id, bit: b.0.bit),
      )
    })
  let counters = kill_counters(tables:)
  let counted = counted_rows(tables:)
  let named = list.map(in_order, fn(found) { #(found.1, slot_of(found.0)) })
  let by_subject = grouped(named)
  let keyed =
    grouped(
      list.flat_map(counted, fn(row) {
        list.map(keys_of(row.need), fn(key) { #(key, row) })
      }),
    )
  Index(
    by_subject:,
    counters: grouped(counters),
    slot_bits: list.fold(
      list.append(named, counters),
      dict.new(),
      fn(bits, found) {
        let slot = found.1
        dict.upsert(bits, slot.achievement_id, fn(word) {
          int.bitwise_or(
            option.unwrap(word, 0),
            int.bitwise_shift_left(1, slot.bit),
          )
        })
      },
    ),
    counted:,
    keyed:,
    groups: list.filter(counted, fn(row) {
      case row.need {
        InGroup(..) -> True
        KillOf(..)
        | LevelAtLeast(..)
        | StandingAtLeast(..)
        | CraftOf(..)
        | UseOf(..)
        | MedalAtLeast(..)
        | TierAtLeast(..)
        | QuestsAmong(..)
        | LastingQuests
        | Occurs(..)
        | ContractOf(..)
        | MissionsDone
        | MissionsDoneOfKind(..) -> False
      }
    }),
    every_quest: list.filter(counted, fn(row) { row.need == LastingQuests }),
    subjects: list.append(
      dict.keys(by_subject),
      list.filter_map(dict.keys(keyed), fn(key) {
        case key {
          Named(subject:) -> Ok(subject)
          _ -> Error(Nil)
        }
      }),
    )
      |> list.unique,
    emotes: in_order
      |> list.filter(fn(found) {
        dict.get(types, found.0.achievement_id) == Ok(emote_checklist_type)
      })
      |> list.map(fn(found) { found.0.object_id_alt })
      |> set.from_list,
    rewards: rewarded(tables:),
    talent_points: points_rewarded(tables:),
  )
}

/// The talent points the completed entries of `held` give, by tradeskill id: the sum of
/// `TradeskillAchievementReward.talentPoints` of the rows of each achievement
/// (`0x14059a900`). A tradeskill with no point is not named.
pub fn talent_points(
  tables tables: table_store.Tables,
  held held: List(store.HeldAchievement),
) -> Dict(Int, Int) {
  let Index(talent_points:, ..) = table_store.derived(tables:, key: index_key)
  list.fold(held, dict.new(), fn(sums, entry) {
    use <- bool.guard(when: entry.completed_filetime == 0, return: sums)
    case dict.get(talent_points, entry.achievement_id) {
      Error(Nil) -> sums
      Ok(#(tradeskill_id, points)) ->
        dict.upsert(sums, tradeskill_id, fn(sum) {
          option.unwrap(sum, 0) + points
        })
    }
  })
}

/// By achievement id, the tradeskill whose achievementCategoryId is the achievement's category or
/// a parent of it, and the talent points the achievement's reward rows give. A row whose
/// achievement is under no tradeskill's category, or is not listed (`achievement_book.is_listed`),
/// is left out (none of the client's rows is).
fn points_rewarded(
  tables tables: table_store.Tables,
) -> Dict(Int, #(Int, Int)) {
  let parents =
    achievement_category.all(tables)
    |> list.map(fn(row) { #(row.id, row.achievement_category_id_parent) })
    |> dict.from_list
  let tradeskills =
    tradeskill.all(tables)
    |> list.map(fn(row) { #(row.achievement_category_id, row.id) })
    |> dict.from_list
    |> dict.delete(0)
  tradeskill_achievement_reward.all(tables)
  |> list.filter(fn(row) { row.talent_points > 0 })
  |> list.fold(dict.new(), fn(points, row) {
    let found = {
      use earned <- result.try(achievement.get(
        tables:,
        id: AchievementId(row.achievement_id),
      ))
      use <- bool.guard(
        when: !achievement_book.is_listed(row: earned),
        return: Error(Nil),
      )
      tradeskill_of(
        category: earned.achievement_category_id,
        tradeskills:,
        parents:,
        steps: dict.size(parents),
      )
    }
    case found {
      Error(Nil) -> points
      Ok(tradeskill_id) ->
        dict.upsert(points, row.achievement_id, fn(sum) {
          let #(_, earlier) = option.unwrap(sum, #(tradeskill_id, 0))
          #(tradeskill_id, earlier + row.talent_points)
        })
    }
  })
}

/// The tradeskill of a category or of its nearest parent that a tradeskill names, going up at
/// most `steps` parents.
fn tradeskill_of(
  category category: Int,
  tradeskills tradeskills: Dict(Int, Int),
  parents parents: Dict(Int, Int),
  steps steps: Int,
) -> Result(Int, Nil) {
  case dict.get(tradeskills, category) {
    Ok(tradeskill_id) -> Ok(tradeskill_id)
    Error(Nil) -> {
      use <- bool.guard(when: steps <= 0, return: Error(Nil))
      use parent <- result.try(dict.get(parents, category))
      tradeskill_of(category: parent, tradeskills:, parents:, steps: steps - 1)
    }
  }
}

/// The recipes the TradeskillAchievementReward rows of each achievement name, each once, in the
/// order of the rows and their columns (`TradeskillAchievementReward.tradeSkillSchematicId00`
/// in `client-facts.toml`). A recipe no TradeskillSchematic2 row holds is left out: it can be
/// taught to nobody.
fn rewarded(tables tables: table_store.Tables) -> Dict(Int, List(Int)) {
  tradeskill_achievement_reward.all(tables)
  |> list.sort(fn(a, b) { int.compare(a.id, b.id) })
  |> list.fold(dict.new(), fn(rewards, row) {
    let named =
      [
        row.trade_skill_schematic_id00,
        row.trade_skill_schematic_id01,
        row.trade_skill_schematic_id02,
        row.trade_skill_schematic_id03,
        row.trade_skill_schematic_id04,
        row.trade_skill_schematic_id05,
        row.trade_skill_schematic_id06,
        row.trade_skill_schematic_id07,
      ]
      |> list.filter(fn(id) {
        result.is_ok(tradeskill_schematic2.get(
          tables:,
          id: TradeskillSchematic2Id(id),
        ))
      })
    dict.upsert(rewards, row.achievement_id, fn(held) {
      list.unique(list.append(option.unwrap(held, []), named))
    })
  })
}

/// The keys of the events that can meet a need. A TargetGroup row and an all-quest row have
/// none: the index holds them apart.
fn keys_of(need: Need) -> List(Key) {
  case need {
    KillOf(creature_id:) -> [Named(Creature(creature_id:))]
    LevelAtLeast(..) -> [AnyLevel]
    StandingAtLeast(faction2_id:, ..) -> [AnyStanding(faction2_id:)]
    CraftOf(item2_ids:) ->
      list.map(set.to_list(item2_ids), fn(id) { Named(ItemCrafted(id)) })
    UseOf(creature_id:) -> [Named(UsedCreature(creature_id:))]
    TierAtLeast(trade_skill_id:, ..) -> [AnyTier(trade_skill_id:)]
    MedalAtLeast(public_event_id:, ..) -> [AnyMedal(public_event_id:)]
    QuestsAmong(quest_ids:) ->
      list.map(set.to_list(quest_ids), fn(id) { Named(Quest(id)) })
    Occurs(subject:) -> [Named(subject)]
    ContractOf(..) -> [AnyContract]
    MissionsDone -> [AnyMissionTotal]
    MissionsDoneOfKind(mission_type:) -> [AnyKindTotal(mission_type:)]
    InGroup(..) | LastingQuests -> []
  }
}

/// The key the counted rows an event of this subject can meet are held under.
fn key_of(subject: Subject) -> Key {
  case subject {
    LevelReached(..) -> AnyLevel
    ReputationLevel(faction2_id:, ..) -> AnyStanding(faction2_id:)
    TierReached(trade_skill_id:, ..) -> AnyTier(trade_skill_id:)
    EventWon(public_event_id:, ..) -> AnyMedal(public_event_id:)
    ContractCompleted(..) -> AnyContract
    PathMissionsCompleted(..) -> AnyMissionTotal
    MissionKindCompleted(mission_type:, ..) -> AnyKindTotal(mission_type:)
    Quest(..)
    | Creature(..)
    | Zone(..)
    | UsedCreature(..)
    | Schematic(..)
    | KilledUnit(..)
    | Achievement(..)
    | ItemGained(..)
    | ItemUsed(..)
    | ItemCrafted(..)
    | ChallengeCompleted
    | DecorBought
    | GuildJoined(..)
    | GroupJoined
    | FriendAdded
    | NeighbourGained
    | TaxiNodeOpen(..)
    | EmotedAt(..) -> Named(subject)
  }
}

/// The counted rows in ascending achievement id: a listed type 2 row whose objectId is a TargetGroup
/// row, a type 1 row of a value over 1 whose objectId is a Creature2 row, a type 54 row, a type
/// 42 row whose objectId is a Faction2 row, and a row of a type of `meanings` whose objects exist.
/// Word A counts up to the value of a row, or to 1 where the value is 0 or the row holds a level,
/// a standing or a tier.
fn counted_rows(tables tables: table_store.Tables) -> List(Counted) {
  let lists =
    achievement_checklist.all(tables)
    |> list.filter(fn(row) { row.object_id != 0 })
    |> list.fold(dict.new(), fn(lists, row) {
      dict.upsert(lists, row.achievement_id, fn(objects) {
        set.insert(option.lazy_unwrap(objects, set.new), row.object_id)
      })
    })
  achievement.all(tables)
  |> list.sort(fn(a, b) { int.compare(a.id, b.id) })
  |> list.filter_map(fn(row) {
    use <- bool.guard(
      when: !achievement_book.is_listed(row:),
      return: Error(Nil),
    )
    let counted = fn(count, need) {
      Ok(Counted(achievement_id: row.id, count:, need:))
    }
    let type_id = row.achievement_type_id
    case type_id {
      _ if type_id == group_counter_type ->
        case target_group.rows_of(tables:)(row.object_id) {
          Ok(_) ->
            counted(
              int.max(row.value, 1),
              InGroup(tree: target_group.load(
                group: row.object_id,
                rows: target_group.rows_of(tables:),
              )),
            )
          Error(_) -> Error(Nil)
        }
      _ if type_id == kill_counter_type && row.value > 1 ->
        creature2.get(tables:, id: Creature2Id(row.object_id))
        |> result.try(fn(_) {
          counted(row.value, KillOf(creature_id: row.object_id))
        })
      _ if type_id == level_type -> counted(1, LevelAtLeast(row.value))
      _ if type_id == standing_type ->
        faction2.get(tables:, id: Faction2Id(row.object_id))
        |> result.try(fn(_) {
          counted(
            1,
            StandingAtLeast(
              faction2_id: row.object_id,
              level: row.object_id_alt,
            ),
          )
        })
      _ -> {
        use meaning <- result.try(list.key_find(meanings, type_id))
        let listed = result.unwrap(dict.get(lists, row.id), set.new())
        use #(count, need) <- result.try(need_of(
          tables:,
          meaning:,
          row:,
          listed:,
        ))
        counted(count, need)
      }
    }
  })
}

/// How far word A of a row of a type of `meanings` counts, and what it waits for, when the
/// objects it names exist: `listed` is the objects of the achievement's checklist.
fn need_of(
  tables tables: table_store.Tables,
  meaning meaning: Meaning,
  row row: achievement.Achievement,
  listed listed: set.Set(Int),
) -> Result(#(Int, Need), Nil) {
  let count = int.max(row.value, 1)
  case meaning {
    MakesObject ->
      item2.get(tables:, id: Item2Id(row.object_id))
      |> result.replace(#(count, CraftOf(set.from_list([row.object_id]))))
    MakesListed -> {
      let items =
        set.filter(listed, fn(id) {
          result.is_ok(item2.get(tables:, id: Item2Id(id)))
        })
      use <- bool.guard(when: set.is_empty(items), return: Error(Nil))
      Ok(#(count, CraftOf(items)))
    }
    UsesObject ->
      creature2.get(tables:, id: Creature2Id(row.object_id))
      |> result.replace(#(count, UseOf(row.object_id)))
    HoldsTier ->
      tradeskill_tier.get(tables:, id: TradeskillTierId(row.object_id))
      |> result.map(fn(tier) {
        #(1, TierAtLeast(trade_skill_id: tier.trade_skill_id, tier: tier.tier))
      })
    QuestsListed -> {
      use <- bool.guard(when: set.is_empty(listed), return: Error(Nil))
      Ok(#(count, QuestsAmong(listed)))
    }
    QuestsDone -> Ok(#(count, LastingQuests))
    WinsEvent -> {
      use <- bool.guard(when: row.object_id_alt < 0, return: Error(Nil))
      use event <- result.try(public_event.get(
        tables:,
        id: PublicEventId(row.object_id),
      ))
      use least <- result.map(
        case event.public_event_type_enum == dungeon_event_type {
          True -> Ok(row.object_id_alt)
          False ->
            case row.object_id_alt <= 1 {
              True -> Ok(0)
              False -> Error(Nil)
            }
        },
      )
      #(count, MedalAtLeast(public_event_id: row.object_id, medal: least))
    }
    PathTotal -> Ok(#(count, MissionsDone))
    KindTotal -> Ok(#(count, MissionsDoneOfKind(row.object_id)))
    CompletesChallenges -> Ok(#(count, Occurs(ChallengeCompleted)))
    JoinsGuild -> {
      use kind <- result.map(guild_kind.of(row.object_id))
      #(count, Occurs(GuildJoined(kind.guild_type)))
    }
    JoinsGroup -> Ok(#(count, Occurs(GroupJoined)))
    AddsFriend -> Ok(#(count, Occurs(FriendAdded)))
    GainsNeighbour -> Ok(#(count, Occurs(NeighbourGained)))
    BuysDecor -> Ok(#(count, Occurs(DecorBought)))
    ContractsOfQuality ->
      Ok(#(count, ContractOf(option.Some(row.object_id), option.None)))
    ContractsOfSide ->
      Ok(#(count, ContractOf(option.None, option.Some(row.object_id))))
    Contracts -> Ok(#(count, ContractOf(option.None, option.None)))
  }
}

/// Whether an event that names this subject meets what a counted row waits for.
fn meets(need need: Need, subject subject: Subject) -> Bool {
  need == Occurs(subject:)
  || case subject, need {
    KilledUnit(unit:), InGroup(tree:) -> target_group.holds(tree:, unit:)
    Creature(creature_id: killed), KillOf(creature_id:) -> killed == creature_id
    LevelReached(level: reached), LevelAtLeast(level:) -> reached >= level
    ReputationLevel(faction2_id: held, level: reached),
      StandingAtLeast(faction2_id:, level:)
    -> held == faction2_id && reached >= level
    ItemCrafted(item2_id:), CraftOf(item2_ids:) ->
      set.contains(item2_ids, item2_id)
    UsedCreature(creature_id: used), UseOf(creature_id:) -> used == creature_id
    EventWon(public_event_id: won, medal:),
      MedalAtLeast(public_event_id:, medal: least)
    -> won == public_event_id && event_medal.tier_number(medal) >= least
    TierReached(trade_skill_id: held, tier: reached),
      TierAtLeast(trade_skill_id:, tier:)
    -> held == trade_skill_id && reached >= tier
    Quest(quest_id:), QuestsAmong(quest_ids:) ->
      set.contains(quest_ids, quest_id)
    // Whether the quest is one that cannot be taken again, `measured` reads.
    Quest(..), LastingQuests -> True
    ContractCompleted(quality:, contract_type:),
      ContractOf(quality: wanted_quality, contract_type: wanted_type)
    ->
      option.unwrap(wanted_quality, quality) == quality
      && option.unwrap(wanted_type, contract_type) == contract_type
    PathMissionsCompleted(..), MissionsDone -> True
    MissionKindCompleted(mission_type: done, ..),
      MissionsDoneOfKind(mission_type:)
    -> done == mission_type
    Quest(..), _
    | Creature(..), _
    | Zone(..), _
    | UsedCreature(..), _
    | Schematic(..), _
    | KilledUnit(..), _
    | LevelReached(..), _
    | ReputationLevel(..), _
    | Achievement(..), _
    | ItemGained(..), _
    | ItemUsed(..), _
    | ItemCrafted(..), _
    | TierReached(..), _
    | ContractCompleted(..), _
    | ChallengeCompleted, _
    | EventWon(..), _
    | DecorBought, _
    | GuildJoined(..), _
    | GroupJoined, _
    | FriendAdded, _
    | NeighbourGained, _
    | PathMissionsCompleted(..), _
    | MissionKindCompleted(..), _
    | TaxiNodeOpen(..), _
    | EmotedAt(..), _
    -> False
  }
}

/// The counted rows the index holds under the key of this subject, in ascending achievement id
/// within the keyed and the all-quest rows: every TargetGroup row for a unit.
fn looked_up_counted(
  tables tables: table_store.Tables,
  subject subject: Subject,
) -> List(Counted) {
  let Index(keyed:, groups:, every_quest:, ..) =
    table_store.derived(tables:, key: index_key)
  let under = fn() { result.unwrap(dict.get(keyed, key_of(subject)), []) }
  case subject {
    KilledUnit(..) -> groups
    Quest(..) -> list.append(under(), every_quest)
    Creature(..)
    | Zone(..)
    | UsedCreature(..)
    | Schematic(..)
    | LevelReached(..)
    | ReputationLevel(..)
    | Achievement(..)
    | ItemGained(..)
    | ItemUsed(..)
    | ItemCrafted(..)
    | TierReached(..)
    | ContractCompleted(..)
    | ChallengeCompleted
    | EventWon(..)
    | DecorBought
    | GuildJoined(..)
    | GroupJoined
    | FriendAdded
    | NeighbourGained
    | PathMissionsCompleted(..)
    | MissionKindCompleted(..)
    | TaxiNodeOpen(..)
    | EmotedAt(..) -> under()
  }
}

/// The counted rows an event that names this subject meets.
fn counted_by(
  tables tables: table_store.Tables,
  subject subject: Subject,
) -> List(Counted) {
  list.filter(looked_up_counted(tables:, subject:), fn(row) {
    meets(need: row.need, subject:)
  })
}

/// The values grouped under their key, each group in the order given.
fn grouped(pairs: List(#(key, value))) -> Dict(key, List(value)) {
  list.fold(list.reverse(pairs), dict.new(), fn(by_key, found) {
    dict.upsert(by_key, found.0, fn(values) {
      [found.1, ..option.unwrap(values, [])]
    })
  })
}

/// The counters one kill completes, in ascending achievement id, each with its creature, a
/// Creature2 row (`one_kill_creature`), held as a slot at bit 0 with no prerequisite of its own.
fn kill_counters(tables tables: table_store.Tables) -> List(#(Subject, Slot)) {
  achievement.all(tables)
  |> list.sort(fn(a, b) { int.compare(a.id, b.id) })
  |> list.filter_map(fn(row) {
    use <- bool.guard(
      when: !achievement_book.is_listed(row:),
      return: Error(Nil),
    )
    use creature_id <- result.try(one_kill_creature(row:))
    use subject <- result.map(named_creature(
      tables:,
      object_id: creature_id,
      kind: Creature,
    ))
    #(subject, Slot(achievement_id: row.id, bit: 0, prerequisite_id: 0))
  })
}

/// The creature whose one kill completes the row: of a type 1 row whose value is 0 or 1, the one
/// its objectId names; of a row of `last_bosses`, the one that list gives.
fn one_kill_creature(row row: achievement.Achievement) -> Result(Int, Nil) {
  use <- result.lazy_or(list.key_find(last_bosses, row.id))
  case
    row.achievement_type_id == kill_counter_type
    && row.value >= 0
    && row.value <= 1
  {
    True -> Ok(row.object_id)
    False -> Error(Nil)
  }
}

/// What a slot of an achievement of this type names, when it names anything: a type 5 or type 16
/// slot names a Creature2 row, a type 8 slot a WorldZone row, a type 44 slot a TradeskillSchematic2
/// row, a type 7 slot an Achievement row (`NameAchievementChecklistSlot` `0x14048c100`; the row's
/// name text is not read); a type 6 slot, a quest; a type 101 slot a TaxiNode row, a type 104 slot
/// a Creature2 row and the emote in its objectIdAlt. A type 9 or type 80 slot is taken to name an
/// Item2 row, which is open (`item_gain_checklist_type`). A slot of any other type, or one whose row is
/// missing, names nothing.
fn named_subject(
  tables tables: table_store.Tables,
  type_id type_id: Int,
  slot slot: AchievementChecklist,
) -> Result(Subject, Nil) {
  let object_id = slot.object_id
  use object <- result.try(list.key_find(slot_types, type_id))
  case object {
    NamesKilledCreature -> named_creature(tables:, object_id:, kind: Creature)
    NamesUsedCreature -> named_creature(tables:, object_id:, kind: UsedCreature)
    NamesZone ->
      world_zone.get(tables:, id: WorldZoneId(object_id))
      |> result.replace(Zone(world_zone_id: object_id))
    NamesSchematic ->
      tradeskill_schematic2.get(tables:, id: TradeskillSchematic2Id(object_id))
      |> result.replace(Schematic(tradeskill_schematic2_id: object_id))
    NamesQuest -> Ok(Quest(quest_id: object_id))
    NamesAchievement ->
      achievement.get(tables:, id: AchievementId(object_id))
      |> result.replace(Achievement(achievement_id: object_id))
    NamesGainedItem ->
      item2.get(tables:, id: Item2Id(object_id))
      |> result.replace(ItemGained(item2_id: object_id))
    NamesUsedItem ->
      item2.get(tables:, id: Item2Id(object_id))
      |> result.replace(ItemUsed(item2_id: object_id))
    NamesCraftedItem ->
      item2.get(tables:, id: Item2Id(object_id))
      |> result.replace(ItemCrafted(item2_id: object_id))
    NamesTaxiNode ->
      taxi_node.get(tables:, id: TaxiNodeId(object_id))
      |> result.replace(TaxiNodeOpen(taxi_node_id: object_id))
    NamesEmote ->
      creature2.get(tables:, id: Creature2Id(object_id))
      |> result.replace(EmotedAt(
        emote_id: slot.object_id_alt,
        creature_id: object_id,
      ))
  }
}

/// The subject of a slot that names the Creature2 row `object_id`, when the row exists: `kind`
/// is the constructor of the slot's type (`Creature` or `UsedCreature`).
fn named_creature(
  tables tables: table_store.Tables,
  object_id object_id: Int,
  kind kind: fn(Int) -> Subject,
) -> Result(Subject, Nil) {
  creature2.get(tables:, id: Creature2Id(object_id))
  |> result.replace(kind(object_id))
}

/// A number that puts the slots in ascending achievement id and bit.
fn place_of(achievement_id achievement_id: Int, bit bit: Int) -> Int {
  achievement_id * slot_bit_limit + bit
}

/// The slot a checklist row is.
pub fn slot_of(row: AchievementChecklist) -> Slot {
  Slot(
    achievement_id: row.achievement_id,
    bit: row.bit,
    prerequisite_id: row.prerequisite_id,
  )
}

/// The slots that name a subject, in ascending achievement id and bit.
pub fn slots_of(
  tables tables: table_store.Tables,
  subject subject: Subject,
) -> List(Slot) {
  let Index(by_subject:, ..) = table_store.derived(tables:, key: index_key)
  result.unwrap(dict.get(by_subject, subject), [])
}

/// The counters of one kill that name a subject, in ascending achievement id.
fn counters_of(
  tables tables: table_store.Tables,
  subject subject: Subject,
) -> List(Slot) {
  let Index(counters:, ..) = table_store.derived(tables:, key: index_key)
  result.unwrap(dict.get(counters, subject), [])
}

/// Whether a slot of the index names the emote, at any creature: an emote that none names asks
/// nothing of the unit.
pub fn emote_named(
  tables tables: table_store.Tables,
  emote_id emote_id: Int,
) -> Bool {
  let Index(emotes:, ..) = table_store.derived(tables:, key: index_key)
  set.contains(emotes, emote_id)
}

/// Whether an achievement of the index is ticked by an event that names this subject: a slot
/// names it, a counter of one kill does, or a counted row's need is met by it.
pub fn names(
  tables tables: table_store.Tables,
  subject subject: Subject,
) -> Bool {
  slots_of(tables:, subject:) != []
  || counters_of(tables:, subject:) != []
  || list.any(looked_up_counted(tables:, subject:), fn(row) {
    meets(need: row.need, subject:)
  })
}

/// The numbers the index holds one kind of subject under, in ascending order: `kind` is the
/// kind's constructor, as in `indexed(tables:, kind: Zone)`.
pub fn indexed(
  tables tables: table_store.Tables,
  kind kind: fn(Int) -> Subject,
) -> List(Int) {
  let Index(by_subject:, ..) = table_store.derived(tables:, key: index_key)
  dict.keys(by_subject)
  |> list.filter_map(fn(subject) {
    use number <- result.try(number_of(subject))
    case kind(number) == subject {
      True -> Ok(number)
      False -> Error(Nil)
    }
  })
  |> list.sort(int.compare)
}

/// The number a subject holds in its kind: the quest, creature, WorldZone or TradeskillSchematic2
/// row it names, or a path total's completed missions. A subject of a unit, a level or a standing
/// is no slot's, so it holds none.
fn number_of(subject: Subject) -> Result(Int, Nil) {
  case subject {
    Quest(quest_id:) -> Ok(quest_id)
    Creature(creature_id:) | UsedCreature(creature_id:) -> Ok(creature_id)
    Zone(world_zone_id:) -> Ok(world_zone_id)
    Schematic(tradeskill_schematic2_id:) -> Ok(tradeskill_schematic2_id)
    Achievement(achievement_id: number)
    | ItemGained(item2_id: number)
    | ItemUsed(item2_id: number)
    | ItemCrafted(item2_id: number) -> Ok(number)
    KilledUnit(..)
    | LevelReached(..)
    | ReputationLevel(..)
    | TierReached(..)
    | ContractCompleted(..)
    | ChallengeCompleted
    | EventWon(..)
    | DecorBought
    | GuildJoined(..)
    | GroupJoined
    | FriendAdded
    | NeighbourGained
    | EmotedAt(..) -> Error(Nil)
    PathMissionsCompleted(completed:) | MissionKindCompleted(completed:, ..) ->
      Ok(completed)
    TaxiNodeOpen(taxi_node_id:) -> Ok(taxi_node_id)
  }
}

/// Whether the index counts an achievement by its events and not by slots.
pub fn is_counted(
  tables tables: table_store.Tables,
  achievement_id achievement_id: Int,
) -> Bool {
  let Index(counted:, ..) = table_store.derived(tables:, key: index_key)
  list.any(counted, fn(row) { row.achievement_id == achievement_id })
}

/// How many slots an achievement needs to complete: the slots it names, whatever its value
/// column says (`0x14048c320`). A row that names none needs none, and never completes.
pub fn needed(
  tables tables: table_store.Tables,
  achievement_id achievement_id: Int,
) -> Int {
  quest_row.set_bits(of: slot_bits(tables:, achievement_id:))
}

/// The bits of word A that the slots of an achievement stand at.
fn slot_bits(
  tables tables: table_store.Tables,
  achievement_id achievement_id: Int,
) -> Int {
  let Index(slot_bits:, ..) = table_store.derived(tables:, key: index_key)
  result.unwrap(dict.get(slot_bits, achievement_id), 0)
}

/// What the events that name these subjects earn a character that holds these entries, asked with
/// the character's state after them, at a moment as a Windows FILETIME: one change per
/// achievement, in ascending achievement id, whatever the order of the subjects or how many of
/// one achievement's slots they name.
pub fn earned_by(
  tables tables: table_store.Tables,
  held held: List(store.HeldAchievement),
  subjects subjects: List(Subject),
  asker asker: quest.Asker,
  now_filetime now_filetime: Int,
) -> Earned {
  cascade(
    tables:,
    held:,
    subjects:,
    asker:,
    now_filetime:,
    so_far: Earned(changes: [], unread: []),
  )
}

/// The rounds of a batch: the events of a round earn their changes, and each achievement a round
/// completes is an event of the next round that names the metas listing it, read from the entries
/// as the changes so far leave them. A complete entry is never changed again, so each achievement
/// completes in one round at most and the rounds end.
fn cascade(
  tables tables: table_store.Tables,
  held held: List(store.HeldAchievement),
  subjects subjects: List(Subject),
  asker asker: quest.Asker,
  now_filetime now_filetime: Int,
  so_far so_far: Earned,
) -> Earned {
  let round =
    earned_round(
      tables:,
      held: applied(held:, changes: so_far.changes),
      subjects:,
      asker:,
      now_filetime:,
    )
  let so_far =
    Earned(
      changes: applied(held: so_far.changes, changes: round.changes),
      unread: list.append(so_far.unread, round.unread),
    )
  case
    list.filter_map(round.changes, fn(change) {
      case change.completed_filetime != 0 {
        True -> Ok(Achievement(achievement_id: change.achievement_id))
        False -> Error(Nil)
      }
    })
  {
    [] -> so_far
    completed ->
      cascade(
        tables:,
        held:,
        subjects: completed,
        asker:,
        now_filetime:,
        so_far:,
      )
  }
}

/// What the events of one round earn, with the entries the character holds before it.
fn earned_round(
  tables tables: table_store.Tables,
  held held: List(store.HeldAchievement),
  subjects subjects: List(Subject),
  asker asker: quest.Asker,
  now_filetime now_filetime: Int,
) -> Earned {
  let slots =
    list.flat_map(list.unique(subjects), fn(subject) {
      list.append(slots_of(tables:, subject:), counters_of(tables:, subject:))
    })
    |> list.sort(fn(a, b) {
      int.compare(
        place_of(achievement_id: a.achievement_id, bit: a.bit),
        place_of(achievement_id: b.achievement_id, bit: b.bit),
      )
    })
  // Each row is met once for each subject that finds it.
  let matched =
    list.flat_map(subjects, fn(subject) { counted_by(tables:, subject:) })
  // Most events match nothing, and the entries are read into no dictionary for them.
  use <- bool.guard(
    when: slots == [] && matched == [],
    return: Earned(changes: [], unread: []),
  )
  let entries =
    list.map(held, fn(entry) { #(entry.achievement_id, entry) })
    |> dict.from_list
  let outcomes =
    list.chunk(slots, fn(slot) { slot.achievement_id })
    |> list.filter_map(fn(of_one) {
      use first <- result.map(list.first(of_one))
      tick_achievement(
        tables:,
        entry: entry_of(entries:, achievement_id: first.achievement_id),
        slots: of_one,
        asker:,
        now_filetime:,
      )
    })
  let met =
    list.fold(matched, dict.new(), fn(met, row) {
      dict.upsert(met, row.achievement_id, fn(times) {
        option.unwrap(times, 0) + 1
      })
    })
  let rows = list.unique(matched)
  // The count reads every completed quest, so it is made only while a row of it is open.
  let lasting_open =
    list.any(rows, fn(row) {
      row.need == LastingQuests
      && entry_of(entries:, achievement_id: row.achievement_id).completed_filetime
      == 0
    })
  let lasting = case lasting_open {
    True -> lasting_quests_done(tables:, asker:)
    False -> 0
  }
  let counted_outcomes =
    list.map(rows, fn(row) {
      tick_counted(
        tables:,
        row:,
        met: result.unwrap(dict.get(met, row.achievement_id), 0),
        lasting:,
        subjects:,
        entry: entry_of(entries:, achievement_id: row.achievement_id),
        asker:,
        now_filetime:,
      )
    })
  let all = list.append(outcomes, counted_outcomes)
  Earned(
    changes: list.filter_map(all, fn(outcome) {
      option.to_result(outcome.change, Nil)
    })
      |> list.sort(fn(a, b) { int.compare(a.achievement_id, b.achievement_id) }),
    unread: list.flat_map(all, fn(outcome) { outcome.unread }),
  )
}

/// What the completion of a quest earns a character that holds these entries, asked with the
/// character's state after the completion, at a moment as a Windows FILETIME.
pub fn earned(
  tables tables: table_store.Tables,
  held held: List(store.HeldAchievement),
  quest_id quest_id: Int,
  asker asker: quest.Asker,
  now_filetime now_filetime: Int,
) -> Earned {
  earned_by(tables:, held:, subjects: [Quest(quest_id:)], asker:, now_filetime:)
}

/// The entries a character holds once `changes` are saved: each change replaces the entry of its
/// achievement whole, or joins the others, and the list stays in ascending achievement id.
pub fn applied(
  held held: List(store.HeldAchievement),
  changes changes: List(store.HeldAchievement),
) -> List(store.HeldAchievement) {
  use <- bool.guard(when: list.is_empty(changes), return: held)
  let changed = list.map(changes, fn(entry) { entry.achievement_id })
  list.filter(held, fn(entry) { !list.contains(changed, entry.achievement_id) })
  |> list.append(changes)
  |> list.sort(fn(a, b) { int.compare(a.achievement_id, b.achievement_id) })
}

/// An achievement that names a title: the earned achievement and the CharacterTitle its
/// `characterTitleId` names.
pub type EarnedTitle {
  EarnedTitle(achievement_id: Int, title_id: Int)
}

/// The titles the achievements completed by `changes` name, split by the table and the held set.
pub type Titled {
  /// The titles to grant, one for each title id, in ascending achievement id.
  Titled(
    grants: List(EarnedTitle),
    /// The titles no CharacterTitle row holds: the earn grants nothing and is logged once each.
    missing: List(EarnedTitle),
  )
}

/// The titles the achievements that `changes` completed name, `Achievement.characterTitleId`
/// (228 rows, 226 not a guild's; a guild's row is not one the client holds, so it names none): a title the table lacks is
/// `missing`, a title the character owns already (revoked or not) is left out, and a title two
/// achievements of one earn name is granted for the first of them. Both lists are in ascending
/// achievement id. Marked guesses of the server: it grants the title at the completion (the client
/// has no rule that does, and only the 0x18A and 0x18B handlers add to its set), and a revoked title
/// earned again stays revoked with nothing sent (the client's 0x18A add path would clear the flag).
/// A play asks it of every achievement it holds, so a title lost after its achievement was saved
/// is granted at the next play.
pub fn titles_of(
  tables tables: table_store.Tables,
  owned owned: List(store.HeldTitle),
  changes changes: List(store.HeldAchievement),
) -> Titled {
  let named =
    completed_rows(tables:, changes:)
    |> list.filter_map(fn(row) {
      use <- bool.guard(when: row.character_title_id == 0, return: Error(Nil))
      Ok(EarnedTitle(achievement_id: row.id, title_id: row.character_title_id))
    })
  let #(_, grants, missing) =
    list.fold(named, #(set.new(), [], []), fn(so_far, source) {
      let #(seen, grants, missing) = so_far
      use <- bool.guard(
        when: set.contains(seen, source.title_id),
        return: so_far,
      )
      let seen = set.insert(seen, source.title_id)
      case title_grant.decide(tables:, owned:, title_id: source.title_id) {
        title_grant.Granted -> #(seen, [source, ..grants], missing)
        title_grant.AlreadyOwned -> #(seen, grants, missing)
        title_grant.NoSuchTitle -> #(seen, grants, [source, ..missing])
      }
    })
  Titled(grants: list.reverse(grants), missing: list.reverse(missing))
}

/// The subjects the index holds slots or counted rows under, each once. A level, a reputation
/// level, a tier, an event's medal, a contract and a path total are not among them, as they are
/// read against each row's own.
pub fn indexed_subjects(tables tables: table_store.Tables) -> List(Subject) {
  let Index(subjects:, ..) = table_store.derived(tables:, key: index_key)
  subjects
}

/// The achievement ids of the counted rows the index holds under the key of this subject.
pub fn looked_up(
  tables tables: table_store.Tables,
  subject subject: Subject,
) -> List(Int) {
  list.map(looked_up_counted(tables:, subject:), fn(row) { row.achievement_id })
}

/// The achievement types a rule counts, in ascending order: those a slot ticks, those of
/// `meanings`, and the kill, TargetGroup, level and reputation counters.
pub fn counted_types() -> List(Int) {
  [kill_counter_type, group_counter_type, level_type, standing_type]
  |> list.append(list.map(slot_types, fn(found) { found.0 }))
  |> list.append(list.map(meanings, fn(found) { found.0 }))
  |> list.sort(int.compare)
}

/// The recipes the TradeskillAchievementReward rows of an achievement name.
pub fn reward_recipes(
  tables tables: table_store.Tables,
  achievement_id achievement_id: Int,
) -> List(Int) {
  let Index(rewards:, ..) = table_store.derived(tables:, key: index_key)
  result.unwrap(dict.get(rewards, achievement_id), [])
}

/// The recipes the completed achievements among `changes` reward that `known` lacks, each once,
/// in ascending achievement id. A marked guess of the server: the completion teaches them.
pub fn rewards_of(
  tables tables: table_store.Tables,
  known known: set.Set(Int),
  changes changes: List(store.HeldAchievement),
) -> List(Int) {
  completed_rows(tables:, changes:)
  |> list.flat_map(fn(row) { reward_recipes(tables:, achievement_id: row.id) })
  |> list.filter(fn(recipe) { !set.contains(known, recipe) })
  |> list.unique
}

/// The listed rows of the achievements that `changes` completed, in ascending achievement id.
fn completed_rows(
  tables tables: table_store.Tables,
  changes changes: List(store.HeldAchievement),
) -> List(achievement.Achievement) {
  list.filter_map(changes, fn(entry) {
    use <- bool.guard(when: entry.completed_filetime == 0, return: Error(Nil))
    use row <- result.try(achievement.get(
      tables:,
      id: AchievementId(entry.achievement_id),
    ))
    case achievement_book.is_listed(row:) {
      True -> Ok(row)
      False -> Error(Nil)
    }
  })
  |> list.sort(fn(a, b) { int.compare(a.id, b.id) })
}

/// A sentence that says which tick the gate held back because it could not read a prerequisite,
/// for the log.
pub fn describe(unread unread: Unread) -> String {
  let reason = case unread.failure {
    quest.PrerequisiteUnread(gap:) -> quest.describe_gap(gap:)
    quest.PrerequisiteBroken(error:) -> quest.describe(error:)
    quest.PrerequisiteUnmet -> "it is not met"
  }
  "the type "
  <> int.to_string(unread.achievement_type_id)
  <> " achievement "
  <> int.to_string(unread.achievement_id)
  <> " is not ticked, because its prerequisite "
  <> int.to_string(unread.prerequisite_id)
  <> " cannot be read: "
  <> reason
}

/// What one achievement's slots that the subjects name change, if anything, and the prerequisites
/// the gate could not read.
type Ticked {
  Ticked(change: option.Option(store.HeldAchievement), unread: List(Unread))
}

/// The entry a character holds of an achievement, or an empty one.
fn entry_of(
  entries entries: Dict(Int, store.HeldAchievement),
  achievement_id achievement_id: Int,
) -> store.HeldAchievement {
  dict.get(entries, achievement_id)
  |> result.unwrap(store.HeldAchievement(
    achievement_id:,
    word_a: 0,
    word_b: 0,
    completed_filetime: 0,
  ))
}

fn tick_achievement(
  tables tables: table_store.Tables,
  entry entry: store.HeldAchievement,
  slots slots: List(Slot),
  asker asker: quest.Asker,
  now_filetime now_filetime: Int,
) -> Ticked {
  case achievement.get(tables:, id: AchievementId(entry.achievement_id)) {
    Error(Nil) -> Ticked(change: option.None, unread: [])
    Ok(row) -> {
      let open =
        list.filter(slots, fn(slot) {
          int.bitwise_and(entry.word_a, int.bitwise_shift_left(1, slot.bit))
          == 0
        })
      use <- bool.guard(
        when: !achievement_book.is_listed(row:)
          || entry.completed_filetime != 0
          || open == [],
        return: Ticked(change: option.None, unread: []),
      )
      past_gate(
        tables:,
        achievement: row,
        entry:,
        asker:,
        now_filetime:,
        then: fn() {
          tick_open_slots(
            tables:,
            achievement: row,
            entry:,
            open:,
            asker:,
            now_filetime:,
          )
        },
      )
    }
  }
}

/// The result of `then` when the achievement's own prerequisites hold for the asker, nothing quietly
/// when one is unmet, and nothing with the reading it failed when the server cannot read one. The
/// column `prerequisiteIdServer` is read by no client file, so both columns must hold. Two choices
/// of the server, as the client's order is not read: every gate of one batch reads the entries held
/// before the batch's changes, and `Achievement.prerequisiteId` is read with the achievement counted
/// as earned (rows 5421 and 5422 ask for themselves there, and would never complete).
fn past_gate(
  tables tables: table_store.Tables,
  achievement achievement: achievement.Achievement,
  entry entry: store.HeldAchievement,
  asker asker: quest.Asker,
  now_filetime now_filetime: Int,
  then then: fn() -> Ticked,
) -> Ticked {
  case
    gate(tables:, achievement:, checks: [
      #(
        achievement.prerequisite_id,
        counting_itself(
          asker:,
          achievement_id: entry.achievement_id,
          now_filetime:,
        ),
      ),
      #(achievement.prerequisite_id_server, asker),
    ])
  {
    Error(unread) -> Ticked(change: option.None, unread:)
    Ok(Nil) -> then()
  }
}

/// The entry of a counted row once `met` events meet its need: word A counts them up to the row's
/// count, or holds what the state measures when that is more, and the entry is complete with the
/// moment's time when it reaches the count. A guild row, a complete entry, a gate that does not
/// hold and a measure that counts nothing new change nothing.
fn tick_counted(
  tables tables: table_store.Tables,
  row row: Counted,
  met met: Int,
  lasting lasting: Int,
  subjects subjects: List(Subject),
  entry entry: store.HeldAchievement,
  asker asker: quest.Asker,
  now_filetime now_filetime: Int,
) -> Ticked {
  case achievement.get(tables:, id: AchievementId(row.achievement_id)) {
    Error(Nil) -> Ticked(change: option.None, unread: [])
    Ok(achievement) -> {
      use <- bool.guard(
        when: !achievement_book.is_listed(row: achievement)
          || entry.completed_filetime != 0
          || met == 0,
        return: Ticked(change: option.None, unread: []),
      )
      use <- past_gate(tables:, achievement:, entry:, asker:, now_filetime:)
      let word_a = case measured(need: row.need, asker:, lasting:, subjects:) {
        option.Some(done) -> int.max(entry.word_a, int.min(done, row.count))
        option.None -> int.min(entry.word_a + met, row.count)
      }
      use <- bool.guard(
        when: word_a == entry.word_a && word_a < row.count,
        return: Ticked(change: option.None, unread: []),
      )
      Ticked(
        change: option.Some(
          store.HeldAchievement(
            ..entry,
            word_a:,
            completed_filetime: case word_a >= row.count {
              True -> now_filetime
              False -> 0
            },
          ),
        ),
        unread: [],
      )
    }
  }
}

/// The greatest number the subjects that meet a need hold. It is read for a counter of path
/// missions alone (`measured`), whose subjects carry the completed total.
fn carried_total(
  need need: Need,
  subjects subjects: List(Subject),
) -> option.Option(Int) {
  list.filter(subjects, fn(subject) { meets(need:, subject:) })
  |> list.filter_map(number_of)
  |> list.reduce(int.max)
  |> option.from_result
}

/// How far the state is toward a need it holds whole, so that no event is counted twice and a
/// lost one is made up: the completed quests of the list, or those that cannot be taken again
/// (`lasting`, `lasting_quests_done`), and the completed path missions the subjects carry
/// (`carried_total`). The other needs count their events.
fn measured(
  need need: Need,
  asker asker: quest.Asker,
  lasting lasting: Int,
  subjects subjects: List(Subject),
) -> option.Option(Int) {
  case need {
    QuestsAmong(quest_ids:) ->
      option.Some(
        set.size(
          set.filter(quest_ids, fn(quest_id) {
            quest_log.is_completed(log: asker.log, quest_id:)
          }),
        ),
      )
    LastingQuests -> option.Some(lasting)
    MissionsDone | MissionsDoneOfKind(..) -> carried_total(need:, subjects:)
    KillOf(..)
    | InGroup(..)
    | LevelAtLeast(..)
    | StandingAtLeast(..)
    | CraftOf(..)
    | UseOf(..)
    | TierAtLeast(..)
    | Occurs(..)
    | ContractOf(..)
    | MedalAtLeast(..) -> option.None
  }
}

/// How many completed quests the asker's log holds that cannot be taken again.
fn lasting_quests_done(
  tables tables: table_store.Tables,
  asker asker: quest.Asker,
) -> Int {
  list.count(quest_log.completed_ids(asker.log), fn(id) {
    quest2.get(tables:, id: Quest2Id(id))
    |> result.map(fn(row) { !quest.takes_again(quest: row) })
    |> result.unwrap(False)
  })
}

/// The open slots whose own prerequisite holds tick; the entry changes when one does.
fn tick_open_slots(
  tables tables: table_store.Tables,
  achievement achievement: achievement.Achievement,
  entry entry: store.HeldAchievement,
  open open: List(Slot),
  asker asker: quest.Asker,
  now_filetime now_filetime: Int,
) -> Ticked {
  let gated =
    list.map(open, fn(slot) {
      #(
        slot,
        gate(tables:, achievement:, checks: [#(slot.prerequisite_id, asker)]),
      )
    })
  let ticked =
    list.filter_map(gated, fn(found) { result.replace(found.1, found.0) })
  let unread =
    list.flat_map(gated, fn(found) { result.unwrap_error(found.1, []) })
  case ticked {
    [] -> Ticked(change: option.None, unread:)
    _ ->
      Ticked(
        change: option.Some(with_ticks(
          tables:,
          entry:,
          bits: list.map(ticked, fn(slot) { slot.bit }),
          now_filetime:,
        )),
        unread:,
      )
  }
}

/// The entry with these bits of word A set, complete with the moment's time when every slot's
/// bit is set.
fn with_ticks(
  tables tables: table_store.Tables,
  entry entry: store.HeldAchievement,
  bits bits: List(Int),
  now_filetime now_filetime: Int,
) -> store.HeldAchievement {
  let word_a =
    list.fold(bits, entry.word_a, fn(word, bit) {
      int.bitwise_or(word, int.bitwise_shift_left(1, bit))
    })
  let every_slot = slot_bits(tables:, achievement_id: entry.achievement_id)
  let complete = int.bitwise_and(word_a, every_slot) == every_slot
  store.HeldAchievement(..entry, word_a:, completed_filetime: case complete {
    True -> now_filetime
    False -> 0
  })
}

/// The asker with the achievement counted as earned in the entries it holds, for the rule of the
/// achievement's own `Achievement.prerequisiteId`. An asker that holds no entries stays so.
fn counting_itself(
  asker asker: quest.Asker,
  achievement_id achievement_id: Int,
  now_filetime now_filetime: Int,
) -> quest.Asker {
  quest.Asker(
    ..asker,
    checker: prerequisite.Checker(
      ..asker.checker,
      achievements: option.map(asker.checker.achievements, fn(view) {
        achievement_book.counting_as_earned(
          view:,
          achievement_id:,
          completed_filetime: now_filetime,
        )
      }),
    ),
  )
}

/// Whether every prerequisite holds for the asker named with it, in order, the first that does
/// not deciding: `Error([])` when it is unmet, `Error` with the reading it failed when the server
/// could not read it. 0 names none. A row is read by each check that names it, so one that both
/// columns of an achievement name is read twice, for the two askers.
fn gate(
  tables tables: table_store.Tables,
  achievement achievement: achievement.Achievement,
  checks checks: List(#(Int, quest.Asker)),
) -> Result(Nil, List(Unread)) {
  list.try_fold(checks, Nil, fn(_, check) {
    let #(prerequisite_id, asker) = check
    case quest.prerequisite_read(tables:, prerequisite_id:, asker:) {
      Ok(Nil) -> Ok(Nil)
      Error(quest.PrerequisiteUnmet) -> Error([])
      Error(failure) ->
        Error([
          Unread(
            achievement_id: achievement.id,
            achievement_type_id: achievement.achievement_type_id,
            prerequisite_id:,
            failure:,
          ),
        ])
    }
  })
}
