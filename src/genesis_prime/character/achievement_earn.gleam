//// The rule that ticks the type 6 achievements (checklists of quests) a completed quest names.
////
//// ```
//// completed quest ─▶ its slots (by-quest index) ─▶ per achievement, in ascending id:
////                       skip a guild row, a complete entry, a slot already set
////                       gate: Achievement.prerequisiteId, prerequisiteIdServer, the slot's own
////                       tick the bit; every named slot set ─▶ the entry is complete, with the time
//// ```
////
//// - **A slot** is an AchievementChecklist row of a type 6 achievement with a bit below 32 and
////   an objectId that is not 0, the first row of a bit, as the client builds them
////   (`BuildAchievementRecords` `0x1406431b0`). The number of slots is the needed count of the
////   row (`0x14048c320`); the value column is not read.
//// - **The client replaces an entry whole** (`opcode.0xae`, `opcode.0xaf`) and raises the
////   completion and adds the points for each entry whose time is not 0, so a change holds every
////   bit set so far and a complete entry is never changed again.
//// - **The gate** reads both prerequisite columns of the achievement and the slot's own: the
////   column `prerequisiteIdServer` is read by no client file, so a row ticks only when every
////   one of them holds. A prerequisite that is unmet ticks nothing quietly; one the server cannot
////   read (a condition it has no case for, or a row that is missing) ticks nothing and is
////   reported, which is not the same as unmet.
//// - **Two choices of the server.** Every gate of one completion reads the entries the character
////   held before the completion's changes, since the client's order is not read. The column
////   `Achievement.prerequisiteId` is read with the achievement counted as earned (rows 5421 and
////   5422 ask for themselves there, which would otherwise hold their own completion back
////   for ever); the server column and the slot's own are read as they are.
//// - **A guild row** (flags bit 4) is refused: the client adds its points to the guild's, and the
////   server holds no guild's list. A hidden row (flags bit 2) ticks like any other.
//// - **Built once**, when the tables load (genesis_prime/root/table_loader/derivation): the slots
////   of each quest and the bits of each achievement's slots.

import genesis_prime/character/quest/quest
import genesis_prime/data/table/achievement
import genesis_prime/data/table/achievement_checklist.{type AchievementChecklist}
import genesis_prime/data/table/id.{AchievementId}
import genesis_prime/data/table/loader/store as table_store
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

/// The type of the achievements that are checklists of quests.
const quest_checklist_type = 6

/// The first bit of a checklist's word A that no slot has: the word holds 32 slots.
const slot_bit_limit = 32

/// One slot of a type 6 achievement's checklist that a quest fills: the achievement, its bit in
/// word A and the prerequisite of the checklist row.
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

/// What a completed quest earns: the entries to save with their whole new words, in ascending
/// achievement id, and the rows the gate could not read.
pub type Earned {
  Earned(changes: List(store.HeldAchievement), unread: List(Unread))
}

/// What a slot names: a quest, as a type 6 slot does, or a creature, as a type 5 slot does. The
/// two kinds are numbered apart in the tables, so a bare id would name a slot of the other kind.
pub type Subject {
  Quest(quest_id: Int)
  Creature(creature_id: Int)
}

/// The slots that name each subject, and the bits of the slots of each achievement.
type Index {
  Index(by_subject: Dict(Subject, List(Slot)), slot_bits: Dict(Int, Int))
}

/// The key of the index in the tables' store.
const index_key: table_store.DerivedKey(Index) =
  table_store.DerivedKey("AchievementSlots")

/// The index as a value the tables' load builds once, under the tables' key, so a completed quest
/// reads its slots without a pass over the checklist.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: index_key, build: fn(tables) {
    Ok(build(tables:))
  })
}

fn build(tables tables: table_store.Tables) -> Index {
  let type_6 =
    achievement.all(tables)
    |> list.filter(fn(row) {
      is_quest_checklist(type_id: row.achievement_type_id)
    })
    |> list.map(fn(row) { row.id })
    |> set.from_list
  let #(kept, _) =
    achievement_checklist.all(tables)
    |> list.filter(fn(row) {
      set.contains(type_6, row.achievement_id)
      && row.bit >= 0
      && row.bit < slot_bit_limit
      && row.object_id != 0
    })
    |> list.fold(#([], set.new()), fn(held, row) {
      let #(slots, seen) = held
      let place = #(row.achievement_id, row.bit)
      case set.contains(seen, place) {
        True -> held
        False -> #([row, ..slots], set.insert(seen, place))
      }
    })
  let in_order =
    list.sort(kept, fn(a, b) {
      int.compare(
        a.achievement_id * slot_bit_limit + a.bit,
        b.achievement_id * slot_bit_limit + b.bit,
      )
    })
  Index(
    by_subject: list.fold(
      list.reverse(in_order),
      dict.new(),
      fn(by_subject, row) {
        dict.upsert(by_subject, Quest(quest_id: row.object_id), fn(found) {
          [slot_of(row), ..option.unwrap(found, [])]
        })
      },
    ),
    slot_bits: list.fold(in_order, dict.new(), fn(bits, row) {
      dict.upsert(bits, row.achievement_id, fn(found) {
        int.bitwise_or(
          option.unwrap(found, 0),
          int.bitwise_shift_left(1, row.bit),
        )
      })
    }),
  )
}

