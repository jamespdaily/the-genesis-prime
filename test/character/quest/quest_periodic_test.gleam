//// Check 16 of the quest accept: a periodic quest, answered from the client's roll.
//// Expected values come from these places.
//// - `0x140552e30` (CanAcceptQuest check 16): a quest with `questRepeatPeriodEnum` 0
////   passes; any other is refused with code 16 unless its group has it among the quests
////   it offers and the quests the character holds from that group, accepted or done in
////   the current period, number less than the group's `maxPeriodicQuestsAllowed`
////   (0xffffffff for no limit).
//// - `0x1404886f0` (the group marks a quest done) and `0x140488640` (the group marks a
////   quest accepted) take the quest out of the group's offers, so a quest the character
////   holds or has done is not offered again.
//// - `0x1405a7c90` (LoadQuests): a quest with a period and a weight joins the group its
////   `periodicQuestGroupId` names or, when no group has that id, the group of the lowest
////   id from 1; a quest of weight 0 joins none.
//// - `opcode.0x362`, `0x1405fb350` (the completed bit): a quest done at or after the
////   start of its period is done in the current period; the periods 1, 2, 3 and 4 of
////   `Quest2.questRepeatPeriodEnum` are the bits 1, 2, 4 and 8 of 0x362 (daily, weekly,
////   monthly, yearly). At the tests' entry, Thursday 2025-04-24 20:26:40 UTC, the starts
////   are the daily reset 2025-04-24 10:00 UTC (Unix second 1745488800), the weekly reset
////   Tuesday 2025-04-22 10:00 (1745316000), the monthly 2025-04-01 10:00 (1743501600) and
////   the yearly 2025-01-01 10:00 (1735725600); they were read off a calendar.
//// - The fixture's PeriodicQuestGroup 29 (set 20 of category 18, both offering all) holds
////   the weekly quest 9713; 9714 (monthly), 9715 (yearly), 9741 (weekly) and 1857 (daily)
////   are moved into it, where a test needs company, by their `periodicQuestGroupId`.
////   Group 34 holds 9578 alone.

import genesis_prime/character/quest/quest.{
  type Verdict, Acceptable, Asker, Refused,
}
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/id.{Quest2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/platform/store/store.{type QuestRow}
import genesis_prime/shared/quest/periodic_offers
import gleam/dict
import gleam/list
import gleam/result
import support/character_tables
import support/fixture_tables
import support/planted_table.{type Cell, Integer}
import support/quest_entry_support
import support/quest_request_support
import support/quest_support
import tools/owned_test
import tools/periodic_walk

/// The mask that asks check 16 alone (bit 14, `0x4000`).
const periodic_check = 0x4000

/// Every group takes all it holds.
const all = -1

/// The edit that sets what a PeriodicQuestGroup offers and holds.
fn group_edit(
  group group: Int,
  offered offered: Int,
  max max: Int,
) -> #(String, Int, List(#(String, Cell))) {
  #("PeriodicQuestGroup", group, [
    #("periodicQuestsOffered", Integer(offered)),
    #("maxPeriodicQuestsAllowed", Integer(max)),
  ])
}

/// The edit that names the group a quest belongs to.
fn into_group(
  quest quest_id: Int,
  group group: Int,
) -> #(String, Int, List(#(String, Cell))) {
  #("Quest2", quest_id, [#("periodicQuestGroupId", Integer(group))])
}

/// Group 29 as it offers and limits, holding these quests besides its own 9713.
fn group_29(
  offered offered: Int,
  max max: Int,
  with members: List(Int),
) -> List(#(String, Int, List(#(String, Cell)))) {
  [
    group_edit(group: 29, offered:, max:),
    ..list.map(members, fn(quest_id) { into_group(quest: quest_id, group: 29) })
  ]
}

