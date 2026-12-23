//// What the plan makes of one PrerequisiteType a gate holds
//// (`prerequisite.prerequisite_type_reading`, `genesis_prime/shared/column_reading`).
//// Expected values come from these places:
//// - The fact file's type records (`Prerequisite.prerequisiteTypeId.N`): a type the server has
////   not decoded and whose record is graded guess or fairly sure is that record's open
////   question; a record graded sure leaves nothing open.
//// - The client's check (`0x1404a2100`): a type it has a case for and the server decodes
////   reads; a number it has no case for (0, 17 and 296) fails and no record explains it.
//// No client files are read.

import genesis_prime/shared/column_reading.{Open, Reads, Unexplained}
import genesis_prime/shared/quest/prerequisite
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/string
import shared/quest/prerequisite_support
import support/fact_file
import tools/coverage/fact_record
import tools/coverage_support
import tools/owned_test

/// The key of a type's record.
fn key_of(type_id type_id: Int) -> String {
  "Prerequisite.prerequisiteTypeId." <> int.to_string(type_id)
}

pub fn an_undecoded_type_with_a_record_reads_as_its_open_question_test() -> Nil {
  use <- owned_test.run(5000)
  // 95 is fairly sure, 149 a guess.
  [95, 149]
  |> list.each(fn(type_id) {
    let label = "prerequisite type " <> int.to_string(type_id)
    assert !prerequisite.is_read(type_id:)
      as { label <> " is undecoded, so a gate on it is refused" }
    let assert Open(question:) =
      prerequisite.prerequisite_type_reading(prerequisite_type: type_id)
      as { label <> " reads as the open question of its record" }
    assert question.fact == key_of(type_id:)
      as { label <> ": the question is in the type's own record" }
    coverage_support.assert_question_recorded(question:, label:)
  })
}

pub fn a_decoded_type_reads_test() -> Nil {
  use <- owned_test.run(5000)
  // 1 the unit's level, 177 its level without the override (`0x1404a2100` case 0xb1), 15 and 59 and 129 the casts held on a unit, 179 the unit's difficulty,
  // 19 the tier the player holds in a tradeskill (`0x14049f0f0`), 44 the first unit's
  // membership in a TargetGroup (`0x14049ee40`).
  // 56 and 77 the crowd-control states the unit holds (`0x1404a2100` cases 56 and 77),
  // 102 the effects listed on the unit (`0x1404a2100` case 102, `0x1404a4fe0`),
  // 27, 30, 76, 142, 167, 193 and 203 the stub slot `0x140001ba0` that fails, 295 a constant answer,
  // 16 the first unit's distance to a WorldLocation2 row (`0x14049e490`),
  // 117 whether a public event is active (`0x1404a0540`), none ever is,
  // 123 how many of a public event objective are counted (`0x1404a09d0`), 0 for every objective,
  // 194 and 195 whether a mount may be called where the player stands (`0x14049ced0`),
  // 231 whether an AMP is in the player's unlocked list (`0x14049d7b0`), none ever is,
  // 232 whether the player's planes share a bit with the value (`0x14049e610`).
  [
    1,
    12,
    15,
    16,
    19,
    27,
    30,
    44,
    56,
    59,
    76,
    77,
    102,
    117,
    123,
    129,
    142,
    167,
    177,
    179,
    193,
    194,
    195,
    203,
    231,
    232,
    290,
    295,
  ]
  |> list.each(fn(type_id) {
    let label = "prerequisite type " <> int.to_string(type_id)
    assert prerequisite.is_read(type_id:)
      as { label <> " is decoded by the server" }
    assert prerequisite.prerequisite_type_reading(prerequisite_type: type_id)
      == Reads
      as { label <> " is decoded" }
  })
}

