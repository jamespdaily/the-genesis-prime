//// A crowd-control state row that holds its state until removed and aims past the caster
//// (`Spell4Effects.effectType.4`, flags bit 2, targetFlags 2, 3, 4 or 6), which the plan keeps
//// only in a spell whose aura ends. Expected values come from these places.
//// - The client ends a state only by 0x880, by the unit's death or when the unit is destroyed,
////   never by time, and never reads targetFlags for it (`opcode.0x880`, `0x14045dd00`).
//// - `Spell4.spellDuration` and `Spell4Base.castMethod`: the client ends an aura at the cast's
////   start plus spellDuration for castMethod 10 and a spellDuration above 0, and for no other
////   spell (`0x1407180c0`), so the node of an aura cast has an end to tell the creature.
//// - `spell_plan.control_of` (the server's choice, a guess): the client cannot settle that a
////   cast's end ends the state its row put on a creature, so the plan keeps only the rows of a
////   spell whose cast has an end, and drops the rest; a kept row behind a prerequisite the plan
////   cannot read is left out as well, where the plan refuses a row that ends by a duration.
//// - The whole table, in the nightly sweep: 205 type 4 rows have flags bit 2 and aim past the
////   caster (Spell4Effects at the commit this was written, 7185 type 4 rows); 62 of them, in 58
////   spells, are in an aura that ends and are planned; 2 more are in an aura that ends and are
////   left out behind an apply prerequisite the plan cannot read (193886 in Spell4 75218, type 15;
////   194303 in Spell4 75299, type 128); 141 are dropped: 126 in 114 spells that
////   never end (castMethod 0 with spellDuration 0: 82, castMethod 10 with spellDuration 0 or
////   below: 39, castMethod 5 or 8: 5) and 15 behind a persistence or suspend prerequisite, in
////   spells that never end (the plan drops them before it reads the prerequisite).
//// - The row is Spell4Effects 182108 (Spell4 71091, type 4, targetFlags 3, flags 2, a Knockdown
////   of the fixture), moved into Mind Burst (Spell4 32809, Spell4Base 19019), whose columns the
////   tests change.

import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_effect
import genesis_prime/shared/spell/spell_plan.{
  type PlanError, type RowReading, Applied,
}
import genesis_prime/unit/spell/effect_row_read
import gleam/dict
import gleam/list
import gleam/result
import shared/quest/prerequisite_support
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/spell_tables
import support/whole_data
import tools/owned_test
import unitest

/// Mind Burst, the spell the planted columns stand in.
const spell4_id = 32_809

/// The row read in Mind Burst with this castMethod and spellDuration, in the place the spell's
/// own rows and columns give it (`effect_row_read.places`).
fn read_in_mind_burst(
  row row: spell4_effects.Spell4Effects,
  cast_method cast_method: Int,
  spell_duration spell_duration: Int,
) -> Result(RowReading, PlanError) {
  fixture_tables.changes_deriving(
    derivations: [],
    edits: [
      #("Spell4", spell4_id, [#("spellDuration", Integer(spell_duration))]),
      #("Spell4Base", 19_019, [#("castMethod", Integer(cast_method))]),
    ],
    body: fn(tables) {
      let row = spell4_effects.Spell4Effects(..row, spell_id: spell4_id)
      let place = effect_row_read.places(tables:, effects: [row])(spell4_id)
      spell_plan.read_row(
        tables:,
        sources: spell_plan.sources_of(tables:),
        place:,
        effect: row,
      )
    },
  )
}

/// The until-removed Knockdown row of the fixture, aimed by these flags.
fn state_row(target_flags target_flags: Int) -> spell4_effects.Spell4Effects {
  spell4_effects.Spell4Effects(
    ..spell_tables.effect_row_in(tables: fixture_tables.shared(), id: 182_108),
    target_flags:,
  )
}

pub fn an_until_removed_state_row_past_the_caster_in_an_aura_that_ends_is_planned_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([2, 3, 4, 6], fn(target_flags) {
    let assert Ok(Applied(spell_plan.ReadEffects(effects: [planned]))) =
      read_in_mind_burst(
        row: state_row(target_flags:),
        cast_method: 10,
        spell_duration: 7000,
      )
      as "a row with flags bit 2 past the caster is planned in a spell whose aura ends"
    let assert spell_plan.ControlEffect(control:) = planned.kind
      as "it is planned as a crowd-control state"
    assert control.row.lasts == lasts.UntilRemoved
      as "it keeps no duration: the creature holds it until its aura's node ends"
    assert control.effect_id == Spell4EffectsId(182_108)
  })
}

