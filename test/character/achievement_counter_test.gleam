//// The type 1 achievements (counters of kills) that one kill of a creature completes
//// (`achievement_earn`: `names`, `earned_by`). Expected values come from these places.
//// - `ClassifyAchievementType` 0x1406428d0 gives type 1 class 0, so the client has no checklist for
////   it: its needed count is `Achievement.value` (`GetNumNeeded` 0x14048c320) and its progress is
////   word A of its entry (`GetNumCompleted` 0x14048c3d0). A row of value 1 is met by one kill, and
////   a row of value 2 or more is a counted row: word A counts the kills up to the value.
//// - What the kill is: the client holds no rule for what raises a counter, so the achievement's own
////   text is the evidence ("You killed Angry Rock ...", the token `$i(creature=N)` or
////   `$m(creature=N)` equals the row's objectId, a Creature2 row). That a kill of the creature ticks
////   a type 1 row, and that a value of 0 is one kill, are marked guesses of the server (bezgelor's
////   `kill_creature` reads a value of 0 as 1, a lead only).
//// - `opcode.0xae`, `opcode.0xaf` and `SetAchievementEntry` 0x140643f00: the client replaces an
////   entry's two words and its time whole, tests no earlier state, and raises AchievementGranted
////   and adds the points for any time that is not 0. So a change is the whole entry (word A 1, word
////   B 0, the batch's time) and a complete entry is never changed again.
//// - `Achievement.flags.4`: the client adds a guild row's points to the guild's, so the rule
////   refuses it; `Achievement.flags.2` is a hidden row, which ticks like any other.
//// - The gate is the checklist rows' own: both prerequisite columns are read (18 is the Dominion,
////   19 the Exile, 6232 a level below 1), and a prerequisite the server cannot read ticks nothing
////   and is reported.
//// - The kinds of subject are numbered apart (a creature killed, a creature used, a zone, a quest,
////   a recipe), so a creature's number names nothing as another kind.
//// - Added achievements stand in no client row (`achievement_support`): ids below 32768 and the
////   creatures the fixture holds. A test that expects nothing from a row also adds a row of the same
////   creature that does complete, so that it cannot pass by indexing nothing. The real-data parts
////   follow the fixture's in each test and are skipped where the client's files are absent.

import genesis_prime/character/achievement_earn
import genesis_prime/character/quest/quest.{type Asker}
import genesis_prime/data/table/achievement
import genesis_prime/data/table/achievement_checklist
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{AchievementId, Creature2Id}
import genesis_prime/shared/player/achievement_book
import gleam/list
import gleam/result
import support/achievement_support.{type Listed, Listed}
import support/client_tables
import support/fixture_tables
import tools/owned_test
import unitest

/// Creature2 rows the fixture holds: the counters name them.
const beast = 73_464

const dagun = 73_465

/// A number no Creature2 row holds.
const no_creature = 990_001

/// The askers that meet the gate of a row, at level 10 (no row of type 1 reads a level but 6232): a
/// Dominion character for prerequisite 18, an Exile for 19, and either for a row that asks nothing.
fn meeting(row row: achievement.Achievement) -> List(Asker) {
  case
    row.prerequisite_id == achievement_support.dominion_only,
    row.prerequisite_id == achievement_support.exile_only
  {
    True, _ -> [achievement_support.dominion(level: 10)]
    _, True -> [achievement_support.exile(level: 10)]
    _, _ -> [
      achievement_support.dominion(level: 10),
      achievement_support.exile(level: 10),
    ]
  }
}

pub fn a_kill_completes_a_one_kill_counter_with_word_a_1_and_the_batch_time_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        "a row of value 1",
        achievement_support.counter_listing(
          id: 20_001,
          creature: beast,
          value: 1,
        ),
      ),
      #(
        "a row of value 0 (a marked guess: one kill)",
        achievement_support.counter_listing(
          id: 20_001,
          creature: beast,
          value: 0,
        ),
      ),
      #(
        "a hidden row",
        Listed(
          ..achievement_support.counter_listing(
            id: 20_001,
            creature: beast,
            value: 1,
          ),
          flags: 2,
        ),
      ),
    ],
    fn(row) {
      let #(when, listed) = row
      use tables <- achievement_support.with_listed(listed: [listed])
      assert achievement_earn.names(
        tables:,
        subject: achievement_earn.Creature(beast),
      )
        as { when <> ": the creature is named by the counter" }
      let earned =
        achievement_support.earn_by(
          tables:,
          held: [],
          subjects: [achievement_earn.Creature(beast)],
          asker: achievement_support.exile(level: 10),
        )
      assert earned.changes
        == [achievement_support.completed(id: 20_001, word_a: 1)]
        as {
          when
          <> ": the kill completes it with word A 1, word B 0 and the batch's time"
        }
      assert earned.unread == [] as { when <> ": nothing was unreadable" }
    },
  )
}

