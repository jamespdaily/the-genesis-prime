//// The coverage measure: the count of the client's rows by type against what
//// each engine declares it handles. The planted tests write small tables laid
//// out by the generated schemas and run everywhere; the real run reads the
//// client's extracted tables and is skipped where `GENESIS_NO_CLIENT=1`.
////
//// Expected values and their sources:
//// - the measure's rule: a type's rows are the non-zero values of the engine's
////   type column(s) that equal it, heaviest first, ties by the lower type
////   number; a zero names no type and is counted apart; a share is a type's
////   rows over all the engine's non-zero rows.
//// - the engine's type columns are the client's own column names in each
////   table's schema (`game_table.schema` in the fact file): Prerequisite
////   `prerequisiteTypeId0` to `2`, QuestObjective `type`, Spell4Effects
////   `effectType`, Creature2 `CreationTypeEnum`. The client's file holds each
////   value as a signed 32-bit integer at the column's record offset
////   (`game_table.file`, `game_table.column_type`).
//// - the message dispatcher has a case for each id from 97 to 2418 whose table
////   entry is not the default: 2,322 entries, 1,677 of them the default, so
////   645 ids with a case (fact 0x1403f1344; fact 0x1403ec6a0: "645 of those
////   ids have a handler").

import genesis_prime/character/quest/kill_objective
import genesis_prime/data/ascii
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/loader/tbl_file.{type Schema}
import genesis_prime/data/table/matching_game_map
import genesis_prime/data/table/matching_game_type
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/table/quest2_reward
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/world/combatant
import genesis_prime/shared/creature/bind_creature
import genesis_prime/shared/creature/boss_ability
import genesis_prime/shared/creature/creature_attack_guess.{
  type Guess, GroupHoldsSeveralSets, Guess, HeldWeapon, LookShare,
  NoRetailGroupMate, Punch,
}
import genesis_prime/shared/creature/creature_auto_attack
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_special
import genesis_prime/shared/creature/spawn
import gleam/bit_array
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import shared/creature/by_name_support
import shared/creature/spawn_support
import support/client_tables
import support/content_support
import support/fixture_tables
import support/planted_table.{Integer}
import support/whole_data
import support/world_content_support
import tools/coverage
import tools/coverage/boss_fight
import tools/coverage/checklist
import tools/coverage/engine.{
  type EngineDeclaration, EngineDeclaration, Listed, Missing, Unreachable,
}
import tools/coverage/measurement.{
  type Measurement, type TypeLine, Handled, HandledWithUnstatedGap, Measured,
  NotDecoded, TypeLine, Unmeasured,
}
import tools/coverage/type_count
import tools/coverage_support
import tools/owned_test
import tools/play_creature_kinds
import unitest

/// The class a report test gives every creature when it does not count by class.
fn struck_only(_creature_id: Int) -> creature_attack_guess.PunchClass {
  creature_attack_guess.StruckOnly
}

/// Plants a QuestObjective table with one row per type value, ids from 1, and
/// measures the engine over it.
fn measured_over_planted_objectives(
  engine: EngineDeclaration,
  types: List(Int),
) -> Measurement {
  let rows =
    list.index_map(types, fn(type_number, index) {
      planted_table.row(quest_objective.schema, [
        #("ID", Integer(index + 1)),
        #("type", Integer(type_number)),
      ])
    })
  let file =
    planted_table.bytes(planted_table.table(quest_objective.schema, rows))
  use folder <- planted_table.in_folder([#("QuestObjective", file)])
  let assert Ok(tables) =
    store.read(
      from: folder,
      entries: [quest_objective.entry()],
      requirements: [],
      derivations: [],
    )
    as "a planted QuestObjective table loads"
  measurement.measure(engine, tables)
}

fn lines(measured: Measurement) -> List(#(Int, Int, Float)) {
  let assert Measured(types:, ..) = measured
    as "the engine's source is a table, so it is measured"
  list.map(types, fn(line) { #(line.type_number, line.rows, line.share) })
}

/// Eight rows with a type (7 four times, 2 twice, 5 and 9 once) and three
/// rows with none; the shares are exact in binary.
const planted_types = [7, 0, 2, 7, 5, 7, 0, 9, 2, 7, 0]

pub fn types_are_counted_by_rows_heaviest_first_with_ties_by_type_number_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  let measured =
    measured_over_planted_objectives(
      coverage_support.engine_named("Quest objectives"),
      planted_types,
    )
  assert lines(measured)
    == [#(7, 4, 0.5), #(2, 2, 0.25), #(5, 1, 0.125), #(9, 1, 0.125)]
    as "the rule: most rows first; 5 and 9 have one row each, so the lower type number comes first; each share is rows over the 8 non-zero rows"
  let assert Measured(rows:, zero_values:, ..) = measured
    as "the planted table is measured"
  assert rows == 8 as "eight planted rows have a type"
  assert zero_values == 3
    as "three planted rows hold 0, which is no type and is counted apart"
}

pub fn a_prerequisite_counts_the_values_of_its_three_type_columns_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  // Prerequisite.prerequisiteTypeId0 to 2: each row holds up to three
  // conditions, so the table's types are the values of all three columns.
  let triples = [#(4, 5, 7), #(4, 0, 0), #(5, 4, 6), #(4, 0, 0)]
  let rows =
    list.index_map(triples, fn(triple, index) {
      planted_table.row(prerequisite.schema, [
        #("ID", Integer(index + 1)),
        #("prerequisiteTypeId0", Integer(triple.0)),
        #("prerequisiteTypeId1", Integer(triple.1)),
        #("prerequisiteTypeId2", Integer(triple.2)),
      ])
    })
  let file = planted_table.bytes(planted_table.table(prerequisite.schema, rows))
  // The engine also reads the Item2 rows to find the rows an equip check loads;
  // the planted Item2 table holds none, so every condition is in a row no item names.
  let no_items = planted_table.bytes(planted_table.table(item2.schema, []))
  use folder <- planted_table.in_folder([
    #("Prerequisite", file),
    #("Item2", no_items),
  ])
  let assert Ok(tables) =
    store.read(
      from: folder,
      entries: [prerequisite.entry(), item2.entry()],
      requirements: [],
      derivations: [],
    )
    as "a planted Prerequisite table and an empty Item2 table load"
  let measured =
    measurement.measure(
      EngineDeclaration(
        ..coverage_support.engine_named("Prerequisites"),
        starting_abilities: None,
      ),
      tables,
    )
  assert lines(measured)
    == [#(4, 4, 0.5), #(5, 2, 0.25), #(6, 1, 0.125), #(7, 1, 0.125)]
    as "4 is in the first column of three rows and the second of one; 5 twice; 6 and 7 once; eight conditions in all"
  let assert Measured(rows:, zero_values:, ..) = measured
    as "the planted table is measured"
  assert rows == 8 as "eight conditions with a type"
  assert zero_values == 4
    as "four of the twelve type values are 0: the empty second and third conditions"
}

pub fn a_handled_type_is_marked_and_every_other_keeps_its_share_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  let declared =
    EngineDeclaration(
      ..coverage_support.engine_named("Quest objectives"),
      handled: Listed(ids: [7, 2]),
      partial: [],
    )
  let assert Measured(types:, breaches:, ..) =
    measured_over_planted_objectives(declared, planted_types)
    as "the planted table is measured"
  assert types
    == [
      TypeLine(
        type_number: 7,
        rows: 4,
        share: 0.5,
        status: Handled,
        starting_abilities: 0,
        starting_unread: 0,
      ),
      TypeLine(
        type_number: 2,
        rows: 2,
        share: 0.25,
        status: Handled,
        starting_abilities: 0,
        starting_unread: 0,
      ),
      TypeLine(
        type_number: 5,
        rows: 1,
        share: 0.125,
        status: NotDecoded,
        starting_abilities: 0,
        starting_unread: 0,
      ),
      TypeLine(
        type_number: 9,
        rows: 1,
        share: 0.125,
        status: NotDecoded,
        starting_abilities: 0,
        starting_unread: 0,
      ),
    ]
    as "the engine declares 7 and 2, so those two are handled and 5 and 9 are not, each with the share it has without the declaration"
  assert breaches == [] as "7 and 2 are types some row uses"
}

pub fn a_declared_type_no_row_uses_is_a_breach_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  let declared =
    EngineDeclaration(
      ..coverage_support.engine_named("Quest objectives"),
      handled: Listed(ids: [7, 99, 0]),
      partial: [],
    )
  let assert Measured(types:, breaches:, ..) =
    measured_over_planted_objectives(declared, planted_types)
    as "the planted table is measured"
  assert breaches == [99, 0]
    as "the rule: a declared type must be a type some row uses; no row has 99, and 0 is no type"
  assert list.filter(types, fn(line) { line.status == Handled })
    |> list.map(fn(line) { line.type_number })
    == [7]
    as "only 7 is both declared and used"
}

/// Each engine's table and the schema of it, to check the declared columns
/// against.
fn schema_of(table_name: String) -> Schema {
  case table_name {
    "Prerequisite" -> prerequisite.schema
    "QuestObjective" -> quest_objective.schema
    "Quest2Reward" -> quest2_reward.schema
    "Spell4Effects" -> spell4_effects.schema
    "Creature2" -> creature2.schema
    "Spell4" -> spell4.schema
    "PublicEventObjective" -> public_event_objective.schema
    _ -> panic as { "no schema is known for the table " <> table_name }
  }
}

/// A column's name without its trailing digits: the stem the client's table repeats for
/// each numbered column (`prerequisiteTypeId0`, `prerequisiteTypeId1`).
fn stem_of(column: String) -> String {
  string.to_graphemes(column)
  |> list.reverse
  |> list.drop_while(ascii.is_digit)
  |> list.reverse
  |> string.concat
}

pub fn every_engine_declares_the_type_columns_its_table_has_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  let tables_read =
    list.filter_map(engine.all(), fn(declaration) {
      case declaration.source {
        engine.TableColumns(table:, columns:, evidence:, ..) -> {
          assert evidence != "" as { table <> " declares no evidence" }
          let names =
            list.map(schema_of(table).columns, fn(column) { column.name })
          list.each(columns, fn(column) {
            assert list.contains(names, column)
              as { table <> " has no column " <> column }
          })
          let stems = list.map(columns, stem_of)
          let numbered =
            list.filter(names, fn(name) { list.contains(stems, stem_of(name)) })
          assert list.sort(numbered, string.compare)
            == list.sort(columns, string.compare)
            as {
              table
              <> " declares the columns "
              <> string.join(columns, ", ")
              <> " but its schema holds "
              <> string.join(numbered, ", ")
              <> " of the same stem"
            }
          Ok(table)
        }
        engine.Cases(..) | engine.CasesNotRecorded(..) -> Error(Nil)
      }
    })
  assert tables_read != [] as "an engine reads the type columns of a table"
}

/// How many of a column's values in the client's own file are not zero, and
/// how many are zero, read from the file's bytes without the code under test:
/// the record count at 0x30, the record block's offset at 0x40 (counted from
/// 0x60) and each column's offset in the record by the client's layout.
fn counted_by_the_file(
  file file: String,
  schema schema: Schema,
  columns columns: List(String),
) -> #(Int, Int) {
  let bytes = client_tables.read(file)
  let assert <<
    _:bytes-size(0x30),
    record_count:size(64)-little,
    _:bytes-size(8),
    block_offset:size(64)-little,
    _:bits,
  >> = bytes
    as "the client's table file is shorter than its header"
  let #(fields, record_size) = tbl_file.layout(schema.columns)
  let offsets =
    list.filter_map(fields, fn(field) {
      case list.contains(columns, field.column.name) {
        True -> Ok(field.offset)
        False -> Error(Nil)
      }
    })
  assert list.length(offsets) == list.length(columns)
    as "every declared column is in the schema"
  let values =
    int.range(from: 0, to: record_count, with: [], run: fn(found, record) {
      list.fold(offsets, found, fn(found, offset) {
        let assert Ok(<<value:size(32)-little-signed>>) =
          bit_array.slice(
            bytes,
            0x60 + block_offset + record * record_size + offset,
            4,
          )
          as "the value lies outside the file"
        [value, ..found]
      })
    })
  let zeros = list.count(values, fn(value) { value == 0 })
  #(list.length(values) - zeros, zeros)
}

/// Whether a type's line is anything but a handled type with rows no rule reads and no
/// stated gap.
fn states_its_gap(line: TypeLine) -> Bool {
  case line.status {
    HandledWithUnstatedGap(..) -> False
    _ -> True
  }
}

fn heaviest_first(types: List(TypeLine)) -> Bool {
  list.window_by_2(types)
  |> list.all(fn(pair) {
    let #(heavier, lighter) = pair
    heavier.rows > lighter.rows
    || {
      heavier.rows == lighter.rows && heavier.type_number < lighter.type_number
    }
  })
}

pub fn every_engine_of_the_clients_tables_gets_a_list_adding_up_to_its_non_zero_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  list.each(engine.all(), fn(declared) {
    let measured = coverage_support.measured(declared.name)
    case declared.source {
      engine.TableColumns(table:, columns:, zero: zero_means, ..) -> {
        let assert Measured(
          types:,
          rows:,
          zero_values:,
          breaches:,
          conflicts:,
          missing_rows:,
          unreachable:,
          ..,
        ) = measured
          as { table <> " is a table the client has, so it is measured" }
        // The rows the client never reaches (Quest2Reward rows with no Quest2 row) are
        // named in their own line and left out of every count.
        let skipped = case unreachable {
          Some(found) -> int.sum(list.map(found.by_type, fn(entry) { entry.1 }))
          None -> 0
        }
        let #(not_zero, zeros) =
          counted_by_the_file(file: table, schema: schema_of(table), columns:)
        // Where 0 is a type (PublicEventObjective's type 0), no value is an empty slot.
        let #(in_file, zero_in_file) = case zero_means {
          type_count.ATypeLikeAnyOther -> #(not_zero + zeros, 0)
          type_count.EmptySlot -> #(not_zero, zeros)
        }
        // Spell4.innateCostEMMId0: three rows hold an id beside no cost (45155 and
        // 48782 with 4, 42075 with 7); the engine counts them as empty slots.
        let beside_no_cost = case table {
          "Spell4" -> 3
          _ -> 0
        }
        let non_zero = in_file - beside_no_cost
        let zero = zero_in_file + beside_no_cost
        assert non_zero > 0 as { table <> ": the client's file has types" }
        assert int.sum(list.map(types, fn(line) { line.rows }))
          == non_zero - skipped
          as {
            table
            <> ": the rows of the types add up to the non-zero values the file holds, less the rows the client never reaches"
          }
        assert rows == non_zero - skipped
          as { table <> ": the total of the non-zero rows the client reaches" }
        assert zero_values == zero
          as { table <> ": the zero values the file holds, counted apart" }
        assert heaviest_first(types)
          as { table <> ": heaviest first, ties by the lower type number" }
        assert breaches == []
          as { table <> ": every declared type is one some row uses" }
        assert conflicts == []
          as { table <> ": no type is both handled and listed as missing" }
        assert list.all(types, states_its_gap)
          as {
            table
            <> ": every handled type with rows no rule reads states its gap"
          }
        assert missing_rows == []
          as {
            table
            <> ": the starting abilities' trees name only rows the table holds"
          }
      }
      engine.Cases(ids:, ..) -> {
        let assert Measured(types:, rows:, ..) = measured
          as "message ids that are recorded are measured"
        assert list.length(ids) == 352
          as "fact 0x1403309a0: the client sends 352 ids in all"
        assert list.length(types) == 352
          as "one row for each id the client sends"
        assert rows == 352 as "each id is one row"
        assert list.all(ids, fn(id) { id >= 0 && id <= 0xFFFF })
          as "a frame's message id is 16 bits (fact 0x140332920, WriteMessageFrame)"
      }
      engine.CasesNotRecorded(needed:, ..) -> {
        assert measured == Unmeasured(engine: declared, needed:)
          as "ids nobody recorded are reported with what is needed, not guessed"
      }
    }
  })
}