pub fn an_until_removed_state_row_past_the_caster_in_a_spell_that_never_ends_stays_dropped_with_its_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(0, 0, "castMethod 0 and spellDuration 0"),
      #(
        0,
        7000,
        "castMethod 0: the client reads spellDuration for method 10 only",
      ),
      #(5, 7000, "castMethod 5"),
      #(8, 7000, "castMethod 8"),
      #(
        10,
        0,
        "castMethod 10 and spellDuration 0: the client has no end for it",
      ),
      #(10, -1, "castMethod 10 and spellDuration -1: the aura never runs out"),
    ],
    fn(spell) {
      let #(cast_method, spell_duration, why) = spell
      list.each([2, 3, 4, 6], fn(target_flags) {
        assert read_in_mind_burst(
            row: state_row(target_flags:),
            cast_method:,
            spell_duration:,
          )
          == Ok(spell_plan.LeftOut(why: spell_plan.StateUntilRemovedNotRead))
          as {
            "a state row of " <> why <> " is dropped, as a state nothing ends"
          }
      })
    },
  )
}

pub fn an_until_removed_state_row_behind_persistence_or_suspend_stays_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let gated = [
    spell4_effects.Spell4Effects(
      ..state_row(target_flags: 3),
      prerequisite_id_caster_persistence: 1,
    ),
    spell4_effects.Spell4Effects(
      ..state_row(target_flags: 3),
      prerequisite_id_target_persistence: 1,
    ),
    spell4_effects.Spell4Effects(
      ..state_row(target_flags: 3),
      prerequisite_id_target_suspend: 1,
    ),
  ]
  list.each(gated, fn(row) {
    assert read_in_mind_burst(row:, cast_method: 10, spell_duration: 7000)
      == Error(spell_plan.ControlPersistenceNotRead(
        spell4_id:,
        effect_id: row.id,
      ))
      as "a row that would be planned is refused behind a persistence or suspend prerequisite, since no creature rule holds that"
    assert read_in_mind_burst(row:, cast_method: 10, spell_duration: 0)
      == Ok(spell_plan.LeftOut(why: spell_plan.StateUntilRemovedNotRead))
      as "a row of a spell that never ends is dropped before the prerequisite is read, as it was"
  })
}

/// The row in Mind Burst (cast method 10, spellDuration 7000) behind the planted Prerequisite
/// 99907 of one condition of this type, held in the column `gate` names.
fn read_behind_gate(
  row row: spell4_effects.Spell4Effects,
  condition_type condition_type: Int,
  gate gate: fn(spell4_effects.Spell4Effects) -> spell4_effects.Spell4Effects,
) -> Result(RowReading, PlanError) {
  let rows = fixture_tables.rows()
  let table = prerequisite.schema.table
  let held = dict.get(rows, table) |> result.unwrap(or: [])
  let rows =
    dict.insert(rows, table, [
      spell_tables.prerequisite_row(id: 99_907, flags: 0, conditions: [
        #(condition_type, 1, 0, 48_404),
      ]),
      ..held
    ])
  let assert Ok(rows) =
    fixture_tables.change_all(rows:, edits: [
      #("Spell4", spell4_id, [#("spellDuration", Integer(7000))]),
      #("Spell4Base", 19_019, [#("castMethod", Integer(10))]),
    ])
    as "the fixture holds Mind Burst's rows"
  fixture_tables.on_rows_deriving(
    rows:,
    reaching: [],
    derivations: [],
    body: fn(tables) {
      let row = gate(spell4_effects.Spell4Effects(..row, spell_id: spell4_id))
      let place = effect_row_read.places(tables:, effects: [row])(spell4_id)
      spell_plan.read_row(
        tables:,
        sources: spell_plan.sources_of(tables:),
        place:,
        effect: row,
      )
    },
  )
}

pub fn an_until_removed_state_row_in_an_aura_that_ends_behind_a_gate_the_plan_cannot_read_is_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let unread = prerequisite_support.unread_type()
  list.each(
    [
      #("a caster apply gate of an undecoded type", unread, fn(row) {
        spell4_effects.Spell4Effects(
          ..row,
          prerequisite_id_caster_apply: 99_907,
        )
      }),
      #("a target apply gate of an undecoded type", unread, fn(row) {
        spell4_effects.Spell4Effects(
          ..row,
          prerequisite_id_target_apply: 99_907,
        )
      }),
      #("a target apply gate on the casts a struck unit holds", 15, fn(row) {
        spell4_effects.Spell4Effects(
          ..row,
          prerequisite_id_target_apply: 99_907,
        )
      }),
    ],
    fn(gated) {
      let #(why, condition_type, gate) = gated
      assert read_behind_gate(
          row: state_row(target_flags: 3),
          condition_type:,
          gate:,
        )
        == Ok(spell_plan.LeftOut(why: spell_plan.StateGateNotRead))
        as {
          "a state row until removed behind "
          <> why
          <> " is left out with its own reason"
        }
      assert result.is_error(read_behind_gate(
        row: spell4_effects.Spell4Effects(
          ..state_row(target_flags: 3),
          flags: 0,
          duration_time: 5000,
        ),
        condition_type:,
        gate:,
      ))
        as {
          "a state row with a duration behind "
          <> why
          <> " is still refused: only a state until removed is left out"
        }
    },
  )
}

