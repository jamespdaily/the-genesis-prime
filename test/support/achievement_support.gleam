//// What the achievement tests share: type 6 and type 5 achievements added to the fixture's rows,
//// the held entries a character carries, and the askers of the two factions.
////
//// - An added achievement is a copy of the fixture's Achievement 1059 (type 6, a quest checklist)
////   with the flags and the prerequisites the test names, and each of its slots a copy of the
////   fixture's AchievementChecklist 641 with the object, the slot's bit (its place in the list)
////   and the slot's own prerequisite. The ids stand in no client row: achievement ids stay below
////   32768 (the 15 bits of the 0xAE entry), the checklist ids are above the client's, and the
////   quests of a type 6 slot are numbers no Quest2 row holds, so the rule is read against the rows
////   alone. A type 5 achievement is the same copy with the type changed, and its slots name
////   Creature2 rows the fixture holds, since the client names a type 5 slot only through one
////   (`0x14048c100`).
//// - A type 8 achievement is the same copy whose slots name WorldZone rows, a type 16 achievement
////   the same copy whose slots name Creature2 rows (`0x14048c100` names a slot of either through
////   its row). The fixture's WorldZone and Creature2 rows are few, so a test adds the zone or the
////   creature it needs as a copy of one (`with_listed_and_added`).
//// - A type 1 achievement is the same copy with no slot, whose objectId names a Creature2 row and
////   whose value is the kills it needs (`counter_listing`).
//// - A type 44 achievement is the same copy whose slots name TradeskillSchematic2 rows the fixture
////   holds (`0x14048c100`); the fixture holds the client's Prerequisite 1048 (`tradeskill_tier_one`).
//// - A FILETIME is the Windows tick count of a moment: the 100 ns ticks since 1601, which is
////   11,644,473,600,000 ms before the Unix epoch (`opcode.0xae`).

import character/character_loot_support as loot
import character/quest/quest_turn_in_support
import character/world_entry_support
import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/quest/quest.{type Asker, Asker}
import genesis_prime/data/message/achievement_entry.{
  type AchievementEntry, AchievementEntry,
}
import genesis_prime/data/message/achievement_update.{
  type AchievementUpdate, AchievementUpdate,
}
import genesis_prime/data/table/achievement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldAchievement, HeldAchievement}
import genesis_prime/shared/player/achievement_book
import genesis_prime/shared/quest/prerequisite.{Checker, Factions}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/character_rule_driver_support as driver
import support/fixture_tables
import support/planted_table.{type Cell, Integer}

/// The Achievement of the fixture each added one copies.
const copied_achievement = 1059

/// The AchievementChecklist row of the fixture each added slot copies.
const copied_checklist = 641

/// The first id of an added checklist row: above every id of the client's table.
pub const first_checklist_id = 90_000

/// The Achievement type of a checklist of quests.
pub const quest_checklist_type = 6

/// The Achievement type of a checklist of creatures.
pub const creature_checklist_type = 5

/// The Achievement type of a counter of kills: its objectId is the creature, its value the kills.
pub const kill_counter_type = 1

/// The Achievement type of a counter of creatures that a TargetGroup holds, killed.
pub const group_counter_type = 2

/// The Achievement type of a checklist-free level row: the player reaches the level.
pub const level_type = 54

/// The Achievement type of a reputation row: the player reaches the level with a faction.
pub const standing_type = 42

/// The TargetGroup row of the fixture each added group copies.
const copied_group = 14_425

/// The WorldZone row of the fixture each added zone copies: a top zone, whose parent the added
/// zone replaces.
const copied_zone = 1220

/// The Creature2 row of the fixture each added creature copies (the Virtual Battle Beast).
const copied_creature = 73_464

/// The Achievement type of a checklist of world zones.
pub const zone_checklist_type = 8

/// The Achievement type of a checklist of creatures used.
pub const use_checklist_type = 16

/// The Achievement type of a checklist of schematics learned.
pub const schematic_checklist_type = 44

/// The Achievement type of a checklist of achievements (a meta): each slot names an Achievement row.
pub const meta_checklist_type = 7

/// The Achievement type of a checklist of items owned: each slot names an Item2 row.
pub const item_gain_checklist_type = 9

