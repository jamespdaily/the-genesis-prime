//// The mount and hoverboard spells' CasterCast gates and the Void gate, pressed for a caster
//// standing in a zone and a plane (prerequisite types 194, 195 and 232). Expected values come
//// from these places:
//// - The client's rows: Spell4 2823 (ground mount) and 38544 (hoverboard) hold CasterCast
////   Prerequisite 16018 (type 129 not under cast 343, type 232 comparison 2 value 4, and a
////   type 11 condition on 35184: types 194 and 195 comparison 1, and 129 not under cast 12);
////   Spell4 38404 and 74999 hold CasterCast 38201 (type 11 conditions on 12939, 7050 and 29468,
////   which is type 232 comparison 2 value 4, 'You cannot be in the Void.'); Spell4 71061 holds
////   CasterCast 35363, whose nest reaches Prerequisite 35365, a type 226 condition
////   (`gleam run -m tools/table_rows -- Spell4 2823 38544 38404 74999 71061` and
////   `-- Prerequisite 16018 35184 38201 35363 35365`).
//// - The WorldZone rows 12 (flags 0) and 271 (flags 210, 0x10 among them), and 1271 (flags 0)
////   under 1220 (flags 210).
//// - `0x1403ace00`: a failed caster gate refuses the press with 151; a gate the server cannot
////   read is refused with 151 and one warning.
//// - The plane mask 1 is the plane every player holds (a marked guess, Spell4Effects 208264);
////   mask 4 is the Void (the row text of 29468).

import genesis_prime/data/message/cast_result
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/spell_plan
import genesis_prime/unit/cast/state as cast_state
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/string
import support/client_tables
import tools/owned_test
import unit/cast/cast_support as support
import unitest

/// The caster standing in these zones, whose rows hold these flags, in this plane.
fn in(
  zones zones: List(Int),
  flags flags: List(Int),
  planes planes: Int,
) -> cast_state.Caster {
  let caster = support.caster()
  cast_state.Caster(
    ..caster,
    player: prerequisite.Player(
      ..caster.player,
      zones:,
      zone_flags: flags,
      planes:,
    ),
  )
}

/// The press of the real spell's CasterCast, as the plan holds it, by this caster: its
/// refusals and the warnings the press writes.
fn pressed(
  spell4_id spell4_id: Int,
  caster caster: cast_state.Caster,
) -> #(List(Int), List(String)) {
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  let assert Ok(planned) =
    spell_plan.spell_alone(tables:, sources:, spell4_id:, chain: [])
    as { "Spell4 " <> int.to_string(spell4_id) <> " plans alone" }
  let #(_, effects) =
    support.press_by(
      plans: support.plans_with(spell: support.gated(
        caster_cast: planned.caster_cast,
        target_cast: None,
      )),
      state: cast_state.new(),
      caster:,
      bag: support.gated_bag_index,
      at: 1000,
    )
  #(
    support.refusal_results(effects:),
    list.filter_map(support.logs(effects:), fn(line) {
      case line.0 {
        LogWarning -> Ok(line.1)
        _ -> Error(Nil)
      }
    }),
  )
}

/// The caster gate's refusal: 151.
fn refused() -> List(Int) {
  [cast_result.to_value(cast_result.PrereqCasterCast)]
}

pub fn mount_spell_casts_where_chain_has_no_flag_0x10_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Spell4 2823 and 38544: in zone 12 (flags 0) and in zone 263 under 262 and 1240 (0x100 alone),
  // in plane 1, the press is accepted and writes no warning.
  list.each([2823, 38_544], fn(spell4_id) {
    list.each(
      [
        in(zones: [12], flags: [0], planes: 1),
        in(zones: [263, 262, 1240], flags: [256, 0, 0], planes: 1),
      ],
      fn(caster) {
        let #(refusals, warnings) = pressed(spell4_id:, caster:)
        assert refusals == []
          as {
            "Spell4 "
            <> int.to_string(spell4_id)
            <> " is cast where no zone of the chain holds flag 0x10"
          }
        assert warnings == []
          as "every type of its gate is read, so no warning is written"
      },
    )
  })
}

pub fn mount_spell_refused_in_zone_with_flag_0x10_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Zone 271 holds flag 0x10; zone 1271, which holds none, is under 1220, which does.
  list.each([2823, 38_544], fn(spell4_id) {
    list.each(
      [
        in(zones: [271], flags: [210], planes: 1),
        in(zones: [1271, 1220], flags: [0, 210], planes: 1),
      ],
      fn(caster) {
        let #(refusals, warnings) = pressed(spell4_id:, caster:)
        assert refusals == refused()
          as {
            "Spell4 "
            <> int.to_string(spell4_id)
            <> " is refused 151 where a zone of the chain holds flag 0x10"
          }
        assert warnings == []
          as "the gate decides by its rule, not as a type the server cannot read"
      },
    )
  })
}

pub fn void_gate_spells_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Spell4 38404 and 74999: the gate 38201 holds 29468 (not in the Void), among conditions on
  // casts and stealth that the default caster passes.
  list.each([38_404, 74_999], fn(spell4_id) {
    let #(refusals, warnings) =
      pressed(spell4_id:, caster: in(zones: [12], flags: [0], planes: 1))
    assert refusals == []
      as {
        "Spell4 " <> int.to_string(spell4_id) <> " is cast outside the Void"
      }
    assert warnings == [] as "its gate reads whole"
    let #(in_void, _) =
      pressed(spell4_id:, caster: in(zones: [12], flags: [0], planes: 4))
    assert in_void == refused()
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " is refused 151 for a caster in plane mask 4, the Void"
      }
  })
}

pub fn spell_with_type_226_also_stays_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Spell4 71061: its gate 35363 holds 232 and the nest 35364 (194 and 195), which reads now,
  // and 35365, whose type 226 condition the server does not read: the press is refused 151 with a
  // warning naming type 226, where a gate that read whole would cast in zone 12.
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  let assert Ok(planned) =
    spell_plan.spell_alone(tables:, sources:, spell4_id: 71_061, chain: [])
    as "Spell4 71061 plans alone"
  let assert spell_plan.CastGate(prerequisite: gate) = planned.caster_cast
    as "Spell4 71061 has a CasterCast gate"
  assert prerequisite.unread_types(prerequisite: gate) == [226]
    as "the only type of its gate the server does not read is 226"
  let #(refusals, warnings) =
    pressed(spell4_id: 71_061, caster: in(zones: [12], flags: [0], planes: 1))
  assert refusals == refused() as "the press is refused 151"
  assert list.any(warnings, string.contains(_, "226"))
    as "and the warning names type 226"
}