pub fn every_until_removed_state_row_past_the_caster_is_planned_refused_or_dropped_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let rows =
    spell_tables.rows_read_where(tables:, keep: fn(effect) {
      effect.effect_type == 4
      && spell_effect.has_flag(flags: effect.flags, bit: 2)
      && case spell_plan.aim_of(target_flags: effect.target_flags) {
        Ok(aim) -> spell_plan.reaches_past_caster(aim:)
        Error(Nil) -> False
      }
    })
  assert list.length(rows) == 205
    as "205 CCStateSet rows have flags bit 2 and aim past the caster"
  let of_class = fn(keep: fn(Result(RowReading, PlanError)) -> Bool) {
    list.filter(rows, fn(found) { keep(found.1) })
  }
  let planned =
    of_class(fn(read) {
      result.map(read, fn(reading) {
        case reading {
          spell_plan.LeftOut(..) -> False
          _ -> True
        }
      })
      |> result.unwrap(or: False)
    })
  let dropped =
    of_class(fn(read) {
      read == Ok(spell_plan.LeftOut(why: spell_plan.StateUntilRemovedNotRead))
    })
  let refused = of_class(fn(read) { result.is_error(read) })
  let gate_left_out =
    of_class(fn(read) {
      read == Ok(spell_plan.LeftOut(why: spell_plan.StateGateNotRead))
    })
  assert list.length(planned) == 62 as "62 rows are planned"
  assert refused == []
    as "no row is refused: a row behind a persistence prerequisite is in a spell that never ends and is dropped first"
  assert list.map(gate_left_out, fn(found) { { found.0 }.id })
    == [193_886, 194_303]
    as "two rows, in aura spells that end, are left out behind a prerequisite the plan cannot read (type 15 in Spell4 75218, type 128 in Spell4 75299)"
  assert list.length(dropped) == 141 as "141 rows are dropped"
  let spells = fn(found: List(#(spell4_effects.Spell4Effects, a))) {
    list.map(found, fn(one) { { one.0 }.spell_id }) |> list.unique
  }
  let columns_of = fn(found: #(spell4_effects.Spell4Effects, a)) {
    let assert Ok(columns) =
      spell_tables.aura_columns_of(tables:, spell4_id: { found.0 }.spell_id)
      as "a spell of a row has its Spell4 and Spell4Base"
    columns
  }
  assert list.length(spells(planned)) == 58
    as "the planned rows are in 58 spells"
  assert list.all(planned, fn(found) {
    spell_tables.ends_as_aura(columns: columns_of(found))
  })
    as "every planned row is in a spell whose aura ends"
  assert list.all(gate_left_out, fn(found) {
    spell_tables.ends_as_aura(columns: columns_of(found))
  })
    as "each row left out behind a gate is in a spell whose aura ends"
  assert list.all(dropped, fn(found) {
    !spell_tables.ends_as_aura(columns: columns_of(found))
  })
    as "no dropped row is in a spell whose aura ends"
  let behind_persistence = fn(found: #(spell4_effects.Spell4Effects, a)) {
    let effect = found.0
    effect.prerequisite_id_caster_persistence != 0
    || effect.prerequisite_id_target_persistence != 0
    || effect.prerequisite_id_target_suspend != 0
  }
  let #(gated, ungated) = list.partition(dropped, behind_persistence)
  assert list.length(gated) == 15
    as "15 dropped rows are behind a persistence or suspend prerequisite"
  assert list.length(ungated) == 126 as "126 dropped rows are not"
  assert list.length(spells(ungated)) == 114
    as "the 126 rows are in 114 spells that never end"
  let count = fn(keep: fn(spell_tables.AuraColumns) -> Bool) {
    list.count(ungated, fn(found) { keep(columns_of(found)) })
  }
  assert count(fn(columns) {
      columns.cast_method == 0 && columns.spell_duration == 0
    })
    == 82
    as "82 rows are of castMethod 0 with spellDuration 0"
  assert count(fn(columns) {
      columns.cast_method == 10 && columns.spell_duration <= 0
    })
    == 39
    as "39 rows are of castMethod 10 with spellDuration 0 or below"
  assert count(fn(columns) {
      columns.cast_method == 5 || columns.cast_method == 8
    })
    == 5
    as "5 rows are of castMethod 5 or 8"
}