/// The Achievement type of a checklist of items consumed: each slot names an Item2 row.
pub const item_use_checklist_type = 80

/// The Achievement type of a checklist of emotes used at creatures.
pub const emote_checklist_type = 104

/// The prerequisite of a tradeskill tier of exactly 1 in the Weaponsmith's tradeskill (type 19,
/// comparison 1, TradeskillTier 65: tradeskill 2, tier 1), the client's `Prerequisite` 1048,
/// which 24 of the 56 type 44 achievements that can earn name.
pub const tradeskill_tier_one = 1048

/// The prerequisite of the Dominion (a faction 166 check, `Prerequisite` 18).
pub const dominion_only = 18

/// The prerequisite of the Exile (a faction 167 check, `Prerequisite` 19).
pub const exile_only = 19

/// One slot of an added achievement: the quest or creature it names, the slot's objectIdAlt
/// column (the emote of a type 104 slot) and its own prerequisite.
pub type Slot {
  Slot(object_id: Int, object_id_alt: Int, prerequisite_id: Int)
}

/// An achievement to add: its id, its type, its flags, its value column, its objectId column, its
/// two prerequisite columns and its slots in order (the slot at index n is the checklist bit n).
pub type Listed {
  Listed(
    id: Int,
    achievement_type_id: Int,
    flags: Int,
    value: Int,
    object_id: Int,
    object_id_alt: Int,
    prerequisite_id: Int,
    prerequisite_id_server: Int,
    slots: List(Slot),
  )
}

/// An achievement of the two columns' prerequisites 0, no flags, the value 0 and the objectId 0,
/// whose slots name these quests and no prerequisite.
pub fn listing(id id: Int, quests quests: List(Int)) -> Listed {
  Listed(
    id:,
    achievement_type_id: quest_checklist_type,
    flags: 0,
    value: 0,
    object_id: 0,
    object_id_alt: 0,
    prerequisite_id: 0,
    prerequisite_id_server: 0,
    slots: list.map(quests, fn(object_id) {
      Slot(object_id:, object_id_alt: 0, prerequisite_id: 0)
    }),
  )
}

/// The same, of this achievement type, whose slots name these objects: the one shape the
/// listings below name for each type.
fn typed_listing(
  id id: Int,
  type_id type_id: Int,
  objects objects: List(Int),
) -> Listed {
  Listed(..listing(id:, quests: objects), achievement_type_id: type_id)
}

/// The same, a type 5 achievement whose slots name these creatures (Creature2 rows).
pub fn creature_listing(id id: Int, creatures creatures: List(Int)) -> Listed {
  typed_listing(id:, type_id: creature_checklist_type, objects: creatures)
}

/// The same, a type 8 achievement whose slots name these WorldZone rows.
pub fn zone_listing(id id: Int, zones zones: List(Int)) -> Listed {
  typed_listing(id:, type_id: zone_checklist_type, objects: zones)
}

/// The same, a type 16 achievement whose slots name these creatures (Creature2 rows), each one
/// used rather than killed.
pub fn use_listing(id id: Int, creatures creatures: List(Int)) -> Listed {
  typed_listing(id:, type_id: use_checklist_type, objects: creatures)
}

/// The same, a type 44 achievement whose slots name these TradeskillSchematic2 rows, each one
/// learned.
pub fn schematic_listing(
  id id: Int,
  schematics schematics: List(Int),
) -> Listed {
  typed_listing(id:, type_id: schematic_checklist_type, objects: schematics)
}

/// The same, a type 7 achievement whose slots name these achievements (Achievement rows).
pub fn meta_listing(
  id id: Int,
  achievements achievements: List(Int),
) -> Listed {
  typed_listing(id:, type_id: meta_checklist_type, objects: achievements)
}

/// The same, a type 9 achievement whose slots name these Item2 rows, each one gained.
pub fn item_gain_listing(id id: Int, items items: List(Int)) -> Listed {
  typed_listing(id:, type_id: item_gain_checklist_type, objects: items)
}

/// The same, a type 80 achievement whose slots name these Item2 rows, each one consumed.
pub fn item_use_listing(id id: Int, items items: List(Int)) -> Listed {
  typed_listing(id:, type_id: item_use_checklist_type, objects: items)
}