fn quest_objectives_over(types: List(Int)) -> Measurement {
  measurement.from_values(
    engine: EngineDeclaration(
      ..coverage_support.engine_named("Quest objectives"),
      handled: Listed(ids: [7, 2]),
      partial: [],
    ),
    values: types,
    starting: [],
  )
}

pub fn the_checklist_lists_each_type_heaviest_first_with_its_rows_share_and_whether_it_is_handled_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  let text = checklist.render([quest_objectives_over(planted_types)])
  let expected_lines = [
    "- [x] type 7: 4 rows (50.0%)",
    "- [x] type 2: 2 rows (25.0%)",
    "- [ ] type 5: 1 row (12.5%)",
    "- [ ] type 9: 1 row (12.5%)",
  ]
  assert string.contains(text, string.join(expected_lines, "\n"))
    as "the area's checklist: a line per type, [x] when handled, heaviest first, a type with one row written 'row'"
  assert string.starts_with(text, "## Quest objectives\n")
    as "the heading is the engine's name"
  assert string.contains(text, "QuestObjective.type")
    as "the heading's text names the column that holds the type"
  assert string.contains(
    text,
    "8 rows over 4 types; 3 zero values left out; 2 of 4 types handled (75.0% of rows)",
  )
    as "the totals: 8 non-zero rows, 4 types, 3 zeros, the two handled types carry 6 of the 8 rows"
}

/// An engine declaration holds no issue number (the record has no such field), so a heading
/// is the engine's name and nothing else, in the checklist and in the totals.
pub fn an_engine_heading_is_its_name_and_declares_no_issue_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  list.each(engine.all(), fn(declaration) {
    let measurements = [Unmeasured(engine: declaration, needed: "the ids")]
    assert string.starts_with(
      checklist.render(measurements),
      "## " <> declaration.name <> "\n",
    )
      as "the heading is the engine's name"
    assert string.contains(
      checklist.totals(measurements),
      "| " <> declaration.name <> " | not measured |",
    )
      as "the totals row starts with the engine's name"
    assert !string.contains(checklist.render(measurements), "(#")
      as "no issue number in the heading"
  })
}

pub fn the_totals_give_each_engine_its_types_rows_zeros_and_handled_types_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  let text =
    checklist.totals([
      quest_objectives_over(planted_types),
      Unmeasured(
        engine: coverage_support.engine_named("Client message routing"),
        needed: "the ids",
      ),
    ])
  assert text
    == string.join(
      [
        "| Engine | Types in use | Rows | Zero values | Types handled | Starting abilities' rows handled |",
        "| --- | --- | --- | --- | --- | --- |",
        "| Quest objectives | 4 | 8 | 3 | 2 |  |",
        "| Client message routing | not measured | | | | |",
      ],
      "\n",
    )
    as "one row per engine; an engine whose types are not recorded is not measured"
}

pub fn an_engine_whose_cases_are_not_recorded_says_what_is_needed_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  let text =
    checklist.render([
      Unmeasured(
        engine: coverage_support.engine_named("Client message routing"),
        needed: "the 645 ids",
      ),
    ])
  assert string.starts_with(text, "## Client message routing\n")
    as "the heading is the engine's name"
  assert string.contains(text, "Not measured: the 645 ids")
    as "no list is made from ids nobody recorded; the text says what is needed"
  assert !string.contains(text, "- [")
    as "no checklist line for an unmeasured engine"
}

pub fn the_message_checklist_says_each_id_the_client_sends_is_one_row_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  let text =
    checklist.render([
      measurement.from_values(
        engine: EngineDeclaration(
          ..coverage_support.engine_named("Client message routing"),
          handled: Listed(ids: [1]),
        ),
        values: [0, 1, 2, 0x244],
        starting: [],
      ),
    ])
  assert string.starts_with(text, "## Client message routing\n")
    as "the heading is the engine's name"
  assert string.contains(
    text,
    "Type: the message ids the client sends to the server, one row for each id.",
  )
    as "the header says what a row is: an id the client sends, as the facts of its send paths give it"
  assert string.contains(
    text,
    "- [ ] type 0: 1 row (25.0%)\n- [x] type 1: 1 row (25.0%)\n- [ ] type 2: 1 row (25.0%)\n- [ ] type 580: 1 row (25.0%)",
  )
    as "equal rows: the lower id first, and 1 is declared handled so it is checked; 580 is 0x244; a quarter each; id 0 is an id like any other, the network layer's own (fact 0x140332580)"
}