/// What check 16 answers for the quest, for a character who entered the world holding
/// these rows.
fn answer(
  tables tables: table_store.Tables,
  quest quest_id: Int,
  holding rows: List(QuestRow),
) -> Verdict {
  answer_after(tables:, quest: quest_id, holding: rows, days: 0)
}

/// The same for a character who entered the world this many days after the tests' entry.
fn answer_after(
  tables tables: table_store.Tables,
  quest quest_id: Int,
  holding rows: List(QuestRow),
  days days: Int,
) -> Verdict {
  let assert Ok(target) = quest2.get(tables:, id: Quest2Id(quest_id))
    as "the fixture holds the quest"
  let asker =
    Asker(
      ..quest_request_support.asker(log: []),
      log: quest_entry_support.log_after_entry(rows:, days:),
    )
  let assert Ok(verdict) =
    quest.can_accept(tables:, quest: target, asker:, mask: periodic_check)
    as "the fixture holds every row check 16 reads"
  verdict
}

/// A quest with no objective, accepted.
fn accepted(quest_id quest_id: Int) -> QuestRow {
  quest_support.accepted(quest_id:, progress: [])
}

/// A quest with no objective, achieved (state 2, still in the active list).
fn achieved(quest_id quest_id: Int) -> QuestRow {
  quest_support.active(
    quest_id:,
    state: 2,
    placeholder: 0,
    tracked: False,
    done_mask: 0,
    progress: [],
  )
}

pub fn a_quest_with_no_period_passes_check_16_test() -> Nil {
  use <- owned_test.run(30_000)
  // 2347 repeats never (period 0). Put into a group that offers nothing it still passes,
  // while a quest with a period in that group is refused.
  use tables <- fixture_tables.changes(edits: [
    into_group(quest: 2347, group: 29),
    ..group_29(offered: 0, max: 0, with: [])
  ])
  assert answer(tables:, quest: 2347, holding: []) == Acceptable
    as "0x140552e30: a quest with no repeat period passes whatever its group offers"
  assert answer(tables:, quest: 9713, holding: []) == Refused(code: 16)
    as "the same group refuses a quest with a period"
}

pub fn a_periodic_quest_outside_the_offered_set_is_refused_with_code_16_test() -> Nil {
  use <- owned_test.run(30_000)
  // A group that offers 0 quests offers none; the shipped rows (offers all) offer 9713.
  use tables <- fixture_tables.changes(edits: [
    group_edit(group: 29, offered: 0, max: all),
    group_edit(group: 34, offered: 0, max: 2),
  ])
  assert answer(tables:, quest: 9713, holding: []) == Refused(code: 16)
    as "group 29 offers no quest, so 9713 is outside its offers"
  assert answer(tables:, quest: 9578, holding: []) == Refused(code: 16)
    as "group 34 offers no quest, so 9578 is outside its offers"
  let whole = character_tables.shared()
  assert answer(tables: whole, quest: 9713, holding: []) == Acceptable
    as "the shipped group 29 offers all its quests"
  // `0x140488640`: a quest the character holds accepted is taken out of the offers.
  assert answer(tables: whole, quest: 9713, holding: [accepted(9713)])
    == Refused(code: 16)
    as "an accepted quest is no longer among the group's offers"
  assert answer(tables: whole, quest: 9713, holding: [
      quest_support.completed(quest_id: 9713, at: 1_745_488_800),
    ])
    == Refused(code: 16)
    as "0x1404886f0: a quest done in the current period is no longer among the offers"
}

pub fn a_periodic_quest_in_the_offered_set_passes_when_accepted_plus_done_is_under_the_group_max_test() -> Nil {
  use <- owned_test.run(30_000)
  // Group 29 offers all of 9713, 9714 and 9715 and holds 2.
  use tables <- fixture_tables.changes(
    edits: group_29(offered: all, max: 2, with: [9714, 9715]),
  )
  assert answer(tables:, quest: 9713, holding: []) == Acceptable
    as "none held: 0 is under 2"
  assert answer(tables:, quest: 9713, holding: [accepted(9714)]) == Acceptable
    as "one accepted: 1 is under 2"
  assert answer(tables:, quest: 9713, holding: [
      quest_support.completed(quest_id: 9715, at: 1_745_488_800),
    ])
    == Acceptable
    as "one done in the current period: 1 is under 2"
}