/// The same, a type 1 achievement of this value whose objectId is this creature (a Creature2 row),
/// with no slot: the client holds a counter's kills in word A and needs `value` of them.
pub fn counter_listing(
  id id: Int,
  creature creature: Int,
  value value: Int,
) -> Listed {
  Listed(
    ..typed_listing(id:, type_id: kill_counter_type, objects: []),
    value:,
    object_id: creature,
  )
}

/// The same, a type 2 achievement of this value whose objectId is this TargetGroup row: the
/// client holds the count in word A and needs `value` of them.
pub fn group_listing(id id: Int, group group: Int, value value: Int) -> Listed {
  Listed(
    ..counter_listing(id:, creature: group, value:),
    achievement_type_id: group_counter_type,
  )
}

/// The same, a type 54 achievement that a character of this level completes: the client's progress
/// is the player's level and its need is `value`.
pub fn level_listing(id id: Int, level level: Int) -> Listed {
  Listed(..typed_listing(id:, type_id: level_type, objects: []), value: level)
}

/// The same, a type 42 achievement that a character standing at this reputation level with this
/// Faction2 completes: the client's need is the threshold of the level `objectIdAlt`, its progress
/// the player's reputation with the faction `objectId`.
pub fn standing_listing(
  id id: Int,
  faction faction: Int,
  level level: Int,
) -> Listed {
  Listed(
    ..typed_listing(id:, type_id: standing_type, objects: []),
    value: 1,
    object_id: faction,
    object_id_alt: level,
  )
}

/// An achievement of a type that names its object in the objectId column, with this value and no
/// slot: the counted types (15, 35, 37, 82) and type 3, which names none.
pub fn object_listing(
  id id: Int,
  type_id type_id: Int,
  object object: Int,
  value value: Int,
) -> Listed {
  Listed(..typed_listing(id:, type_id:, objects: []), value:, object_id: object)
}

/// An achievement of a type whose checklist rows name its objects, with this value: types 40, 45
/// and 76.
pub fn valued_listing(
  id id: Int,
  type_id type_id: Int,
  objects objects: List(Int),
  value value: Int,
) -> Listed {
  Listed(..typed_listing(id:, type_id:, objects:), value:)
}

/// The same, a type 104 achievement whose slots each name one of these creatures (Creature2
/// rows) and the emote to use at it (`AchievementChecklist.type104.objectIdAlt`).
pub fn emote_listing(
  id id: Int,
  emote emote: Int,
  creatures creatures: List(Int),
) -> Listed {
  Listed(
    ..listing(id:, quests: []),
    achievement_type_id: emote_checklist_type,
    slots: list.map(creatures, fn(object_id) {
      Slot(object_id:, object_id_alt: emote, prerequisite_id: 0)
    }),
  )
}

/// The TradeskillAchievementReward row of the fixture each added one copies.
const copied_reward = 162

/// The first id of an added reward row: above every id of the client's table.
const first_reward_id = 90_000

