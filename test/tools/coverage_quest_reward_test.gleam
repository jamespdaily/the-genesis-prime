//// The coverage measure's quest reward section: its handled types are read from the reward
//// decode, so the measure and the turn-in cannot disagree. Expected values and their sources:
//// - The client's Quest2Reward table holds 5,415 rows of the types 1, 2, 3, 4, 5, 7 and 10; 24 of
////   them name a quest2Id that no Quest2 row has (8 quest ids), and the client skips such a row
////   at load with no error (`0x1405a7c90.rewards`), so 5,391 rows are reachable.
////   types 6, 8 and 9 have no row (`Quest2Reward.quest2RewardTypeId`).
//// - Types 4 and 5 are given by the turn-in with a stated gap: the amount rule of a type 4
////   row is `0x1405be210`, the refusal of a fixed type 4 row for a tradeskill the player has
////   not learned is `0x140557000` (`Quest2Reward.quest2RewardTypeId.4`, `.5`).

import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import gleam/int
import gleam/list
import gleam/option
import gleam/set
import gleam/string
import support/client_tables
import support/planted_table.{Integer}
import tools/coverage/checklist
import tools/coverage/engine.{EngineDeclaration, Missing, Unreachable}
import tools/coverage/measurement.{
  DecodedMissing, Handled, HandledWithGap, Measured,
}
import tools/coverage_support
import tools/owned_test
import unitest

const section = "Quest rewards"

const gap_words_the_text_avoids = [
  " now", " yet", "no longer", "used to", "so far", "still",
]

pub fn every_quest_reward_row_type_is_decoded_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let rows = quest2_reward.all(client_tables.shared())
  assert rows != []
    as "Quest2Reward.quest2RewardTypeId: the client's table has rows"
  list.each(rows, fn(row) {
    let label =
      "Quest2Reward "
      <> int.to_string(row.id)
      <> " of type "
      <> int.to_string(row.quest2_reward_type_id)
    assert quest_reward_kind.of_row(row)
      != quest_reward_kind.Unread(row.quest2_reward_type_id)
      as { label <> ": the decode reads it" }
    assert quest_reward_kind.is_read(type_number: row.quest2_reward_type_id)
      as { label <> ": the rule reads its type" }
  })
  let types =
    list.map(rows, fn(row) { row.quest2_reward_type_id }) |> set.from_list
  assert list.all([6, 8, 9], fn(type_number) {
    !set.contains(types, type_number)
  })
    as "Quest2Reward.quest2RewardTypeId: types 6, 8 and 9 have no row"
}

pub fn quest_rewards_measure_lists_no_missing_type_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let declared = coverage_support.engine_named(section)
  assert declared.missing == []
    as "the section declares no type missing: the turn-in gives every type the table uses"
  let measured = coverage_support.measured(section)
  let assert Measured(types:, conflicts:, breaches:, ..) = measured
    as "the section's source is a table"
  assert list.all(types, fn(line) {
    measurement.is_handled(status: line.status)
  })
    as "every type in use is handled"
  assert conflicts == [] && breaches == []
    as "the declaration and the rows agree"
  assert list.length(types) == 7
    as "Quest2Reward.quest2RewardTypeId: 7 types are in use"
  assert string.contains(
    checklist.render([measured]),
    "7 of 7 types handled (100.0% of rows)",
  )
    as "the checklist shows every type handled, all rows counted"
}

pub fn quest_rewards_measure_states_the_gaps_of_types_4_and_5_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let declared = coverage_support.engine_named(section)
  coverage_support.assert_gaps_stated(
    declared:,
    gaps: declared.partial,
    handled: True,
  )
  let assert HandledWithGap(reason: tradeskill_experience, fact_key: key_4, ..) =
    coverage_support.partial_line(section, 4).status
  assert key_4 == "Quest2Reward.quest2RewardTypeId.4"
  assert string.contains(tradeskill_experience, "no cap")
    as "0x1405be210: the client's amount rule has no cap, and no client code or table limits the sum"
  assert string.contains(tradeskill_experience, "choice")
    as "0x140557000 tests only the fixed rows: a type 4 choice row is left out"
  let assert HandledWithGap(reason: new_tradeskill, fact_key: key_5, ..) =
    coverage_support.partial_line(section, 5).status
  assert key_5 == "Quest2Reward.quest2RewardTypeId.5"
  assert string.contains(new_tradeskill, "learn")
    as "a type 5 grant the book does not learn is left out"
  list.each(declared.partial, fn(gap) {
    list.each(gap_words_the_text_avoids, fn(word) {
      assert !string.contains(string.lowercase(gap.reason), word)
        as {
          "the gap of type "
          <> int.to_string(gap.type_number)
          <> " holds \""
          <> word
          <> "\""
        }
    })
  })
}