pub fn a_periodic_quest_is_refused_when_accepted_plus_done_reaches_the_group_max_test() -> Nil {
  use <- owned_test.run(30_000)
  use tables <- fixture_tables.changes(
    edits: group_29(offered: all, max: 2, with: [9714, 9715]),
  )
  assert answer(tables:, quest: 9713, holding: [accepted(9714), accepted(9715)])
    == Refused(code: 16)
    as "two accepted reach the max of 2"
  assert answer(tables:, quest: 9713, holding: [
      accepted(9714),
      quest_support.completed(quest_id: 9715, at: 1_745_488_800),
    ])
    == Refused(code: 16)
    as "one accepted and one done in the period reach the max of 2"
  use one <- fixture_tables.changes(
    edits: group_29(offered: all, max: 1, with: [9714]),
  )
  assert answer(tables: one, quest: 9713, holding: [accepted(9714)])
    == Refused(code: 16)
    as "one accepted reaches the max of 1"
  use unlimited <- fixture_tables.changes(
    edits: group_29(offered: all, max: all, with: [9714, 9715]),
  )
  assert answer(tables: unlimited, quest: 9713, holding: [
      accepted(9714),
      accepted(9715),
    ])
    == Acceptable
    as "a group with no limit (0xffffffff) refuses none that it offers"
}

pub fn a_quest_completed_in_the_current_period_counts_done_and_one_whose_period_reset_does_not_test() -> Nil {
  use <- owned_test.run(30_000)
  // Group 29 holds 1 and offers all of 9713 and a quest of each period: daily 1857,
  // weekly 9741, monthly 9714, yearly 9715 (the bits 1, 2, 4 and 8 of 0x362).
  use tables <- fixture_tables.changes(
    edits: group_29(offered: all, max: 1, with: [1857, 9741, 9714, 9715]),
  )
  list.each(
    [
      #(1857, 1_745_488_800, "daily"),
      #(9741, 1_745_316_000, "weekly"),
      #(9714, 1_743_501_600, "monthly"),
      #(9715, 1_735_725_600, "yearly"),
    ],
    fn(period) {
      let #(quest_id, starts, name) = period
      assert answer(tables:, quest: 9713, holding: [
          quest_support.completed(quest_id:, at: starts),
        ])
        == Refused(code: 16)
        as { "a " <> name <> " quest done at the start of its period counts" }
      assert answer(tables:, quest: 9713, holding: [
          quest_support.completed(quest_id:, at: starts - 1),
        ])
        == Acceptable
        as {
          "a "
          <> name
          <> " quest done a second before its period counts no more"
        }
    },
  )
}

pub fn an_accepted_or_achieved_quest_counts_toward_its_group_and_a_mentioned_one_does_not_test() -> Nil {
  use <- owned_test.run(30_000)
  use tables <- fixture_tables.changes(
    edits: group_29(offered: all, max: 2, with: [9714, 9715]),
  )
  assert answer(tables:, quest: 9713, holding: [accepted(9714), achieved(9715)])
    == Refused(code: 16)
    as "an accepted (state 1) and an achieved (state 2) quest count 2"
  assert answer(tables:, quest: 9713, holding: [
      quest_support.known(9714, 5),
      quest_support.known(9715, 4),
    ])
    == Acceptable
    as "quests the log only knows (states 4 to 7) count none"
}