pub fn a_counter_of_more_than_one_kill_keeps_a_count_and_completes_at_its_value_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.counter_listing(id: 20_001, creature: dagun, value: 2),
    achievement_support.counter_listing(id: 20_002, creature: dagun, value: 50),
    achievement_support.counter_listing(id: 20_003, creature: beast, value: 1),
  ])
  let asker = achievement_support.exile(level: 10)
  assert achievement_earn.names(
    tables:,
    subject: achievement_earn.Creature(dagun),
  )
    as "the creature of the rows of value 2 and 50 is named by a counted row"
  let held = [achievement_support.ticked(id: 20_001, word_a: 1)]
  let kill =
    achievement_support.earn_by(
      tables:,
      held:,
      subjects: [achievement_earn.Creature(dagun)],
      asker:,
    )
  assert kill.changes
    == [
      achievement_support.completed(id: 20_001, word_a: 2),
      achievement_support.ticked(id: 20_002, word_a: 1),
    ]
    as "a kill completes the row it brings to its value and starts the count of the other"
  assert kill.unread == [] as "and reports nothing"
  let both =
    achievement_support.earn_by(
      tables:,
      held:,
      subjects: [
        achievement_earn.Creature(dagun),
        achievement_earn.Creature(beast),
      ],
      asker:,
    )
  assert achievement_support.changed_ids(earned: both)
    == [20_001, 20_002, 20_003]
    as "a batch that also kills the creature of the row of value 1 changes that row too"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let assert Ok(fifty) =
    list.find(
      achievement_support.rows_of_type(
        tables: real,
        type_id: achievement_support.kill_counter_type,
      ),
      fn(row) { row.id == 3567 },
    )
    as "the client's table has the type 1 row 3567"
  assert fifty.value == 50 as "which counts 50 kills"
  let killed =
    achievement_support.earn_by(
      tables: real,
      held: [],
      subjects: [achievement_earn.Creature(fifty.object_id)],
      asker: achievement_support.dominion(level: 50),
    )
  assert killed.changes == [achievement_support.ticked(id: 3567, word_a: 1)]
    as "so a kill of its creature starts the count and does not complete it"
}

pub fn a_guild_row_a_complete_entry_and_a_gate_that_does_not_hold_change_nothing_for_a_counter_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows =
    achievement_support.prerequisite_of_type(
      rows: fixture_tables.rows(),
      id: 900_193,
      type_id: 5,
    )
  let control =
    achievement_support.counter_listing(id: 20_099, creature: beast, value: 1)
  let on = fn(listed: Listed, prerequisite_id: Int) {
    Listed(..listed, prerequisite_id:, prerequisite_id_server: prerequisite_id)
  }
  let row =
    achievement_support.counter_listing(id: 20_001, creature: beast, value: 1)
  let done = achievement_support.held(id: 20_001, word_a: 1, completed: 1000)
  let unread =
    achievement_earn.Unread(
      achievement_id: 20_001,
      achievement_type_id: 1,
      prerequisite_id: 900_193,
      failure: quest.PrerequisiteUnread(gap: quest.PrerequisiteType(
        prerequisite_type: 5,
      )),
    )
  list.each(
    [
      #(
        "a guild row (flags 4)",
        Listed(..row, flags: 4),
        [],
        achievement_support.exile(level: 10),
        [],
      ),
      #(
        "an entry held complete",
        row,
        [done],
        achievement_support.exile(level: 10),
        [],
      ),
      #(
        "the Dominion's row, asked by an Exile",
        on(row, achievement_support.dominion_only),
        [],
        achievement_support.exile(level: 10),
        [],
      ),
      #(
        "the Exile's row, asked by a Dominion character",
        on(row, achievement_support.exile_only),
        [],
        achievement_support.dominion(level: 10),
        [],
      ),
      #(
        "a row on prerequisite 6232, a level below 1",
        on(row, 6232),
        [],
        achievement_support.exile(level: 50),
        [],
      ),
      #(
        "a prerequisite of a type the server cannot read",
        on(row, 900_193),
        [],
        achievement_support.exile(level: 10),
        [unread],
      ),
    ],
    fn(case_) {
      let #(when, listed, held, asker, expected_unread) = case_
      use tables <- fixture_tables.on_rows(
        rows: achievement_support.listed_rows(rows:, listed: [listed, control]),
        reaching: [],
      )
      let earned =
        achievement_support.earn_by(
          tables:,
          held:,
          subjects: [achievement_earn.Creature(beast)],
          asker:,
        )
      assert earned.changes
        == [achievement_support.completed(id: 20_099, word_a: 1)]
        as {
          when
          <> ": the row changes nothing, while the row of the same creature that asks nothing completes"
        }
      assert earned.unread == expected_unread
        as {
          when
          <> ": only a prerequisite the server cannot read is reported, which is not an unmet one"
        }
    },
  )
}

