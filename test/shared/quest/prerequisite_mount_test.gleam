//// Prerequisite types 194 and 195 (`genesis_prime/shared/quest/prerequisite`): whether a ground
//// mount (194) or a hoverboard (195) may be used where the player stands, by the WorldZone
//// flags of its zone chain. Expected values come from these places:
//// - `Prerequisite.prerequisiteTypeId.194` and `.195`, `0x14049ced0` (both slots give the
////   same function): for the player, mounting is refused when the zone it stands in, or any
////   zone above it, has WorldZone flag 0x10; comparison 1 passes when allowed, comparison 2
////   when refused, any other comparison fails; the objectId and the value are not read. For a
////   first unit that is not the player, comparison 1 fails and comparison 2 passes.
//// - The WorldZone rows (`gleam run -m tools/table_rows -- WorldZone 271 1220 1271 12 263`):
////   271 (parent 0) and 1220 (parent 0) hold flags 210, which includes 0x10; 1271 (parent
////   1220) holds flags 0; 12 (parent 0) holds flags 0; 263 (parent 262, which holds 0 and sits
////   under 1240) holds flags 256, which is 0x100 alone.
//// - The server holds no scene state, so it reads the client's scene state as not set (a marked
////   guess), and flag 0x100 then changes nothing: only flag 0x10 refuses.

import genesis_prime/shared/quest/prerequisite.{Fails, NotRead, Passes}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support
import tools/owned_test

/// The player of a subject that stands in these zones, whose WorldZone rows hold these
/// flags, and whose first unit is `unit`.
fn standing(
  zones zones: List(Int),
  flags flags: List(Int),
  unit unit: prerequisite.FirstUnit,
) -> prerequisite.Subject {
  prerequisite.Subject(
    ..prerequisite_support.holding(held: [], second_unit: None),
    player: Some(
      prerequisite.Player(
        ..prerequisite_support.player(),
        zones:,
        zone_flags: flags,
      ),
    ),
    first_unit: unit,
  )
}

fn mount_verdict(
  type_id type_id: Int,
  comparison comparison: Int,
  subject subject: prerequisite.Subject,
) -> prerequisite.Verdict {
  prerequisite_support.verdict(
    condition: #(type_id, comparison, 0, 0),
    subject:,
  )
}

pub fn mount_gate_comparison_1_fails_in_zone_with_flag_0x10_test() -> Nil {
  use <- owned_test.run(5000)
  // Zone 271 holds flags 210 (0x10 among them), on its own and as the top of a chain.
  list.each([[271], [271, 1220]], fn(zones) {
    list.each([194, 195], fn(type_id) {
      let subject =
        standing(
          zones:,
          flags: list.map(zones, fn(_) { 210 }),
          unit: prerequisite.TheChecker,
        )
      assert mount_verdict(type_id:, comparison: 1, subject:) == Fails
        as {
          "type "
          <> int.to_string(type_id)
          <> " comparison 1 wants mounting allowed, and a zone with flag 0x10 refuses it"
        }
      assert mount_verdict(type_id:, comparison: 2, subject:) == Passes
        as {
          "type "
          <> int.to_string(type_id)
          <> " comparison 2 wants mounting refused, and it is"
        }
    })
  })
}

pub fn mount_gate_comparison_1_passes_without_flag_0x10_test() -> Nil {
  use <- owned_test.run(5000)
  // Zone 12 holds flags 0; 0x20 and 0x40 are other flags of the table (flags 210 is 0x10 +
  // 0x02 + 0x40 + 0x80).
  list.each([[0], [0x20], [0x40, 0x8], [0xEF]], fn(flags) {
    list.each([194, 195], fn(type_id) {
      let subject =
        standing(
          zones: list.map(flags, fn(_) { 12 }),
          flags:,
          unit: prerequisite.TheChecker,
        )
      assert mount_verdict(type_id:, comparison: 1, subject:) == Passes
        as {
          "type "
          <> int.to_string(type_id)
          <> " comparison 1 passes where no zone of the chain holds flag 0x10"
        }
      assert mount_verdict(type_id:, comparison: 2, subject:) == Fails
        as {
          "type "
          <> int.to_string(type_id)
          <> " comparison 2 wants mounting refused, and it is not"
        }
    })
  })
}