pub fn a_quest_with_a_weight_of_zero_is_refused_and_one_in_no_group_row_joins_the_lowest_group_test() -> Nil {
  use <- owned_test.run(30_000)
  // 1857 is in group 0, which no row has: `0x1405a7c90` puts it in group 1.
  assert answer(tables: character_tables.shared(), quest: 1857, holding: [])
    == Acceptable
    as "the shipped group 1 offers every quest with no limit"
  use tables <- fixture_tables.changes(edits: [
    group_edit(group: 1, offered: 0, max: all),
    into_group(quest: 3204, group: 999_999),
  ])
  assert answer(tables:, quest: 1857, holding: []) == Refused(code: 16)
    as "group 0 has no row, so 1857 is in group 1, which offers none here"
  assert answer(tables:, quest: 3204, holding: []) == Refused(code: 16)
    as "an id with no row is group 1 as well"
  assert answer(tables:, quest: 9713, holding: []) == Acceptable
    as "a quest with a group row keeps it"
  use weightless <- fixture_tables.changes(edits: [
    #("Quest2", 1857, [#("periodicQuestWeight", Integer(0))]),
  ])
  assert answer(tables: weightless, quest: 1857, holding: [])
    == Refused(code: 16)
    as "a quest of weight 0 joins no group, though group 1 offers all"
}

pub fn a_quest_done_in_the_period_that_the_roll_does_not_offer_counts_none_test() -> Nil {
  use <- owned_test.run(30_000)
  // Group 29 holds five quests and offers one; its limit is 1. The client counts the
  // quests done among the ones the roll offers (`0x140489aa0` refills the offers with
  // the new roll only), so a quest done that the roll leaves out holds none of the limit.
  let members = [9713, 9714, 9715, 9741, 1857]
  use tables <- fixture_tables.changes(
    edits: group_29(offered: 1, max: 1, with: [9714, 9715, 9741, 1857]),
  )
  let tree = periodic_offers.tree(tables:)
  let reset_time =
    quest_log.told_reset(log: quest_entry_support.log_at_entry(rows: []))
  let assert [offered] =
    periodic_walk.roll(tree:, reset_time:).quests
    |> dict.get(29)
    |> result.unwrap([])
    as "group 29 offers exactly one quest"
  let assert [left_out, ..] = list.filter(members, fn(id) { id != offered })
  assert answer(tables:, quest: offered, holding: [
      quest_support.completed(quest_id: left_out, at: 1_745_488_800),
    ])
    == Acceptable
    as "a quest done that the roll does not offer takes none of the limit of 1"
  assert answer(tables:, quest: offered, holding: [
      quest_support.completed(quest_id: offered, at: 1_745_488_800),
    ])
    == Refused(code: 16)
    as "the offered quest done itself is refused"
}

pub fn check_16_follows_the_reset_time_for_a_group_that_offers_fewer_than_it_holds_test() -> Nil {
  use <- owned_test.run(30_000)
  // Group 29 holds 9713 and 9714 and offers 1. The draw of node 29 over these two children
  // (`0x1404895e0`; `pick` is pinned to an independent MT19937) is 9714 at the daily reset
  // 1745488800 and 9713 at the next, 1745575200.
  use tables <- fixture_tables.changes(
    edits: group_29(offered: 1, max: all, with: [9714]),
  )
  assert quest_log.told_reset(log: quest_entry_support.log_after_entry(
      rows: [],
      days: 1,
    ))
    == 1_745_575_200
    as "an entry a day later is told the next daily reset"
  assert answer_after(tables:, quest: 9714, holding: [], days: 0) == Acceptable
    as "the reset 1745488800 offers 9714"
  assert answer_after(tables:, quest: 9713, holding: [], days: 0)
    == Refused(code: 16)
    as "the reset 1745488800 does not offer 9713"
  assert answer_after(tables:, quest: 9713, holding: [], days: 1) == Acceptable
    as "the reset 1745575200 offers 9713"
  assert answer_after(tables:, quest: 9714, holding: [], days: 1)
    == Refused(code: 16)
    as "the reset 1745575200 does not offer 9714"
}