/// Whether an Achievement type number is the checklist of quests.
fn is_quest_checklist(type_id type_id: Int) -> Bool {
  type_id == quest_checklist_type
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

/// The quests that name a slot of a type 6 achievement, in ascending order.
pub fn indexed_quests(tables tables: table_store.Tables) -> List(Int) {
  let Index(by_subject:, ..) = table_store.derived(tables:, key: index_key)
  dict.keys(by_subject)
  |> list.filter_map(fn(subject) {
    case subject {
      Quest(quest_id:) -> Ok(quest_id)
      Creature(..) -> Error(Nil)
    }
  })
  |> list.sort(int.compare)
}

/// The creatures that name a slot of a type 5 achievement, in ascending order.
pub fn indexed_creatures(tables tables: table_store.Tables) -> List(Int) {
  let Index(by_subject:, ..) = table_store.derived(tables:, key: index_key)
  dict.keys(by_subject)
  |> list.filter_map(fn(subject) {
    case subject {
      Creature(creature_id:) -> Ok(creature_id)
      Quest(..) -> Error(Nil)
    }
  })
  |> list.sort(int.compare)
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
/// achievement, in ascending achievement id.
pub fn earned_by(
  tables _tables: table_store.Tables,
  held _held: List(store.HeldAchievement),
  subjects _subjects: List(Subject),
  asker _asker: quest.Asker,
  now_filetime _now_filetime: Int,
) -> Earned {
  Earned(changes: [], unread: [])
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
  let slots = slots_of(tables:, subject: Quest(quest_id:))
  let outcomes =
    list.map(
      list.unique(list.map(slots, fn(slot) { slot.achievement_id })),
      fn(achievement_id) {
        tick_achievement(
          tables:,
          entry: entry_of(held:, achievement_id:),
          slots: list.filter(slots, fn(slot) {
            slot.achievement_id == achievement_id
          }),
          asker:,
          now_filetime:,
        )
      },
    )
  Earned(
    changes: list.filter_map(outcomes, fn(outcome) {
      option.to_result(outcome.change, Nil)
    }),
    unread: list.flat_map(outcomes, fn(outcome) { outcome.unread }),
  )
}

/// The entries a character holds once `changes` are saved: each change replaces the entry of its
/// achievement whole, or joins the others, and the list stays in ascending achievement id.
pub fn applied(
  held held: List(store.HeldAchievement),
  changes changes: List(store.HeldAchievement),
) -> List(store.HeldAchievement) {
  let changed = list.map(changes, fn(entry) { entry.achievement_id })
  list.filter(held, fn(entry) { !list.contains(changed, entry.achievement_id) })
  |> list.append(changes)
  |> list.sort(fn(a, b) { int.compare(a.achievement_id, b.achievement_id) })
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

/// What one achievement's slots that the quest names change, if anything, and the prerequisites
/// the gate could not read.
type Ticked {
  Ticked(change: option.Option(store.HeldAchievement), unread: List(Unread))
}

/// The entry a character holds of an achievement, or an empty one.
fn entry_of(
  held held: List(store.HeldAchievement),
  achievement_id achievement_id: Int,
) -> store.HeldAchievement {
  list.find(held, fn(entry) { entry.achievement_id == achievement_id })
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
      case
        gate(tables:, achievement: row, checks: [
          #(
            row.prerequisite_id,
            counting_itself(
              asker:,
              achievement_id: entry.achievement_id,
              now_filetime:,
            ),
          ),
          #(row.prerequisite_id_server, asker),
        ])
      {
        Error(unread) -> Ticked(change: option.None, unread:)
        Ok(Nil) ->
          tick_open_slots(
            tables:,
            achievement: row,
            entry:,
            open:,
            asker:,
            now_filetime:,
          )
      }
    }
  }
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