pub fn mount_gate_other_comparison_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let allowed = standing(zones: [12], flags: [0], unit: prerequisite.TheChecker)
  let refused =
    standing(zones: [271], flags: [210], unit: prerequisite.TheChecker)
  list.each([0, 3, 4, 5, 6, 7], fn(comparison) {
    list.each([194, 195], fn(type_id) {
      list.each([allowed, refused], fn(subject) {
        assert mount_verdict(type_id:, comparison:, subject:) == Fails
          as {
            "type "
            <> int.to_string(type_id)
            <> " comparison "
            <> int.to_string(comparison)
            <> " is neither 1 nor 2: the slot returns 0 whatever the zone"
          }
      })
    })
  })
}

pub fn mount_gate_refused_when_only_parent_zone_has_flag_0x10_test() -> Nil {
  use <- owned_test.run(5000)
  // Zone 1271 holds flags 0 and its parent 1220 holds 210: the client walks the parents, so
  // the player in 1271 is refused. The flag may sit at any step of the chain.
  list.each(
    [
      #([1271, 1220], [0, 210]),
      #([1, 2, 3], [0, 0x10, 0]),
      #([1, 2, 3], [0, 0, 0x10]),
    ],
    fn(chain) {
      let #(zones, flags) = chain
      let subject = standing(zones:, flags:, unit: prerequisite.TheChecker)
      list.each([194, 195], fn(type_id) {
        assert mount_verdict(type_id:, comparison: 1, subject:) == Fails
          as {
            "type "
            <> int.to_string(type_id)
            <> ": a flag on a parent zone refuses a player whose own zone holds none"
          }
        assert mount_verdict(type_id:, comparison: 2, subject:) == Passes
          as "and the refusal is what comparison 2 asks for"
      })
    },
  )
}

pub fn mount_gate_zone_with_flag_0x100_only_is_allowed_test() -> Nil {
  use <- owned_test.run(5000)
  // Zone 263 holds flags 256, which is 0x100 alone, under 262 and 1240 with flags 0. The
  // client refuses a mount under a set scene state unless a zone holds 0x100; the server holds
  // no scene state and reads it as not set (a marked guess), so 0x100 changes nothing.
  let alone =
    standing(
      zones: [263, 262, 1240],
      flags: [256, 0, 0],
      unit: prerequisite.TheChecker,
    )
  let with_0x10 =
    standing(
      zones: [263, 262, 1240],
      flags: [0x110, 0, 0],
      unit: prerequisite.TheChecker,
    )
  list.each([194, 195], fn(type_id) {
    assert mount_verdict(type_id:, comparison: 1, subject: alone) == Passes
      as "flag 0x100 without flag 0x10 allows the mount"
    assert mount_verdict(type_id:, comparison: 2, subject: alone) == Fails
      as "and comparison 2 fails there"
    assert mount_verdict(type_id:, comparison: 1, subject: with_0x10) == Fails
      as "flag 0x10 refuses whether or not the zone also holds flag 0x100"
  })
}

pub fn mount_gate_other_unit_comparison_1_fails_2_passes_test() -> Nil {
  use <- owned_test.run(5000)
  // Another player and a creature (the Creature2 row 73464): the client's function requires
  // the first unit to be the player; for any other unit comparison 1 fails and comparison 2
  // passes, in a zone that refuses a mount and in one that allows it, and with no player held.
  let others = [
    prerequisite.OtherPlayer,
    prerequisite.NonPlayer(creature2_id: 73_464),
  ]
  list.each(others, fn(unit) {
    list.each([194, 195], fn(type_id) {
      let subjects = [
        standing(zones: [271], flags: [210], unit:),
        standing(zones: [12], flags: [0], unit:),
        prerequisite.Subject(
          ..prerequisite_support.holding(held: [], second_unit: None),
          first_unit: unit,
        ),
      ]
      list.each(subjects, fn(subject) {
        assert mount_verdict(type_id:, comparison: 1, subject:) == Fails
          as {
            "type "
            <> int.to_string(type_id)
            <> " comparison 1 on a unit that is not the player fails"
          }
        assert mount_verdict(type_id:, comparison: 2, subject:) == Passes
          as {
            "type "
            <> int.to_string(type_id)
            <> " comparison 2 on a unit that is not the player passes"
          }
        assert mount_verdict(type_id:, comparison: 3, subject:) == Fails
          as "any other comparison fails"
      })
    })
  })
}