pub fn a_handled_type_with_unread_rows_and_no_stated_gap_stops_the_measure_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  // The planted engine handles type 7 and states no gap for it, and its rule leaves one of
  // the two type 7 rows unread: the declaration says a type is read for every row or states
  // what it leaves out.
  let declared =
    EngineDeclaration(
      ..coverage_support.engine_named("Quest objectives"),
      handled: Listed(ids: [7]),
      partial: [],
      unread_rows: fn(_) { dict.from_list([#(7, 1)]) },
    )
  let measured = measured_over_planted_objectives(declared, [7, 7, 2])
  let assert Measured(types:, ..) = measured as "the planted table is measured"
  let assert Ok(seven) = list.find(types, fn(line) { line.type_number == 7 })
  assert seven.status == HandledWithUnstatedGap(unread_rows: 1)
    as "the type is handled, one of its two rows is not read, and no gap is stated"
  assert coverage.breaches([measured])
    == [
      "Quest objectives handles type 7 with 1 of its 2 rows not read and states no gap for it",
    ]
    as "the measure reports the type, and its main function exits 1 on any breach (`coverage.main`)"
  let text = checklist.render([measured])
  assert string.contains(
    text,
    "- [x] type 7: 2 rows (66.67%); handled with no gap stated, 1 of its 2 rows not read",
  )
    as "the checklist says the gap is not stated"
  assert string.contains(text, "1 row of the handled types not read")
    as "and the row counts among those not read"
  let stated =
    EngineDeclaration(..declared, partial: [
      Missing(type_number: 7, reason: "a gap", fact_key: "a.key"),
    ])
  assert coverage.breaches([
      measured_over_planted_objectives(stated, [7, 7, 2]),
    ])
    == []
    as "with the gap stated the same unread row stops nothing"
}

pub fn the_checklist_names_the_owners_of_unreachable_rows_with_the_engines_own_noun_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  // A planted engine whose unreachable rows belong to spells: the line names their owners
  // with the engine's noun, and not as quest ids (`checklist.unreachable_line`).
  let declared =
    EngineDeclaration(
      ..coverage_support.engine_named("Quest objectives"),
      unreachable_rows: fn(_) {
        Some(Unreachable(
          reason: "no Spell4 row",
          fact_key: "a.key",
          by_type: [#(7, 2)],
          owner_ids: [11, 12],
          owner_noun: "spell ids",
        ))
      },
    )
  let text =
    checklist.render([measured_over_planted_objectives(declared, planted_types)])
  assert string.contains(text, "2 rows (type 7: 2) under the spell ids 11, 12,")
    as "the line names the owners with the noun the engine gives"
  assert !string.contains(text, "under the quest ids")
    as "no quest ids are named for rows that are not a quest's"
}

pub fn the_coverage_measure_prints_guessed_and_punching_creatures_by_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  // Fixture creatures at their own factions: a staff, claws, two rifles (one at a spawn
  // Friendly to both players), one holding nothing and one holding a slot 43 Sword_1Hand.
  let derived =
    creature_attack_guess.plan(
      names: dict.new(),
      tables: fixture_tables.shared(),
      kill_named: set.new(),
      named: set.new(),
      summoned: set.new(),
      kind_rows: [],
      special_rows: [],
      auto_attack_rows: [],
      retail_rows: [],
      spawns: [
        #(27_669, 248),
        #(27_669, 248),
        #(24_176, 218),
        #(24_691, 218),
        #(14_395, 219),
        #(14_402, 219),
        #(11_061, 171),
        #(30_233, 1017),
      ],
      factions: creature_faction.none(),
    )
  let lines =
    creature_attack_guess.report(
      derived:,
      kill_named: set.new(),
      class_of: struck_only,
    )
  let counts = fn(creatures: Int, spawns: Int) {
    "creatures "
    <> int.to_string(creatures)
    <> ", spawns "
    <> int.to_string(spawns)
  }
  assert derived.guesses != [] && derived.punching != []
    as "the creatures divide into guessed and punching"
  let guessed_spawns =
    list.fold(derived.guesses, 0, fn(sum, guess) { sum + guess.spawns })
  assert list.any(lines, fn(line) {
    string.contains(line, "guessed")
    && string.contains(line, "held weapon")
    && string.contains(
      line,
      counts(list.length(derived.guesses), guessed_spawns),
    )
  })
    as "a line names the basis, a held weapon, with its creatures and spawns, from the run"
  let reasons =
    list.map(derived.punching, fn(punch) {
      creature_attack_guess.describe_reason(reason: punch.reason)
    })
    |> list.unique
  assert reasons != [] as "some creature punches"
  list.each(reasons, fn(reason) {
    let punches =
      list.filter(derived.punching, fn(punch) {
        creature_attack_guess.describe_reason(reason: punch.reason) == reason
      })
    let spawns = list.fold(punches, 0, fn(sum, punch) { sum + punch.spawns })
    assert list.any(lines, fn(line) {
      string.contains(line, "punching")
      && string.contains(line, reason)
      && string.contains(line, counts(list.length(punches), spawns))
    })
      as {
        "a line names the reason '"
        <> reason
        <> "' with its creatures and spawns"
      }
  })
  // A prop (race 37) and a Splorg (race 260) that hold nothing and no retail page lists an
  // attack for: the report counts them on a line of their own by class, and no punch line
  // counts them. A Jabbit joins them by hand. The Splorg is 11061, a quest giver that takes no
  // part in combat with no attack row, so its three quest columns are set to 0 as well.
  let classed =
    fixture_tables.changes(
      edits: [
        #("Creature2", 11_061, [
          #("unitRaceId", Integer(260)),
          #("questIdGiven00", Integer(0)),
          #("questIdReceive00", Integer(0)),
          #("questIdReceive01", Integer(0)),
        ]),
        #("Creature2", 11_710, [#("unitRaceId", Integer(37))]),
      ],
      body: fn(tables) {
        creature_attack_guess.plan(
          names: dict.new(),
          tables:,
          kill_named: set.new(),
          named: set.new(),
          summoned: set.new(),
          kind_rows: [],
          special_rows: [],
          auto_attack_rows: [],
          retail_rows: [],
          spawns: [#(11_061, 171), #(11_710, 248), #(11_710, 248)],
          factions: creature_faction.none(),
        )
      },
    )
  let no_strike_line = fn(class, creatures, spawns) {
    "attack guess, no strike, "
    <> creature_attack_guess.describe_reason(
      reason: creature_attack_guess.NoStrike(class:),
    )
    <> ": "
    <> counts(creatures, spawns)
  }
  let class_lines =
    creature_attack_guess.report(
      derived: classed,
      kill_named: set.new(),
      class_of: struck_only,
    )
  assert list.contains(
    class_lines,
    no_strike_line(creature_attack_guess.Splorg, 1, 1),
  )
    as "the Splorg is counted as a Splorg with its spawn"
  assert list.contains(
    class_lines,
    no_strike_line(creature_attack_guess.Prop, 1, 2),
  )
    as "the prop is counted as a prop with its two spawns"
  let by_hand =
    creature_attack_guess.report(
      derived: creature_attack_guess.Derived(
        guesses: [],
        punching: [],
        no_strike: [
          Punch(
            creature_id: 5,
            reason: creature_attack_guess.NoStrike(
              class: creature_attack_guess.Jabbit,
            ),
            spawns: 4,
          ),
        ],
      ),
      kill_named: set.new(),
      class_of: struck_only,
    )
  assert list.contains(
    by_hand,
    no_strike_line(creature_attack_guess.Jabbit, 1, 4),
  )
    as "a Jabbit is counted as a Jabbit"
  assert classed.no_strike != []
    && list.all(classed.punching, fn(punch) {
      punch.creature_id != 11_061 && punch.creature_id != 11_710
    })
    as "the punch lines no longer count them"
  assert !list.any(class_lines, fn(line) {
    string.contains(line, "still punching")
    && { string.contains(line, "prop") || string.contains(line, "Splorg") }
  })
    as "and no punching line names their class"
}

pub fn the_coverage_measure_counts_look_share_guesses_by_group_size_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  // Look-share guesses with 1, 1, 2, 4, 5 and 9 retail group-mates (the buckets are 1, 2 to
  // 4 and 5 or more), one held-weapon guess, and creatures that punch for the two new
  // reasons; every count the lines must show is worked out from these values.
  let look = fn(creature, mates, spawns) {
    Guess(
      creature_id: creature,
      spells: [2605],
      basis: LookShare(group_id: 28_300, mates:),
      spawns:,
      apart: None,
    )
  }
  let looks = [
    look(1, 1, 3),
    look(2, 1, 5),
    look(3, 2, 7),
    look(4, 4, 11),
    look(5, 5, 13),
    look(6, 9, 17),
  ]
  let weapon =
    Guess(
      creature_id: 7,
      spells: [34_062],
      basis: HeldWeapon(creature_attack_guess.Staff),
      spawns: 19,
      apart: None,
    )
  let punches = [
    Punch(creature_id: 8, reason: NoRetailGroupMate, spawns: 23),
    Punch(creature_id: 9, reason: NoRetailGroupMate, spawns: 29),
    Punch(creature_id: 10, reason: GroupHoldsSeveralSets, spawns: 31),
  ]
  let lines =
    creature_attack_guess.report(
      derived: creature_attack_guess.Derived(
        guesses: [weapon, ..looks],
        punching: punches,
        no_strike: [],
      ),
      kill_named: set.new(),
      class_of: struck_only,
    )
  let counts = fn(creatures: Int, spawns: Int) {
    "creatures "
    <> int.to_string(creatures)
    <> ", spawns "
    <> int.to_string(spawns)
  }
  let in_group_of = fn(low, high) {
    list.filter(looks, fn(guess) {
      let assert LookShare(mates:, ..) = guess.basis
      mates >= low && mates <= high
    })
  }
  let spawns_of = fn(guesses) {
    list.fold(guesses, 0, fn(sum, guess: creature_attack_guess.Guess) {
      sum + guess.spawns
    })
  }
  let buckets = [
    #("1 retail group-mate", in_group_of(1, 1)),
    #("2 to 4 retail group-mates", in_group_of(2, 4)),
    #("5 or more retail group-mates", in_group_of(5, 1_000_000)),
  ]
  list.each(buckets, fn(bucket) {
    let #(label, guesses) = bucket
    assert guesses != []
      as { "the case holds a creature in the bucket " <> label }
    assert list.any(lines, fn(line) {
      string.contains(line, "look share")
      && string.contains(line, "(a marked guess)")
      && string.contains(line, label <> ":")
      && string.contains(line, counts(list.length(guesses), spawns_of(guesses)))
    })
      as {
        "a line names the look share, the bucket '"
        <> label
        <> "' and its counts"
      }
  })
  assert list.fold(buckets, 0, fn(sum, bucket) { sum + list.length(bucket.1) })
    == list.length(looks)
    as "the buckets hold every look-share guess once"
  assert list.any(lines, fn(line) {
    string.contains(line, "held weapon")
    && string.contains(line, counts(1, weapon.spawns))
  })
    as "the held-weapon line counts only the held-weapon guess"
  let punch_line = fn(reason, matching) {
    let spawns =
      list.fold(matching, 0, fn(sum, punch: creature_attack_guess.Punch) {
        sum + punch.spawns
      })
    list.any(lines, fn(line) {
      string.contains(line, "punching")
      && string.contains(
        line,
        creature_attack_guess.describe_reason(reason:) <> ":",
      )
      && string.contains(line, counts(list.length(matching), spawns))
    })
  }
  assert punch_line(
    NoRetailGroupMate,
    list.filter(punches, fn(punch) { punch.reason == NoRetailGroupMate }),
  )
    as "a line counts the creatures whose look group holds no retail creature"
  assert punch_line(
    GroupHoldsSeveralSets,
    list.filter(punches, fn(punch) { punch.reason == GroupHoldsSeveralSets }),
  )
    as "a line counts the creatures whose look group holds several sets"
}