pub fn an_undecoded_type_is_reported_missing_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  let declared =
    EngineDeclaration(
      ..coverage_support.engine_named(section),
      partial: [],
      missing: [
        Missing(
          type_number: 6,
          reason: "a fixture type the decode does not read",
          fact_key: "Quest2Reward.quest2RewardTypeId",
        ),
      ],
    )
  let assert Measured(types:, conflicts:, breaches:, ..) =
    measurement.from_values(engine: declared, values: [1, 4, 6], starting: [])
    as "the section's source is a table"
  let status_of = fn(type_number) {
    let assert Ok(line) =
      list.find(types, fn(line) { line.type_number == type_number })
    line.status
  }
  assert status_of(1) == Handled as "a type the decode reads is handled"
  assert status_of(4) == Handled
    as "type 4 is read by the decode, so it is handled and not missing"
  assert status_of(6)
    == DecodedMissing(
      reason: "a fixture type the decode does not read",
      fact_key: "Quest2Reward.quest2RewardTypeId",
    )
    as "a type the decode does not read and the declaration lists is decoded and missing"
  assert conflicts == [] && breaches == []
    as "the decode and the missing list agree"
}

pub fn the_measure_handled_set_equals_the_decoded_kinds_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  let declared = coverage_support.engine_named(section)
  list.each(
    int.range(from: 0, to: 41, with: [], run: list.prepend),
    fn(type_number) {
      assert engine.handles(engine: declared, type_number:)
        == {
          quest_reward_kind.kind_of(type_number:, object_id: 0)
          != quest_reward_kind.Unread(type_number)
        }
        as {
          "type "
          <> int.to_string(type_number)
          <> ": the measure handles it exactly when the decode reads it"
        }
    },
  )
  use <- unitest.guard(client_tables.present())
  let assert Measured(types:, ..) = coverage_support.measured(section)
    as "the section's source is a table"
  let rows = quest2_reward.all(client_tables.shared())
  let decoded =
    list.filter(rows, fn(row) {
      quest_reward_kind.of_row(row)
      != quest_reward_kind.Unread(row.quest2_reward_type_id)
    })
    |> list.map(fn(row) { row.quest2_reward_type_id })
    |> list.unique
    |> list.sort(int.compare)
  let handled =
    list.filter(types, fn(line) { measurement.is_handled(status: line.status) })
    |> list.map(fn(line) { line.type_number })
    |> list.sort(int.compare)
  assert handled == decoded
    as "the types the measure counts handled are the types of the rows the decode reads"
}

/// The rows of the client's Quest2Reward table whose quest2Id no Quest2 row has, read from the
/// two tables here and not from the engine.
fn rows_with_no_quest_row(tables: store.Tables) -> List(Quest2Reward) {
  let quest_ids =
    quest2.all(tables) |> list.map(fn(quest) { quest.id }) |> set.from_list
  list.filter(quest2_reward.all(tables), fn(row) {
    !set.contains(quest_ids, row.quest2_id)
  })
}

pub fn the_rows_with_no_quest_row_are_found_by_the_quest_reward_engine_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let orphans = rows_with_no_quest_row(tables)
  // The client's table: 24 rows over 8 quest ids (`0x1405a7c90.rewards`).
  assert list.length(orphans) == 24
    as "the client's Quest2Reward table holds 24 rows whose quest2Id has no Quest2 row"
  let quest_ids =
    list.map(orphans, fn(row) { row.quest2_id })
    |> list.unique
    |> list.sort(int.compare)
  assert list.length(quest_ids) == 8 as "the 24 rows are on 8 quest ids"
  let by_type =
    list.map(orphans, fn(row) { row.quest2_reward_type_id })
    |> list.sort(int.compare)
    |> list.chunk(fn(type_number) { type_number })
    |> list.map(fn(chunk) {
      let assert [type_number, ..] = chunk
      #(type_number, list.length(chunk))
    })
  let declared = coverage_support.engine_named(section)
  let assert option.Some(Unreachable(
    reason:,
    fact_key:,
    by_type: found,
    owner_ids:,
    ..,
  )) = declared.unreachable_rows(tables)
    as "the engine finds rows the client never reaches"
  assert found == by_type
    as "the engine counts the rows by type the way the two tables give them"
  assert owner_ids == quest_ids
    as "the engine names the quest ids the rows are filed under, ascending"
  assert string.contains(reason, "no Quest2 row")
    as "the reason says what the rows lack"
  assert fact_key == "0x1405a7c90.rewards"
  assert coverage_support.has_record(
    facts: coverage_support.fact_file(),
    key: fact_key,
  )
    as "the fact file holds the record the engine cites"
}