/// The rows with one TradeskillAchievementReward row added for each of these achievements, naming
/// its recipes (eight at most) in the schematic columns.
pub fn rewarding(
  rows rows: fixture_tables.Rows,
  rewards rewards: List(#(Int, List(Int))),
) -> fixture_tables.Rows {
  list.index_fold(rewards, rows, fn(rows, reward, index) {
    let #(achievement_id, recipes) = reward
    let cells =
      list.index_map(
        list.append(recipes, list.repeat(0, 8 - list.length(recipes))),
        fn(recipe, column) {
          #("tradeSkillSchematicId0" <> int.to_string(column), Integer(recipe))
        },
      )
    refused_or(
      fixture_tables.add(
        rows:,
        table: "TradeskillAchievementReward",
        copy_of: copied_reward,
        id: first_reward_id + index,
        with: [#("achievementId", Integer(achievement_id)), ..cells],
      ),
    )
  })
}

/// `with_listed` whose achievements reward these recipes (`rewarding`).
pub fn with_rewards(
  listed listed: List(Listed),
  rewards rewards: List(#(Int, List(Int))),
  body body: fn(table_store.Tables) -> a,
) -> a {
  let rows =
    listed_rows(rows: fixture_tables.rows(), listed:) |> rewarding(rewards:)
  fixture_tables.on_rows(rows:, reaching: [], body:)
}

/// Runs the body on the fixture's tables with these achievements added, built on the body's
/// heap; the shared tables are not touched.
pub fn with_listed(
  listed listed: List(Listed),
  body body: fn(table_store.Tables) -> a,
) -> a {
  with_listed_after(changes: [], listed:, body:)
}

/// Runs the body on the fixture's tables with these rows changed (each a table, an id and the
/// cells to replace, as `fixture_tables.change` takes them) and then these achievements added.
pub fn with_listed_after(
  changes changes: List(#(String, Int, List(#(String, Cell)))),
  listed listed: List(Listed),
  body body: fn(table_store.Tables) -> a,
) -> a {
  let changed =
    refused_or(fixture_tables.change_all(
      rows: fixture_tables.rows(),
      edits: changes,
    ))
  fixture_tables.on_rows(
    rows: listed_rows(rows: changed, listed:),
    reaching: [],
    body:,
  )
}

/// A row of the fixture to add besides the achievements: a WorldZone under a parent, or a
/// Creature2.
pub type Added {
  AddedZone(world_zone_id: Int, parent_zone_id: Int)
  AddedCreature(creature_id: Int)
  /// A TargetGroup of this type whose data words are these (the other words 0).
  AddedGroup(target_group_id: Int, type_id: Int, words: List(Int))
  /// A Prerequisite whose one condition is of this type, which the gate cannot read.
  AddedPrerequisite(prerequisite_id: Int, type_id: Int)
  /// A Prerequisite whose one condition is of this type, comparison and value (the objectId 0).
  AddedCondition(
    prerequisite_id: Int,
    type_id: Int,
    comparison: Int,
    value: Int,
  )
}

/// Runs the body on the fixture's tables with these rows added and then these achievements added,
/// built on the body's heap; the shared tables are not touched. The ids of the added rows are the
/// client's own where a test reads the live rows' shape, and the rows are copies of the fixture's
/// (`copied_zone`, `copied_creature`).
pub fn with_listed_and_added(
  added added: List(Added),
  listed listed: List(Listed),
  body body: fn(table_store.Tables) -> a,
) -> a {
  let rows =
    list.fold(added, fixture_tables.rows(), fn(rows, one) {
      refused_or(case one {
        AddedZone(world_zone_id:, parent_zone_id:) ->
          fixture_tables.add(
            rows:,
            table: "WorldZone",
            copy_of: copied_zone,
            id: world_zone_id,
            with: [#("parentZoneId", Integer(parent_zone_id))],
          )
        AddedCreature(creature_id:) ->
          fixture_tables.add(
            rows:,
            table: "Creature2",
            copy_of: copied_creature,
            id: creature_id,
            with: [],
          )
        AddedPrerequisite(prerequisite_id:, type_id:) ->
          Ok(prerequisite_of_type(rows:, id: prerequisite_id, type_id:))
        AddedCondition(prerequisite_id:, type_id:, comparison:, value:) ->
          fixture_tables.add(
            rows:,
            table: "Prerequisite",
            copy_of: dominion_only,
            id: prerequisite_id,
            with: [
              #("prerequisiteTypeId0", Integer(type_id)),
              #("prerequisiteComparisonId0", Integer(comparison)),
              #("objectId0", Integer(0)),
              #("value0", Integer(value)),
            ],
          )
        AddedGroup(target_group_id:, type_id:, words:) ->
          fixture_tables.add(
            rows:,
            table: "TargetGroup",
            copy_of: copied_group,
            id: target_group_id,
            with: [
              #("type", Integer(type_id)),
              ..list.index_map(
                list.append(words, list.repeat(0, 7 - list.length(words))),
                fn(word, index) {
                  #("data" <> int.to_string(index), Integer(word))
                },
              )
            ],
          )
      })
    })
  fixture_tables.on_rows(rows: listed_rows(rows:, listed:), reaching: [], body:)
}

/// The rows with these achievements added: each an Achievement row and a checklist row to a slot,
/// for a test that edits the rows further before it loads them.
pub fn listed_rows(
  rows rows: fixture_tables.Rows,
  listed listed: List(Listed),
) -> fixture_tables.Rows {
  let #(rows, _) =
    list.fold(listed, #(rows, first_checklist_id), fn(held, one) {
      let #(rows, next_id) = held
      let with_achievement =
        refused_or(
          fixture_tables.add(
            rows:,
            table: "Achievement",
            copy_of: copied_achievement,
            id: one.id,
            with: [
              #("achievementTypeId", Integer(one.achievement_type_id)),
              #("flags", Integer(one.flags)),
              #("value", Integer(one.value)),
              #("objectId", Integer(one.object_id)),
              #("objectIdAlt", Integer(one.object_id_alt)),
              #("prerequisiteId", Integer(one.prerequisite_id)),
              #("prerequisiteIdServer", Integer(one.prerequisite_id_server)),
            ],
          ),
        )
      list.index_fold(
        one.slots,
        #(with_achievement, next_id),
        fn(held, slot, bit) {
          let #(rows, id) = held
          #(
            refused_or(
              fixture_tables.add(
                rows:,
                table: "AchievementChecklist",
                copy_of: copied_checklist,
                id:,
                with: [
                  #("achievementId", Integer(one.id)),
                  #("bit", Integer(bit)),
                  #("objectId", Integer(slot.object_id)),
                  #("objectIdAlt", Integer(slot.object_id_alt)),
                  #("prerequisiteId", Integer(slot.prerequisite_id)),
                ],
              ),
            ),
            id + 1,
          )
        },
      )
    })
  rows
}

/// The rows with one Prerequisite added, a copy of the Dominion's whose first condition has this
/// type, for a row of the client's tables the server cannot read: types 193 and 290 are the ones a
/// type 5 achievement names.
pub fn prerequisite_of_type(
  rows rows: fixture_tables.Rows,
  id id: Int,
  type_id type_id: Int,
) -> fixture_tables.Rows {
  refused_or(
    fixture_tables.add(
      rows:,
      table: "Prerequisite",
      copy_of: dominion_only,
      id:,
      with: [#("prerequisiteTypeId0", Integer(type_id))],
    ),
  )
}

fn refused_or(
  result: Result(fixture_tables.Rows, fixture_tables.Refusal),
) -> fixture_tables.Rows {
  case result {
    Ok(rows) -> rows
    Error(refusal) -> panic as fixture_tables.describe(refusal)
  }
}

/// An entry the character holds: the words and the completion time.
pub fn held(
  id id: Int,
  word_a word_a: Int,
  completed completed_filetime: Int,
) -> HeldAchievement {
  HeldAchievement(achievement_id: id, word_a:, word_b: 0, completed_filetime:)
}

/// The entry of a checklist whose slots at these bits are set, not complete.
pub fn ticked(id id: Int, word_a word_a: Int) -> HeldAchievement {
  held(id:, word_a:, completed: 0)
}

/// The entry of an achievement of one slot once that slot is met, completed at the clock of the
/// character and connection tests (`world_entry_support.filetime`, which the connection's
/// `filetime` is).
pub fn met(id id: Int) -> HeldAchievement {
  held(id:, word_a: 1, completed: world_entry_support.filetime)
}

/// The entry of a checklist whose slots at these bits are set and which the moment of the test
/// (`now_filetime`) completed.
pub fn completed(id id: Int, word_a word_a: Int) -> HeldAchievement {
  held(id:, word_a:, completed: now_filetime)
}

/// The bit fields of these entries as the client's reader takes them: each Achievement id in 15
/// bits, the two words in 32 and the completion time in 64 (`opcode.0xae`).
pub fn entry_fields(
  entries entries: List(#(Int, Int, Int, Int)),
) -> List(#(Int, Int)) {
  list.flat_map(entries, fn(entry) {
    let #(id, word_a, word_b, time) = entry
    [#(15, id), #(32, word_a), #(32, word_b), #(64, time)]
  })
}

/// The message entries these tuples (id, word A, word B, completion time) make.
pub fn entry_values(
  entries entries: List(#(Int, Int, Int, Int)),
) -> List(AchievementEntry) {
  list.map(entries, fn(entry) {
    let #(achievement_id, word_a, word_b, completed_filetime) = entry
    AchievementEntry(achievement_id:, word_a:, word_b:, completed_filetime:)
  })
}

/// A moment of a turn-in as the step clock gives it, a Windows FILETIME (ticks of 100 ns since
/// 1601, `opcode.0xae`): the Unix moment 1,700,000,000,000 ms, which is (ms + 11,644,473,600,000)
/// * 10,000.
pub const now_filetime = 133_444_736_000_000_000

/// What a batch of events that name these subjects earns a character that holds these entries, at
/// the moment of the test (`now_filetime`).
pub fn earn_by(
  tables tables: table_store.Tables,
  held held: List(HeldAchievement),
  subjects subjects: List(achievement_earn.Subject),
  asker asker: Asker,
) -> achievement_earn.Earned {
  achievement_earn.earned_by(tables:, held:, subjects:, asker:, now_filetime:)
}

/// The ids of the entries that changed.
pub fn changed_ids(earned earned: achievement_earn.Earned) -> List(Int) {
  ids(entries: earned.changes)
}

/// The asker of an Exile (faction 167) of the level, with an empty quest log.
pub fn exile(level level: Int) -> Asker {
  asker(level:, faction: 167)
}

/// The asker of a Dominion character (faction 166) of the level, with an empty quest log.
pub fn dominion(level level: Int) -> Asker {
  asker(level:, faction: 166)
}

fn asker(level level: Int, faction faction: Int) -> Asker {
  let scene = quest_turn_in_support.scene(quest_id: 10_520)
  quest_turn_in_support.asker(
    scene: quest_turn_in_support.Scene(
      ..scene,
      log: [],
      level:,
      factions: Factions(current: faction, base: faction),
    ),
  )
}

/// The same asker, whose checker holds these entries as the client's tree holds them after the
/// 0x00AE list (`opcode.0xae`): the view the list makes of them on these tables
/// (`achievement_book.view`), so an Achievement not among them, with no row or a guild's row,
/// measures 0.
pub fn holding(
  asker asker: Asker,
  tables tables: table_store.Tables,
  held held: List(HeldAchievement),
) -> Asker {
  Asker(
    ..asker,
    checker: Checker(
      ..asker.checker,
      achievements: Some(achievement_book.view(tables:, held:)),
    ),
  )
}

/// The same asker, who holds these tiers in the tradeskills (a tradeskill's id and the tier the
/// player holds in it; a tradeskill not listed measures 0, `0x14049f0f0`).
pub fn at_tradeskill_tiers(
  asker asker: Asker,
  tiers tiers: List(#(Int, Int)),
) -> Asker {
  Asker(
    ..asker,
    checker: Checker(..asker.checker, tradeskill_tiers: dict.from_list(tiers)),
  )
}

/// The ids of the entries, in order.
pub fn ids(entries entries: List(HeldAchievement)) -> List(Int) {
  list.map(entries, fn(entry) { entry.achievement_id })
}

/// The update of these entries as the client's reader takes it: remove 0 and each whole entry.
pub fn update_of(entries entries: List(HeldAchievement)) -> AchievementUpdate {
  AchievementUpdate(
    remove: 0,
    entries: list.map(entries, fn(entry) {
      AchievementEntry(
        achievement_id: entry.achievement_id,
        word_a: entry.word_a,
        word_b: entry.word_b,
        completed_filetime: entry.completed_filetime,
      )
    }),
  )
}

/// The rows of the client's Achievement table of this type, in id order.
pub fn rows_of_type(
  tables tables: table_store.Tables,
  type_id type_id: Int,
) -> List(achievement.Achievement) {
  achievement.all(tables)
  |> list.filter(fn(row) { row.achievement_type_id == type_id })
}

/// One end of the input: the state it leaves and what it asks.
pub fn end_of_input_taken(
  state state: State,
  rules rules: Rules,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [loot.end_of_input()])
}

/// The character after the store saved the achievements asked of it, and what the rule did then.
pub fn saved(state state: State, rules rules: Rules) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    driver.an_achievements_answer(answer: store.AchievementsSaved),
  ])
}

/// A held path mission of this objective word.
pub fn mission_row(
  mission mission: Int,
  completed completed: Bool,
  word word: Int,
) -> store.HeldPathMission {
  store.HeldPathMission(
    path_mission_id: mission,
    completed:,
    objective_word: word,
    state_word: 0,
  )
}
