//// The quest log's rules (`genesis_prime/character/quest/quest_log`): which saved quest the
//// client would refuse at a load, and what the log sent at a play entry (0x35F)
//// carries for a periodic quest. Expected values come from these places.
//// - `opcode.0x35f.unknown_quest`: the client answers a quest id it has no Quest2
////   row for with the Client/Server Data Mismatch disconnect.
//// - `opcode.0x35f.active_state_crash` and 0x1405fbdc0 (the client's quest state
////   setter): the active list holds a quest's progress for its objectives, and a
////   placeholder objective replaces the quest's type 31 objective slot.
//// - `0x1405fb350.completed_bit` and 0x140489aa0: a periodic quest completed in
////   its current period is flagged in the completed list; the period of a quest is
////   its `Quest2.questRepeatPeriodEnum` (`table_rows -- Quest2 1857 9713 9714 9715
////   2347`: 1, 2, 3, 4 and 0 for the one-time quest 2347).
//// - The reset instants are the server's choice: daily at 10:00
////   UTC, weekly on Tuesday at 10:00 UTC, monthly and yearly at the first daily
////   reset of the month and year. The instants below are calendar dates read off a
////   calendar: 2025-04-24 20:26:40 UTC (a Thursday) is the entry time the tests'
////   connections run at (`world_entry_support.filetime`), the daily reset of that
////   day was 2025-04-24 10:00:00 UTC, the weekly one 2025-04-22 10:00:00 UTC (the
////   Tuesday before), the monthly one 2025-04-01 10:00:00 UTC and the yearly one
////   2025-01-01 10:00:00 UTC.

import character/world_entry_support
import genesis_prime/character/quest/quest_log
import genesis_prime/character/world_entry
import genesis_prime/data/message/quest_completed.{type QuestCompleted}
import genesis_prime/data/message/quest_log as quest_message
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/step/step.{LogError, Now}
import genesis_prime/platform/store/store.{type QuestRow}
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/string
import shared/creature/spawn_support
import support/character_tables
import support/connection_rule_support as support
import support/game_connection_support
import support/quest_support
import tools/owned_test

/// The store's answer holding these quest rows, for a play of the tests'
/// character: what the load leads to.
fn loaded_holding(quests quests: List(QuestRow)) -> world_entry.Loaded {
  world_entry_support.loaded_holding(
    tables: character_tables.shared(),
    character: game_connection_support.world_character(),
    items: [],
    saved_experience: None,
    quests:,
  ).1
}

/// The text of the fault a load of these rows ends in.
fn fault_of(quests quests: List(QuestRow)) -> String {
  let assert world_entry.Fault(text:) = loaded_holding(quests:)
    as "the quest log the client would refuse fails the load"
  text
}

/// What the load of these rows refuses, from the log's own function.
fn refused_by_the_load(quests quests: List(QuestRow)) -> quest_log.Refused {
  let assert Error(refused) =
    quest_log.from_rows(rows: quests, tables: character_tables.shared())
    as "the rows are ones the client would refuse"
  refused
}