pub fn death_state_is_an_own_state_reading_test() -> Nil {
  use <- owned_test.run(5000)
  // Type 12 reads a flag of the unit itself (`0x14049c800`: its words 0x250 and 0x254 and its
  // unit type), so a gate on it is held by a creature and by the caster's picture of a player or
  // a creature, and the record leaves no question open for it.
  assert prerequisite.is_read(type_id: 12) as "the server decodes type 12"
  assert prerequisite.prerequisite_type_reading(prerequisite_type: 12) == Reads
    as "type 12 is decoded, so its reading is not an open question"
  let gate = prerequisite_support.single(id: 1, condition: #(12, 1, 0, 0))
  assert prerequisite.unread_on_a_struck_unit(prerequisite: gate) == []
    as "a gate of type 12 reads a flag the caster's picture of a player or a creature holds, so nothing of it is left unread"
  assert prerequisite.unread_on_a_player(prerequisite: gate) == []
    as "a gate of type 12 is read for a player the caster heals"
  assert prerequisite.checked_by_creature(prerequisite: gate)
    as "a creature checks a gate of type 12 from its own state"
}

pub fn cc_state_is_a_unit_state_reading_test() -> Nil {
  use <- owned_test.run(5000)
  // Types 56 and 77 read the unit's own 28-entry crowd-control table (`0x1404a2100` cases 56
  // and 77, `0x14045d440.count`), so a gate on one is held by a creature and by the caster's
  // picture of a player or a creature, and the record leaves no question open for it.
  list.each([56, 77], fn(type_id) {
    let label = "prerequisite type " <> int.to_string(type_id)
    assert prerequisite.is_read(type_id:)
      as { label <> " is decoded by the server" }
    assert prerequisite.prerequisite_type_reading(prerequisite_type: type_id)
      == Reads
      as { label <> " is decoded, so its reading is not an open question" }
    let gate =
      prerequisite_support.single(id: 1, condition: #(type_id, 1, 0, 0))
    assert prerequisite.unread_on_a_struck_unit(prerequisite: gate) == []
      as {
        label
        <> ": the caster's picture of a player or a creature holds its states, so nothing of it is left unread"
      }
    assert prerequisite.unread_on_a_player(prerequisite: gate) == []
      as { label <> ": it is read for a player the caster heals" }
    assert prerequisite.checked_by_creature(prerequisite: gate)
      as { label <> ": a creature checks a gate of it from its own state" }
  })
}

pub fn prerequisite_86_and_87_are_read_test() -> Nil {
  use <- owned_test.run(5000)
  // Types 86 and 87 read bits 0x40 and 0x2 of the first unit's word 0x1070 (`0x1404a2100` cases
  // 86 and 87), which a creature holds itself, the caster holds for its own unit and the
  // caster's picture of another unit holds none of: the check is `NotRead` there, and the plan
  // reads the type.
  list.each([86, 87], fn(type_id) {
    let label = "prerequisite type " <> int.to_string(type_id)
    assert prerequisite.is_read(type_id:)
      as { label <> " is decoded by the server" }
    assert prerequisite.prerequisite_type_reading(prerequisite_type: type_id)
      == Reads
      as { label <> " is decoded, so its reading is not an open question" }
    let gate =
      prerequisite_support.single(id: 1, condition: #(type_id, 1, 0, 0))
    assert prerequisite.unread_on_a_struck_unit(prerequisite: gate) == []
      as {
        label
        <> ": a struck unit is checked, so nothing of it is left unread by the plan"
      }
    assert prerequisite.unread_on_a_player(prerequisite: gate) == []
      as { label <> ": it is read for a player the caster heals" }
    assert prerequisite.checked_by_creature(prerequisite: gate)
      as { label <> ": a creature checks a gate of it from its own word" }
  })
}

pub fn a_type_whose_check_is_read_in_full_has_a_sure_record_and_reads_test() -> Nil {
  use <- owned_test.run(5000)
  // 61 and 67: the client's read of the player's path mission count and path mission
  // completion (2026-12-05) settled each; the server holds none.
  // 103: the client's read of the caster of a spell effect held on a unit (2026-12-18).
  // Type 190, a PetFlair's unlock bits, is no longer here: it is read as none unlocked, since
  // the server stores no unlock of a pet flair.
  // 273: the client's count of one entitlement (2026-12-22); no gate reads it yet.
  // 289: bit 0 of the RealmDataCenter row's flags; 293: the account's held amount of one
  // account currency (the quest walker's reading of the quests' gates).
  [61, 67, 103, 273, 289, 293]
  |> list.each(fn(type_id) {
    let label = "prerequisite type " <> int.to_string(type_id)
    assert !prerequisite.is_read(type_id:)
      as { label <> " is undecoded, so a gate on it is refused" }
    assert fact_file.grade_of(record: key_of(type_id:))
      == Ok(Some(fact_record.Sure))
      as { label <> ": the client's check is read, so its record is sure" }
    assert prerequisite.prerequisite_type_reading(prerequisite_type: type_id)
      == Reads
      as { label <> ": a sure record leaves no question open" }
  })
}

pub fn a_type_no_record_names_is_unexplained_test() -> Nil {
  use <- owned_test.run(5000)
  // 0 is below the first type, 17 is one of the 24 types from 1 to 295 the client's check has
  // no case for, and 296 is above the highest (295).
  [0, 17, 296]
  |> list.each(fn(type_id) {
    let label = "number " <> int.to_string(type_id)
    assert !coverage_support.has_record(
      facts: fact_file.records(),
      key: key_of(type_id:),
    )
      as { label <> ": the fact file holds no record of it" }
    assert prerequisite.prerequisite_type_reading(prerequisite_type: type_id)
      == Unexplained
      as { label <> " is no type a record explains" }
  })
}

pub fn the_reading_of_every_type_the_fact_file_records_follows_its_grade_and_decoding_test() -> Nil {
  use <- owned_test.run(10_000)
  let records = fact_file.records()
  let types =
    dict.keys(records)
    |> list.filter_map(fn(key) {
      case string.split_once(key, "Prerequisite.prerequisiteTypeId.") {
        Ok(#("", rest)) -> int.parse(rest)
        _ -> Error(Nil)
      }
    })
  assert list.length(types) > 60
    as "the fact file holds a record for each prerequisite type read so far"
  list.each(types, fn(type_id) {
    let label = "prerequisite type " <> int.to_string(type_id)
    let reading =
      prerequisite.prerequisite_type_reading(prerequisite_type: type_id)
    let assert Ok(grade) = fact_file.grade_of(record: key_of(type_id:))
      as { label <> " has a record" }
    case prerequisite.is_read(type_id:), grade {
      True, _ -> {
        assert reading == Reads as { label <> " is decoded" }
      }
      False, Some(fact_record.Sure) -> {
        assert reading == Reads
          as { label <> ": a sure record leaves nothing open" }
      }
      False, _ -> {
        let assert Open(question:) = reading
          as { label <> " is undecoded with a gap, so it is an open question" }
        assert question.fact == key_of(type_id:)
          as { label <> ": the question is in the type's own record" }
        coverage_support.assert_question_recorded(question:, label:)
      }
    }
  })
}

pub fn every_type_the_classifier_asks_about_or_reads_without_decoding_has_its_record_test() -> Nil {
  use <- owned_test.run(10_000)
  // Walks the classifier's numbers, not the fact file's keys, so a deleted record fails here
  // and not only in the whole-table test over the refused spell rows. 300 is above the
  // client's highest type (295).
  int.range(from: 0, to: 301, with: Nil, run: fn(_, type_id) {
    let label = "prerequisite type " <> int.to_string(type_id)
    case prerequisite.prerequisite_type_reading(prerequisite_type: type_id) {
      Open(question:) ->
        coverage_support.assert_question_recorded(question:, label:)
      Reads ->
        case prerequisite.is_read(type_id:) {
          True -> Nil
          False -> {
            assert fact_file.grade_of(record: key_of(type_id:))
              == Ok(Some(fact_record.Sure))
              as {
                label
                <> ": the classifier reads it with no decoding, so its record is sure"
              }
            Nil
          }
        }
      Unexplained -> Nil
    }
  })
}

pub fn the_records_for_types_15_59_129_keep_their_gaps_and_stay_decoded_test() -> Nil {
  use <- owned_test.run(5000)
  // The creature now answers these three from its ledger, but the client's own check is
  // unchanged: 15 and 129 leave open when a target node leaves the unit's cast list, 59 is read
  // in full, and all three are decoded and read.
  [15, 59, 129]
  |> list.each(fn(type_id) {
    let label = "prerequisite type " <> int.to_string(type_id)
    assert prerequisite.is_read(type_id:) as { label <> " is decoded" }
    assert prerequisite.prerequisite_type_reading(prerequisite_type: type_id)
      == Reads
      as { label <> " reads" }
    let assert Ok(gap) = fact_file.gap_of(record: key_of(type_id:))
      as { label <> " has a record" }
    case type_id {
      59 -> {
        assert gap == option.None
          as "type 59 is read in full, so no gap is open"
        Nil
      }
      _ -> {
        let assert Some(question) = gap as { label <> " keeps its open gap" }
        assert string.contains(question, "0x15c8")
          as { label <> ": the gap is the unit's cast list" }
        Nil
      }
    }
  })
  // What the stored gap says holds only while the creature takes the three types from its
  // ledger: a gate of them alone is checked there.
  let gate = fn(condition) {
    prerequisite_support.loaded_with_arcs(
      id: 1,
      rows: [
        prerequisite_support.row(id: 1, flags: 0, conditions: [condition]),
      ],
      arcs: [prerequisite_support.behind_arc()],
    )
  }
  assert prerequisite.checked_by_creature(
    prerequisite: gate(#(15, 1, 0, 41_886)),
  )
    as "type 15 is answered from the ledger"
  assert prerequisite.checked_by_creature(
    prerequisite: gate(#(59, 5, 41_886, 2)),
  )
    as "type 59 is answered from the ledger"
  assert prerequisite.checked_by_creature(prerequisite: gate(#(129, 2, 313, 0)))
    as "type 129 is answered from the ledger"
  Nil
}