pub fn a_one_kill_counter_on_a_faction_prerequisite_ticks_only_that_factions_character_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(
      ..achievement_support.counter_listing(
        id: 20_001,
        creature: beast,
        value: 1,
      ),
      prerequisite_id: achievement_support.dominion_only,
      prerequisite_id_server: achievement_support.dominion_only,
    ),
    Listed(
      ..achievement_support.counter_listing(
        id: 20_002,
        creature: beast,
        value: 1,
      ),
      prerequisite_id: achievement_support.exile_only,
      prerequisite_id_server: achievement_support.exile_only,
    ),
  ])
  let by_beast = fn(asker) {
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(beast)],
      asker:,
    )
  }
  let dominion = by_beast(achievement_support.dominion(level: 10))
  assert dominion.changes
    == [achievement_support.completed(id: 20_001, word_a: 1)]
    as "a Dominion character completes the Dominion's row only"
  assert dominion.unread == []
    as "the Exile's row is not met, which is not reported"
  let exile = by_beast(achievement_support.exile(level: 10))
  assert exile.changes == [achievement_support.completed(id: 20_002, word_a: 1)]
    as "an Exile completes the Exile's row only"
  assert exile.unread == [] as "and the Dominion's row is not reported"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let one_kill = fn(prerequisite_id) {
    achievement_support.rows_of_type(
      tables: real,
      type_id: achievement_support.kill_counter_type,
    )
    |> list.filter(fn(row) {
      row.value <= 1
      && row.prerequisite_id == prerequisite_id
      && row.prerequisite_id_server == prerequisite_id
    })
    |> list.map(fn(row) { row.id })
  }
  assert one_kill(achievement_support.dominion_only)
    == [2906, 3794, 3799, 3802, 4252, 5318, 6838]
    as "7 one-kill type 1 rows ask for the Dominion in both columns"
  assert one_kill(achievement_support.exile_only) == [1724, 2907, 6837]
    as "and 3 ask for the Exile"
  let completes = fn(row_id, asker) {
    let assert Ok(row) =
      achievement.get(tables: real, id: AchievementId(row_id))
    let earned =
      achievement_support.earn_by(
        tables: real,
        held: [],
        subjects: [achievement_earn.Creature(row.object_id)],
        asker:,
      )
    list.contains(achievement_support.changed_ids(earned:), row_id)
  }
  list.each(one_kill(achievement_support.dominion_only), fn(row_id) {
    assert completes(row_id, achievement_support.dominion(level: 20))
      as "a Dominion character completes each of the Dominion's rows"
    assert !completes(row_id, achievement_support.exile(level: 20))
      as "and an Exile none of them"
  })
  list.each(one_kill(achievement_support.exile_only), fn(row_id) {
    assert completes(row_id, achievement_support.exile(level: 20))
      as "an Exile completes each of the Exile's rows"
    assert !completes(row_id, achievement_support.dominion(level: 20))
      as "and a Dominion character none of them"
  })
}

pub fn the_real_type_1_rows_index_96_one_kill_rows_and_95_complete_on_a_kill_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let rows =
    achievement_support.rows_of_type(
      tables: real,
      type_id: achievement_support.kill_counter_type,
    )
  assert list.length(rows) == 98 as "the client's table has 98 type 1 rows"
  let #(guild, others) =
    list.partition(rows, fn(row) { !achievement_book.is_listed(row:) })
  assert list.map(guild, fn(row) { row.id }) == [2969]
    as "one is a guild's row (flags 4), which the rule refuses"
  assert list.length(others) == 97 as "the other 97 are listed"
  assert list.all(others, fn(row) {
    creature2.get(tables: real, id: Creature2Id(row.object_id)) |> result.is_ok
  })
    as "and each names a Creature2 row"
  let one_kill = list.filter(others, fn(row) { row.value <= 1 })
  assert list.length(one_kill) == 96
    as "96 of them have a value of 0 or 1; row 3567 has 50"
  assert list.all(one_kill, fn(row) {
    achievement_earn.names(
      tables: real,
      subject: achievement_earn.Creature(row.object_id),
    )
  })
    as "a kill of each one's creature is named, by a counter or by a type 5 slot: the completions below show the counter"
  let every_checklist_row =
    list.map(achievement_checklist.all(real), fn(row) { row.achievement_id })
  assert list.all(rows, fn(row) { !list.contains(every_checklist_row, row.id) })
    as "no AchievementChecklist row belongs to a type 1 row, so only a counter can tick one"
  let never = [2606]
  let completable =
    list.filter(one_kill, fn(row) { !list.contains(never, row.id) })
  assert list.length(completable) == 95
    as "95 of the 96 can complete: row 2606 is on prerequisite 6232"
  list.each(completable, fn(row) {
    list.each(meeting(row:), fn(asker) {
      let earned =
        achievement_support.earn_by(
          tables: real,
          held: [],
          subjects: [achievement_earn.Creature(row.object_id)],
          asker:,
        )
      assert list.contains(
        earned.changes,
        achievement_support.completed(id: row.id, word_a: 1),
      )
        as "a kill of the creature completes the row for a character that meets its gate"
    })
  })
  list.each(
    [
      achievement_support.dominion(level: 1),
      achievement_support.exile(level: 1),
      achievement_support.dominion(level: 50),
      achievement_support.exile(level: 50),
    ],
    fn(asker) {
      let assert Ok(row) = list.find(one_kill, fn(row) { row.id == 2606 })
        as "the one-kill rows hold row 2606"
      let earned =
        achievement_support.earn_by(
          tables: real,
          held: [],
          subjects: [achievement_earn.Creature(row.object_id)],
          asker:,
        )
      assert !list.contains(achievement_support.changed_ids(earned:), 2606)
        as "no character completes row 2606"
      assert list.all(earned.unread, fn(unread) {
        unread.achievement_id != 2606
      })
        as "and its level condition is read, not unreadable"
    },
  )
}