pub fn a_saved_entry_the_client_would_refuse_fails_the_load_test() -> Nil {
  use <- owned_test.run(10_000)
  // The same rows, each with one fault of the kind the client's code refuses, and
  // the quest and the kind of fault the load names.
  let refused = [
    #(
      "an id with no Quest2 row (opcode.0x35f.unknown_quest)",
      quest_support.accepted(quest_id: quest_support.no_row, progress: []),
      quest_log.Refused(
        quest_id: quest_support.no_row,
        reason: quest_log.NoQuest2Row,
      ),
    ),
    #(
      "a quest the client has no row for in the second list too",
      quest_support.known(quest_id: quest_support.no_row, state: 6),
      quest_log.Refused(
        quest_id: quest_support.no_row,
        reason: quest_log.NoQuest2Row,
      ),
    ),
    #(
      "two progress values for a quest of one objective (0x1405fbdc0)",
      quest_support.accepted(quest_id: quest_support.daily, progress: [1, 2]),
      quest_log.Refused(
        quest_id: quest_support.daily,
        reason: quest_log.ProgressCountIsNotObjectiveCount(
          progress: 2,
          objectives: 1,
        ),
      ),
    ),
    #(
      "no progress value for a quest of one objective (0x1405fbdc0 counts the objectives the entry holds the progress of)",
      quest_support.accepted(quest_id: quest_support.daily, progress: []),
      quest_log.Refused(
        quest_id: quest_support.daily,
        reason: quest_log.ProgressCountIsNotObjectiveCount(
          progress: 0,
          objectives: 1,
        ),
      ),
    ),
    #(
      "one progress value for a quest of three objectives",
      quest_support.accepted(quest_id: quest_support.one_time, progress: [1]),
      quest_log.Refused(
        quest_id: quest_support.one_time,
        reason: quest_log.ProgressCountIsNotObjectiveCount(
          progress: 1,
          objectives: 3,
        ),
      ),
    ),
    #(
      "one progress value for a quest of two objectives",
      quest_support.accepted(
        quest_id: quest_support.daily_two_objectives,
        progress: [1],
      ),
      quest_log.Refused(
        quest_id: quest_support.daily_two_objectives,
        reason: quest_log.ProgressCountIsNotObjectiveCount(
          progress: 1,
          objectives: 2,
        ),
      ),
    ),
    #(
      "a placeholder that is no QuestObjective row, on a quest with a type 31 slot (0x1405fbdc0)",
      quest_support.active(
        quest_id: quest_support.daily_with_a_placeholder,
        state: 2,
        placeholder: 999_999,
        tracked: False,
        done_mask: 0,
        progress: [0],
      ),
      quest_log.Refused(
        quest_id: quest_support.daily_with_a_placeholder,
        reason: quest_log.NoPlaceholderRow(objective_id: 999_999),
      ),
    ),
  ]
  list.each(refused, fn(case_) {
    let #(what, row, expected) = case_
    assert refused_by_the_load(quests: [row]) == expected as what
    let text = fault_of(quests: [row])
    assert string.contains(
      text,
      "quest " <> int.to_string(expected.quest_id) <> ":",
    )
      as { what <> ": the fault names the quest, got: " <> text }
  })
  // The quests are also refused after the first, in the order the rows came.
  let text =
    fault_of(quests: [
      quest_support.completed(
        quest_id: quest_support.one_time,
        at: 1_745_488_800,
      ),
      quest_support.accepted(quest_id: quest_support.daily, progress: [1, 2]),
    ])
  assert string.contains(text, "quest 1857:")
    as "a quest the client accepts before it does not hide the one it refuses"
  // The same quests with rows the client accepts load.
  let accepted = [
    quest_support.accepted(quest_id: quest_support.one_time, progress: [4, 0, 9]),
    quest_support.accepted(quest_id: quest_support.daily, progress: [1]),
    quest_support.active(
      quest_id: quest_support.daily_with_a_placeholder,
      state: 2,
      placeholder: quest_support.placeholder_objective,
      tracked: True,
      done_mask: 1,
      progress: [1],
    ),
    quest_support.completed(quest_id: quest_support.weekly, at: 1_745_488_800),
    quest_support.known(quest_id: quest_support.monthly, state: 5),
  ]
  let assert world_entry.Join(..) = loaded_holding(quests: accepted)
    as "rows within the client's quest rows load, so the faults above are the rows', not the test's"
  // The state setter looks a placeholder id up only for a quest that has a type 31
  // slot and puts the row it finds there, whatever its type (0x1405fbdc0), so it
  // refuses neither a placeholder id on a quest with no such slot, which it does
  // not look at, nor a row of another type, which it puts in the slot.
  let placeholder_rows = [
    quest_support.active(
      quest_id: quest_support.daily,
      state: 1,
      placeholder: quest_support.placeholder_objective,
      tracked: False,
      done_mask: 0,
      progress: [0],
    ),
    quest_support.active(
      quest_id: quest_support.daily_with_a_placeholder,
      state: 1,
      placeholder: quest_support.ordinary_objective,
      tracked: False,
      done_mask: 0,
      progress: [0],
    ),
  ]
  let assert world_entry.Join(..) = loaded_holding(quests: placeholder_rows)
    as "a placeholder id the state setter does not refuse loads"
  Nil
}

/// Kept: the end of the connection for a refused log is the host's decision;
/// the rule's part is `a_saved_entry_the_client_would_refuse_fails_the_load_test`.
pub fn a_refused_saved_log_ends_the_connection_with_one_error_line_test() -> Nil {
  use <- owned_test.run(10_000)
  // The connection ends for a refused log, writing no 0x35F and no entry.
  let #(_, taken) =
    game_connection_support.joining_holding(
      in_character_select: game_connection_support.in_select(),
      character: game_connection_support.world_character(),
      saved_health: None,
      saved_experience: None,
      quests: [
        quest_support.accepted(quest_id: quest_support.daily, progress: [1, 2]),
      ],
    )
  let assert [line] = support.logs_of(step: taken, level: LogError)
    as "one error line says the saved log is one the client would refuse"
  assert support.says(line, "quest 1857") && support.says(line, "would refuse")
    as "the line names the quest and what the client would do"
  assert support.asked(taken) == None as "no map is asked for the character"
  assert list.all(game_connection_support.written(taken:), fn(frame) {
    frame.message_id != quest_message.message_id
  })
    as "no quest log is sent to the client"
}