pub fn the_coverage_lines_split_the_special_only_and_the_kill_named_guesses_by_basis_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  // Fixture creatures: 24176 (a rifle) and 11061 (nothing) each hold only a creature_special
  // row, so no attack row of their own; 11710 (nothing) holds no row at all; 27669 (a staff)
  // has flags bit 0, so no player can target it, and a kill objective names it.
  use tables <- fixture_tables.changed(table: "Creature2", id: 27_669, with: [
    #("flags", Integer(16_389)),
  ])
  let derived =
    creature_attack_guess.plan(
      names: dict.new(),
      tables:,
      kill_named: set.from_list([27_669]),
      named: set.new(),
      summoned: set.new(),
      kind_rows: [],
      special_rows: [
        creature_special.Row(
          creature_id: 24_176,
          spell4_id: 5649,
          order_index: 0,
          cooldown_ms: 1000,
        ),
        creature_special.Row(
          creature_id: 11_061,
          spell4_id: 5649,
          order_index: 0,
          cooldown_ms: 1000,
        ),
      ],
      auto_attack_rows: [],
      retail_rows: [],
      spawns: [
        #(27_669, 248),
        #(24_176, 218),
        #(24_176, 218),
        #(11_061, 171),
        #(11_710, 1441),
      ],
      factions: creature_faction.none(),
    )
  // Beside them, hand-made candidates for the cases the fixture cannot give: a creature with
  // only a special row that takes the look share, and a kill-named creature no player can
  // target that has an attack row of its own.
  let claws = [2605, 2607]
  let candidate = fn(creature_id, held, mates, has_row, apart) {
    creature_attack_guess.Candidate(
      creature_id:,
      held:,
      fights: True,
      has_own_attack_row: has_row,
      spawn_factions: [218],
      own_faction: 218,
      summoned_only: False,
      look: creature_attack_guess.Look(group_id: 28_300, mates:),
      apart:,
      no_strike_class: None,
      kin: None,
    )
  }
  let by_hand =
    creature_attack_guess.judge(
      candidates: [
        candidate(
          12_487,
          creature_attack_guess.NothingHeld,
          [claws, claws],
          False,
          Some(creature_attack_guess.SpecialsOnly),
        ),
        candidate(
          12_537,
          creature_attack_guess.NothingHeld,
          [],
          True,
          Some(creature_attack_guess.KillNamedUntargetable),
        ),
      ],
      tables:,
    )
  let guesses = list.append(derived.guesses, by_hand.guesses)
  let punching = list.append(derived.punching, by_hand.punching)
  let apart_of = fn(kind, basis_is) {
    list.filter(guesses, fn(guess) {
      guess.apart == Some(kind) && basis_is(guess.basis)
    })
  }
  let by_weapon = fn(basis) {
    case basis {
      HeldWeapon(..) -> True
      LookShare(..)
      | creature_attack_guess.SpeciesWord(..)
      | creature_attack_guess.TurretRace -> False
    }
  }
  let by_look = fn(basis) { !by_weapon(basis) }
  let ids = fn(guesses: List(Guess)) {
    list.map(guesses, fn(guess) { guess.creature_id })
  }
  assert ids(apart_of(creature_attack_guess.SpecialsOnly, by_weapon))
    == [24_176]
    as "a guessed creature with only a special row is marked apart, by the held weapon"
  assert ids(apart_of(creature_attack_guess.SpecialsOnly, by_look)) == [12_487]
    as "and by the look share"
  assert ids(apart_of(creature_attack_guess.KillNamedUntargetable, by_weapon))
    == [27_669]
    as "the guessed kill-named creature no player can target is marked apart"
  assert list.sort(
      list.map(punching, fn(punch) { punch.creature_id }),
      int.compare,
    )
    == [11_061, 11_710, 12_537]
    as "every creature that punches is left on a reason line, whatever it holds"
  let lines =
    creature_attack_guess.report(
      derived: creature_attack_guess.Derived(guesses:, punching:, no_strike: []),
      kill_named: set.new(),
      class_of: struck_only,
    )
  let counts = fn(creatures: Int, spawns: Int) {
    "creatures "
    <> int.to_string(creatures)
    <> ", spawns "
    <> int.to_string(spawns)
  }
  let spawns = fn(guesses: List(Guess)) {
    list.fold(guesses, 0, fn(sum, guess) { sum + guess.spawns })
  }
  let apart_line = fn(label, basis, found) {
    list.any(lines, fn(line) {
      string.contains(line, label)
      && string.contains(line, basis)
      && string.ends_with(line, counts(list.length(found), spawns(found)))
    })
  }
  assert apart_line(
    "only a special row",
    "the held weapon",
    apart_of(creature_attack_guess.SpecialsOnly, by_weapon),
  )
    as "a line counts the special-only guesses by the held weapon, with their spawns"
  assert apart_line(
    "only a special row",
    "the look share",
    apart_of(creature_attack_guess.SpecialsOnly, by_look),
  )
    as "a line counts the special-only guesses by the look share"
  assert apart_line(
    "kill objective",
    "the held weapon",
    apart_of(creature_attack_guess.KillNamedUntargetable, by_weapon),
  )
    as "a line counts the kill-named guesses by the held weapon"
  assert apart_line("kill objective", "the look share", [])
    as "and a line shows none by the look share"
  let basis_lines =
    list.filter(lines, fn(line) {
      string.contains(line, "not counted on the basis lines")
    })
  assert list.length(basis_lines) == 6 as "three kinds, each split by two bases"
  let reason_line = fn(reason, creatures, spawns) {
    list.any(lines, fn(line) {
      string.contains(line, "punching")
      && string.contains(
        line,
        creature_attack_guess.describe_reason(reason:) <> ":",
      )
      && string.ends_with(line, counts(creatures, spawns))
    })
  }
  assert list.contains(
    lines,
    "attack guess, "
      <> creature_attack_guess.describe_reason(
      reason: creature_attack_guess.HasRow,
    )
      <> ": "
      <> counts(1, 1),
  )
    as "the kill-named creature with an attack row of its own stays on its line, apart from the punch lines"
  assert reason_line(NoRetailGroupMate, 2, 2)
    as "the creature with only a special row that punches counts with the other for the same reason, 11061 with 1 spawn and 11710 with 1"
  // Creatures that never strike are split by whether a kill objective names them: 1 and 2 are
  // named, 3 is not, and 9 is named but strikes (it is no punch of this list).
  let never = fn(id, class, spawns) {
    Punch(
      creature_id: id,
      reason: creature_attack_guess.NoStrike(class:),
      spawns:,
    )
  }
  let split =
    creature_attack_guess.report(
      derived: creature_attack_guess.Derived(
        guesses: [],
        punching: [],
        no_strike: [
          never(1, creature_attack_guess.Prop, 3),
          never(2, creature_attack_guess.Jabbit, 0),
          never(3, creature_attack_guess.Prop, 5),
        ],
      ),
      kill_named: set.from_list([1, 2, 9]),
      class_of: struck_only,
    )
  assert list.contains(
    split,
    "attack guess, kill objective names them, no strike: " <> counts(2, 3),
  )
    as "a line counts the never-striking creatures a kill objective names, with their spawns"
  assert list.length(
      list.filter(split, string.starts_with(_, "attack guess, no strike")),
    )
    == 2
    as "the class lines still count all three creatures, on two lines (the two props with spawns on one, the Jabbit with none on the other): the kill-named line is a split of them, not a second count"
}

pub fn the_default_attack_gap_says_the_remaining_creatures_punch_as_a_guess_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("gaps")
  let entries = creature_attack_guess.gaps()
  assert entries != [] as "the rule states its gap"
  let text =
    entries
    |> list.map(fn(entry) { entry.area <> " " <> entry.missing })
    |> string.join(" ")
    |> string.lowercase
  list.each(
    [
      "no weapon",
      "not a weapon",
      "hammer",
      "scythe",
      "spear",
      "no shared attack",
      "punch",
      "marked guess",
      "no stored spawn",
      "kill objective",
      "summoned",
      "look",
      "retail record",
      "two or more",
    ],
    fn(part) {
      assert string.contains(text, part) as { "the gap names '" <> part <> "'" }
    },
  )
  assert !string.contains(text, "#") && !string.contains(text, "issue")
    as "the gap names no issue"
  assert !string.contains(text, "no-strike rule")
    as "it no longer says a no-strike rule is not read for a guess: a creature of the class is read, and judged"
  list.each(["prop", "jabbit", "splorg", "never strikes"], fn(part) {
    assert string.contains(text, part)
      as { "the gap names the new rule's '" <> part <> "'" }
  })
}

pub fn the_coverage_measure_counts_the_creatures_that_fight_on_sight_and_the_four_left_out_by_the_activate_spell_guess_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  // Fixture creatures: 26326, 32983 and 8125 are kill-named, targetable, of faction 219, with no
  // activate spell; 33030, 42140 and 48517 are the same but for an activate spell.
  let tables = fixture_tables.shared()
  let class =
    combatant.class_of(tables:, kills: set.new(), has_override: fn(_) { False })
  assert list.all([8125, 26_326, 32_983], list.contains(class.fighting, _))
    as "a kill-named, targetable, Friendly To All creature with no activate spell fights on sight"
  assert list.all([33_030, 42_140, 48_517], list.contains(
    class.left_out_by_activate_spell,
    _,
  ))
    as "one with an activate spell is left out, and counted"
  assert list.all(class.left_out_by_activate_spell, fn(id) {
    !list.contains(class.fighting, id)
  })
    as "no creature is in both lists"
  let overridden =
    combatant.class_of(tables:, kills: set.new(), has_override: fn(id) {
      id == 26_326
    })
  assert !list.contains(overridden.fighting, 26_326)
    as "a creature with a chosen faction is out"
  let lines =
    combatant.class_report(class:, spawned: set.from_list([26_326, 8125]))
  let counted = fn(what: String, creatures: Int, spawns: Int) {
    list.any(lines, fn(line) {
      string.contains(line, what)
      && string.contains(line, "creatures " <> int.to_string(creatures))
      && string.contains(line, "with spawns " <> int.to_string(spawns))
    })
  }
  assert counted("fight on sight", list.length(class.fighting), 2)
    as "a line counts the class and those of its creatures with spawns"
  assert counted(
    "activate spell",
    list.length(class.left_out_by_activate_spell),
    0,
  )
    as "a line counts the creatures the activate-spell guess leaves out"
}

pub fn over_the_clients_tables_twenty_creatures_fight_on_sight_and_four_are_left_out_by_the_activate_spell_guess_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["coverage"])
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let class =
    combatant.class_of(
      tables: client_tables.shared(),
      kills: content_support.objective_ids(table: kill_objective.table),
      has_override: fn(id) { list.contains([73_494, 74_862, 73_499], id) },
    )
  assert list.length(class.fighting) == 20
    as "the class is the 20 kill-named, targetable creatures of faction 219 with no activate spell or chosen faction"
  assert list.sort(class.left_out_by_activate_spell, int.compare)
    == [33_030, 38_780, 42_140, 48_517]
    as "the four kill-named creatures with an activate spell are counted apart"
}

/// The three creatures of the striker tests, each with flags bit 0 and no uiFlags bit 8 and
/// each of a faction Hostile to a player at its spawns (faction 248), over the fixture's rows:
/// 18917 gets a kind row, 26326 an auto-attack row and 24176 a special row.
fn striker_edits() -> List(#(String, Int, List(#(String, planted_table.Cell)))) {
  list.map([18_917, 26_326, 24_176], fn(id) {
    #("Creature2", id, [#("flags", Integer(16_385)), #("uiFlags", Integer(0))])
  })
}

fn striker_spawn(number: Int, creature_id: Int, faction_id: Int) -> spawn.Row {
  spawn.Row(
    ..spawn_support.beast_row(number:),
    creature_id:,
    faction_id:,
    base_faction_id: faction_id,
  )
}

