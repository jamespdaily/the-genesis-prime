//// The coverage measure's quest reward section: its handled types are read from the reward
//// decode, so the measure and the turn-in cannot disagree. Expected values and their sources:
//// - The client's Quest2Reward table holds 5,415 rows of the types 1, 2, 3, 4, 5, 7 and 10;
////   types 6, 8 and 9 have no row (`Quest2Reward.quest2RewardTypeId`).
//// - Types 4 and 5 are given by the turn-in with a stated gap: the amount rule of a type 4
////   row is `0x1405be210`, the refusal of a fixed type 4 row for a tradeskill the player has
////   not learned is `0x140557000` (`Quest2Reward.quest2RewardTypeId.4`, `.5`).

import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/data/table/quest2_reward
import gleam/int
import gleam/list
import gleam/set
import gleam/string
import support/client_tables
import tools/coverage/checklist
import tools/coverage/engine.{EngineDeclaration, Missing}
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
