//// Prerequisite types 86 and 87, the movement state flags word of the check's first unit
//// (`genesis_prime/shared/quest/prerequisite`). Expected values come from these places.
//// - The client's evaluator `0x1404a2100`, cases 86 and 87 (`Prerequisite.prerequisiteTypeId.86`
////   and `.87`): the first unit's word 0x1070 is tested for one bit, 0x40 for type 86 (error text
////   158172, "Jump requirement not met") and 0x2 for type 87 (text 158173, "Moving requirement
////   not met"). Comparison 1 passes when the bit is set, 2 when it is not set, any other fails;
////   the objectId and the value are not read, and a check with no first unit fails.
//// - `unit.state_flags.jump`, `.move` and `.source`: bit 0x40 is the jump flag of the player's own
////   unit, bit 0x2 is a move asked (not the actual speed), and the player's word comes from the
////   kind 24 entries of its 0x637 alone. A creature holds bit 0x40 only if the server sends it,
////   and the server sends it for no creature; another player's word is whatever the server
////   relays, which the caster does not hold.
//// - A subject that holds no word is `NotRead`, which is a guess of the server's: the client
////   fails on a missing unit by reading null, and the server has no such case in the rows it
////   plans.

import genesis_prime/shared/quest/prerequisite.{
  type Subject, Fails, NonPlayer, NotRead, OtherPlayer, Passes, Subject,
}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import shared/quest/prerequisite_support as support
import support/player_state_support
import tools/coverage/gaps
import tools/owned_test
import unit/cast/cast_support
import unitest

/// A subject that holds this movement state flags word and nothing else.
fn holding(word word: Option(Int)) -> Subject {
  Subject(..support.holding(held: [], second_unit: None), state_flags: word)
}

/// The verdict of a condition of this type, comparison, objectId and value on a unit holding
/// this word.
fn verdict(
  type_id type_id: Int,
  comparison comparison: Int,
  object_id object_id: Int,
  value value: Int,
  word word: Int,
) -> prerequisite.Verdict {
  support.verdict(
    condition: #(type_id, comparison, object_id, value),
    subject: holding(word: Some(word)),
  )
}

/// What comparison 1 and 2 and the others give, as the client's case does: 1 passes a set bit,
/// 2 a clear one, and any other comparison fails.
fn by_comparison(set set: Bool) -> List(#(Int, prerequisite.Verdict)) {
  [
    #(0, Fails),
    #(1, case set {
      True -> Passes
      False -> Fails
    }),
    #(2, case set {
      True -> Fails
      False -> Passes
    }),
    #(3, Fails),
    #(7, Fails),
  ]
}

pub fn jump_flag_set_passes_comparison_1_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([0x40, 0x42, 0x840, 0x3ffff], fn(word) {
    assert verdict(type_id: 86, comparison: 1, object_id: 0, value: 0, word:)
      == Passes
      as "comparison 1 passes a word with bit 0x40 set"
    assert verdict(type_id: 86, comparison: 2, object_id: 0, value: 0, word:)
      == Fails
      as "comparison 2 fails it"
  })
}

pub fn jump_flag_clear_passes_comparison_2_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([0, 0x2, 0x100, 0x800, 0x3ffbf], fn(word) {
    assert verdict(type_id: 86, comparison: 2, object_id: 0, value: 0, word:)
      == Passes
      as "comparison 2 passes a word with bit 0x40 clear"
    assert verdict(type_id: 86, comparison: 1, object_id: 0, value: 0, word:)
      == Fails
      as "comparison 1 fails it"
  })
}

pub fn jump_flag_other_comparison_fails_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([#(0x40, True), #(0, False)], fn(case_) {
    let #(word, set) = case_
    list.each(by_comparison(set:), fn(expected) {
      let #(comparison, want) = expected
      assert verdict(type_id: 86, comparison:, object_id: 0, value: 0, word:)
        == want
        as "1 passes a set flag, 2 a clear one, and every other comparison fails (0x1404a2100 case 86)"
    })
  })
}

pub fn jump_flag_ignores_object_and_value_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([#(0x40, True), #(0, False)], fn(case_) {
    let #(word, set) = case_
    list.each([#(0, 0), #(5, 0), #(0, 6), #(12_345, 0x40), #(1, 1)], fn(pair) {
      list.each(by_comparison(set:), fn(expected) {
        let #(comparison, want) = expected
        assert verdict(
            type_id: 86,
            comparison:,
            object_id: pair.0,
            value: pair.1,
            word:,
          )
          == want
          as "the objectId and the value change nothing"
      })
    })
  })
}