fn kind_row_of(creature_id: Int) -> creature_kind.Row {
  creature_kind.Row(
    creature_id:,
    respawn_ms: 60_000,
    attack_spell4_id: 5649,
    attack_interval_ms: 1500,
    guard: None,
  )
}

fn auto_row_of(creature_id: Int) -> creature_auto_attack.Row {
  creature_auto_attack.Row(creature_id:, spell4_id: 5649, order_index: 0)
}

fn special_row_of(creature_id: Int) -> creature_special.Row {
  creature_special.Row(
    creature_id:,
    spell4_id: 5649,
    order_index: 0,
    cooldown_ms: 1000,
  )
}

pub fn the_coverage_counts_the_bit_0_creatures_the_retail_record_gives_a_row_by_creatures_spawns_and_kill_named_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  // Creature2 flags bit 0 means a player's cast at the unit is refused (client fact
  // Creature2.flags.bit0, CheckCastActivateSpell 0x1403b44b0), so it strikes only with a retail
  // row (`combatant.fights`). One creature per row source, each spawned at the Hostile faction
  // 248: 18917 (kind row, 2 spawns), 26326 (auto-attack row, 1 spawn; a kill objective of the
  // fixture names it) and 24176 (special row, 3 spawns).
  use tables <- fixture_tables.changes(edits: striker_edits())
  let lines =
    creature_attack_guess.strikers_report(
      tables:,
      kills: set.new(),
      kind_rows: [kind_row_of(0), kind_row_of(18_917)],
      special_rows: [special_row_of(24_176)],
      auto_attack_rows: [auto_row_of(26_326)],
      rows: [
        striker_spawn(1, 18_917, 248),
        striker_spawn(2, 18_917, 248),
        striker_spawn(3, 26_326, 248),
        striker_spawn(4, 24_176, 248),
        striker_spawn(5, 24_176, 248),
        striker_spawn(6, 24_176, 248),
      ],
      factions: creature_faction.none(),
    )
  assert list.length(lines) == 1 as "one line holds the class"
  let assert [line] = lines
  assert string.contains(line, "creatures 3,")
    as "a creature of each row source is counted"
  assert string.contains(line, "spawns 6,") as "its spawn rows are counted"
  assert string.contains(line, "kill-named 1 (Creature2 ids 26326)")
    as "the kill-named creature is counted and named"
  assert string.ends_with(line, "Creature2 ids 18917, 24176, 26326")
    as "the line names every creature of the class, in id order"
}

pub fn a_bit_0_creature_with_only_a_retired_row_or_no_hostile_spawn_or_ui_flag_bit_8_is_not_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  // Rule of the class: flags bit 0, no uiFlags bit 8, a stored row (a retired row is not read
  // from the database, so the creature holds none), a NonPlayer spawn at a faction Hostile to
  // a player (`faction_level.hostile` over Faction2). 18917 holds a row and a Hostile spawn
  // but draws dead (uiFlags 0x100); 27669 holds a row and spawns only at faction 219 (Friendly
  // To All) and as a Turret at 248; 24176 holds no row; 11061 holds a row and a Hostile spawn
  // but its flags lack bit 0 and the default kind row 0 is no row of its own.
  use tables <- fixture_tables.changes(edits: [
    #("Creature2", 18_917, [
      #("flags", Integer(16_385)),
      #("uiFlags", Integer(256)),
    ]),
    #("Creature2", 27_669, [
      #("flags", Integer(16_385)),
      #("uiFlags", Integer(0)),
    ]),
    #("Creature2", 24_176, [
      #("flags", Integer(16_385)),
      #("uiFlags", Integer(0)),
    ]),
    #("Creature2", 11_061, [
      #("flags", Integer(16_384)),
      #("uiFlags", Integer(0)),
    ]),
  ])
  let lines =
    creature_attack_guess.strikers_report(
      tables:,
      kills: set.new(),
      kind_rows: [kind_row_of(0), kind_row_of(18_917)],
      special_rows: [special_row_of(11_061)],
      auto_attack_rows: [auto_row_of(27_669)],
      rows: [
        striker_spawn(1, 18_917, 248),
        striker_spawn(2, 27_669, 219),
        spawn.Row(..striker_spawn(3, 27_669, 248), entity_type: 13),
        striker_spawn(4, 24_176, 248),
        striker_spawn(5, 11_061, 248),
      ],
      factions: creature_faction.none(),
    )
  let assert [line] = lines
  assert string.contains(line, "creatures 0,")
    as "no creature is counted: a drawn-dead one, one with no Hostile NonPlayer spawn, one with no row and one without flags bit 0 are left out"
  assert string.contains(line, "spawns 0,")
  assert string.contains(line, "kill-named 0")
}

pub fn the_coverage_line_counts_punching_creatures_by_reason_with_and_without_a_spawn_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  let punches = [
    Punch(creature_id: 1, reason: NoRetailGroupMate, spawns: 3),
    Punch(creature_id: 2, reason: NoRetailGroupMate, spawns: 0),
    Punch(creature_id: 3, reason: NoRetailGroupMate, spawns: 0),
    Punch(creature_id: 4, reason: creature_attack_guess.Summoned, spawns: 0),
    Punch(creature_id: 5, reason: creature_attack_guess.HasRow, spawns: 0),
    Punch(creature_id: 6, reason: creature_attack_guess.HasRow, spawns: 2),
  ]
  let lines =
    creature_attack_guess.report(
      derived: creature_attack_guess.Derived(
        guesses: [],
        punching: punches,
        no_strike: [],
      ),
      kill_named: set.new(),
      class_of: struck_only,
    )
  let line_of = fn(reason, suffix, creatures, spawns) {
    "attack guess, still punching, "
    <> creature_attack_guess.describe_reason(reason:)
    <> suffix
    <> ": creatures "
    <> int.to_string(creatures)
    <> ", spawns "
    <> int.to_string(spawns)
  }
  let none = ", with no stored spawn"
  assert list.contains(lines, line_of(NoRetailGroupMate, "", 1, 3))
    as "the creature with spawns stays on its reason line with its spawns"
  assert list.contains(lines, line_of(NoRetailGroupMate, none, 2, 0))
    as "the two with no stored spawn have a line of their own for the same reason"
  assert list.contains(
    lines,
    line_of(creature_attack_guess.Summoned, none, 1, 0),
  )
    as "a summoned creature is counted by its reason, with no stored spawn"
  let row_line_of = fn(suffix, creatures, spawns) {
    "attack guess, "
    <> creature_attack_guess.describe_reason(
      reason: creature_attack_guess.HasRow,
    )
    <> suffix
    <> ": creatures "
    <> int.to_string(creatures)
    <> ", spawns "
    <> int.to_string(spawns)
  }
  assert list.contains(lines, row_line_of("", 1, 2))
    && list.contains(lines, row_line_of(none, 1, 0))
    as "a creature with an attack row of its own is counted on both lines, none of them a punch line"
  assert list.length(list.filter(lines, reason_punch_line)) == 3
    as "each reason that punches has a line with spawns and a line with none, and no line is empty"
  // Creatures that never strike are counted the same way, and the punch counts do not hold them.
  let never = fn(id, class, spawns) {
    Punch(
      creature_id: id,
      reason: creature_attack_guess.NoStrike(class:),
      spawns:,
    )
  }
  let never_lines =
    creature_attack_guess.report(
      derived: creature_attack_guess.Derived(
        guesses: [],
        punching: [Punch(creature_id: 10, reason: NoRetailGroupMate, spawns: 5)],
        no_strike: [
          never(1, creature_attack_guess.Prop, 3),
          never(2, creature_attack_guess.Prop, 0),
          never(3, creature_attack_guess.Prop, 0),
          never(4, creature_attack_guess.Jabbit, 2),
        ],
      ),
      kill_named: set.new(),
      class_of: struck_only,
    )
  let never_line = fn(class, suffix, creatures, spawns) {
    "attack guess, no strike, "
    <> creature_attack_guess.describe_reason(
      reason: creature_attack_guess.NoStrike(class:),
    )
    <> suffix
    <> ": creatures "
    <> int.to_string(creatures)
    <> ", spawns "
    <> int.to_string(spawns)
  }
  assert list.contains(
      never_lines,
      never_line(creature_attack_guess.Prop, "", 1, 3),
    )
    && list.contains(
      never_lines,
      never_line(creature_attack_guess.Prop, none, 2, 0),
    )
    as "a prop with spawns and the two with none are counted apart"
  assert list.contains(
    never_lines,
    never_line(creature_attack_guess.Jabbit, "", 1, 2),
  )
    as "a Jabbit is counted on its own line"
  assert list.length(
      list.filter(never_lines, string.starts_with(_, "attack guess, no strike")),
    )
    == 3
    as "no line is empty, and a class with no creature without a spawn has no such line"
  assert list.length(list.filter(never_lines, reason_punch_line)) == 1
    as "the punch lines count only the creature that punches: the four that never strike are on no punch line"
}

pub fn the_coverage_run_counts_a_creature_with_a_worthless_row_as_guessed_not_as_having_its_own_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  // Creature2 18917 holds a rifle and one stored row of Spell4 7504, worth 0 to every caster;
  // 27669 holds a staff and a stored row of 5649, worth something. The run reads the rows
  // through `kinds_of_rows`, which the play-database query feeds.
  let tables = fixture_tables.shared()
  let row = fn(number, creature_id) {
    spawn_support.beast_row(number:)
    |> fn(row) { spawn.Row(..row, creature_id:, faction_id: 248) }
  }
  let #(selected, derived) =
    play_creature_kinds.kinds_of_rows(
      tables:,
      kind_rows: [
        creature_kind.Row(
          creature_id: 0,
          respawn_ms: 60_000,
          attack_spell4_id: 5649,
          attack_interval_ms: 1500,
          guard: None,
        ),
      ],
      special_rows: [],
      auto_attack_rows: [
        creature_auto_attack.Row(
          creature_id: 18_917,
          spell4_id: 7504,
          order_index: 0,
        ),
        creature_auto_attack.Row(
          creature_id: 27_669,
          spell4_id: 5649,
          order_index: 0,
        ),
      ],
      retail_rows: [],
      boss_rows: [],
      spawn_rows: [row(1, 18_917), row(2, 27_669)],
      kills: set.new(),
      clicks: set.new(),
      factions: creature_faction.none(),
      names: dict.new(),
    )
  let assert Ok(kinds) = selected as "the kinds accept the rows"
  // The fixture's other creatures with no row and no spawn are guessed too, with 0 spawns: only
  // the two with a stored spawn are the cases.
  let spawned = fn(spawns: Int) { spawns > 0 }
  assert list.filter(derived.guesses, fn(guess) { spawned(guess.spawns) })
    == [
      Guess(
        creature_id: 18_917,
        spells: [2764],
        basis: HeldWeapon(creature_attack_guess.Rifle),
        spawns: 1,
        apart: Some(creature_attack_guess.RowsWorthNothing),
      ),
    ]
    as "the creature with the worthless row is counted as guessed from its weapon"
  assert list.filter(derived.punching, fn(punch) { spawned(punch.spawns) })
    == [
      Punch(
        creature_id: 27_669,
        reason: creature_attack_guess.HasRow,
        spawns: 1,
      ),
    ]
    as "only the creature with a valid row is counted as having a row of its own"
  assert creature_kind.kind_of(kinds:, creature2_id: 18_917).attack_spell4_id
    == id.Spell4Id(2764)
    as "the kinds the run selects hold the guess in place of the worthless row"
  assert creature_kind.kind_of(kinds:, creature2_id: 27_669).attack_spell4_id
    == id.Spell4Id(5649)
    as "and the valid row"
}