pub fn the_quest_reward_engine_counts_only_rows_with_a_quest_row_and_lists_the_rest_as_unreachable_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let orphans = rows_with_no_quest_row(tables)
  let all_rows = list.length(quest2_reward.all(tables))
  assert all_rows == 5415 && list.length(orphans) == 24
    as "the client's table: 5415 rows, 24 of them with no Quest2 row"
  let measured = coverage_support.measured(section)
  let assert Measured(types:, rows:, ..) = measured
    as "the section's source is a table"
  assert rows == 5391 as "the counted rows are the 5391 the client reaches"
  assert list.fold(types, 0, fn(total, line) { total + line.rows }) == 5391
    as "the types' counts add up to the reachable rows"
  assert list.all(types, fn(line) {
    measurement.is_handled(status: line.status)
  })
    as "every type is still handled"
  let text = checklist.render([measured])
  assert string.contains(text, "unreachable: no Quest2 row")
    as "one line names the rows the client never reaches"
  assert string.contains(text, " under the quest ids ")
    as "the line names the owners of the quest rewards as quest ids"
  assert string.contains(text, "24 rows")
    as "the line gives the count of the rows"
  list.each(
    list.map(orphans, fn(row) { int.to_string(row.quest2_id) })
      |> list.unique,
    fn(quest_id) {
      assert string.contains(text, quest_id)
        as { "the line names quest " <> quest_id }
    },
  )
  assert string.contains(text, "0x1405a7c90.rewards")
    as "the line cites the client's reading"
  assert string.contains(text, "7 of 7 types handled (100.0% of rows)")
    as "the share of rows is of the reachable rows"
}

pub fn an_orphan_reward_row_of_type_0_is_counted_apart_not_as_a_type_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  // Planted: the client's table has no row of type 0. Quest 1 has a row (type 3) and quest 99
  // has no Quest2 row, so its rows of type 0 and type 1 are the ones the client never reaches.
  let reward = fn(id, quest_id, type_number) {
    planted_table.row(quest2_reward.schema, [
      #("ID", Integer(id)),
      #("quest2Id", Integer(quest_id)),
      #("quest2RewardTypeId", Integer(type_number)),
    ])
  }
  let files = [
    #(
      "Quest2Reward",
      planted_table.bytes(
        planted_table.table(quest2_reward.schema, [
          reward(1, 1, 3),
          reward(2, 99, 0),
          reward(3, 99, 1),
        ]),
      ),
    ),
    #(
      "Quest2",
      planted_table.bytes(
        planted_table.table(quest2.schema, [
          planted_table.row(quest2.schema, [#("ID", Integer(1))]),
        ]),
      ),
    ),
  ]
  use folder <- planted_table.in_folder(files)
  let assert Ok(tables) =
    store.read(
      from: folder,
      entries: [quest2_reward.entry(), quest2.entry()],
      requirements: [],
      derivations: [],
    )
    as "the planted Quest2Reward and Quest2 tables load"
  let assert option.Some(Unreachable(by_type:, ..)) =
    coverage_support.engine_named(section).unreachable_rows(tables)
    as "the engine finds the rows of quest 99"
  assert by_type == [#(1, 1)]
    as "the row of type 0 is no \"type 0\" among the unreachable counts: a 0 names no type, as in the engine's own count"
}

pub fn each_orphan_row_has_a_declared_reward_type_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let declared = coverage_support.engine_named(section)
  let orphans = rows_with_no_quest_row(client_tables.shared())
  assert orphans != [] as "the client's table holds rows with no Quest2 row"
  list.each(orphans, fn(row) {
    let label =
      "Quest2Reward "
      <> int.to_string(row.id)
      <> " of type "
      <> int.to_string(row.quest2_reward_type_id)
    assert engine.handles(
        engine: declared,
        type_number: row.quest2_reward_type_id,
      )
      || list.any(declared.missing, fn(gap) {
        gap.type_number == row.quest2_reward_type_id
      })
      as {
        label
        <> ": the engine declares its type, so the line cannot hide a new type"
      }
  })
}