pub fn mount_gate_without_player_or_unit_is_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  // A first unit the check cannot name, and the checker with no player held, give no verdict.
  let bare = prerequisite_support.holding(held: [], second_unit: None)
  assert bare.player == None as "the plain subject holds no player"
  assert bare.first_unit == prerequisite.TheChecker
    as "the plain subject's first unit is the checker"
  // With the player held and the checker as the first unit, the same condition is decided.
  list.each([194, 195], fn(type_id) {
    let held = standing(zones: [12], flags: [0], unit: prerequisite.TheChecker)
    assert mount_verdict(type_id:, comparison: 1, subject: held)
      != NotRead(type_id)
      as "the checker with its player is decided, not not read"
  })
  let subjects = [
    #("the checker with no player", bare),
    #(
      "an unknown unit with a player",
      standing(zones: [12], flags: [0], unit: prerequisite.UnknownUnit),
    ),
    #(
      "an unknown unit with no player",
      prerequisite.Subject(..bare, first_unit: prerequisite.UnknownUnit),
    ),
  ]
  list.each(subjects, fn(named) {
    let #(name, subject) = named
    list.each([1, 2], fn(comparison) {
      assert mount_verdict(type_id: 194, comparison:, subject:) == NotRead(194)
        as { "type 194 on " <> name <> " is not read" }
      assert mount_verdict(type_id: 195, comparison:, subject:) == NotRead(195)
        as { "type 195 on " <> name <> " is not read, and names its own type" }
    })
  })
}

pub fn hoverboard_gate_195_decides_as_194_test() -> Nil {
  use <- owned_test.run(5000)
  // The client's slots 0xf8 and 0x100 are one function: for every zone chain, unit and
  // comparison the two types decide alike.
  let units = [
    prerequisite.TheChecker,
    prerequisite.OtherPlayer,
    prerequisite.NonPlayer(creature2_id: 73_464),
  ]
  let chains = [
    #([12], [0]),
    #([271], [210]),
    #([1271, 1220], [0, 210]),
    #([263, 262, 1240], [256, 0, 0]),
    #([], []),
  ]
  list.each(units, fn(unit) {
    list.each(chains, fn(chain) {
      let subject = standing(zones: chain.0, flags: chain.1, unit:)
      list.each([0, 1, 2, 3, 6, 7], fn(comparison) {
        assert mount_verdict(type_id: 195, comparison:, subject:)
          == mount_verdict(type_id: 194, comparison:, subject:)
          as {
            "comparison "
            <> int.to_string(comparison)
            <> ": the hoverboard gate decides as the ground mount gate"
          }
      })
    })
  })
}

pub fn plane_and_mount_gates_read_neither_value_nor_object_id_test() -> Nil {
  use <- owned_test.run(5000)
  // Types 194 and 195 read neither the objectId nor the value; type 232 reads the value as the
  // mask to test and not the objectId.
  let refused =
    standing(zones: [271], flags: [210], unit: prerequisite.TheChecker)
  let allowed = standing(zones: [12], flags: [0], unit: prerequisite.TheChecker)
  list.each([194, 195], fn(type_id) {
    list.each(
      [#(refused, 2, Passes), #(allowed, 1, Passes), #(refused, 1, Fails)],
      fn(case_) {
        let #(subject, comparison, expected) = case_
        list.each([0, 1, 12, 343, 4_000_000], fn(object_id) {
          list.each([0, 4, 0x10, 77_357], fn(value) {
            assert prerequisite_support.verdict(
                condition: #(type_id, comparison, object_id, value),
                subject:,
              )
              == expected
              as {
                "type "
                <> int.to_string(type_id)
                <> " with objectId "
                <> int.to_string(object_id)
                <> " and value "
                <> int.to_string(value)
                <> " decides as with 0 and 0"
              }
          })
        })
      },
    )
  })
  let in_plane_1 =
    prerequisite.Subject(
      ..prerequisite_support.holding(held: [], second_unit: None),
      player: Some(
        prerequisite.Player(..prerequisite_support.player(), planes: 1),
      ),
    )
  list.each([0, 1, 12, 343, 4_000_000], fn(object_id) {
    assert prerequisite_support.verdict(
        condition: #(232, 2, object_id, 4),
        subject: in_plane_1,
      )
      == Passes
      as "type 232 does not read the objectId: the mask 1 shares no bit with 4"
    assert prerequisite_support.verdict(
        condition: #(232, 1, object_id, 1),
        subject: in_plane_1,
      )
      == Passes
      as "and the same for comparison 1 and the shared bit 1"
  })
}