/// The completed list a log of these rows sends at the entry time, as pairs of
/// quest id and the period flag, and the reset time, after the log is read from
/// the rows and then sent.
fn completed_flags(
  rows rows: List(QuestRow),
) -> #(List(#(Int, Int)), Int, quest_log.QuestLog) {
  let assert Ok(log) =
    quest_log.from_rows(rows:, tables: character_tables.shared())
    as "the rows are quests the client accepts"
  let #(told, frame) =
    quest_log.login(
      log:,
      numbers: spawn_support.numbers,
      tables: character_tables.shared(),
      now: Now(monotonic_ms: 0, filetime: world_entry_support.filetime),
    )
  assert frame.message_id == quest_message.message_id
    as "the log is sent as 0x35F"
  let assert Ok(message) = quest_message.decode(frame.body)
    as "the frame the log is sent in decodes"
  #(
    list.map(message.completed, fn(entry: QuestCompleted) {
      #(entry.quest_id, entry.in_current_period)
    }),
    message.reset_time,
    told,
  )
}

pub fn the_login_log_marks_a_periodic_quest_done_only_when_completed_in_its_current_period_test() -> Nil {
  use <- owned_test.run(10_000)
  // Completed after the reset of its current period: the flag is set, and a
  // quest completed exactly at the reset instant is in the period that starts there.
  let #(flags, reset_time, told) =
    completed_flags(rows: [
      quest_support.completed(quest_id: quest_support.daily, at: 1_745_488_800),
      quest_support.completed(
        quest_id: quest_support.one_time,
        at: 1_745_496_000,
      ),
      quest_support.completed(
        quest_id: quest_support.daily_two_objectives,
        at: 1_745_488_799,
      ),
      quest_support.completed(quest_id: quest_support.weekly, at: 1_745_409_600),
      quest_support.completed(
        quest_id: quest_support.monthly,
        at: 1_743_588_000,
      ),
      quest_support.completed(quest_id: quest_support.yearly, at: 1_738_368_000),
    ])
  assert flags
    == [
      #(1857, 1),
      #(2347, 0),
      #(3204, 0),
      #(9713, 1),
      #(9714, 1),
      #(9715, 1),
    ]
    as "0x1405fb350.completed_bit: a daily quest done at or after 2025-04-24 10:00 and a weekly one done after 2025-04-22 10:00 carry the bit, one done a second before the daily reset does not, and a one-time quest (Quest2 2347, period 0) never does; a monthly quest done 2025-04-02 and a yearly one done 2025-02-01 are in their periods; all are in the completed list in quest id order"
  assert reset_time == 1_745_488_800
    as "the reset time sent is the latest reset instant, 2025-04-24 10:00:00 UTC, in Unix seconds"
  assert quest_log.told_reset(told) == 1_745_488_800
    as "the log remembers the time the client was told"
  // Completed before the reset of its current period: the flag is clear.
  let #(flags, _, _) =
    completed_flags(rows: [
      quest_support.completed(quest_id: quest_support.weekly, at: 1_745_315_999),
      quest_support.completed(
        quest_id: quest_support.monthly,
        at: 1_743_462_000,
      ),
      quest_support.completed(quest_id: quest_support.yearly, at: 1_735_646_400),
      quest_support.completed(quest_id: quest_support.daily, at: 1_745_402_400),
    ])
  assert flags == [#(1857, 0), #(9713, 0), #(9714, 0), #(9715, 0)]
    as "a weekly quest done a second before 2025-04-22 10:00, a monthly one done 2025-03-31 and a yearly one done 2024-12-31, a daily one done the day before, are each of an earlier period"
}

/// Quest 6723 (QuestObjective 10383, type 23 on TargetGroup 3568, count 15) as the tests'
/// tables hold it.
fn the_use_quest() -> quest_row.Quest {
  let assert Ok(quest) =
    quest_row.quest_of(tables: character_tables.shared(), id: 6723)
    as "the fixture holds quest 6723's rows"
  quest
}

/// Quest 6723 accepted with nothing done.
fn the_use_quest_fresh() -> quest_log.QuestLog {
  quest_support.log_of(rows: [quest_support.untouched(quest_id: 6723)])
}

pub fn the_quest_rows_carry_the_used_spawns_in_objective_then_spawn_order_test() -> Nil {
  use <- owned_test.run(10_000)
  // The rows hold each active quest's used objects as an objective index and a spawn id,
  // objective then spawn ascending, so a log that did not change saves the rows it
  // loaded; a quest that is not active holds none. Objective 0 holds forty spawns beyond 3 and
  // 7, given from the highest down: an Erlang map of more than 32 keys lists them out of
  // order, so only the sort puts them in order.
  let highest_first =
    int.range(from: 101, to: 141, with: [], run: fn(so_far, spawn) {
      [spawn, ..so_far]
    })
  let beyond = list.reverse(highest_first)
  let saved = [
    quest_support.accepted_with_used(
      quest_id: quest_support.one_time,
      progress: [2, 1, 0],
      used: list.flatten([
        [#(1, 9), #(0, 7), #(0, 3)],
        list.map(highest_first, fn(spawn) { #(0, spawn) }),
      ]),
    ),
    quest_support.accepted(quest_id: quest_support.daily, progress: [0]),
    quest_support.completed(quest_id: quest_support.weekly, at: 1_700_000_000),
    quest_support.known(quest_id: quest_support.monthly, state: 6),
  ]
  let log = quest_support.log_of(rows: saved)
  assert quest_support.used_of(log:, quest_id: quest_support.one_time)
    == list.flatten([
      [#(0, 3), #(0, 7)],
      list.map(beyond, fn(spawn) { #(0, spawn) }),
      [#(1, 9)],
    ])
    as "a log with used objects builds them in objective then spawn order"
  assert quest_support.used_of(log:, quest_id: quest_support.daily) == []
    as "a quest with none used builds none"
  assert list.map(quest_log.rows(log:, now_ms: 0), fn(row) {
      store.quest_columns(row).2
    })
    |> list.filter(option.is_none)
    |> list.length
    == 2
    as "a completed and a known quest hold no entry, so no used object"
  let rows = quest_log.rows(log:, now_ms: 0)
  assert quest_log.rows(log: quest_support.log_of(rows:), now_ms: 0) == rows
    as "a log loaded from rows and saved again builds the same rows"
}

pub fn a_quest_taken_again_starts_with_no_used_spawn_test() -> Nil {
  use <- owned_test.run(10_000)
  // The used set lives on the quest's `Active` entry, which an abandon replaces by the
  // Known entry (`quest_log.hold`, as the abandon does) and an accept replaces by a new
  // one. That a retaken quest starts afresh is the server's choice.
  let quest = the_use_quest()
  let unit = SpawnId(7)
  let assert Ok(counted) =
    quest_log.used(
      log: the_use_quest_fresh(),
      quest:,
      index: 0,
      unit:,
      now_ms: 0,
    )
    as "a use of an object counts for the open type 23 objective"
  assert quest_support.used_of(log: counted.log, quest_id: 6723) == [#(0, 7)]
    as "the quest's rows keep the object used"
  let abandoned =
    quest_log.hold(log: counted.log, quest_id: 6723, state: store.Abandoned)
  let retaken =
    quest_log.accept(log: abandoned, quest:, max_time_ms: 0, now_ms: 0)
  assert quest_support.used_of(log: retaken, quest_id: 6723) == []
    as "the retaken quest saves no used object"
  let assert Ok(again) =
    quest_log.used(log: retaken, quest:, index: 0, unit:, now_ms: 0)
    as "the object counts again in the retaken quest"
  assert again.progress == 1 as "the retaken quest's progress starts at 0"
  assert again.changed as "the count is a change"
}

pub fn used_counts_each_unit_of_an_objective_once_and_refuses_a_closed_one_test() -> Nil {
  use <- owned_test.run(60_000)
  // QuestObjective 4470 (quest 3480) is type 12 on Creature2 11070 with count 3
  // (`table_rows -- QuestObjective 4470`); `0x1405517a0` keeps no unit record of it, so
  // the once is the server's choice. The log takes no reuse argument: the objectives whose
  // unit counts again never reach it (`objective.advance`). An objective that is done is
  // not open, so its unit counts nothing (`quest_view.objective_open`).
  let tables = character_tables.shared()
  let assert Ok(quest) = quest_row.quest_of(tables:, id: 3480)
    as "the fixture holds quest 3480's rows"
  let unit = SpawnId(7)
  let fresh =
    quest_support.log_of(rows: [quest_support.untouched(quest_id: 3480)])
  let assert Ok(first) =
    quest_log.used(log: fresh, quest:, index: 0, unit:, now_ms: 0)
    as "an open objective counts a unit"
  assert first.progress == 1 as "the first use counts one"
  assert first.changed as "and changes the log"
  let assert Ok(again) =
    quest_log.used(log: first.log, quest:, index: 0, unit:, now_ms: 0)
    as "the same unit is answered, not refused"
  assert !again.changed as "the same unit again changes nothing"
  assert again.progress == 1 as "and the progress stays 1"
  let done =
    quest_support.log_of(rows: [
      quest_support.active(
        quest_id: 3480,
        state: 2,
        placeholder: 0,
        tracked: False,
        done_mask: 0b1,
        progress: [3, 0],
      ),
    ])
  assert quest_log.used(log: done, quest:, index: 0, unit:, now_ms: 0)
    == Error(Nil)
    as "a done objective is refused"
}

pub fn the_used_set_of_a_type_12_objective_is_dropped_when_it_is_done_test() -> Nil {
  use <- owned_test.run(60_000)
  // Objective 4470 (quest 3480, type 12, count 3) is done by its third unit, and
  // `remember_used` drops the set then, as it does for a type 23 objective.
  let tables = character_tables.shared()
  let assert Ok(quest) = quest_row.quest_of(tables:, id: 3480)
    as "the fixture holds quest 3480's rows"
  let units = [7, 8, 9] |> list.map(SpawnId)
  let counted =
    list.fold(
      units,
      quest_support.log_of(rows: [quest_support.untouched(quest_id: 3480)]),
      fn(log, unit) {
        let assert Ok(counted) =
          quest_log.used(log:, quest:, index: 0, unit:, now_ms: 0)
          as "each of the three survivors counts"
        counted.log
      },
    )
  assert quest_view.objective_progress(
      view: quest_log.view(log: counted),
      quest:,
      index: 0,
    )
    == 3
    as "the objective is at 3 of 3"
  assert list.all(units, fn(unit) {
    !quest_log.is_used(log: counted, quest:, index: 0, unit:)
  })
    as "no unit is remembered once the objective is done"
}

pub fn the_used_set_of_a_type_32_objective_is_dropped_when_it_is_done_test() -> Nil {
  use <- owned_test.run(60_000)
  // Objective 4813 (quest 3741, type 32 through the crate Creature2 12919, count 6) is
  // done by its sixth crate, and `remember_used` drops the set then; a relog empties it
  // too (the server's choice), so no crate is remembered after the objective is done.
  let tables = character_tables.shared()
  let assert Ok(quest) = quest_row.quest_of(tables:, id: 3741)
    as "the fixture holds quest 3741's rows"
  let units = [7, 8, 9, 10, 11, 12] |> list.map(SpawnId)
  let counted =
    list.fold(
      units,
      quest_support.log_of(rows: [quest_support.untouched(quest_id: 3741)]),
      fn(log, unit) {
        let assert Ok(counted) =
          quest_log.used(log:, quest:, index: 0, unit:, now_ms: 0)
          as "each of the six crates counts"
        counted.log
      },
    )
  assert quest_view.objective_progress(
      view: quest_log.view(log: counted),
      quest:,
      index: 0,
    )
    == 6
    as "the objective is at 6 of 6"
  assert list.all(units, fn(unit) {
    !quest_log.is_used(log: counted, quest:, index: 0, unit:)
  })
    as "no crate is remembered once the objective is done"
}

pub fn a_quest_view_is_a_snapshot_a_later_change_to_the_log_does_not_reach_test() -> Nil {
  use <- owned_test.run(10_000)
  let quest = the_use_quest()
  let before = quest_support.log_of(rows: [])
  let old_view = quest_log.view(log: before)
  assert quest_view.state(view: old_view, quest:) == 0
    as "a quest not in the log reads state 0"
  let accepted =
    quest_log.accept(log: before, quest:, max_time_ms: 0, now_ms: 0)
  let new_view = quest_log.view(log: accepted)
  assert quest_view.state(view: new_view, quest:) == 1
    as "a view built after the accept reads the quest Accepted (0x1405fbc40)"
  assert quest_view.active_ids(view: new_view) == [quest.id]
    as "and holds it in the active list"
  assert quest_view.state(view: old_view, quest:) == 0
    as "the view built before the accept still reads state 0"
  assert quest_view.active_ids(view: old_view) == []
    as "and still holds no active quest"
}
