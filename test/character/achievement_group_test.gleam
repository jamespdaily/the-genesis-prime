//// The achievements that count a unit, a level or a standing: type 2 (a creature killed
//// that a TargetGroup holds), type 54 (a level reached) and type 42 (a reputation level with a
//// faction), and the part-way counts of the rows that need more than one (`achievement_earn`:
//// `names`, `earned_by`, `is_counted`). Expected values come from these places.
//// - `ClassifyAchievementType` 0x1406428d0 gives type 2 class 0: its need is `Achievement.value`
////   (`GetNumNeeded` 0x14048c320) and its progress is word A (`GetNumCompleted` 0x14048c3d0). Type 54
////   reads the player's own level for its progress with `value` as its need; type 42 reads the
////   player's reputation with the Faction2 `objectId` against the threshold of the reputation level
////   `objectIdAlt`, which is its need and not `value` (`GetNumNeeded` 0x14048c320 reads it from
////   0x1407a2950; `ReputationToLevel` 0x1407a2a00 is `faction_level.of_reputation`). Neither
////   reads word A, so a completed entry of either carries word A 1, word B 0 and the batch's time,
////   which is all the client's points need (`SetAchievementEntry` 0x140643f00).
//// - The event of every type here is a marked guess of the server: the client holds no rule for
////   what raises a counter. A creature killed that the row's TargetGroup holds
////   (`target_group.contains`, the table's own rule) counts a type 2 row (a creature used counts none: all 90 retail texts of type 2 rows read Kill,
////   Defeat or Destroy, and bezgelor maps type 2 to kills only); a character's own level
////   rise counts a type 54 row; a gain of reputation counts a type 42 row. A zone entered is no
////   creature, so no TargetGroup holds it.
//// - A row of a value of 0 or 1 is met by one event; a row of a value over 1 keeps its count in word A
////   and completes when it reaches the value (a marked guess: word A counts up by 1 for each event).
//// - `opcode.0xae`, `opcode.0xaf`: the client replaces an entry whole, so a change is the whole entry
////   and a complete entry is never changed again; a guild row (flags 4) is refused.
//// - Added rows stand in no client row (`achievement_support`): ids below 32768, TargetGroup rows
////   30001 and above, and the creatures the fixture holds. The real-data tests are skipped where the
////   client's files are absent.