pub fn the_report_counts_species_and_turret_guesses_by_family_apart_from_the_weapon_and_look_share_lines_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  let guess = fn(id, basis, spawns) {
    Guess(creature_id: id, spells: [1], basis:, spawns:, apart: None)
  }
  let held = guess(1, HeldWeapon(creature_attack_guess.Rifle), 2)
  let looked = guess(2, LookShare(group_id: 7, mates: 1), 0)
  let word = fn(species) { creature_attack_guess.SpeciesWord(species) }
  let kin = [
    guess(10, word(creature_attack_guess.Spider), 3),
    guess(11, word(creature_attack_guess.Spider), 2),
    guess(12, word(creature_attack_guess.Spider), 0),
    guess(13, word(creature_attack_guess.Gronyx), 4),
    guess(14, word(creature_attack_guess.Squirg), 39),
    guess(15, word(creature_attack_guess.Squirg), 0),
    guess(16, word(creature_attack_guess.Vind), 0),
    guess(17, creature_attack_guess.TurretRace, 4),
    guess(18, creature_attack_guess.TurretRace, 5),
    guess(19, creature_attack_guess.TurretRace, 0),
  ]
  // Creature 14 (the Squirg with 39 spawns) stands at the critter faction; the other
  // Squirg, 15, does not.
  let squirg_critter = fn(creature_id: Int) -> creature_attack_guess.PunchClass {
    case creature_id {
      14 -> creature_attack_guess.Critter
      _ -> creature_attack_guess.StruckOnly
    }
  }
  let report = fn(guesses) {
    creature_attack_guess.report(
      derived: creature_attack_guess.Derived(
        guesses:,
        punching: [],
        no_strike: [],
      ),
      kill_named: set.new(),
      class_of: squirg_critter,
    )
  }
  let lines = report([held, looked, ..kin])
  let line = fn(start: String, middle: String, creatures, spawns) {
    "attack guess, guessed from "
    <> start
    <> " (a marked guess"
    <> middle
    <> "): creatures "
    <> int.to_string(creatures)
    <> ", spawns "
    <> int.to_string(spawns)
  }
  assert list.contains(lines, line("the species word Spider", "", 2, 5))
    as "the Spiders with a stored spawn, on their own line"
  assert list.contains(
    lines,
    line("the species word Spider", ", with no stored spawn", 1, 0),
  )
    as "the Spider with no stored spawn, on a line of its own"
  assert list.contains(lines, line("the species word Gronyx", "", 1, 4))
    as "the Gronyx"
  assert list.contains(
    lines,
    line(
      "the species word Squirg",
      ", the weakest: no retail page holds this family's attack",
      1,
      39,
    ),
  )
    as "the Squirg critter is on its own line, marked the weakest guess"
  assert list.contains(
    lines,
    line("the species word Squirg", ", with no stored spawn", 1, 0),
  )
    as "a Squirg that is not the critter is on an unmarked line of its own"
  assert list.contains(
    lines,
    line(
      "the species word Vind",
      ", with no stored spawn, the weakest: no retail page holds this family's attack",
      1,
      0,
    ),
  )
    as "the Vind with no spawn is counted on its own line, marked the weakest"
  assert list.contains(lines, line("the species word Frizlet", "", 0, 0))
    as "a species with no creature still has its line, at 0"
  assert list.contains(lines, line("the turret race", "", 2, 9))
    as "the two turrets with spawns, on one line"
  assert list.contains(
    lines,
    line("the turret race", ", with no stored spawn", 1, 0),
  )
    as "the turret with no spawn, on a line of its own"
  let only_weapon_and_look = report([held, looked])
  let basis_lines = fn(all: List(String)) {
    list.filter(all, fn(line) {
      string.contains(line, "the held weapon")
      || string.contains(line, "the look share")
    })
  }
  assert basis_lines(lines) == basis_lines(only_weapon_and_look)
    as "the held weapon and look share lines, the no-spawn ones among them, do not move when the species and turret guesses are added"
  assert basis_lines(lines) != [] as "the lines compared are not empty"
}

pub fn only_a_squirg_that_stands_at_the_critter_faction_and_every_vind_carry_the_weakest_mark_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  let guess = fn(id, species, spawns) {
    Guess(
      creature_id: id,
      spells: [1],
      basis: creature_attack_guess.SpeciesWord(species),
      spawns:,
      apart: None,
    )
  }
  let class_of = fn(creature_id: Int) -> creature_attack_guess.PunchClass {
    case creature_id {
      2 -> creature_attack_guess.Critter
      _ -> creature_attack_guess.HostileOnSight
    }
  }
  let lines =
    creature_attack_guess.report(
      derived: creature_attack_guess.Derived(
        guesses: [
          guess(1, creature_attack_guess.Squirg, 5),
          guess(2, creature_attack_guess.Squirg, 39),
          guess(3, creature_attack_guess.Vind, 86),
        ],
        punching: [],
        no_strike: [],
      ),
      kill_named: set.new(),
      class_of:,
    )
  let squirg = fn(mark: String) {
    "attack guess, guessed from the species word Squirg (a marked guess" <> mark
  }
  assert list.contains(lines, squirg("") <> "): creatures 1, spawns 5")
    as "a Squirg that stands at no critter faction carries no weakest mark"
  assert list.contains(
    lines,
    squirg(", the weakest: no retail page holds this family's attack")
      <> "): creatures 1, spawns 39",
  )
    as "the Squirg critter carries it, counted apart"
  assert list.contains(
    lines,
    "attack guess, guessed from the species word Vind (a marked guess, the weakest: no retail page holds this family's attack): creatures 1, spawns 86",
  )
    as "every Vind carries it"
}

pub fn the_report_counts_the_creatures_whose_name_text_the_file_lacks_with_their_spawns_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  // Creatures 7 and 8 hold a name text id the file lacks; 7 stands twice as a NonPlayer, 8 not
  // at all. The line gives the reason, as the other lines do.
  assert creature_attack_guess.lacking_name_line(
      lacking: [#(7, 1001), #(8, 1002)],
      spawns: [#(7, 248), #(7, 248), #(9, 248)],
    )
    == "attack guess, name text the client's file lacks, so the species word is read from the description alone: creatures 2, spawns 2"
    as "2 creatures, the spawns of those two only"
  assert creature_attack_guess.lacking_name_line(lacking: [], spawns: [])
    == "attack guess, name text the client's file lacks, so the species word is read from the description alone: creatures 0, spawns 0"
    as "no creature lacks one: the line says 0"
}

pub fn the_report_counts_the_still_punching_creatures_by_reason_and_by_class_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("coverage")
  // The fixture's faction 248 is Hostile to both player factions, 168 is Neutral to them and
  // attackable, 174 is the critter faction (Neutral, attackable): the spawns' factions give
  // each creature its class.
  let class_of =
    creature_attack_guess.punch_class_reader(
      tables: fixture_tables.shared(),
      factions: creature_faction.none(),
      spawns: [
        #(1, 248),
        #(1, 248),
        #(2, 248),
        #(3, 168),
        #(4, 174),
        #(4, 174),
        #(4, 174),
        #(5, 174),
        #(6, 168),
        #(6, 248),
      ],
    )
  assert class_of(1) == creature_attack_guess.HostileOnSight
    as "a creature at a Hostile faction fights on sight"
  assert class_of(3) == creature_attack_guess.StruckOnly
    as "a creature at an attackable faction that is not Hostile is struck only"
  assert class_of(4) == creature_attack_guess.Critter
    as "a creature at faction 174 is a critter"
  assert class_of(6) == creature_attack_guess.HostileOnSight
    as "a creature with one Hostile spawn fights on sight"
  let punch = fn(id, reason, spawns) {
    Punch(creature_id: id, reason:, spawns:)
  }
  let lines =
    creature_attack_guess.report(
      derived: creature_attack_guess.Derived(
        guesses: [],
        punching: [
          punch(1, NoRetailGroupMate, 2),
          punch(2, GroupHoldsSeveralSets, 1),
          punch(3, NoRetailGroupMate, 1),
          punch(4, NoRetailGroupMate, 3),
          punch(5, creature_attack_guess.HasRow, 1),
          punch(6, NoRetailGroupMate, 2),
          punch(7, NoRetailGroupMate, 0),
          punch(8, NoRetailGroupMate, 0),
          punch(
            9,
            creature_attack_guess.SetAsideNoGuess(reason: NoRetailGroupMate),
            0,
          ),
        ],
        no_strike: [],
      ),
      kill_named: set.new(),
      class_of: fn(id) {
        case id {
          7 -> creature_attack_guess.Critter
          8 -> creature_attack_guess.StruckOnly
          9 -> creature_attack_guess.Critter
          _ -> class_of(id)
        }
      },
    )
  let line = fn(class, suffix, creatures, spawns) {
    "attack guess, still punching, class "
    <> creature_attack_guess.describe_class(class:)
    <> " (a marked guess)"
    <> suffix
    <> ": creatures "
    <> int.to_string(creatures)
    <> ", spawns "
    <> int.to_string(spawns)
  }
  let none = ", with no stored spawn"
  assert list.contains(
    lines,
    line(creature_attack_guess.HostileOnSight, "", 3, 5),
  )
    as "the creatures that fight on sight: 1, 2 and 6, with their 5 spawns"
  assert list.contains(lines, line(creature_attack_guess.StruckOnly, "", 1, 1))
    as "the struck-only creature with a spawn"
  assert list.contains(
    lines,
    line(creature_attack_guess.StruckOnly, none, 1, 0),
  )
    as "the struck-only creature with no spawn is counted apart"
  assert list.contains(lines, line(creature_attack_guess.Critter, "", 1, 3))
    as "the critter of faction 174 with spawns: 4; creature 5 holds an attack row of its own, so it is on no class line"
  assert list.contains(lines, line(creature_attack_guess.Critter, none, 1, 0))
    as "the critter with no spawn is counted apart, and the set-aside creature that never punches is on no class line"
  assert list.contains(
    lines,
    line(creature_attack_guess.HostileOnSight, none, 0, 0),
  )
    as "a class with no creature of a kind still has its line, at 0"
  assert creature_attack_guess.describe_class(
      class: creature_attack_guess.Critter,
    )
    == "critter of faction 174"
    as "the critter class names its faction"
  assert list.length(
      list.filter(lines, string.starts_with(
        _,
        "attack guess, still punching, class ",
      )),
    )
    == 6
    as "three classes, each with a line for its spawned creatures and one for the ones with none"
}