pub fn jump_flag_with_no_unit_fails_test() -> Nil {
  use <- owned_test.run(5000)
  // The client fails a check with no first unit; the server holds no such case, so a subject
  // that holds no word is not read, whatever the comparison, and a gate on it does not pass.
  list.each([86, 87], fn(type_id) {
    list.each([0, 1, 2, 3], fn(comparison) {
      assert support.verdict(
          condition: #(type_id, comparison, 0, 0),
          subject: holding(word: None),
        )
        == NotRead(prerequisite_type: type_id)
        as "a unit whose word the server does not hold leaves the condition unread"
    })
  })
  let gate = support.single(id: 1, condition: #(86, 2, 0, 0))
  assert prerequisite.check(prerequisite: gate, subject: holding(word: None))
    != Passes
    as "an unread gate does not pass"
  assert prerequisite.check(prerequisite: gate, subject: holding(word: Some(0)))
    == Passes
    as "a unit whose word is 0 is read: the same gate passes it"
}

pub fn jump_flag_reads_only_bit_0x40_test() -> Nil {
  use <- owned_test.run(5000)
  // Every one of the 18 bits a state flags word holds (movement_command.kind_24) but 0x40
  // leaves the jump flag clear, and 0x40 alone sets it.
  let every_other_bit =
    int.range(from: 0, to: 18, with: [], run: fn(masks, bit) {
      [int.bitwise_shift_left(1, bit), ..masks]
    })
    |> list.filter(fn(mask) { mask != 0x40 })
  list.each(every_other_bit, fn(word) {
    assert verdict(type_id: 86, comparison: 1, object_id: 0, value: 0, word:)
      == Fails
      as "a word without bit 0x40 is not a jump"
  })
  assert verdict(type_id: 86, comparison: 1, object_id: 0, value: 0, word: 0x40)
    == Passes
    as "bit 0x40 alone is a jump"
}

pub fn moving_flag_decides_on_bit_2_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([#(0x2, True), #(0x42, True), #(0x3ffff, True)], fn(case_) {
    let #(word, _) = case_
    list.each(by_comparison(set: True), fn(expected) {
      let #(comparison, want) = expected
      assert verdict(type_id: 87, comparison:, object_id: 0, value: 0, word:)
        == want
        as "a word with bit 2 set: 1 passes, 2 fails, any other fails (0x1404a2100 case 87)"
    })
  })
  list.each([0, 0x1, 0x40, 0x100, 0x800, 0x3fffd], fn(word) {
    list.each(by_comparison(set: False), fn(expected) {
      let #(comparison, want) = expected
      assert verdict(type_id: 87, comparison:, object_id: 0, value: 0, word:)
        == want
        as "a word with bit 2 clear: 2 passes, 1 fails, any other fails"
    })
  })
}

pub fn moving_flag_ignores_object_and_value_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([#(0x2, True), #(0x40, False)], fn(case_) {
    let #(word, set) = case_
    list.each([#(0, 0), #(9, 0), #(0, 2), #(777, 0x40)], fn(pair) {
      list.each(by_comparison(set:), fn(expected) {
        let #(comparison, want) = expected
        assert verdict(
            type_id: 87,
            comparison:,
            object_id: pair.0,
            value: pair.1,
            word:,
          )
          == want
          as "the objectId and the value change nothing"
      })
    })
  })
}