import character/character_loot_support as loot
import character/quest/dorian_support
import genesis_prime/character/achievement_earn.{
  type Subject, KilledUnit, LevelReached, ReputationLevel,
}
import genesis_prime/character/character.{State}
import genesis_prime/character/character_rule
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest
import genesis_prime/character/reputation_standing
import genesis_prime/data/message/achievement_update
import genesis_prime/data/table/achievement
import genesis_prime/data/table/faction2
import genesis_prime/data/table/id.{AchievementId, Faction2Id, XpPerLevelId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/xp_per_level
import genesis_prime/platform/store/store
import genesis_prime/shared/player/achievement_book
import genesis_prime/shared/unit/copy
import gleam/list
import gleam/result
import gleam/string
import support/achievement_support.{
  type Listed, AddedGroup, AddedPrerequisite, Listed,
}
import support/character_rule_driver_support.{Player}
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_plan_support
import tools/owned_test
import unitest

/// Creature2 rows the fixture holds.
const beast = 73_464

const dagun = 73_465

const bruiser = 12_516

/// The TargetGroup rows the tests add: type 1 groups of one creature each.
const group_of_beast = 30_001

const group_of_dagun = 30_002

/// The Faction2 row the standing tests use, which the fixture holds.
const faction = 260

fn the_groups() -> List(achievement_support.Added) {
  [
    AddedGroup(target_group_id: group_of_beast, type_id: 1, words: [beast]),
    AddedGroup(target_group_id: group_of_dagun, type_id: 1, words: [dagun]),
  ]
}

/// The subject of a creature killed, as a TargetGroup reads its unit.
fn killed(
  tables tables: table_store.Tables,
  creature creature: Int,
) -> Subject {
  KilledUnit(unit: quest_plan_support.unit_of(tables:, creature:))
}

/// The entries of a batch of subjects taken one at a time, each from the entries the one before
/// left, by a character who holds these entries: the entries at the end.
fn after_each(
  tables tables: table_store.Tables,
  held held: List(store.HeldAchievement),
  subjects subjects: List(Subject),
  asker asker: quest.Asker,
) -> List(store.HeldAchievement) {
  list.fold(subjects, held, fn(held, subject) {
    let earned =
      achievement_support.earn_by(tables:, held:, subjects: [subject], asker:)
    achievement_earn.applied(held:, changes: earned.changes)
  })
}

pub fn a_subject_a_target_group_holds_completes_a_type_2_row_of_value_0_or_1_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed_and_added(
    added: the_groups(),
    listed: [
      achievement_support.group_listing(
        id: 20_001,
        group: group_of_beast,
        value: 1,
      ),
      achievement_support.group_listing(
        id: 20_002,
        group: group_of_beast,
        value: 0,
      ),
      achievement_support.group_listing(
        id: 20_003,
        group: group_of_dagun,
        value: 1,
      ),
      achievement_support.group_listing(id: 20_004, group: 0, value: 1),
    ],
  )
  let asker = achievement_support.exile(level: 10)
  let earned = fn(creature) {
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [killed(tables, creature)],
      asker:,
    )
  }
  assert achievement_earn.names(tables:, subject: killed(tables, beast))
    as "a creature killed that a group holds is named"
  assert !achievement_earn.names(tables:, subject: killed(tables, bruiser))
    as "a creature killed that no group holds is named by nothing"
  assert earned(beast).changes
    == [
      achievement_support.completed(id: 20_001, word_a: 1),
      achievement_support.completed(id: 20_002, word_a: 1),
    ]
    as "the rows of the beast's group, of value 1 and of value 0, complete with word A 1 and the batch's time"
  assert earned(dagun).changes
    == [achievement_support.completed(id: 20_003, word_a: 1)]
    as "a creature of another group completes that group's row"
  assert earned(bruiser).changes == []
    as "a subject outside the groups changes nothing"
  assert earned(beast).unread == [] as "nothing was unreadable"
  assert achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Zone(1220)],
      asker:,
    ).changes
    == []
    as "a zone entered is no creature, so no group holds it and no type 2 row completes"
  assert achievement_earn.is_counted(tables:, achievement_id: 20_001)
    as "a row of a TargetGroup is counted"
  assert !achievement_earn.is_counted(tables:, achievement_id: 20_004)
    as "a row with no TargetGroup is not"
  // The client's rows: each listed type 2 row that names a TargetGroup is counted.
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let #(named, unnamed) =
    achievement_support.rows_of_type(
      tables: real,
      type_id: achievement_support.group_counter_type,
    )
    |> list.filter(fn(row) { achievement_book.is_listed(row:) })
    |> list.partition(fn(row) { row.object_id != 0 })
  assert list.length(named) == 292
    as "292 of the 294 listed type 2 rows name a TargetGroup in objectId"
  assert list.map(unnamed, fn(row) { row.id }) == [1457, 2676]
    as "and Achievements 1457 and 2676 name none"
  assert list.all(named, fn(row) {
    achievement_earn.is_counted(tables: real, achievement_id: row.id)
  })
    as "each of the 292 is counted"
  assert list.all(unnamed, fn(row) {
    !achievement_earn.is_counted(tables: real, achievement_id: row.id)
  })
    as "and neither of the two is"
}