pub fn the_gaps_text_names_the_species_and_turret_rules_their_marks_and_the_rejected_words_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("gaps")
  let text =
    creature_attack_guess.gaps()
    |> list.map(fn(entry) { entry.area <> " " <> entry.missing })
    |> string.join(" ")
  let lowered = string.lowercase(text)
  list.each(
    [
      "species word",
      "turret",
      "marked guess",
      "retail record",
      "Spider",
      "Gronyx",
      "Frizlet",
      "Squirg",
      "Vind",
      "Pell",
      "Protector",
      "Eldan",
      "Augmentor",
      "Lopp",
      "35002",
      "23121",
      "weakest",
      "no retail page holds this family's attack",
    ],
    fn(part) {
      assert string.contains(text, part)
        || string.contains(lowered, string.lowercase(part))
        as { "the gap names '" <> part <> "'" }
    },
  )
  assert !string.contains(lowered, "the client links no retail page")
    as "the client links no retail page to anything; the retail record is a sample the server holds"
  assert !string.contains(lowered, "is not read for a guess")
    as "it no longer says a species-word or turret creature is not read for a guess"
}

pub fn the_coverage_rows_over_the_names_the_load_reads_guess_the_species_and_the_turret_and_select_their_spells_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  // Creature2 51597 (Augmented Spiderling, archetype 11), 24066 (a Squirg), 24051 (a
  // Venombite Hatchling) and 26068 (a turret, archetype 14) each stand once at a Hostile
  // faction. The run reads the creatures' names through `names`, as the load does, and takes
  // the rows the load reads. The Spiderling and the Squirg hold their word in their Creature2
  // description (the Spiderling's name holds only "Spiderling", no whole-word match); only the
  // Hatchling's word is in its name text alone.
  let tables = fixture_tables.shared()
  let row = fn(number, creature_id) {
    spawn_support.beast_row(number:)
    |> fn(row) { spawn.Row(..row, creature_id:, faction_id: 248) }
  }
  let names =
    dict.from_list([
      #(51_597, "Augmented Spiderling"),
      #(24_066, "Outbreak Squirg{p:Outbreak Squirg}"),
      #(24_051, "Venombite Spider"),
      #(26_068, "Seismic Suppression Emitter"),
    ])
  let #(selected, derived) =
    play_creature_kinds.kinds_of_rows(
      tables:,
      kind_rows: [
        creature_kind.Row(
          creature_id: 0,
          respawn_ms: 60_000,
          attack_spell4_id: 5649,
          attack_interval_ms: 1500,
          guard: None,
        ),
      ],
      special_rows: [],
      auto_attack_rows: [],
      retail_rows: [],
      boss_rows: [],
      spawn_rows: [
        row(1, 51_597),
        row(2, 24_066),
        row(3, 26_068),
        row(4, 24_051),
      ],
      kills: set.new(),
      clicks: set.new(),
      factions: creature_faction.none(),
      names:,
    )
  let assert Ok(kinds) = selected as "the kinds accept the rows"
  let spells = fn(creature_id) {
    list.find(derived.guesses, fn(guess) { guess.creature_id == creature_id })
    |> result.map(fn(guess) { guess.spells })
  }
  assert spells(51_597) == Ok([35_002])
    as "the run guesses the Augmented Spiderling's ranged spider attack from its description"
  assert spells(24_066) == Ok([32_651])
    as "the run guesses the Squirg from its name, markup and all, which its description repeats"
  assert spells(24_051) == Ok([6651, 6652])
    as "the run guesses the Hatchling by the word only its name text holds"
  assert spells(26_068) == Ok([23_121])
    as "the run guesses the turret from its race"
  assert creature_kind.kind_of(kinds:, creature2_id: 51_597).attack_spell4_id
    == id.Spell4Id(35_002)
    as "the kinds the run selects hold the Spiderling's guess, not the punch"
  assert creature_kind.kind_of(kinds:, creature2_id: 24_066).attack_spell4_id
    == id.Spell4Id(32_651)
    as "and the Squirg's"
  assert creature_kind.kind_of(kinds:, creature2_id: 26_068).attack_spell4_id
    == id.Spell4Id(23_121)
    as "and the turret's"
  let without_names =
    play_creature_kinds.kinds_of_rows(
      tables:,
      kind_rows: [
        creature_kind.Row(
          creature_id: 0,
          respawn_ms: 60_000,
          attack_spell4_id: 5649,
          attack_interval_ms: 1500,
          guard: None,
        ),
      ],
      special_rows: [],
      auto_attack_rows: [],
      retail_rows: [],
      boss_rows: [],
      spawn_rows: [row(1, 24_051)],
      kills: set.new(),
      clicks: set.new(),
      factions: creature_faction.none(),
      names: dict.new(),
    )
  assert !list.any(without_names.1.guesses, fn(guess) {
    guess.creature_id == 24_051
  })
    as "the same Hatchling with no name text is no species guess: its description holds no word"
}

/// Blade-Wind (Creature2 17160) strikes with its kit's auto-attack, Spell4 38818, so the
/// guess the coverage run would make for it is one the server never strikes with: the run
/// lists the boss under the boss fights alone. A kit with no auto-attack keeps the guess
/// (genesis_prime/shared/creature/creature_kind).
pub fn the_measure_lists_a_boss_by_its_kit_and_not_by_a_guess_the_server_ignores_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  let tables = fixture_tables.shared()
  let spawned =
    spawn.Row(
      ..spawn_support.beast_row(number: 1),
      creature_id: 17_160,
      world_id: 382,
      faction_id: 586,
    )
  let guessed = fn(boss_rows: List(boss_ability.Row)) {
    let #(_, derived) =
      play_creature_kinds.kinds_of_rows(
        tables:,
        kind_rows: [kind_row_of(0)],
        special_rows: [],
        auto_attack_rows: [],
        retail_rows: [],
        boss_rows:,
        spawn_rows: [spawned],
        kills: set.new(),
        clicks: set.new(),
        factions: creature_faction.none(),
        names: dict.new(),
      )
    list.any(derived.guesses, fn(guess) { guess.creature_id == 17_160 })
    || list.any(derived.punching, fn(punch) { punch.creature_id == 17_160 })
  }
  let struck =
    boss_ability.Row(
      creature_id: 17_160,
      spell4_id: 38_818,
      slot: boss_ability.Auto,
      order_index: 0,
    )
  let special =
    boss_ability.Row(
      creature_id: 17_160,
      spell4_id: 39_935,
      slot: boss_ability.Special(
        first_ms: 6000,
        every_ms: 8000,
        health_above: 0,
        health_at_most: 100,
      ),
      order_index: 0,
    )
  assert guessed([]) as "with no kit the run speaks for the creature's attack"
  assert guessed([special])
    as "a kit with no auto-attack strikes with the guess"
  assert !guessed([struck, special])
    as "a kit's auto-attack leaves the guess unused"
  assert string.contains(
    boss_fight.report(
      tables: with_stormtalons_map(tables:),
      kits: [struck, special],
      spawns: [spawned],
    ),
    "- world 382: Creature2 17160",
  )
}

pub fn the_measure_lists_each_child_a_kit_spell_starts_and_each_it_leaves_out_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  let tables = fixture_tables.shared()
  let kit =
    list.index_map(
      [
        #(32_534, 37_315),
        #(32_534, 37_585),
        #(32_531, 51_970),
        #(32_531, 52_512),
        #(24_490, 70_217),
        #(24_493, 41_016),
      ],
      fn(spell, order_index) {
        boss_ability.Row(
          creature_id: spell.0,
          spell4_id: spell.1,
          slot: boss_ability.Special(
            first_ms: 6000,
            every_ms: 8000,
            health_above: 0,
            health_at_most: 100,
          ),
          order_index:,
        )
      },
    )
  let report =
    boss_fight.report(
      tables: with_stormtalons_map(tables:),
      kits: kit,
      spawns: [],
    )
  list.each(
    [
      "- Spell4 37315 starts Spell4 40109, 48829",
      "- Spell4 37585 starts Spell4 50232",
      // 52507 holds a Fluff row alone, and 58767 asks for a cast Trogun never makes.
      "- Spell4 51970 starts no child of rows 129443, 143775",
      // 58751 holds a RavelSignal alone, and 143633's gate fails.
      "- Spell4 52512 starts no child of rows 141180, 143633",
      // 177813 names 41853 and 91712 names 63270, left out by name; 39283 holds a
      // SpellForceRemove alone.
      "- Spell4 70217 starts no child of rows 177813",
      "- Spell4 41016 starts no child of rows 212731, 91712",
    ],
    fn(line) {
      assert string.contains(report, line) as line
    },
  )
}

/// `tables` with the two content tables the boss section takes its dungeons from, holding
/// Stormtalon's Lair alone: MatchingGameMap 10, of World 382, and its MatchingGameType 7,
/// whose matchTypeEnum 1 is a dungeon's.
fn with_stormtalons_map(tables tables: store.Tables) -> store.Tables {
  let entries = [matching_game_map.entry(), matching_game_type.entry()]
  let map = list.map([10, 0, 0, 0, 7, 382, 0, 0, 0], Integer)
  let kind = list.map([7, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0], Integer)
  use folder <- planted_table.in_folder([
    #(
      "MatchingGameMap",
      planted_table.bytes(planted_table.table(matching_game_map.schema, [map])),
    ),
    #(
      "MatchingGameType",
      planted_table.bytes(
        planted_table.table(matching_game_type.schema, [kind]),
      ),
    ),
  ])
  let assert Ok(maps) = store.read_without_digest(folder:, entries:)
    as "the two planted tables read"
  store.merge(tables:, more: maps)
}

/// A punch line counted by its reason, not by the class its faction gives.
fn reason_punch_line(line: String) -> Bool {
  string.contains(line, "still punching")
  && !string.contains(line, "still punching, class ")
}

/// A spawn row of the world database's entity type 19 for the creature.
fn terminal_row(number number: Int, creature_id creature_id: Int) -> spawn.Row {
  spawn.Row(..spawn_support.beast_row(number:), entity_type: 19, creature_id:)
}

/// Spell4 8566, the bind spell, holds Spell4Effects 22123, which its cast leaves out
/// (`spell4.8566`): the coverage run lists the row after the other gaps, in plain words.
pub fn the_coverage_run_lists_the_bind_spells_left_out_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  let lines =
    coverage.bind_creature_lines(tables: fixture_tables.shared(), rows: [
      terminal_row(number: 1, creature_id: 10_483),
    ])
  let #(_, left_out) =
    list.partition(lines, fn(line) {
      !string.starts_with(line, "left out of an activate cast: ")
    })
  let assert [line] = left_out
    as "the run lists the one row the activate cast leaves out"
  assert string.starts_with(
    line,
    "left out of an activate cast: Spell4Effects 22123, ",
  )
    as "the line names the row by its Spell4Effects id"
  assert string.contains(line, "dataBits01")
    as "and says why: no reader of the client settles what its dataBits01 does"
  assert !string.contains(line, "#") as "the line names no issue"
}

