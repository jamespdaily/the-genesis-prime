//// Prerequisite type 232 (`genesis_prime/shared/quest/prerequisite`): the plane mask the
//// player holds tested against the condition's value. Expected values come from these places:
//// - `Prerequisite.prerequisiteTypeId.232`, `0x14049e610`: `(game 0x6758 & value) != 0`;
////   comparison 1 passes when the mask shares a bit with the value, comparison 2 when it
////   shares none, any other comparison fails; the units and the objectId are not read.
//// - Row 29468 ('You cannot be in the Void.'): comparison 2, value 4, the shape of the Void
////   gate (`gleam run -m tools/table_rows -- Prerequisite 29468`); rows 34027 (comparison 1,
////   value 1) and 34083 (comparison 1, value 2) are the two other values.
//// - The server holds the player's mask in `Player.planes` and never changes it from 1
////   (the table test of the starting plane holds the guess and its source).

import genesis_prime/shared/quest/prerequisite.{Fails, NotRead, Passes}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support
import tools/owned_test

/// A subject that is the player, holding this plane mask.
fn in_planes(planes planes: Int) -> prerequisite.Subject {
  prerequisite.Subject(
    ..prerequisite_support.holding(held: [], second_unit: None),
    player: Some(prerequisite.Player(..prerequisite_support.player(), planes:)),
  )
}

fn verdict_in(
  planes planes: Int,
  comparison comparison: Int,
  value value: Int,
) -> prerequisite.Verdict {
  prerequisite_support.verdict(
    condition: #(232, comparison, 0, value),
    subject: in_planes(planes:),
  )
}

pub fn plane_gate_comparison_1_passes_on_shared_bit_test() -> Nil {
  use <- owned_test.run(5000)
  // Each case: the player's mask, the condition's value, and whether they share a bit.
  let cases = [
    #(1, 1, Passes),
    #(1, 3, Passes),
    #(5, 4, Passes),
    #(4, 4, Passes),
    #(1, 2, Fails),
    #(1, 4, Fails),
    #(3, 4, Fails),
    #(0, 7, Fails),
    #(7, 0, Fails),
  ]
  list.each(cases, fn(case_) {
    let #(planes, value, expected) = case_
    assert verdict_in(planes:, comparison: 1, value:) == expected
      as {
        "mask "
        <> int.to_string(planes)
        <> " and value "
        <> int.to_string(value)
        <> " under comparison 1: it passes exactly when a bit is shared"
      }
  })
}

pub fn plane_gate_comparison_2_passes_on_no_shared_bit_test() -> Nil {
  use <- owned_test.run(5000)
  // Row 29468 is comparison 2 on value 4: the Void gate passes outside the Void (mask bit 4).
  let cases = [
    #(1, 4, Passes),
    #(2, 4, Passes),
    #(3, 4, Passes),
    #(0, 4, Passes),
    #(4, 4, Fails),
    #(5, 4, Fails),
    #(7, 4, Fails),
    #(1, 1, Fails),
    #(2, 1, Passes),
  ]
  list.each(cases, fn(case_) {
    let #(planes, value, expected) = case_
    assert verdict_in(planes:, comparison: 2, value:) == expected
      as {
        "mask "
        <> int.to_string(planes)
        <> " and value "
        <> int.to_string(value)
        <> " under comparison 2: it passes exactly when no bit is shared"
      }
  })
}

pub fn plane_gate_other_comparison_fails_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([0, 3, 4, 5, 6, 7], fn(comparison) {
    list.each([0, 1, 4, 5], fn(planes) {
      assert verdict_in(planes:, comparison:, value: 4) == Fails
        as {
          "comparison "
          <> int.to_string(comparison)
          <> " is neither 1 nor 2: the slot returns 0 whatever the mask"
        }
    })
  })
}

pub fn plane_gate_without_player_is_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  // A subject that holds no player holds no plane mask: the check cannot tell.
  let bare = prerequisite_support.holding(held: [], second_unit: None)
  assert bare.player == None as "the plain subject holds no player"
  list.each([1, 2], fn(comparison) {
    assert prerequisite_support.verdict(
        condition: #(232, comparison, 0, 4),
        subject: bare,
      )
      == NotRead(232)
      as "a subject with no player gives not read, never a guess at the mask"
  })
  // Every builder that holds no player says so; every builder that holds one decides.
  list.each(prerequisite_support.every_builder(), fn(builder) {
    let #(name, subject) = builder
    let verdict =
      prerequisite_support.verdict(condition: #(232, 2, 0, 4), subject:)
    case subject.player {
      None -> {
        assert verdict == NotRead(232) as { name <> " holds no player" }
      }
      Some(_) -> {
        assert verdict != NotRead(232) as { name <> " holds a player" }
      }
    }
  })
}