pub fn a_level_or_a_reputation_that_reaches_the_value_completes_a_type_54_or_42_row_once_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.level_listing(id: 20_001, level: 20),
    achievement_support.standing_listing(id: 20_002, faction:, level: 10),
    achievement_support.standing_listing(id: 20_003, faction: 261, level: 10),
    achievement_support.level_listing(id: 20_004, level: 2),
    achievement_support.level_listing(id: 20_005, level: 50),
  ])
  let asker = achievement_support.exile(level: 10)
  // The level 2 and level 50 rows (20004, 20005) are the rule part's; a level of 19 reaches 2.
  let earned = fn(held, subject) {
    achievement_support.earn_by(tables:, held:, subjects: [subject], asker:).changes
    |> list.filter(fn(change) { change.achievement_id < 20_004 })
  }
  assert achievement_earn.names(tables:, subject: LevelReached(level: 20))
    as "a level is named by a level row"
  assert earned([], LevelReached(level: 19)) == []
    as "a level below the value completes nothing"
  assert earned([], LevelReached(level: 20))
    == [achievement_support.completed(id: 20_001, word_a: 1)]
    as "the level at the value completes the row with word A 1 and the batch's time"
  assert earned([], LevelReached(level: 30))
    == [achievement_support.completed(id: 20_001, word_a: 1)]
    as "a level above the value completes it as well"
  assert earned([], ReputationLevel(faction2_id: faction, level: 9)) == []
    as "a reputation level below the row's level completes nothing"
  assert earned([], ReputationLevel(faction2_id: faction, level: 10))
    == [achievement_support.completed(id: 20_002, word_a: 1)]
    as "the level at the row's completes the row of that faction only"
  assert earned([], ReputationLevel(faction2_id: 999, level: 10)) == []
    as "a faction no row names completes nothing"
  let done = achievement_support.held(id: 20_001, word_a: 1, completed: 1000)
  assert earned([done], LevelReached(level: 30)) == []
    as "a row held complete is not changed again"
  // The rule: a turn-in that raises the level puts the level row in its own save.
  let asked = fn(tables, quest_id, standing) {
    let #(entered, rules, facts) =
      dorian_support.a_player_at_dorian_holding(
        tables:,
        quest_id:,
        tradeskills: [],
      )
    let entered =
      Player(
        ..entered,
        character: State(
          ..entered.character,
          standings: reputation_standing.from_held(held: standing),
        ),
      )
    let #(_, outs) =
      dorian_support.turn_in_of_asked(entered:, rules:, facts:, quest_id:)
    let assert [
      character_rule.Ask(
        request: store.Items(store.TurnInQuest(achievements:, ..)),
        ..,
      ),
    ] = outs
      as "the turn-in asks the store once"
    achievements
  }
  assert asked(tables, 10_520, []) == [achievement_support.met(id: 20_004)]
    as "the turn-in of quest 10520 gives 1055 experience from level 1: it reaches level 2, so the level 2 row is in the save and the level 50 row is not"
  // And one that gives reputation: quest 1808 gives 200 with faction 260.
  let assert Ok(receiving) =
    fixture_tables.change(
      rows: fixture_tables.rows(),
      table: "Creature2",
      id: 74_812,
      with: [#("questIdReceive01", Integer(1808))],
    )
    as "Dorian Walker's row takes the quest in his second slot"
  let rows =
    achievement_support.listed_rows(rows: receiving, listed: [
      achievement_support.standing_listing(id: 20_002, faction:, level: 10),
      achievement_support.standing_listing(id: 20_003, faction: 261, level: 10),
    ])
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  assert asked(tables, 1808, [
      store.HeldReputation(faction2_id: faction, value: 31_900.0),
    ])
    == [achievement_support.met(id: 20_002)]
    as "a gain of 200 from 31900 reaches level 10 with faction 260: its row is in the save, the other faction's is not"
  assert asked(tables, 1808, [
      store.HeldReputation(faction2_id: faction, value: 100.0),
    ])
    == []
    as "a gain that stays below level 10 completes nothing"
}