pub fn a_creature_never_holds_the_jump_bit_test() -> Nil {
  use <- owned_test.run(5000)
  // A guess, marked in the prerequisite's gaps: the server sends no creature the jump flag, so
  // the word a creature's unit holds has bit 0x40 clear. Whether it holds bit 0x2 is not
  // known (a creature's moves are relayed in a kind 26 that the unit's word does not hold),
  // so type 87 is not read for a creature.
  let creature_check = fn(subject: Subject) {
    #(
      support.verdict(condition: #(86, 1, 0, 0), subject:),
      support.verdict(condition: #(86, 2, 0, 0), subject:),
      support.verdict(condition: #(87, 1, 0, 0), subject:),
      support.verdict(condition: #(87, 2, 0, 0), subject:),
    )
  }
  let expected = #(
    Fails,
    Passes,
    NotRead(prerequisite_type: 87),
    NotRead(prerequisite_type: 87),
  )
  assert creature_check(
      prerequisite.of_creature(facts: support.creature_facts()),
    )
    == expected
    as "a creature checking its own gate holds no jump flag"
  let caster = cast_support.caster()
  let struck =
    cast_tick.struck_subject(
      cast: cast_state.new(),
      caster:,
      primary_target: 20,
      poses: dict.new(),
      indexes: dict.new(),
      units: dict.from_list([#(20, NonPlayer(creature2_id: 73_464))]),
    )
  assert creature_check(struck) == expected
    as "a creature the caster checks for holds none either"
}

pub fn a_struck_other_player_is_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  // A guess, stated in the prerequisite's gaps: another player's word is whatever the server
  // relays for it, which the caster's picture does not keep.
  let caster =
    cast_state.Caster(
      ..cast_support.caster(),
      other_players: dict.from_list([
        #(9, player_state_support.a_player()),
      ]),
    )
  let struck =
    cast_tick.struck_subject(
      cast: cast_state.new(),
      caster:,
      primary_target: 9,
      poses: dict.new(),
      indexes: dict.new(),
      units: dict.from_list([#(9, OtherPlayer)]),
    )
  assert struck.state_flags == None
    as "a struck player holds no word in the caster's picture"
  let creature =
    cast_tick.struck_subject(
      cast: cast_state.new(),
      caster:,
      primary_target: 9,
      poses: dict.new(),
      indexes: dict.new(),
      units: dict.from_list([#(9, NonPlayer(creature2_id: 73_464))]),
    )
  assert creature.state_flags == Some(0)
    as "a struck creature holds a word, so only another player's is left unread"
  list.each([86, 87], fn(type_id) {
    list.each([1, 2], fn(comparison) {
      assert support.verdict(
          condition: #(type_id, comparison, 0, 0),
          subject: struck,
        )
        == NotRead(prerequisite_type: type_id)
        as "a gate on another player's word is not read"
    })
  })
}

pub fn a_gate_with_jump_and_another_read_type_decides_by_both_test() -> Nil {
  use <- owned_test.run(5000)
  // One row of two conditions under AND: the unit is in combat (type 28, comparison 1) and not
  // jumping (type 86, comparison 2).
  let gate =
    support.loaded(id: 1, rows: [
      support.row(id: 1, flags: 0, conditions: [#(28, 1, 0, 0), #(86, 2, 0, 0)]),
    ])
  let subject = fn(in_combat, word) {
    Subject(..holding(word: Some(word)), in_combat:)
  }
  assert prerequisite.check(prerequisite: gate, subject: subject(True, 0))
    == Passes
    as "in combat and not jumping passes"
  assert prerequisite.check(prerequisite: gate, subject: subject(True, 0x40))
    == Fails
    as "in combat and jumping fails on the jump condition"
  assert prerequisite.check(prerequisite: gate, subject: subject(False, 0))
    == Fails
    as "out of combat and not jumping fails on the combat condition"
  assert prerequisite.check(
      prerequisite: gate,
      subject: Subject(..holding(word: None), in_combat: True),
    )
    == NotRead(prerequisite_type: 86)
    as "a unit with no word leaves the jump condition unread"
}

pub fn the_coverage_gaps_name_the_flags_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("gaps")
  // The three limits the checks of types 86 and 87 keep, each one entry of the prerequisite's
  // gaps (the registry the coverage measure prints): what the server holds of a creature, of
  // another player, and on a join from inside the world.
  let limits = [
    #(
      ["movement flags of a creature", "types 86 and 87", "not read"],
      "a creature holds no jump flag and no moving flag",
    ),
    #(
      ["movement flags of another player", "types 86 and 87", "not read"],
      "a struck or pressed player other than the caster has no word",
    ),
    #(
      ["state flags word", "moving bit", "join"],
      "a join from inside the world carries the moving bit alone",
    ),
  ]
  list.each(limits, fn(limit) {
    let matching =
      list.filter(prerequisite.gaps(), fn(entry) {
        list.all(limit.0, string.contains(entry.missing, _))
      })
    assert list.length(matching) == 1 as limit.1
    let assert [entry] = matching
    assert entry.area == "Prerequisites" as limit.1
    assert list.contains(gaps.registry(), entry)
      as { limit.1 <> ": the registry prints it" }
    let text = string.lowercase(entry.missing)
    assert !list.any(
      ["no longer", "used to", "so far", "issue", "#"],
      string.contains(text, _),
    )
      as { limit.1 <> ": the sentence names no history and no issue" }
    let words =
      string.split(
        string.replace(
          string.replace(string.replace(text, ",", " "), ".", " "),
          ":",
          " ",
        ),
        " ",
      )
    assert !list.any(["now", "yet", "still"], list.contains(words, _))
      as { limit.1 <> ": the sentence says what is missing, not when" }
  })
}