pub fn the_coverage_run_states_no_service_link_leave_outs_and_names_the_portal_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(
    world_content_support.spawn_file_sha256()
    == world_content_support.pinned_spawn_sha256,
  )
  // The run prints each world's coverage line (`spawn.describe_coverage`), then the lines of
  // the bind creatures, which carry the gap the service-link leave-out states. A taxi creature
  // starts, and no stored row has a portal link, so none is left out as a service link
  // (`world_data_counts_test`).
  let service_link_counts =
    list.map(world_content_support.selection().coverage, fn(world) {
      let line = spawn.describe_coverage(coverage: world)
      let assert [_, after] = string.split(line, "a service link ")
        as "each world's coverage line states its service-link leave-outs"
      let assert [count, ..] = string.split(after, ",")
        as "the count is followed by the next reason"
      let assert Ok(counted) = int.parse(count)
        as "the service-link leave-out count is a number"
      counted
    })
  assert int.sum(service_link_counts) == 0
    as "the coverage lines state no service-link leave-outs in any world"
  let lines =
    coverage.bind_creature_lines(
      tables: client_tables.shared(),
      rows: world_content_support.stored_rows(),
    )
  let assert Ok(gap) =
    list.find(lines, string.starts_with(_, "left out as a service link: "))
    as "the run lists the service-link gap"
  assert string.contains(gap, "portal") && !string.contains(gap, "taxi")
    as "the gap names the portal and no taxi: a flight master starts"
  assert !string.contains(gap, "station")
    as "the gap names no station: a station creature starts"
  assert !string.contains(gap, "trainer")
    as "the gap names no trainer: those rows start"
}

pub fn the_coverage_run_lists_the_bind_creatures_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  // The fixture's four Transmat Terminals (Creature2 10483, 10817, 22411 and 26294), three
  // of them with a spawn row.
  assert list.take(
      coverage.bind_creature_lines(tables: fixture_tables.shared(), rows: [
        terminal_row(number: 1, creature_id: 10_483),
        terminal_row(number: 2, creature_id: 10_817),
        terminal_row(number: 3, creature_id: 26_294),
      ]),
      3,
    )
    == [
      "bind creatures: 4, of them 3 with a spawn (unit type 19) and 1 with no spawn",
      "no spawn: Creature2 22411 Transmat Terminal - Galeras - Tract 4 - Sky Reach Post (bind point 25)",
      "left out as a service link: " <> spawn.service_link_gap,
    ]
    as "the run lists the count of bind creatures, each one without a spawn row and the service-link gap"
  assert spawn.service_link_gap
    == "a creature with an instance portal link and no quest does not start: the portal waits for its own system"
    as "the gap names the portal that waits for its own system, and not the bind point, the station or the taxi node"
  assert !string.contains(spawn.service_link_gap, "bind")
    as "a creature with a bind point is a unit of type 19, so the gap does not name it"
  use <- unitest.guard(client_tables.present())
  // The client's Creature2 table: 55 terminals, of which a spawn row stands for the first 44
  // and the other 11 have none (the world database's counts, held in `world_data_counts_test`).
  let tables = client_tables.shared()
  let terminals = bind_creature.terminals(tables:)
  assert list.length(terminals) == 55
    as "the client's Creature2 table has 55 bind creatures"
  let rows =
    list.index_map(list.take(terminals, 44), fn(terminal, index) {
      terminal_row(number: index + 1, creature_id: terminal.creature_id)
    })
  let lines = coverage.bind_creature_lines(tables:, rows:)
  assert list.take(lines, 1)
    == [
      "bind creatures: 55, of them 44 with a spawn (unit type 19) and 11 with no spawn",
    ]
    as "55 bind creatures, 44 with a spawn and 11 with none"
  assert list.count(lines, string.starts_with(_, "no spawn: Creature2 ")) == 11
    as "one line for each of the 11 without a spawn row"
  // The station creatures: 43 Creature2 rows with a station, 16 naming a tradeskill and 27
  // of -1, 32 of them friendly to both by their own faction with no quest or objective link (the measure of
  // `a_station_row_names_a_tradeskill_row_or_is_listed_as_a_gap_test`).
  assert coverage.station_creature_lines(tables:, rows: [])
    == [
      "station creatures: 43 Creature2 rows with a station (16 name a tradeskill, 27 are -1), 32 of them no player faction may attack by its own faction's levels, with no quest and no objective link",
      "stored spawn rows of station creatures: 0, of them 0 NonPlayer rows",
      "left out as Friendly to both: " <> spawn.station_gap,
    ]
    as "the run counts the station creatures and states the Friendly to both gap"
}

/// The creatures a report counts as still punching with no stored spawn: the lines of the
/// reasons (the creatures that hold a row of their own are on a line apart, since the row is
/// their attack).
fn punching_with_no_spawn(lines: List(String)) -> Int {
  lines
  |> list.filter(fn(line) {
    string.starts_with(line, "attack guess, still punching, ")
    && !string.starts_with(line, "attack guess, still punching, class ")
    && string.contains(line, ", with no stored spawn: ")
  })
  |> list.map(content_support.creatures_counted_in(line: _))
  |> list.fold(0, int.add)
}

/// The creatures the lines of the class count, with no stored spawn.
fn class_punching_with_no_spawn(lines: List(String)) -> Int {
  lines
  |> list.filter(fn(line) {
    string.starts_with(line, "attack guess, still punching, class ")
    && string.contains(line, ", with no stored spawn: ")
  })
  |> list.map(content_support.creatures_counted_in(line: _))
  |> list.fold(0, int.add)
}

pub fn the_coverage_counts_the_creatures_that_hold_a_by_name_row_apart_and_the_punching_total_falls_by_them_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  // Fixture creatures with no stored spawn, each at the hostile faction 248: 11710 and 12487
  // share look group 28300, which no retail row names, so both punch; 27669 holds a staff and
  // is guessed.
  let named = [11_710, 12_487, 27_669]
  let report = fn(by_name_rows: List(creature_auto_attack.Row)) {
    let derived =
      by_name_support.planned(
        named:,
        faction: 248,
        retail: [],
        by_name: by_name_rows,
        names: dict.new(),
      )
    list.append(
      creature_attack_guess.report(
        derived:,
        kill_named: set.new(),
        class_of: struck_only,
      ),
      creature_attack_guess.by_name_report(
        derived:,
        by_name: set.from_list(
          list.map(by_name_rows, fn(row) { row.creature_id }),
        ),
      ),
    )
  }
  let before = report([])
  let after =
    report(creature_attack_guess.rows_of(creature_id: 11_710, spells: [5652]))
  assert punching_with_no_spawn(before) == 2
    as "with no by-name row both creatures of the look group punch"
  assert punching_with_no_spawn(after) == 1
    as "the creature with a by-name row no longer counts as punching, the other still does"
  assert class_punching_with_no_spawn(before) == 2
    as "the class lines count both creatures before"
  assert class_punching_with_no_spawn(after) == 1
    as "and the one that holds a row leaves them"
  assert list.contains(before, by_name_support.line(creatures: 0, spawns: 0))
    as "before, no creature holds a by-name row"
  assert list.contains(after, by_name_support.line(creatures: 1, spawns: 0))
    as "after, one creature holds a by-name row, counted apart with its spawns"
  assert list.contains(
    after,
    "attack guess, "
      <> creature_attack_guess.describe_reason(
      reason: creature_attack_guess.HasRow,
    )
      <> ", with no stored spawn: "
      <> creature_attack_guess.counts(creatures: 1, spawns: 0),
  )
    as "and it is on the line of the creatures that hold a row of their own, which the by-name line splits, not on a punch line"
  let guessed = fn(lines: List(String)) {
    list.filter(lines, string.starts_with(_, "attack guess, guessed"))
  }
  assert guessed(before) == guessed(after)
    as "the creature that is guessed keeps its guess line whatever the others hold"
  assert list.contains(
    guessed(after),
    "attack guess, guessed from the held weapon (a marked guess): "
      <> creature_attack_guess.counts(creatures: 1, spawns: 0),
  )
    as "and its weapon line counts it"
}

pub fn the_gaps_text_says_a_page_by_name_whose_pages_disagree_or_list_no_auto_attack_leaves_the_creature_punching_or_guessed_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("gaps")
  let text =
    creature_attack_guess.gaps()
    |> list.map(fn(entry) { entry.area <> " " <> entry.missing })
    |> string.join(" ")
    |> string.lowercase
  list.each(
    [
      "retail_page_by_name",
      "retail page by name",
      "every page of the name lists the same spells",
      "pages of the name list different spells",
      "pages of the name list no auto attack",
      "no page holds the name",
      "the client gives the creature no name",
      "keeps its guess or the punch",
    ],
    fn(part) {
      assert string.contains(text, part)
        as { "the gap names the by-name rule's '" <> part <> "'" }
    },
  )
}

pub fn the_coverage_line_counts_creatures_with_ui_flags_0x4000_armed_to_fight_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  // Creature2.uiFlags bit 0x4000: the client refuses a player's target at the unit
  // (`SetPlayerTarget`, 0x14055b0e0). Three creatures get it: 73464 (an ordinary enemy, with an
  // attack row of its own and two NonPlayer spawns), 28256 (named by QuestObjective 14676, one
  // Turret spawn) and 11061 (a quest giver, one spawn of unit type 10, which fights no one).
  // Each is the most arming case of its kind, so the line counts 0 armed only while the rule
  // `combatant.fights` takes the bit before every other input.
  use tables <- fixture_tables.changes(edits: [
    #("Creature2", 73_464, [#("uiFlags", Integer(0x4000))]),
    #("Creature2", 28_256, [#("uiFlags", Integer(0x4000))]),
    #("Creature2", 11_061, [#("uiFlags", Integer(0x4000))]),
  ])
  let flagged =
    list.count(creature2.all(tables), fn(row) {
      int.bitwise_and(row.ui_flags, 0x4000) != 0
    })
  let spawn_of = fn(number, creature_id, entity_type) {
    spawn.Row(..spawn_support.beast_row(number:), creature_id:, entity_type:)
  }
  let line =
    creature_attack_guess.untargetable_ui_report(
      tables:,
      kills: set.from_list([14_676]),
      has_attack_row: fn(creature_id) {
        creature_id == 73_464 || creature_id == 11_061
      },
      rows: [
        spawn_of(1, 73_464, 0),
        spawn_of(2, 73_464, 0),
        spawn_of(3, 28_256, 13),
        spawn_of(4, 11_061, 10),
      ],
    )
  assert string.contains(line, "combatant.fights") as "the line names the rule"
  assert string.contains(line, "uiFlags has bit 0x4000")
    as "and the client's bit"
  assert string.contains(
    line,
    "armed to fight: 0 of " <> int.to_string(flagged) <> " Creature2 rows",
  )
    as {
      "no flagged row is armed, of " <> int.to_string(flagged) <> ": " <> line
    }
  assert string.contains(
    line,
    "(3 with world spawns, 2 of those with a fighter spawn)",
  )
    as {
      "the spawns are counted by creature, and a fighter spawn is unit type 0 or 13: "
      <> line
    }
}