pub fn the_real_type_54_42_and_75_rows_are_each_indexed_or_in_the_gaps_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let listed = fn(type_id) {
    achievement_support.rows_of_type(tables: real, type_id:)
    |> list.filter(fn(row) { achievement_book.is_listed(row:) })
  }
  let levels = listed(achievement_support.level_type)
  let standings = listed(achievement_support.standing_type)
  let credits = listed(75) |> list.filter(fn(row) { row.value > 1 })
  assert list.length(levels) == 21 as "21 listed type 54 rows"
  assert list.length(standings) == 26 as "26 listed type 42 rows"
  assert list.length(credits) == 3 as "3 listed type 75 rows of a value over 1"
  assert list.all(levels, fn(row) {
    achievement_earn.is_counted(tables: real, achievement_id: row.id)
  })
    as "each type 54 row is indexed"
  assert list.all(standings, fn(row) {
    achievement_earn.is_counted(tables: real, achievement_id: row.id)
  })
    as "each type 42 row is indexed"
  assert list.all(standings, fn(row) {
    faction2.get(tables: real, id: Faction2Id(row.object_id)) |> result.is_ok
  })
    as "each type 42 row names a Faction2 row in objectId (the table has no Reputation table)"
  assert list.all(standings, fn(row) { row.object_id_alt == 10 })
    as "and each asks for reputation level 10, the threshold of its need (not value, which is 1 or 0)"
  assert list.all(credits, fn(row) {
    !achievement_earn.is_counted(tables: real, achievement_id: row.id)
  })
    as "no type 75 row is, so the gaps say why"
  let printed = list.map(achievement_book.gaps(), fn(entry) { entry.missing })
  assert list.any(printed, fn(line) {
    string.contains(line, "type 75 progress of the 3 rows")
    && string.contains(line, "no single event of credits earned")
  })
    as "a gap line names the 3 type 75 rows and says no single event counts the credits earned"
  list.each(levels, fn(row) {
    let earned =
      achievement_support.earn_by(
        tables: real,
        held: [],
        subjects: [LevelReached(level: row.value)],
        asker: achievement_support.dominion(level: 50),
      )
    assert list.contains(
        earned.changes,
        achievement_support.completed(id: row.id, word_a: 1),
      )
      || row.prerequisite_id != 0
      as "a level at the row's value completes it for a character that meets its gate"
  })
}

pub fn a_counted_row_completes_when_its_count_reaches_the_value_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed_and_added(
    added: the_groups(),
    listed: [
      achievement_support.group_listing(
        id: 20_001,
        group: group_of_beast,
        value: 3,
      ),
      achievement_support.counter_listing(id: 20_002, creature: dagun, value: 3),
    ],
  )
  let asker = achievement_support.exile(level: 10)
  let kill = killed(tables:, creature: beast)
  let after = fn(held, subject) {
    after_each(tables:, held:, subjects: [subject], asker:)
  }
  let first = after([], kill)
  assert first == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "a first kill keeps word A 1 and no time"
  let second = after(first, kill)
  assert second == [achievement_support.ticked(id: 20_001, word_a: 2)]
    as "a second kill keeps word A 2"
  let third = after(second, kill)
  assert third == [achievement_support.completed(id: 20_001, word_a: 3)]
    as "the third reaches the value and completes with the batch's time"
  assert after(third, kill) == third
    as "a fourth adds nothing to a complete entry"
  let dagun_kills = list.repeat(achievement_earn.Creature(dagun), 3)
  assert after_each(tables:, held: [], subjects: dagun_kills, asker:)
    == [achievement_support.completed(id: 20_002, word_a: 3)]
    as "a type 1 row of value 3 counts the same, by the creature's kills"
  // The client's row 3567: a type 1 counter of 50 kills of creature 23469 (Dominion only).
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let assert Ok(row) = achievement.get(tables: real, id: AchievementId(3567))
  assert row.value == 50 && row.achievement_type_id == 1
    as "Achievement 3567 is a type 1 row of value 50"
  assert achievement_earn.is_counted(tables: real, achievement_id: 3567)
    as "it is counted"
  let fifty =
    after_each(
      tables: real,
      held: [],
      subjects: list.repeat(achievement_earn.Creature(row.object_id), 50),
      asker: achievement_support.dominion(level: 50),
    )
  assert fifty == [achievement_support.completed(id: 3567, word_a: 50)]
    as "50 kills complete it with word A 50"
  assert after_each(
      tables: real,
      held: fifty,
      subjects: [achievement_earn.Creature(row.object_id)],
      asker: achievement_support.dominion(level: 50),
    )
    == fifty
    as "one more kill adds nothing"
  assert after_each(
      tables: real,
      held: [],
      subjects: list.repeat(achievement_earn.Creature(row.object_id), 49),
      asker: achievement_support.dominion(level: 50),
    )
    == [achievement_support.ticked(id: 3567, word_a: 49)]
    as "49 kills keep it part way"
}

