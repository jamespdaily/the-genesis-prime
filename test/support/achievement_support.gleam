//// What the achievement tests share: type 6 achievements added to the fixture's rows, the held
//// entries a character carries, and the askers of the two factions.
////
//// - An added achievement is a copy of the fixture's Achievement 1059 (type 6, a quest checklist)
////   with the flags and the prerequisites the test names, and each of its slots a copy of the
////   fixture's AchievementChecklist 641 with the quest, the slot's bit (its place in the list)
////   and the slot's own prerequisite. The ids stand in no client row: achievement ids stay below
////   32768 (the 15 bits of the 0xAE entry), the checklist ids are above the client's, and the
////   quests are numbers no Quest2 row holds, so the rule is read against the rows alone.
//// - A FILETIME is the Windows tick count of a moment: the 100 ns ticks since 1601, which is
////   11,644,473,600,000 ms before the Unix epoch (`opcode.0xae`).

import character/quest/quest_turn_in_support
import genesis_prime/character/quest/quest.{type Asker, Asker}
import genesis_prime/data/message/achievement_entry.{
  type AchievementEntry, AchievementEntry,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldAchievement, HeldAchievement}
import genesis_prime/shared/quest/prerequisite.{Checker, Factions}
import gleam/dict
import gleam/list
import gleam/option.{Some}
import support/fixture_tables
import support/planted_table.{type Cell, Integer}

/// The Achievement of the fixture each added one copies.
const copied_achievement = 1059

/// The AchievementChecklist row of the fixture each added slot copies.
const copied_checklist = 641

/// The first id of an added checklist row: above every id of the client's table.
const first_checklist_id = 90_000

/// The prerequisite of the Dominion (a faction 166 check, `Prerequisite` 18).
pub const dominion_only = 18

/// The prerequisite of the Exile (a faction 167 check, `Prerequisite` 19).
pub const exile_only = 19

/// One slot of an added achievement: the quest it names and the slot's own prerequisite.
pub type Slot {
  Slot(quest_id: Int, prerequisite_id: Int)
}

/// An achievement to add: its id, its flags, its value column, its two prerequisite columns and
/// its slots in order (the slot at index n is the checklist bit n).
pub type Listed {
  Listed(
    id: Int,
    flags: Int,
    value: Int,
    prerequisite_id: Int,
    prerequisite_id_server: Int,
    slots: List(Slot),
  )
}

/// An achievement of the two columns' prerequisites 0, no flags and the value 0, whose slots name
/// these quests and no prerequisite.
pub fn listing(id id: Int, quests quests: List(Int)) -> Listed {
  Listed(
    id:,
    flags: 0,
    value: 0,
    prerequisite_id: 0,
    prerequisite_id_server: 0,
    slots: list.map(quests, fn(quest_id) { Slot(quest_id:, prerequisite_id: 0) }),
  )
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
  let #(rows, _) =
    list.fold(listed, #(changed, first_checklist_id), fn(held, one) {
      let #(rows, next_id) = held
      let with_achievement =
        refused_or(
          fixture_tables.add(
            rows:,
            table: "Achievement",
            copy_of: copied_achievement,
            id: one.id,
            with: [
              #("flags", Integer(one.flags)),
              #("value", Integer(one.value)),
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
                  #("objectId", Integer(slot.quest_id)),
                  #("prerequisiteId", Integer(slot.prerequisite_id)),
                ],
              ),
            ),
            id + 1,
          )
        },
      )
    })
  fixture_tables.on_rows(rows:, reaching: [], body:)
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

/// The entry of a checklist whose slots at these bits are set and which the moment of a turn-in
/// (`now_unix_ms`) completed.
pub fn completed(id id: Int, word_a word_a: Int) -> HeldAchievement {
  held(id:, word_a:, completed: filetime_of(unix_ms: now_unix_ms))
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

/// The FILETIME of a Unix moment in milliseconds: the ticks of 100 ns since 1601
/// (`opcode.0xae`).
pub fn filetime_of(unix_ms unix_ms: Int) -> Int {
  { unix_ms + 11_644_473_600_000 } * 10_000
}

/// A moment of a turn-in, in Unix milliseconds.
pub const now_unix_ms = 1_700_000_000_000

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
/// 0x00AE list (`opcode.0xae`): these and nothing else, so an Achievement not among them
/// measures 0.
pub fn holding(asker asker: Asker, held held: List(HeldAchievement)) -> Asker {
  Asker(
    ..asker,
    checker: Checker(
      ..asker.checker,
      achievements: Some(
        dict.from_list(
          list.map(held, fn(entry) {
            #(
              entry.achievement_id,
              AchievementEntry(
                achievement_id: entry.achievement_id,
                word_a: entry.word_a,
                word_b: entry.word_b,
                completed_filetime: entry.completed_filetime,
              ),
            )
          }),
        ),
      ),
    ),
  )
}

/// The ids of the entries, in order.
pub fn ids(entries entries: List(HeldAchievement)) -> List(Int) {
  list.map(entries, fn(entry) { entry.achievement_id })
}