pub fn a_kill_naming_a_type_5_slot_and_a_type_1_row_changes_both_in_one_batch_in_ascending_id_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("the counter has the higher id", 20_002, 20_001, [
        achievement_support.ticked(id: 20_001, word_a: 1),
        achievement_support.completed(id: 20_002, word_a: 1),
      ]),
      #("the counter has the lower id", 20_001, 20_002, [
        achievement_support.completed(id: 20_001, word_a: 1),
        achievement_support.ticked(id: 20_002, word_a: 1),
      ]),
    ],
    fn(row) {
      let #(when, counter, checklist, changes) = row
      use tables <- achievement_support.with_listed(listed: [
        achievement_support.counter_listing(
          id: counter,
          creature: beast,
          value: 1,
        ),
        achievement_support.creature_listing(id: checklist, creatures: [
          beast,
          dagun,
        ]),
      ])
      let earned =
        achievement_support.earn_by(
          tables:,
          held: [],
          subjects: [
            achievement_earn.Creature(beast),
            achievement_earn.Creature(beast),
          ],
          asker: achievement_support.exile(level: 10),
        )
      assert earned.changes == changes
        as {
          when
          <> ": one change per achievement in ascending id, the checklist's part-way as it is today and the counter's complete"
        }
      assert earned.unread == [] as { when <> ": nothing was unreadable" }
    },
  )
}

pub fn a_counter_is_named_only_by_a_type_1_row_whose_object_id_is_a_creature2_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.counter_listing(
      id: 20_001,
      creature: no_creature,
      value: 1,
    ),
    Listed(
      ..achievement_support.counter_listing(
        id: 20_002,
        creature: beast,
        value: 1,
      ),
      achievement_type_id: 2,
    ),
    Listed(
      ..achievement_support.counter_listing(
        id: 20_003,
        creature: beast,
        value: 1,
      ),
      achievement_type_id: 12,
    ),
    achievement_support.counter_listing(id: 20_004, creature: beast, value: 1),
  ])
  let asker = achievement_support.exile(level: 10)
  let earned_by_subject = fn(subject) {
    achievement_support.earn_by(tables:, held: [], subjects: [subject], asker:).changes
  }
  assert achievement_earn.names(
    tables:,
    subject: achievement_earn.Creature(beast),
  )
    as "a creature killed is named by a type 1 row that names it"
  assert earned_by_subject(achievement_earn.Creature(beast))
    == [achievement_support.completed(id: 20_004, word_a: 1)]
    as "and ticks that row only, not the type 2 row or the type 12 row of the same creature"
  assert !achievement_earn.names(
    tables:,
    subject: achievement_earn.Creature(no_creature),
  )
    as "a type 1 row whose objectId no Creature2 row holds is dropped"
  assert earned_by_subject(achievement_earn.Creature(no_creature)) == []
    as "so a kill of that number changes nothing"
  list.each(
    [
      #("a creature used", achievement_earn.UsedCreature(beast)),
      #("a zone entered", achievement_earn.Zone(beast)),
      #("a quest completed", achievement_earn.Quest(beast)),
      #("a recipe learned", achievement_earn.Schematic(beast)),
    ],
    fn(row) {
      let #(when, subject) = row
      assert !achievement_earn.names(tables:, subject:)
        as { when <> " by the creature's number names no counter" }
      assert earned_by_subject(subject) == []
        as { when <> " by the creature's number ticks no counter" }
    },
  )
}