pub fn a_batch_with_a_slot_a_counter_and_a_group_count_changes_each_achievement_once_in_ascending_id_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed_and_added(
    added: the_groups(),
    listed: [
      achievement_support.creature_listing(id: 20_001, creatures: [beast, dagun]),
      achievement_support.counter_listing(id: 20_002, creature: beast, value: 1),
      achievement_support.group_listing(
        id: 20_003,
        group: group_of_beast,
        value: 2,
      ),
      achievement_support.group_listing(
        id: 20_004,
        group: group_of_beast,
        value: 3,
      ),
    ],
  )
  let kill = killed(tables:, creature: beast)
  let earned =
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(beast), kill, kill],
      asker: achievement_support.exile(level: 10),
    )
  assert earned.changes
    == [
      achievement_support.ticked(id: 20_001, word_a: 1),
      achievement_support.completed(id: 20_002, word_a: 1),
      achievement_support.completed(id: 20_003, word_a: 2),
      achievement_support.ticked(id: 20_004, word_a: 2),
    ]
    as "one change for each achievement in ascending id: the slot, the counter, the group row that two kills complete and the one they leave part way"
}

pub fn a_guild_row_a_complete_entry_and_a_gate_that_does_not_hold_change_nothing_for_a_group_or_counted_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let on = fn(listed: Listed, prerequisite_id: Int) {
    Listed(..listed, prerequisite_id:, prerequisite_id_server: prerequisite_id)
  }
  let rows = [
    #(
      "a type 2 row",
      2,
      fn(id) {
        achievement_support.group_listing(id:, group: group_of_beast, value: 2)
      },
      fn(tables) { killed(tables:, creature: beast) },
    ),
    #(
      "a type 54 row",
      54,
      fn(id) { achievement_support.level_listing(id:, level: 20) },
      fn(_) { LevelReached(level: 30) },
    ),
    #(
      "a type 42 row",
      42,
      fn(id) { achievement_support.standing_listing(id:, faction:, level: 10) },
      fn(_) { ReputationLevel(faction2_id: faction, level: 10) },
    ),
  ]
  list.each(rows, fn(kind) {
    let #(what, type_id, make, subject) = kind
    let row = make(20_001)
    let control = make(20_099)
    let unread =
      achievement_earn.Unread(
        achievement_id: 20_001,
        achievement_type_id: type_id,
        prerequisite_id: 900_193,
        failure: quest.PrerequisiteUnread(gap: quest.PrerequisiteType(
          prerequisite_type: 193,
        )),
      )
    let done = achievement_support.held(id: 20_001, word_a: 3, completed: 1000)
    list.each(
      [
        #("a guild row (flags 4)", Listed(..row, flags: 4), [], 10, 167, []),
        #("an entry held complete", row, [done], 10, 167, []),
        #(
          "the Dominion's row, asked by an Exile",
          on(row, achievement_support.dominion_only),
          [],
          10,
          167,
          [],
        ),
        #(
          "the Exile's row, asked by a Dominion character",
          on(row, achievement_support.exile_only),
          [],
          10,
          166,
          [],
        ),
        #(
          "a row on prerequisite 6232, a level below 1",
          on(row, 6232),
          [],
          50,
          167,
          [],
        ),
        #(
          "a prerequisite the gate cannot read: no change, reported as unread",
          on(row, 900_193),
          [],
          10,
          167,
          [unread],
        ),
      ],
      fn(case_) {
        let #(when, listed, held, level, faction_id, expected_unread) = case_
        use tables <- achievement_support.with_listed_and_added(
          added: [
            AddedPrerequisite(prerequisite_id: 900_193, type_id: 193),
            ..the_groups()
          ],
          listed: [listed, control],
        )
        let asker = case faction_id {
          166 -> achievement_support.dominion(level:)
          _ -> achievement_support.exile(level:)
        }
        let earned =
          achievement_support.earn_by(
            tables:,
            held:,
            subjects: case type_id {
              2 -> [subject(tables), subject(tables)]
              _ -> [subject(tables)]
            },
            asker:,
          )
        assert list.all(earned.changes, fn(change) {
          change.achievement_id == 20_099
        })
          as { what <> ", " <> when <> ": the row changes nothing" }
        assert list.map(earned.changes, fn(change) { change.achievement_id })
          == [20_099]
          as {
            what
            <> ", "
            <> when
            <> ": the control row of the same event that asks nothing completes"
          }
        assert earned.unread == expected_unread
          as { what <> ", " <> when <> ": only an unreadable gate is reported" }
      },
    )
  })
}

pub fn a_creature_used_owes_no_type_2_row_while_a_kill_of_it_does_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed_and_added(
    added: the_groups(),
    listed: [
      achievement_support.group_listing(
        id: 20_001,
        group: group_of_beast,
        value: 1,
      ),
    ],
  )
  let #(entered, state, rules) =
    character_rule_driver_support.a_player_holding_achievements(
      tables:,
      held: [],
    )
  let from = entered.unit.address
  let #(used, _) =
    character_rule_driver_support.steps(state:, rules:, messages: [
      character_rule_driver_support.a_use_of(
        creature: beast,
        spawn: 11,
        by_item: False,
        from:,
      ),
    ])
  assert used.achievements_owed == []
    as "the use of a creature a type 2 group holds owes nothing: every type 2 text says kill"
  let #(_, outs) =
    character_rule_driver_support.steps(state: used, rules:, messages: [
      loot.end_of_input(),
    ])
  assert list.filter(outs, loot.is_ask) == []
    as "and the end of the input asks no save of a type 2 row"
  let #(killed, _) =
    character_rule_driver_support.steps(state:, rules:, messages: [
      character_rule_driver_support.a_kill_of(creature: beast, from:),
    ])
  assert killed.achievements_owed != []
    as "while the kill of the same creature is owed"
}

pub fn a_kill_that_raises_the_level_asks_for_the_level_row_and_its_answer_sends_one_0xaf_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.level_listing(id: 20_001, level: 2),
    achievement_support.level_listing(id: 20_002, level: 3),
  ])
  let #(entered, rules) =
    character_rule_driver_support.a_player_in(tables:, level: 1, quests: [])
  let assert Ok(second) = xp_per_level.get(tables:, id: XpPerLevelId(2))
    as "the fixture holds the row of level 2"
  let state =
    State(
      ..entered.character,
      experience: second.min_xp_for_level - 1,
      achievements: [],
    )
  let from = entered.unit.address
  let #(killed, event_outs) =
    character_rule_driver_support.steps(state:, rules:, messages: [
      character_rule_driver_support.a_kill_of(creature: beast, from:),
    ])
  assert killed.loaded.level == 2
    as "the kill's experience raises the level to 2"
  assert killed.achievements_owed == [LevelReached(level: 2)]
    as "the rise owes the level, and the kill's creature, which no row names, owes nothing"
  assert list.filter(event_outs, loot.is_ask) == []
    as "a unit's event asks nothing"
  let #(waiting, outs) =
    character_rule_driver_support.steps(state: killed, rules:, messages: [
      loot.end_of_input(),
    ])
  let changes = [achievement_support.met(id: 20_001)]
  assert character_rule_driver_support.achievement_saves(outs:)
    == [
      character_rule_driver_support.achievement_ask_for(
        state: waiting,
        rules:,
        changes:,
      ),
    ]
    as "the end of the input asks the store once to save the level 2 row, and not the level 3 row"
  let #(answered, outs) =
    character_rule_driver_support.steps(state: waiting, rules:, messages: [
      character_rule_driver_support.an_achievements_answer(
        answer: store.AchievementsSaved,
      ),
    ])
  assert answered.achievements == changes as "the answer keeps the entry"
  assert loot.achievement_updates(outs:) == []
    as "the 0xAF waits behind the level copy, which the unit has not applied"
  let #(_, released) =
    character_rule_driver_support.steps(state: answered, rules:, messages: [
      character_message.Applied(from:, kind: copy.LevelKind, revision: 1),
    ])
  assert list.filter(loot.ids(outs: released), fn(id) {
      id == achievement_update.message_id
    })
    == [achievement_update.message_id]
    as "the unit's apply of the level releases one 0xAF"
  assert loot.achievement_updates(outs: released)
    == [achievement_support.update_of(entries: changes)]
    as "the one 0xAF holds the level 2 entry"
}
